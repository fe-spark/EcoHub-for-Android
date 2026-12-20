import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../utils/server_config_manager.dart';

/// 视频控制器创建工厂类型
typedef VideoControllerFactory = VideoPlayerController Function(
  Uri uri, {
  required VideoViewType viewType,
});

/// 控制器打开结果
class OpenedVideoController {
  final VideoPlayerController controller;
  final VideoViewType viewType;

  const OpenedVideoController({
    required this.controller,
    required this.viewType,
  });
}

/// Android 播放器视图渲染回退策略：
/// 部分华为/荣耀等设备（如 HarmonyOS 3/4 API > 29）在使用默认的
/// `VideoViewType.textureView`（ImageReaderSurfaceProducer）时，硬件解码器可能抛出
/// `MediaCodecVideoRenderer error`。检测到渲染器或 Surface 异常后自动回退为
/// `VideoViewType.platformView`（原生 SurfaceView）并在当前会话记住该偏好。
class PlayerViewFallback {
  static bool _preferPlatformView = false;

  static const List<String> _rendererErrorKeywords = [
    'mediacodecvideorenderer',
    'mediacodec',
    'decoderinitializationexception',
    'video codec error',
    'imagereader',
    'hardwarebuffer',
    'nbuffercountactual',
    '0xfffffc0e',
  ];

  /// 当前运行平台是否为 Android（排除 Web）
  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 当前会话是否已标记优先使用 platformView
  @visibleForTesting
  static bool get preferPlatformView => _preferPlatformView;

  /// 重置测试状态
  @visibleForTesting
  static void resetForTest() {
    _preferPlatformView = false;
  }

  /// 默认网络视频控制器工厂（同源清洗地址自动附带登录 Cookie）
  static VideoPlayerController defaultFactory(
    Uri uri, {
    required VideoViewType viewType,
  }) {
    final headers = ServerConfigManager.instance.authHeadersForUrl(uri.toString());
    return VideoPlayerController.networkUrl(
      uri,
      httpHeaders: headers,
      viewType: viewType,
    );
  }

  /// 解析本次初始化应使用的视图类型
  static VideoViewType resolveInitialViewType() {
    if (isAndroid && _preferPlatformView) {
      return VideoViewType.platformView;
    }
    return VideoViewType.textureView;
  }

  /// 判断当前异常是否应从 textureView 回退到 platformView
  static bool shouldFallback(
    Object error, {
    required VideoViewType currentViewType,
  }) {
    if (!isAndroid || currentViewType != VideoViewType.textureView) {
      return false;
    }
    return isRendererOrSurfaceError(error);
  }

  /// 记录当前会话优先使用 platformView
  static void markPreferPlatformView() {
    _preferPlatformView = true;
  }

  /// 判断异常是否属于解码器/渲染器/Surface 兼容问题（排除纯网络/资源错误）
  static bool isRendererOrSurfaceError(Object error) {
    final text = _extractErrorText(error).toLowerCase();
    for (final keyword in _rendererErrorKeywords) {
      if (text.contains(keyword)) return true;
    }
    return false;
  }

  /// 打开并初始化视频控制器；若在 Android 上触发渲染器/Surface 异常则自动降级为 platformView 重试
  static Future<OpenedVideoController?> openController({
    required Uri uri,
    required VideoControllerFactory factory,
    required bool Function() isStale,
  }) {
    return _attemptOpen(
      uri: uri,
      factory: factory,
      viewType: resolveInitialViewType(),
      isStale: isStale,
    );
  }

  static Future<OpenedVideoController?> _attemptOpen({
    required Uri uri,
    required VideoControllerFactory factory,
    required VideoViewType viewType,
    required bool Function() isStale,
  }) async {
    VideoPlayerController? controller;
    try {
      controller = factory(uri, viewType: viewType);
      await controller.initialize();
      if (isStale()) {
        controller.dispose().catchError((_) {});
        return null;
      }
      return OpenedVideoController(controller: controller, viewType: viewType);
    } catch (e) {
      controller?.dispose().catchError((_) {});
      if (isStale()) return null;
      if (shouldFallback(e, currentViewType: viewType)) {
        markPreferPlatformView();
        return _attemptOpen(
          uri: uri,
          factory: factory,
          viewType: VideoViewType.platformView,
          isStale: isStale,
        );
      }
      rethrow;
    }
  }

  static String _extractErrorText(Object error) {
    if (error is PlatformException) {
      return '${error.code} ${error.message ?? ''} ${error.details ?? ''}';
    }
    return error.toString();
  }
}
