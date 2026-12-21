import 'dart:convert';
import 'dart:io' show Platform;

const String authCookieName = 'ecohub_auth_token';
const String deviceCookieName = 'ecohub_browser_device';

/// 当前站点的登录账号信息
class AuthUser {
  final int id;
  final String userName;
  final String nickName;
  final String email;
  final String avatar;
  final int role;

  const AuthUser({
    this.id = 0,
    this.userName = '',
    this.nickName = '',
    this.email = '',
    this.avatar = '',
    this.role = 0,
  });

  String get displayName {
    final nick = nickName.trim();
    if (nick.isNotEmpty) return nick;
    return userName.trim();
  }

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    final rawRole = json['role'];
    return AuthUser(
      id: rawId is int ? rawId : (int.tryParse('$rawId') ?? 0),
      userName: '${json['userName'] ?? ''}'.trim(),
      nickName: '${json['nickName'] ?? ''}'.trim(),
      email: '${json['email'] ?? ''}'.trim(),
      avatar: '${json['avatar'] ?? ''}'.trim(),
      role: rawRole is int ? rawRole : (int.tryParse('$rawRole') ?? 0),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'userName': userName,
        'nickName': nickName,
        'email': email,
        'avatar': avatar,
        'role': role,
      };

  String encode() => jsonEncode(toJson());

  static AuthUser? decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        final user = AuthUser.fromJson(parsed);
        return user.userName.isNotEmpty || user.id > 0 ? user : null;
      }
      if (parsed is Map) {
        final user = AuthUser.fromJson(parsed.map((k, v) => MapEntry('$k', v)));
        return user.userName.isNotEmpty || user.id > 0 ? user : null;
      }
    } catch (_) {}
    return null;
  }
}

/// 从响应头 Set-Cookie 提取的会话 Cookie
class ParsedAuthCookies {
  final String authToken;
  final String deviceCookie;
  final bool authTokenCleared;

  const ParsedAuthCookies({
    this.authToken = '',
    this.deviceCookie = '',
    this.authTokenCleared = false,
  });

  bool get hasAuthToken => authToken.isNotEmpty;
  bool get hasDeviceCookie => deviceCookie.isNotEmpty;
}

/// 拆分可能被逗号合并的多条 Set-Cookie（跳过 Expires 日期里的逗号）
List<String> splitSetCookieHeader(String raw) {
  final result = <String>[];
  final buffer = StringBuffer();
  var inExpires = false;
  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (ch == ',') {
      if (inExpires) {
        buffer.write(ch);
        inExpires = false;
        continue;
      }
      final entry = buffer.toString().trim();
      if (entry.isNotEmpty) result.add(entry);
      buffer.clear();
      continue;
    }
    buffer.write(ch);
    if (ch == ';') {
      inExpires = false;
    } else if (ch == '=' && buffer.length >= 8) {
      final tail = buffer.toString();
      if (tail.toLowerCase().endsWith('; expires=') ||
          tail.toLowerCase().endsWith(';expires=')) {
        inExpires = true;
      }
    }
  }
  final last = buffer.toString().trim();
  if (last.isNotEmpty) result.add(last);
  return result;
}

/// 解析响应头 Set-Cookie，提取 ecohub_auth_token 与 ecohub_browser_device
ParsedAuthCookies parseSetCookieHeaders(Iterable<String> rawHeaders) {
  var authToken = '';
  var deviceCookie = '';
  var authTokenCleared = false;

  for (final header in rawHeaders) {
    if (header.trim().isEmpty) continue;
    for (final entry in splitSetCookieHeader(header)) {
      final parts = entry.split(';');
      if (parts.isEmpty) continue;
      final kv = parts.first.trim();
      final eq = kv.indexOf('=');
      if (eq <= 0) continue;
      final name = kv.substring(0, eq).trim();
      final value = kv.substring(eq + 1).trim();
      final cleared = value.isEmpty ||
          parts.skip(1).any((attr) {
            final lower = attr.trim().toLowerCase();
            return lower == 'max-age=0' || lower.startsWith('max-age=-');
          });
      if (name == authCookieName) {
        if (cleared) {
          authToken = '';
          authTokenCleared = true;
        } else {
          authToken = value;
          authTokenCleared = false;
        }
      } else if (name == deviceCookieName && !cleared) {
        deviceCookie = value;
      }
    }
  }

  return ParsedAuthCookies(
    authToken: authToken,
    deviceCookie: deviceCookie,
    authTokenCleared: authTokenCleared,
  );
}

/// 组装发送给服务端的 Cookie 请求头
String buildAuthCookieHeader({
  String authToken = '',
  String deviceCookie = '',
}) {
  final parts = <String>[];
  final token = authToken.trim();
  final device = deviceCookie.trim();
  if (token.isNotEmpty) parts.add('$authCookieName=$token');
  if (device.isNotEmpty) parts.add('$deviceCookieName=$device');
  return parts.join('; ');
}

/// 构造上报给服务端登录接口的设备描述
Map<String, String> buildClientDevicePayload({bool isTablet = false}) {
  final platform = Platform.isAndroid
      ? 'Android'
      : (Platform.isIOS ? 'iOS' : Platform.operatingSystem);
  final model = Platform.operatingSystemVersion.trim();
  return {
    'type': isTablet ? 'tablet' : 'phone',
    'platform': platform,
    'model': model.length > 48 ? model.substring(0, 48) : model,
  };
}
