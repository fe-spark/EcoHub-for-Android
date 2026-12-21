import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_cookie_util.dart';

const String _keyServerUrl = 'server_base_url';
const String _keyServerHistory = 'server_url_history';
const String _keyDeviceId = 'device_unique_id';
const String _keyAuthTokenPrefix = 'auth_token';
const String _keyDeviceCookiePrefix = 'device_cookie';
const String _keyAuthUserPrefix = 'auth_user';
const int _maxServerHistory = 10;

/// 软件源配置与账号会话管理器
class ServerConfigManager {
  static final ServerConfigManager _instance = ServerConfigManager._internal();
  SharedPreferences? _pref;
  String _cachedUrl = '';
  String _cachedDeviceId = '';
  String _cachedAuthToken = '';
  String _cachedDeviceCookie = '';
  AuthUser? _cachedUser;

  factory ServerConfigManager() => _instance;
  static ServerConfigManager get instance => _instance;

  ServerConfigManager._internal();

  Future<void> init() async {
    try {
      _pref = await SharedPreferences.getInstance();
      _cachedUrl = _pref?.getString(_keyServerUrl) ?? '';
      _loadSessionFromPrefs(storageScope());
    } catch (_) {}
  }

  SharedPreferences? get preferences => _pref;

  String get authToken => _cachedAuthToken;
  String get deviceCookie => _cachedDeviceCookie;
  AuthUser? get currentUser => _cachedUser;
  bool get hasAuthToken => _cachedAuthToken.isNotEmpty;

  String authCookieHeader({String? authTokenOverride, String? deviceCookieOverride}) {
    return buildAuthCookieHeader(
      authToken: authTokenOverride ?? _cachedAuthToken,
      deviceCookie: deviceCookieOverride ?? _cachedDeviceCookie,
    );
  }

  String _scopeKeyFor(String prefix, String scope) => scope.isEmpty ? '' : '$prefix@$scope';

  void _loadSessionFromPrefs(String scope) {
    if (scope.isEmpty) {
      _cachedAuthToken = '';
      _cachedDeviceCookie = '';
      _cachedUser = null;
      return;
    }
    _cachedAuthToken = _pref?.getString(_scopeKeyFor(_keyAuthTokenPrefix, scope)) ?? '';
    _cachedDeviceCookie = _pref?.getString(_scopeKeyFor(_keyDeviceCookiePrefix, scope)) ?? '';
    _cachedUser = AuthUser.decode(_pref?.getString(_scopeKeyFor(_keyAuthUserPrefix, scope)));
  }

  /// 读取指定站点的已存会话（用于切换或探测尚未保存的新源）
  ({String authToken, String deviceCookie, AuthUser? user}) readSessionForOrigin(String origin) {
    final scope = hostScope(stripApiSuffix(normalizeRaw(origin)));
    if (scope.isEmpty) {
      return (authToken: '', deviceCookie: '', user: null);
    }
    if (scope == storageScope()) {
      return (
        authToken: _cachedAuthToken,
        deviceCookie: _cachedDeviceCookie,
        user: _cachedUser,
      );
    }
    return (
      authToken: _pref?.getString(_scopeKeyFor(_keyAuthTokenPrefix, scope)) ?? '',
      deviceCookie: _pref?.getString(_scopeKeyFor(_keyDeviceCookiePrefix, scope)) ?? '',
      user: AuthUser.decode(_pref?.getString(_scopeKeyFor(_keyAuthUserPrefix, scope))),
    );
  }

  Future<void> setAuthSessionForOrigin(
    String origin, {
    required String authToken,
    String? deviceCookie,
    AuthUser? user,
  }) async {
    if (_pref == null) await init();
    final scope = hostScope(stripApiSuffix(normalizeRaw(origin)));
    if (scope.isEmpty) return;

    await _pref?.setString(_scopeKeyFor(_keyAuthTokenPrefix, scope), authToken);
    if (deviceCookie != null && deviceCookie.isNotEmpty) {
      await _pref?.setString(_scopeKeyFor(_keyDeviceCookiePrefix, scope), deviceCookie);
    }
    if (user != null) {
      await _pref?.setString(_scopeKeyFor(_keyAuthUserPrefix, scope), user.encode());
    } else {
      await _pref?.remove(_scopeKeyFor(_keyAuthUserPrefix, scope));
    }

    if (scope == storageScope()) {
      _cachedAuthToken = authToken;
      if (deviceCookie != null && deviceCookie.isNotEmpty) {
        _cachedDeviceCookie = deviceCookie;
      }
      _cachedUser = user;
    }
  }

  Future<void> setCurrentUserForOrigin(String origin, AuthUser? user) async {
    if (_pref == null) await init();
    final scope = hostScope(stripApiSuffix(normalizeRaw(origin)));
    if (scope.isEmpty) return;

    if (user != null) {
      await _pref?.setString(_scopeKeyFor(_keyAuthUserPrefix, scope), user.encode());
    } else {
      await _pref?.remove(_scopeKeyFor(_keyAuthUserPrefix, scope));
    }
    if (scope == storageScope()) {
      _cachedUser = user;
    }
  }

  Future<void> clearAuthToken({String? origin}) async {
    if (_pref == null) await init();
    final scope = origin != null && origin.trim().isNotEmpty
        ? hostScope(stripApiSuffix(normalizeRaw(origin)))
        : storageScope();
    if (scope.isEmpty) return;

    await _pref?.remove(_scopeKeyFor(_keyAuthTokenPrefix, scope));
    await _pref?.remove(_scopeKeyFor(_keyAuthUserPrefix, scope));
    if (scope == storageScope()) {
      _cachedAuthToken = '';
      _cachedUser = null;
    }
  }

  Future<String> getDeviceId() async {
    if (_cachedDeviceId.isNotEmpty) return _cachedDeviceId;
    if (_pref == null) await init();
    var id = _pref?.getString(_keyDeviceId) ?? '';
    if (id.isEmpty) {
      final rand = Random().nextInt(1 << 32).toRadixString(36);
      id = 'and_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}_$rand';
      await _pref?.setString(_keyDeviceId, id);
    }
    _cachedDeviceId = id;
    return id;
  }

  Future<String> getServerUrl() async {
    if (_cachedUrl.isNotEmpty) return _cachedUrl;
    if (_pref == null) await init();
    _cachedUrl = _pref?.getString(_keyServerUrl) ?? '';
    _loadSessionFromPrefs(storageScope());
    return _cachedUrl;
  }

  String getCachedServerUrl() => _cachedUrl;

  String getOrigin() {
    if (_cachedUrl.trim().isEmpty) return '';
    return stripApiSuffix(normalizeRaw(_cachedUrl));
  }

  String storageScope() {
    return hostScope(getOrigin());
  }

  String scopedKey(String name) {
    final scope = storageScope();
    if (scope.isEmpty) return '';
    return '$name@$scope';
  }

  static String hostScope(String origin) {
    var value = origin.trim().toLowerCase();
    if (value.isEmpty) return '';
    if (value.startsWith('https://')) {
      value = value.substring(8);
    } else if (value.startsWith('http://')) {
      value = value.substring(7);
    }
    final slash = value.indexOf('/');
    if (slash >= 0) {
      value = value.substring(0, slash);
    }
    return value;
  }

  String getApiBase() {
    final origin = getOrigin();
    return origin.isNotEmpty ? '$origin/api' : '';
  }

  bool isSameOrigin(String url) {
    final origin = getOrigin().toLowerCase();
    if (origin.isEmpty) return false;
    final target = Uri.tryParse(url.trim());
    final base = Uri.tryParse(origin);
    if (target == null || base == null || !target.hasScheme || !base.hasScheme) {
      return false;
    }
    return target.scheme.toLowerCase() == base.scheme.toLowerCase() &&
        target.host.toLowerCase() == base.host.toLowerCase() &&
        target.port == base.port;
  }

  /// 仅对同源请求附带登录 Cookie，防止会话凭据泄露给第三方域名
  Map<String, String> authHeadersForUrl(String url) {
    if (!isSameOrigin(url)) return const {};
    final cookie = authCookieHeader();
    if (cookie.isEmpty) return const {};
    return {'Cookie': cookie};
  }

  String resolveMediaUrl(String path) {
    if (path.isEmpty) return '';
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    final origin = getOrigin();
    if (origin.isEmpty) return path;
    return path.startsWith('/') ? '$origin$path' : '$origin/$path';
  }

  Future<List<String>> getServerHistory() async {
    if (_pref == null) await init();
    try {
      final raw = _pref?.getString(_keyServerHistory) ?? '[]';
      final list = (jsonDecode(raw) as List).map((e) => '$e').toList();
      if (list.isNotEmpty) return list;
      if (_cachedUrl.isNotEmpty) return [_cachedUrl];
      return [];
    } catch (_) {
      return _cachedUrl.isNotEmpty ? [_cachedUrl] : [];
    }
  }

  Future<void> addServerHistory(String url) async {
    final cleanUrl = stripApiSuffix(normalizeRaw(url));
    if (cleanUrl.isEmpty) return;
    if (_pref == null) await init();
    try {
      final current = await getServerHistory();
      final filtered = current.where((item) => item != cleanUrl).toList();
      filtered.insert(0, cleanUrl);
      if (filtered.length > _maxServerHistory) {
        filtered.removeRange(_maxServerHistory, filtered.length);
      }
      await _pref?.setString(_keyServerHistory, jsonEncode(filtered));
    } catch (_) {}
  }

  Future<void> removeServerHistory(String url) async {
    if (_pref == null) await init();
    try {
      final current = await getServerHistory();
      final filtered = current.where((item) => item != url).toList();
      await _pref?.setString(_keyServerHistory, jsonEncode(filtered));
    } catch (_) {}
  }

  Future<void> clearServerHistory() async {
    if (_pref == null) await init();
    try {
      await _pref?.setString(_keyServerHistory, '[]');
    } catch (_) {}
  }

  Future<void> setServerUrl(String url) async {
    final cleanUrl = stripApiSuffix(normalizeRaw(url));
    _cachedUrl = cleanUrl;
    if (_pref == null) await init();
    await _pref?.setString(_keyServerUrl, cleanUrl);
    await addServerHistory(cleanUrl);
    _loadSessionFromPrefs(storageScope());
  }

  Future<void> clearServerUrl() async {
    final scope = storageScope();
    _cachedUrl = '';
    _cachedAuthToken = '';
    _cachedDeviceCookie = '';
    _cachedUser = null;
    if (_pref == null) await init();
    await _pref?.remove(_keyServerUrl);
    if (scope.isNotEmpty) {
      await _pref?.remove(_scopeKeyFor(_keyAuthTokenPrefix, scope));
      await _pref?.remove(_scopeKeyFor(_keyAuthUserPrefix, scope));
    }
  }

  String normalizeRaw(String url) {
    var cleanUrl = url.trim();
    while (cleanUrl.endsWith('/')) {
      cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
    }
    if (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://')) {
      cleanUrl = 'https://$cleanUrl';
    }
    return cleanUrl;
  }

  /// 解析站点根地址（移除查询参数、尾部斜杠与 `/api` 后缀）
  static String stripApiSuffix(String url) {
    var base = url.trim();
    final queryIndex = base.indexOf('?');
    if (queryIndex >= 0) {
      base = base.substring(0, queryIndex);
    }
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    while (base.toLowerCase().endsWith('/api')) {
      base = base.substring(0, base.length - 4);
      while (base.endsWith('/')) {
        base = base.substring(0, base.length - 1);
      }
    }
    return base;
  }

  String buildApiUrl(String path) {
    final apiBase = getApiBase();
    if (apiBase.isEmpty) {
      throw Exception('未配置软件源');
    }
    final apiPath = path.startsWith('/') ? path : '/$path';
    return '$apiBase$apiPath';
  }
}
