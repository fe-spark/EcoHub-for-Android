import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../utils/auth_cookie_util.dart';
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
  final bool isAuthFailure;

  const HttpStatusException(
    this.statusCode,
    this.message, {
    this.isAuthFailure = false,
  });

  @override
  String toString() => message;
}

class ConnectionResult {
  final bool ok;
  final String? message;
  final bool isPrivate;
  final bool needLogin;
  final String siteName;
  final String siteLogo;

  const ConnectionResult({
    required this.ok,
    this.message,
    this.isPrivate = false,
    this.needLogin = false,
    this.siteName = '',
    this.siteLogo = '',
  });
}

class LoginResult {
  final bool ok;
  final String? message;
  final String authToken;
  final String deviceCookie;
  final AuthUser? user;

  const LoginResult({
    required this.ok,
    this.message,
    this.authToken = '',
    this.deviceCookie = '',
    this.user,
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
    final prefix = Platform.isAndroid
        ? 'EcoHub-Android'
        : (Platform.isIOS ? 'EcoHub-iOS' : 'EcoHub-App');
    try {
      final version = await AppVersionUtil.getVersionName();
      _userAgent = version.isNotEmpty ? '$prefix/$version' : prefix;
    } catch (_) {
      _userAgent = prefix;
    }
    return _userAgent;
  }

  Future<Map<String, String>> _buildHeaders({
    String? cookieOverride,
    bool includeJsonContentType = true,
  }) async {
    final userAgent = await _resolveUserAgent();
    final manager = ServerConfigManager.instance;
    String deviceId = '';
    try {
      deviceId = await manager.getDeviceId();
    } catch (_) {}
    final cookie = cookieOverride ?? manager.authCookieHeader();
    return {
      if (includeJsonContentType) 'Content-Type': 'application/json',
      'Accept': 'application/json',
      'User-Agent': userAgent,
      if (deviceId.isNotEmpty) 'X-Device-Id': deviceId,
      if (deviceId.isNotEmpty) 'Device-Id': deviceId,
      if (cookie.isNotEmpty) 'Cookie': cookie,
    };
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
    bool interceptOnAuthFail = true,
  }) =>
      _sendWithBody(
        'POST',
        path,
        data: data,
        timeoutMs: timeoutMs,
        interceptOnAuthFail: interceptOnAuthFail,
      );

  Future<ApiResponse> put(
    String path, {
    dynamic data,
    int timeoutMs = 15000,
    bool interceptOnAuthFail = true,
  }) =>
      _sendWithBody(
        'PUT',
        path,
        data: data,
        timeoutMs: timeoutMs,
        interceptOnAuthFail: interceptOnAuthFail,
      );

  Future<ApiResponse> delete(
    String path, {
    dynamic data,
    int timeoutMs = 15000,
    bool interceptOnAuthFail = true,
  }) =>
      _sendWithBody(
        'DELETE',
        path,
        data: data,
        timeoutMs: timeoutMs,
        interceptOnAuthFail: interceptOnAuthFail,
      );

  Future<ApiResponse> _sendWithBody(
    String method,
    String path, {
    dynamic data,
    int timeoutMs = 15000,
    bool interceptOnAuthFail = true,
  }) async {
    final manager = ServerConfigManager.instance;
    String url;
    try {
      url = manager.buildApiUrl(path);
    } catch (e) {
      SourceGuard.intercept();
      rethrow;
    }
    final requestOrigin = manager.getOrigin();
    final requestToken = manager.authToken;
    final headers = await _buildHeaders();
    final uri = Uri.parse(url);
    final body = data != null ? jsonEncode(data) : null;

    try {
      late final http.Response res;
      if (method == 'PUT') {
        res = await http.put(uri, headers: headers, body: body).timeout(Duration(milliseconds: timeoutMs));
      } else if (method == 'DELETE') {
        res = await http.delete(uri, headers: headers, body: body).timeout(Duration(milliseconds: timeoutMs));
      } else {
        res = await http.post(uri, headers: headers, body: body).timeout(Duration(milliseconds: timeoutMs));
      }
      return _handleResponse(
        res,
        url,
        interceptOnAuthFail: interceptOnAuthFail,
        requestOrigin: requestOrigin,
        requestToken: requestToken,
      );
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
    final headers = await _buildHeaders();

    try {
      await http
          .post(
            Uri.parse(url),
            headers: headers,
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
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return '连接超时，服务可能未启动或网络不可达';
    }
    if (lower.contains('nodename nor servname') ||
        lower.contains('host lookup') ||
        lower.contains('failed host lookup')) {
      return '无法解析软件源地址，请检查域名或网络';
    }
    return msg.isNotEmpty ? msg : '服务未启动或网关异常 (服务错误)';
  }

  String _normalizeOrigin(String baseUrl) {
    final raw = baseUrl.trim();
    if (raw.isEmpty) return '';
    final origin = ServerConfigManager.stripApiSuffix(
      ServerConfigManager.instance.normalizeRaw(raw),
    );
    if (origin.isEmpty || origin == 'https://' || origin == 'http://') {
      return '';
    }
    return origin;
  }

  Future<ConnectionResult> testConnection(String baseUrl) async {
    final origin = _normalizeOrigin(baseUrl);
    if (origin.isEmpty) {
      return const ConnectionResult(ok: false, message: '请输入有效的软件源地址');
    }

    final manager = ServerConfigManager.instance;
    final saved = manager.readSessionForOrigin(origin);
    final cookie = buildAuthCookieHeader(
      authToken: saved.authToken,
      deviceCookie: saved.deviceCookie,
    );
    SourceGuard.beginSkip();
    try {
      final response = await _send(
        '$origin/api/config/basic',
        5000,
        cookieOverride: cookie,
        interceptOnAuthFail: false,
      );
      if (response.code != 0 || response.data is! Map) {
        return ConnectionResult(
          ok: false,
          message: response.msg.isNotEmpty ? response.msg : '软件源响应异常',
        );
      }
      final data = response.data as Map;
      final siteName = '${data['siteName'] ?? ''}'.trim();
      final rawLogo = '${data['logo'] ?? ''}'.trim();
      final siteLogo = rawLogo.isEmpty
          ? ''
          : (rawLogo.startsWith('http://') || rawLogo.startsWith('https://')
              ? rawLogo
              : (rawLogo.startsWith('/') ? '$origin$rawLogo' : '$origin/$rawLogo'));
      final state = data['state'] != false;
      final privateAccess = data['privateAccess'] == true;
      if (!state) {
        return ConnectionResult(
          ok: false,
          siteName: siteName,
          siteLogo: siteLogo,
          message: '站点系统维护中，请稍后再试',
        );
      }
      if (!privateAccess) {
        if (saved.authToken.isNotEmpty) {
          unawaited(
            fetchAccountInfo(
              origin: origin,
              authToken: saved.authToken,
              deviceCookie: saved.deviceCookie,
            ).then((user) async {
              if (user != null) {
                await manager.setCurrentUserForOrigin(origin, user);
              }
            }).catchError((_) {}),
          );
        }
        return ConnectionResult(ok: true, siteName: siteName, siteLogo: siteLogo);
      }
      if (saved.authToken.isEmpty) {
        return ConnectionResult(
          ok: false,
          isPrivate: true,
          needLogin: true,
          siteName: siteName,
          siteLogo: siteLogo,
          message: '该站点已开启前台需登录访问，请登录账号',
        );
      }
      try {
        final user = await fetchAccountInfo(
          origin: origin,
          authToken: saved.authToken,
          deviceCookie: saved.deviceCookie,
        );
        await manager.setCurrentUserForOrigin(origin, user);
        return ConnectionResult(
          ok: true,
          isPrivate: true,
          siteName: siteName,
          siteLogo: siteLogo,
        );
      } catch (e) {
        if (isPrivateAuthError(e)) {
          await manager.clearAuthToken(origin: origin);
          return ConnectionResult(
            ok: false,
            isPrivate: true,
            needLogin: true,
            siteName: siteName,
            siteLogo: siteLogo,
            message: '登录状态已失效，请重新登录',
          );
        }
        rethrow;
      }
    } catch (e) {
      if (isServiceMaintenanceError(e)) {
        return const ConnectionResult(ok: false, message: '站点系统维护中，请稍后再试');
      }
      return ConnectionResult(ok: false, message: _formatConnectionError(e));
    } finally {
      SourceGuard.endSkip();
    }
  }

  /// 调用站点 /api/login 并从 Set-Cookie 提取会话凭据
  Future<LoginResult> login(
    String baseUrl, {
    required String userName,
    required String password,
    bool isTablet = false,
  }) async {
    final origin = _normalizeOrigin(baseUrl);
    if (origin.isEmpty) {
      return const LoginResult(ok: false, message: '请输入有效的软件源地址');
    }
    final manager = ServerConfigManager.instance;
    final saved = manager.readSessionForOrigin(origin);
    final cookie = buildAuthCookieHeader(deviceCookie: saved.deviceCookie);
    final headers = await _buildHeaders(cookieOverride: cookie);
    final url = '$origin/api/login';

    SourceGuard.beginSkip();
    try {
      final res = await http
          .post(
            Uri.parse(url),
            headers: headers,
            body: jsonEncode({
              'userName': userName.trim(),
              'password': password,
              'clientDevice': buildClientDevicePayload(isTablet: isTablet),
            }),
          )
          .timeout(const Duration(seconds: 15));
      final apiRes = _handleResponse(
        res,
        url,
        interceptOnAuthFail: false,
        requestOrigin: origin,
        requestToken: '',
      );
      if (apiRes.code != 0) {
        return LoginResult(
          ok: false,
          message: apiRes.msg.isNotEmpty ? apiRes.msg : '登录失败，请检查账号或密码',
        );
      }
      final setCookie = res.headers['set-cookie'];
      final parsed = parseSetCookieHeaders(
        setCookie != null ? [setCookie] : const [],
      );
      if (!parsed.hasAuthToken) {
        return const LoginResult(ok: false, message: '登录成功但未收到会话凭据');
      }
      final deviceCookie = parsed.hasDeviceCookie
          ? parsed.deviceCookie
          : saved.deviceCookie;
      AuthUser? user;
      try {
        user = await fetchAccountInfo(
          origin: origin,
          authToken: parsed.authToken,
          deviceCookie: deviceCookie,
        );
      } catch (_) {}
      return LoginResult(
        ok: true,
        authToken: parsed.authToken,
        deviceCookie: deviceCookie,
        user: user,
      );
    } catch (e) {
      return LoginResult(ok: false, message: _formatConnectionError(e));
    } finally {
      SourceGuard.endSkip();
    }
  }

  /// 获取当前登录账号信息
  Future<AuthUser?> fetchAccountInfo({
    String? origin,
    String? authToken,
    String? deviceCookie,
    int timeoutMs = 8000,
  }) async {
    final manager = ServerConfigManager.instance;
    final targetOrigin = origin != null && origin.trim().isNotEmpty
        ? _normalizeOrigin(origin)
        : manager.getOrigin();
    if (targetOrigin.isEmpty) return null;
    final token = authToken ?? manager.authToken;
    if (token.isEmpty) return null;
    final cookie = buildAuthCookieHeader(
      authToken: token,
      deviceCookie: deviceCookie ?? manager.deviceCookie,
    );
    final res = await _send(
      '$targetOrigin/api/account/info',
      timeoutMs,
      cookieOverride: cookie,
      interceptOnAuthFail: false,
    );
    if (res.code != 0 || res.data is! Map) {
      return null;
    }
    final raw = res.data as Map;
    return AuthUser.fromJson(raw.map((k, v) => MapEntry('$k', v)));
  }

  /// 退出当前站点登录态（保留设备 Cookie 以便下次登录复用同一设备槽位）
  Future<void> logout() async {
    final manager = ServerConfigManager.instance;
    final origin = manager.getOrigin();
    if (origin.isNotEmpty && manager.hasAuthToken) {
      try {
        final headers = await _buildHeaders();
        await http
            .post(Uri.parse('$origin/api/logout'), headers: headers)
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    await manager.clearAuthToken();
  }

  Future<bool> checkPrivateAccessValid({int timeoutMs = 5000}) async {
    final manager = ServerConfigManager.instance;
    final origin = manager.getOrigin();
    if (origin.isEmpty) return true;
    final token = manager.authToken;
    if (token.isEmpty) return false;
    try {
      final user = await fetchAccountInfo(
        origin: origin,
        authToken: token,
        timeoutMs: timeoutMs,
      );
      if (user != null && origin == manager.getOrigin() && token == manager.authToken) {
        await manager.setCurrentUserForOrigin(origin, user);
      }
      return true;
    } catch (e) {
      if (isSessionInvalidError(e)) {
        if (origin == manager.getOrigin() && token == manager.authToken) {
          await manager.clearAuthToken(origin: origin);
        }
        return false;
      }
      return true;
    }
  }

  /// 仅将 HTTP 401 或带明确后端鉴权标记的 403 判定为会话失效，避免反代临时 403 误清登录态
  static bool isSessionInvalidError(Object e) {
    if (e is HttpStatusException) {
      return e.statusCode == 401 || (e.statusCode == 403 && e.isAuthFailure);
    }
    return false;
  }

  static bool isPrivateAuthError(Object e) {
    if (e is HttpStatusException) {
      return e.statusCode == 401 || (e.statusCode == 403 && e.isAuthFailure);
    }
    final msg = e.toString();
    return msg.contains('私有化') ||
        msg.contains('请先登录') ||
        msg.contains('请登录') ||
        msg.contains('HTTP 401');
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

  static bool _isBackendAuthFailure(dynamic body, String errMsg) {
    final isPrivatePayload =
        body is Map &&
        body['data'] is Map &&
        body['data']['private_access'] == true;
    if (isPrivatePayload) return true;
    return errMsg.contains('私有化') ||
        errMsg.contains('请先登录') ||
        errMsg.contains('请登录') ||
        errMsg.contains('禁用') ||
        errMsg.contains('身份验证信息已失效') ||
        errMsg.contains('登录已失效');
  }

  static void _checkPrivateIntercept(
    int statusCode,
    dynamic body,
    String errMsg, {
    required String requestOrigin,
    required String requestToken,
  }) {
    if (SourceGuard.isSkipping || (statusCode != 401 && statusCode != 403)) {
      return;
    }
    final manager = ServerConfigManager.instance;
    if (requestOrigin != manager.getOrigin() ||
        requestToken != manager.authToken) {
      return;
    }
    if (_isBackendAuthFailure(body, errMsg)) {
      unawaited(manager.clearAuthToken(origin: requestOrigin));
      SourceGuard.intercept(mode: 'login');
    }
  }

  ApiResponse _handleResponse(
    http.Response res,
    String url, {
    required bool interceptOnAuthFail,
    required String requestOrigin,
    required String requestToken,
  }) {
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
      final isAuthFailure = _isBackendAuthFailure(parsedBody, errMsg);
      if (interceptOnAuthFail) {
        _checkPrivateIntercept(
          res.statusCode,
          parsedBody,
          errMsg,
          requestOrigin: requestOrigin,
          requestToken: requestToken,
        );
        _checkMaintenanceIntercept(res.statusCode, errMsg);
      }
      if (res.statusCode >= 500 && res.statusCode != 503) {
        TelemetryReporter.instance.captureError(
          HttpStatusException(
            res.statusCode,
            errMsg,
            isAuthFailure: isAuthFailure,
          ),
          null,
          'android.api',
          {'http.status': '${res.statusCode}', 'url': url},
        );
      }
      throw HttpStatusException(
        res.statusCode,
        errMsg,
        isAuthFailure: isAuthFailure,
      );
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is Map<String, dynamic>) {
      return ApiResponse.fromJson(body);
    } else if (body is Map) {
      return ApiResponse.fromJson(body.map((k, v) => MapEntry('$k', v)));
    }
    throw Exception('响应格式错误');
  }

  Future<ApiResponse> _send(
    String url,
    int timeoutMs, {
    String? cookieOverride,
    bool interceptOnAuthFail = true,
  }) async {
    final manager = ServerConfigManager.instance;
    final requestOrigin = manager.getOrigin();
    final requestToken = manager.authToken;
    final headers = await _buildHeaders(cookieOverride: cookieOverride);
    try {
      final res = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(Duration(milliseconds: timeoutMs));
      return _handleResponse(
        res,
        url,
        interceptOnAuthFail: interceptOnAuthFail,
        requestOrigin: requestOrigin,
        requestToken: requestToken,
      );
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('网络请求失败');
    }
  }
}
