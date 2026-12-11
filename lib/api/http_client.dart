import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../utils/server_config_manager.dart';
import '../utils/source_guard.dart';
import '../utils/app_version_util.dart';
import '../utils/telemetry_reporter.dart';
import '../services/server_compat.dart';

class ApiResponse {
  final int code;
  final String msg;
  final dynamic data;

  /// 响应顶层的 meta（如弹幕接口的本站 / 全网条数与全网拉取结果），没有时为 null
  final dynamic meta;

  ApiResponse({required this.code, required this.msg, this.data, this.meta});

  factory ApiResponse.fromJson(Map<String, dynamic> json) {
    return ApiResponse(
      code: json['code'] is int
          ? json['code']
          : (int.tryParse('${json['code']}') ?? -1),
      msg: '${json['msg'] ?? ''}',
      data: json['data'],
      meta: json['meta'],
    );
  }
}

class HttpStatusException implements Exception {
  final int statusCode;
  final String message;

  const HttpStatusException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ConnectionResult {
  final bool ok;
  final String? message;
  final bool isPrivate;

  const ConnectionResult({
    required this.ok,
    this.message,
    this.isPrivate = false,
  });
}

/// HTTP 客户端单例
class HttpClient {
  static final HttpClient _instance = HttpClient._internal();
  static void Function(String hint)? onMaintenance;
  String _userAgent = '';

  factory HttpClient() => _instance;
  static HttpClient get instance => _instance;

  HttpClient._internal();

  Future<String> _resolveUserAgent() async {
    if (_userAgent.isNotEmpty) return _userAgent;
    try {
      final version = await AppVersionUtil.getVersionName();
      _userAgent = version.isNotEmpty ? 'EcoHub-App/$version' : 'EcoHub-App';
    } catch (_) {
      _userAgent = 'EcoHub-App';
    }
    return _userAgent;
  }

  Future<ApiResponse> get(
    String path, {
    Map<String, dynamic>? params,
    int timeoutMs = 15000,
  }) async {
    final manager = ServerConfigManager.instance;
    String url;
    try {
      url = manager.buildApiUrl(path);
    } catch (e) {
      SourceGuard.intercept();
      rethrow;
    }

    if (params != null && params.isNotEmpty) {
      final queryPairs = <String>[];
      params.forEach((k, v) {
        if (v != null && '$v'.trim().isNotEmpty) {
          queryPairs.add(
            '${Uri.encodeComponent(k)}=${Uri.encodeComponent('$v')}',
          );
        }
      });
      if (queryPairs.isNotEmpty) {
        url += (url.contains('?') ? '&' : '?') + queryPairs.join('&');
      }
    }

    return _send(url, timeoutMs);
  }
  Future<ApiResponse> post(
    String path, {
    dynamic data,
    int timeoutMs = 15000,
  }) async {
    final manager = ServerConfigManager.instance;
    String url;
    try {
      url = manager.buildApiUrl(path);
    } catch (e) {
      SourceGuard.intercept();
      rethrow;
    }
    final userAgent = await _resolveUserAgent();
    String deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_) {}
    final provideKey = manager.provideKey;

    try {
      final res = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'User-Agent': userAgent,
          if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
          if (deviceId.isNotEmpty) 'Device-Id': deviceId,
          if (provideKey.isNotEmpty) 'X-Provide-Key': provideKey,
        },
        body: data != null ? jsonEncode(data) : null,
      ).timeout(Duration(milliseconds: timeoutMs));

      if (res.statusCode != 200) {
        String errMsg = 'HTTP ${res.statusCode}';
        dynamic parsedBody;
        try {
          parsedBody = jsonDecode(utf8.decode(res.bodyBytes));
          if (parsedBody is Map &&
              parsedBody['msg'] != null &&
              parsedBody['msg'].toString().isNotEmpty) {
            errMsg = parsedBody['msg'].toString();
          }
        } catch (_) {}
        _checkPrivateIntercept(res.statusCode, parsedBody, errMsg);
        _checkMaintenanceIntercept(res.statusCode, errMsg);
        if (res.statusCode >= 500 && res.statusCode != 503) {
          TelemetryReporter.instance.captureError(
            HttpStatusException(res.statusCode, errMsg),
            null,
            'android.api',
            {'http.status': '${res.statusCode}', 'url': url},
          );
        }
        throw HttpStatusException(res.statusCode, errMsg);
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is Map<String, dynamic>) {
        return ApiResponse.fromJson(body);
      } else if (body is Map) {
        return ApiResponse.fromJson(body.map((k, v) => MapEntry('$k', v)));
      }
      throw Exception('响应格式错误');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('网络请求失败');
    }
  }

  void trackView(
    String action, [
    String resource = '',
    String page = '',
    String deviceModel = '',
    String resourceCat = '',
    String resourceTitle = '',
    String collectSource = '',
  ]) {
    if (!TelemetryReporter.instance.isAnalyticsEnabled) return;
    _sendTrack(
      action,
      resource,
      page,
      deviceModel,
      resourceCat,
      resourceTitle,
      collectSource,
    ).catchError((_) {});
  }

  Future<void> _sendTrack(
    String action,
    String resource,
    String page,
    String deviceModel,
    String resourceCat,
    String resourceTitle,
    String collectSource,
  ) async {
    final manager = ServerConfigManager.instance;
    String url;
    try {
      url = manager.buildApiUrl(
        ServerCompat.instance.endpoint(ApiEndpoint.statsView),
      );
    } catch (_) {
      return;
    }
    final userAgent = await _resolveUserAgent();
    String version = '';
    try {
      version = await AppVersionUtil.getVersionName();
    } catch (_) {}

    final source = Platform.isAndroid
        ? 'android'
        : (Platform.isIOS ? 'ios' : 'app');
    String deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_) {}
    final resolvedModel = deviceModel.trim().isNotEmpty
        ? deviceModel.trim()
        : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'
              .trim();
    final screen = _trackScreen();
    final provideKey = manager.provideKey;

    try {
      await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': userAgent,
              if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
              if (deviceId.isNotEmpty) 'Device-Id': deviceId,
              if (provideKey.isNotEmpty) 'X-Provide-Key': provideKey,
            },
            body: jsonEncode({
              'source': source,
              if (collectSource.trim().isNotEmpty)
                'collect_source': collectSource.trim(),
              'action': action,
              'resource': resource,
              'page': page.isNotEmpty ? page : action,
              if (resourceCat.isNotEmpty) 'resource_cat': resourceCat,
              if (resourceTitle.isNotEmpty) 'resource_title': resourceTitle,
              'app_version': version,
              'device_model': resolvedModel,
              'device_id': deviceId,
              if (screen.isNotEmpty) 'screen': screen,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  String _trackScreen() {
    final view = PlatformDispatcher.instance.views.firstOrNull;
    if (view == null || view.devicePixelRatio <= 0) {
      return '';
    }
    final size = view.physicalSize / view.devicePixelRatio;
    final w = size.width.round();
    final h = size.height.round();
    if (w <= 0 || h <= 0) {
      return '';
    }
    return '${w}x$h';
  }

  @visibleForTesting
  String formatConnectionError(dynamic error) => _formatConnectionError(error);

  String _formatConnectionError(dynamic error) {
    final msg = error.toString().replaceFirst('Exception: ', '').trim();
    final lower = msg.toLowerCase();

    // 1. 服务未启动、网关异常或拒绝连接，统一归为服务错误
    if (lower.contains('502') ||
        lower.contains('503') ||
        lower.contains('504') ||
        lower.contains('bad gateway') ||
        lower.contains('gateway timeout') ||
        lower.contains('service unavailable') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('failed to connect') ||
        lower.contains('connection failed') ||
        lower.contains('socketexception') ||
        lower.contains('errno = 111') ||
        lower.contains('errno = 61')) {
      return '服务未启动或网关异常 (服务错误)';
    }

    // 2. 超时
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return '连接超时，服务可能未启动或网络不可达';
    }

    // 3. 域名/地址解析失败
    if (lower.contains('nodename nor servname') ||
        lower.contains('host lookup') ||
        lower.contains('failed host lookup')) {
      return '无法解析软件源地址，请检查域名或网络';
    }

    return msg.isNotEmpty ? msg : '服务未启动或网关异常 (服务错误)';
  }

  Future<ConnectionResult> testConnection(String baseUrl) async {
    final raw = baseUrl.trim();
    if (raw.isEmpty) {
      return const ConnectionResult(ok: false, message: '请输入有效的软件源地址');
    }
    final manager = ServerConfigManager.instance;
    final origin = ServerConfigManager.stripApiSuffix(
      manager.normalizeRaw(baseUrl),
    );
    if (origin.isEmpty || origin == 'https://' || origin == 'http://') {
      return const ConnectionResult(ok: false, message: '请输入有效的软件源地址');
    }

    final key = ServerConfigManager.extractProvideKey(baseUrl);
    SourceGuard.beginSkip();
    try {
      final query = key.isNotEmpty ? '?key=${Uri.encodeComponent(key)}' : '';
      // 优先探测专有端点 /api/provide/app，可直接检验私有化与订阅密钥
      try {
        final response = await _send(
          '$origin/api/provide/app$query',
          5000,
          customKey: key,
        );
        if (response.code == 1 || response.code == 0) {
          await ServerCompat.instance.updateFromProvideApp(response.data, ServerConfigManager.hostScope(origin));
          return const ConnectionResult(ok: true);
        }
      } catch (appErr) {
        final msg = appErr.toString().replaceFirst('Exception: ', '');
        final lower = msg.toLowerCase();

        // 优先拦截 502/503/504 与拒绝连接等服务错误，防止误判为私有化
        if (isServiceMaintenanceError(appErr)) {
          return const ConnectionResult(
            ok: false,
            message: '站点系统维护中，请稍后再试',
          );
        }
        if (lower.contains('502') ||
            lower.contains('503') ||
            lower.contains('504') ||
            lower.contains('bad gateway') ||
            lower.contains('gateway timeout') ||
            lower.contains('service unavailable') ||
            lower.contains('connection refused') ||
            lower.contains('connection reset') ||
            lower.contains('socketexception')) {
          return ConnectionResult(
            ok: false,
            message: _formatConnectionError(appErr),
          );
        }

        // 明确包含私有化或订阅密钥提示
        if (msg.contains('私有化') || msg.contains('订阅密钥')) {
          return ConnectionResult(ok: false, isPrivate: true, message: msg);
        }

        // TODO(清理v2兼容): 若 /api/provide/app 返回 404（早期 v2.x 服务端），兜底探测 /api/health 并降级为 v2。
        // 停止支持 v2.x 时移除此 404 降级分支；服务端 /api/health 现已作为就绪/维护健康检查公开端点长期保留。
        if (msg.contains('404')) {
          final healthRes = await _send(
            '$origin/api/health$query',
            5000,
            customKey: key,
          );
          if (healthRes.code == 0) {
            await ServerCompat.instance.markFallbackV2(ServerConfigManager.hostScope(origin));
            return const ConnectionResult(ok: true);
          }
        }
        rethrow;
      }
      return const ConnectionResult(ok: true);
    } catch (e) {
      if (isServiceMaintenanceError(e)) {
        return const ConnectionResult(
          ok: false,
          message: '站点系统维护中，请稍后再试',
        );
      }
      return ConnectionResult(ok: false, message: _formatConnectionError(e));
    } finally {
      SourceGuard.endSkip();
    }
  }

  Future<bool> checkPrivateAccessValid({int timeoutMs = 5000}) async {
    final manager = ServerConfigManager.instance;
    final cachedUrl = manager.getCachedServerUrl();
    if (cachedUrl.isEmpty) return true;
    final origin = ServerConfigManager.stripApiSuffix(
      manager.normalizeRaw(cachedUrl),
    );
    if (origin.isEmpty || origin == 'https://' || origin == 'http://') {
      return true;
    }
    final key = manager.provideKey;
    if (key.isEmpty) {
      return false;
    }
    try {
      await _send(
        '$origin/api/provide/app',
        timeoutMs,
        customKey: key,
        interceptOnAuthFail: false,
      );
      return true;
    } catch (e) {
      return !isPrivateAuthError(e);
    }
  }

  static bool isPrivateAuthError(Object e) {
    if (e is HttpStatusException &&
        (e.statusCode == 401 || e.statusCode == 403)) {
      return true;
    }
    final msg = e.toString();
    return msg.contains('私有化') ||
        msg.contains('订阅密钥') ||
        msg.contains('HTTP 401') ||
        msg.contains('HTTP 403');
  }

  static bool isServiceMaintenanceError(Object e) {
    if (e is HttpStatusException && e.statusCode == 503) {
      return true;
    }
    final msg = e.toString();
    return msg.contains('HTTP 503') || msg.contains('系统维护中');
  }

  static void _checkMaintenanceIntercept(int statusCode, String errMsg) {
    if (statusCode != 503 || SourceGuard.isSkipping) return;
    final trimmed = errMsg.trim();
    final hint = (trimmed.isNotEmpty && trimmed != 'HTTP 503') ? trimmed : '';
    onMaintenance?.call(hint);
  }

  static void _checkPrivateIntercept(
    int statusCode,
    dynamic body,
    String errMsg,
  ) {
    if (statusCode != 401 && statusCode != 403) return;
    final isPrivatePayload =
        body is Map &&
        body['data'] is Map &&
        body['data']['private_access'] == true;
    if (isPrivatePayload ||
        errMsg.contains('私有化') ||
        errMsg.contains('订阅密钥')) {
      SourceGuard.intercept();
    }
  }

  Future<ApiResponse> _send(
    String url,
    int timeoutMs, {
    String? customKey,
    bool interceptOnAuthFail = true,
  }) async {
    final userAgent = await _resolveUserAgent();
    final manager = ServerConfigManager.instance;
    String deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_) {}
    final key =
        customKey ??
        (manager.provideKey.isNotEmpty ? manager.provideKey : null);
    try {
      final res = await http
          .get(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': userAgent,
              if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
              if (deviceId.isNotEmpty) 'Device-Id': deviceId,
              if (key != null && key.isNotEmpty) 'X-Provide-Key': key,
            },
          )
          .timeout(Duration(milliseconds: timeoutMs));

      if (res.statusCode != 200) {
        String errMsg = 'HTTP ${res.statusCode}';
        dynamic parsedBody;
        try {
          parsedBody = jsonDecode(utf8.decode(res.bodyBytes));
          if (parsedBody is Map &&
              parsedBody['msg'] != null &&
              parsedBody['msg'].toString().isNotEmpty) {
            errMsg = parsedBody['msg'].toString();
          }
        } catch (_) {}
        if (interceptOnAuthFail) {
          _checkPrivateIntercept(res.statusCode, parsedBody, errMsg);
          _checkMaintenanceIntercept(res.statusCode, errMsg);
        }
        if (res.statusCode >= 500 && res.statusCode != 503) {
          TelemetryReporter.instance.captureError(
            HttpStatusException(res.statusCode, errMsg),
            null,
            'android.api',
            {'http.status': '${res.statusCode}', 'url': url},
          );
        }
        throw HttpStatusException(res.statusCode, errMsg);
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is Map<String, dynamic>) {
        return ApiResponse.fromJson(body);
      } else if (body is Map) {
        return ApiResponse.fromJson(body.map((k, v) => MapEntry('$k', v)));
      }
      throw Exception('响应格式错误');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('网络请求失败');
    }
  }
}
