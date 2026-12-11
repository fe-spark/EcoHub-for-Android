import 'package:ecohub_android/components/player/player_playback_controller.dart';
import 'package:ecohub_android/components/player/player_view_fallback.dart';
import 'package:ecohub_android/services/hls_clean_url.dart';
import 'package:ecohub_android/utils/app_settings_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeVideoPlayerController extends VideoPlayerController {
  final Future<void> Function(_FakeVideoPlayerController self)? onInitialize;
  bool disposed = false;
  bool played = false;
  bool paused = false;
  Duration? seekedTo;

  _FakeVideoPlayerController(
    super.url, {
    super.viewType,
    this.onInitialize,
  }) : super.networkUrl();

  @override
  Future<void> initialize() async {
    if (onInitialize != null) {
      await onInitialize!(this);
    }
    value = value.copyWith(
      isInitialized: true,
      duration: const Duration(minutes: 10),
      size: const Size(1920, 1080),
    );
  }

  @override
  Future<void> play() async {
    played = true;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    paused = true;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seekedTo = position;
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    value = value.copyWith(volume: volume);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PlayerViewFallback.resetForTest();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    PlayerViewFallback.resetForTest();
  });

  group('PlayerViewFallback & PlayerPlaybackController', () {
    test('falls back to platformView on Android when MediaCodecVideoRenderer fails during initialize', () async {
      final requestedViewTypes = <VideoViewType>[];
      final createdControllers = <_FakeVideoPlayerController>[];

      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          requestedViewTypes.add(viewType);
          final fake = _FakeVideoPlayerController(
            uri,
            viewType: viewType,
            onInitialize: (_) async {
              if (viewType == VideoViewType.textureView) {
                throw PlatformException(
                  code: 'VideoError',
                  message:
                      'Video player had error k0.j: MediaCodecVideoRenderer error, index=0, format=Format(0, null, video/mp2t, video/avc, avc1.640028, -1, null, [1920, 1088, -1.0, ColorInfo(Unset color space, Unset color range, Unset color transfer, false, 8bit Luma, 8bit Chroma)], [-1, -1]), format_supported=YES, null, null',
                );
              }
            },
          );
          createdControllers.add(fake);
          return fake;
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.initPlayer('https://example.com/test.m3u8', initialTime: 12);

      expect(requestedViewTypes, [
        VideoViewType.textureView,
        VideoViewType.platformView,
      ]);
      expect(createdControllers.first.disposed, isTrue);
      expect(createdControllers.last.disposed, isFalse);
      expect(createdControllers.last.seekedTo, const Duration(seconds: 12));
      expect(ctrl.activeViewType, VideoViewType.platformView);
      expect(ctrl.errorText, isEmpty);
      expect(ctrl.isReady, isTrue);
      expect(ctrl.isPlaying, isTrue);
      expect(PlayerViewFallback.preferPlatformView, isTrue);

      // 同一会话后续打开直接走 platformView，不再先失败一次
      requestedViewTypes.clear();
      await ctrl.initPlayer('https://example.com/next.m3u8');
      expect(requestedViewTypes, [VideoViewType.platformView]);
    });

    test('does not fall back for non-renderer network/source errors', () async {
      final requestedViewTypes = <VideoViewType>[];
      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          requestedViewTypes.add(viewType);
          return _FakeVideoPlayerController(
            uri,
            viewType: viewType,
            onInitialize: (_) async {
              throw PlatformException(
                code: 'VideoError',
                message: 'Video player had error: Source error (HTTP 404)',
              );
            },
          );
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.initPlayer('https://example.com/missing.m3u8');

      expect(requestedViewTypes, [VideoViewType.textureView]);
      expect(PlayerViewFallback.preferPlatformView, isFalse);
      expect(ctrl.errorText, contains('视频加载失败:'));
      expect(ctrl.isOpening, isFalse);
      expect(ctrl.isPlaying, isFalse);
    });

    test('does not fall back on non-Android platforms', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final requestedViewTypes = <VideoViewType>[];
      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          requestedViewTypes.add(viewType);
          return _FakeVideoPlayerController(
            uri,
            viewType: viewType,
            onInitialize: (_) async {
              throw PlatformException(
                code: 'VideoError',
                message: 'MediaCodecVideoRenderer error',
              );
            },
          );
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.initPlayer('https://example.com/test.m3u8');

      expect(requestedViewTypes, [VideoViewType.textureView]);
      expect(PlayerViewFallback.preferPlatformView, isFalse);
      expect(ctrl.errorText, contains('视频加载失败:'));
    });

    test('falls back when MediaCodecVideoRenderer error arrives asynchronously via controller value', () async {
      final requestedViewTypes = <VideoViewType>[];
      late _FakeVideoPlayerController firstController;
      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          requestedViewTypes.add(viewType);
          final fake = _FakeVideoPlayerController(uri, viewType: viewType);
          if (viewType == VideoViewType.textureView) {
            firstController = fake;
          }
          return fake;
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.initPlayer('https://example.com/test.m3u8');
      expect(ctrl.activeViewType, VideoViewType.textureView);

      firstController.value = VideoPlayerValue.erroneous(
        'Video player had error k0.j: MediaCodecVideoRenderer error',
      );
      await Future<void>.delayed(Duration.zero);

      expect(requestedViewTypes, [
        VideoViewType.textureView,
        VideoViewType.platformView,
      ]);
      expect(ctrl.activeViewType, VideoViewType.platformView);
      expect(ctrl.errorText, isEmpty);
      expect(ctrl.isReady, isTrue);
    });

    test('reports error when runtime error occurs after already using platformView', () async {
      PlayerViewFallback.markPreferPlatformView();
      late _FakeVideoPlayerController pvController;
      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          pvController = _FakeVideoPlayerController(uri, viewType: viewType);
          return pvController;
        },
      );
      addTearDown(ctrl.dispose);

      await ctrl.initPlayer('https://example.com/test.m3u8');
      expect(ctrl.activeViewType, VideoViewType.platformView);

      pvController.value = VideoPlayerValue.erroneous(
        'Video player had error: MediaCodecVideoRenderer error',
      );

      expect(ctrl.errorText, '视频加载失败: Video player had error: MediaCodecVideoRenderer error');
      expect(ctrl.isOpening, isFalse);
      expect(ctrl.isPlaying, isFalse);
    });

    testWidgets('marks isBuffering when position stalls without platform buffering flag', (tester) async {
      try {
        late _FakeVideoPlayerController pvController;
        final ctrl = PlayerPlaybackController(
          controllerFactory: (uri, {required VideoViewType viewType}) {
            pvController = _FakeVideoPlayerController(uri, viewType: viewType);
            return pvController;
          },
        );
        addTearDown(ctrl.dispose);

        await ctrl.initPlayer('https://example.com/test.m3u8');
        await tester.pump();
        expect(ctrl.isBuffering, isFalse);

        // 短于 2s 窗口（正常 1s 粒度更新）不会误报缓冲
        await tester.pump(const Duration(milliseconds: 1000));
        expect(ctrl.isBuffering, isFalse);

        // 超过 2s 位置未变化（即使底层 isBuffering 为 false），自动标为缓冲卡顿
        await tester.pump(const Duration(milliseconds: 1100));
        expect(ctrl.isBuffering, isTrue);

        // 恢复推进后自动取消缓冲态
        pvController.value = pvController.value.copyWith(
          position: const Duration(seconds: 2),
          isPlaying: true,
          isBuffering: false,
        );
        await tester.pump();
        expect(ctrl.isBuffering, isFalse);

        // 用户暂停时不会误报缓冲
        ctrl.pause();
        await tester.pump(const Duration(milliseconds: 1000));
        expect(ctrl.isBuffering, isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('plays cloud clean url and falls back to the original stream', () async {
      SharedPreferences.setMockInitialValues({});
      await AppSettingsManager.instance.init();
      await AppSettingsManager.instance.setAdFilterEnabled(true);

      final messages = <String>[];
      final openedUris = <Uri>[];
      final ctrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          openedUris.add(uri);
          return _FakeVideoPlayerController(uri, viewType: viewType);
        },
        cloudPlanner: (rawUrl, {required enabled, required allowAdFilter}) {
          if (!enabled || !allowAdFilter) return CloudHlsPlay(playUrl: rawUrl);
          return const CloudHlsPlay(playUrl: 'http://127.0.0.1:18080/clean.m3u8?id=1', viaCloud: true);
        },
        summaryReader: (_) async => '已跳过 2 段插播广告 · 约 10 秒',
      );
      addTearDown(() async {
        ctrl.dispose();
        await AppSettingsManager.instance.setAdFilterEnabled(false);
      });
      ctrl.onAdFiltered = messages.add;

      await ctrl.initPlayer('https://cdn.example.com/vod/test.m3u8');
      await Future<void>.delayed(Duration.zero);

      expect(openedUris, [Uri.parse('http://127.0.0.1:18080/clean.m3u8?id=1')]);
      expect(messages, ['已跳过 2 段插播广告 · 约 10 秒']);

      messages.clear();
      final zeroCtrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          return _FakeVideoPlayerController(uri, viewType: viewType);
        },
        cloudPlanner: (rawUrl, {required enabled, required allowAdFilter}) {
          if (!enabled || !allowAdFilter) return CloudHlsPlay(playUrl: rawUrl);
          return CloudHlsPlay(playUrl: rawUrl, viaCloud: true);
        },
        summaryReader: (_) async => '广告过滤已开启 · 跳过 0 段广告',
      );
      addTearDown(zeroCtrl.dispose);
      zeroCtrl.onAdFiltered = messages.add;

      await zeroCtrl.initPlayer('https://cdn.example.com/vod/clean.m3u8');
      await Future<void>.delayed(Duration.zero);
      expect(messages, ['广告过滤已开启 · 跳过 0 段广告']);

      final fallbackCtrl = PlayerPlaybackController(
        controllerFactory: (uri, {required VideoViewType viewType}) {
          if (uri.host == '127.0.0.1') {
            throw StateError('filtered manifest failed');
          }
          return _FakeVideoPlayerController(uri, viewType: viewType);
        },
        cloudPlanner: (rawUrl, {required enabled, required allowAdFilter}) {
          if (!enabled || !allowAdFilter) return CloudHlsPlay(playUrl: rawUrl);
          return const CloudHlsPlay(playUrl: 'http://127.0.0.1:18080/clean.m3u8?id=2', viaCloud: true);
        },
        summaryReader: (_) async => null,
      );
      addTearDown(fallbackCtrl.dispose);

      await fallbackCtrl.initPlayer('https://cdn.example.com/vod/resume.m3u8', initialTime: 185);
      await Future<void>.delayed(Duration.zero);
      expect(fallbackCtrl.controller?.value.position, const Duration(seconds: 185));
    });
  });
}
