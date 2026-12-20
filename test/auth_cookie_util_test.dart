import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ecohub_android/api/http_client.dart';
import 'package:ecohub_android/utils/auth_cookie_util.dart';
import 'package:ecohub_android/utils/server_config_manager.dart';
import 'package:ecohub_android/utils/source_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServerConfigManager.instance.init();
    await ServerConfigManager.instance.clearServerUrl();
  });

  test('parseSetCookieHeaders skips commas in Expires and extracts auth cookies', () {
    const raw =
        'ecohub_auth_token=jwt.abc.def; Path=/; Expires=Sat, 19 Dec 2026 15:00:00 GMT; Max-Age=86400; HttpOnly; SameSite=Lax,'
        ' ecohub_browser_device=0123456789abcdef0123456789abcdef; Path=/; Expires=Sun, 19 Dec 2027 15:00:00 GMT; Max-Age=31536000; HttpOnly';
    final parsed = parseSetCookieHeaders([raw]);
    expect(parsed.authToken, 'jwt.abc.def');
    expect(parsed.deviceCookie, '0123456789abcdef0123456789abcdef');
    expect(parsed.authTokenCleared, isFalse);

    final cookieHeader = buildAuthCookieHeader(
      authToken: parsed.authToken,
      deviceCookie: parsed.deviceCookie,
    );
    expect(
      cookieHeader,
      'ecohub_auth_token=jwt.abc.def; ecohub_browser_device=0123456789abcdef0123456789abcdef',
    );
  });

  test('parseSetCookieHeaders marks cleared auth cookie', () {
    final parsed = parseSetCookieHeaders([
      'ecohub_auth_token=; Path=/; Max-Age=-1; HttpOnly',
    ]);
    expect(parsed.hasAuthToken, isFalse);
    expect(parsed.authTokenCleared, isTrue);
  });

  test('testConnection and login work against private server without provideKey', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? accountCookie;
    Map<String, dynamic>? loginBody;

    server.listen((req) async {
      if (req.uri.path == '/api/config/basic') {
        req.response.statusCode = 200;
        req.response.write(jsonEncode({
          'code': 0,
          'data': {'siteName': '家庭影院', 'state': true, 'privateAccess': true},
        }));
      } else if (req.uri.path == '/api/login') {
        loginBody = jsonDecode(await utf8.decodeStream(req));
        req.response.cookies.add(Cookie('ecohub_auth_token', 'tok_abc')
          ..path = '/'
          ..maxAge = 3600);
        req.response.cookies.add(Cookie('ecohub_browser_device', 'dev_0123456789abcdef0123456789ab')
          ..path = '/'
          ..maxAge = 86400);
        req.response.statusCode = 200;
        req.response.write(jsonEncode({'code': 0, 'data': {'isViewer': true}}));
      } else if (req.uri.path == '/api/account/info') {
        accountCookie = req.headers.value('Cookie');
        if (accountCookie?.contains('ecohub_auth_token=tok_abc') ?? false) {
          req.response.statusCode = 200;
          req.response.write(jsonEncode({
            'code': 0,
            'data': {'id': 7, 'userName': 'alice', 'nickName': 'Alice', 'role': 3},
          }));
        } else {
          req.response.statusCode = 401;
          req.response.write(jsonEncode({'code': 1, 'msg': '请先登录'}));
        }
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final origin = 'http://${server.address.host}:${server.port}';
    final initial = await HttpClient.instance.testConnection(origin);
    expect(initial.ok, isFalse);
    expect(initial.needLogin, isTrue);
    expect(initial.siteName, '家庭影院');

    final loginRes = await HttpClient.instance.login(
      origin,
      userName: 'alice',
      password: 'secret',
    );
    expect(loginRes.ok, isTrue);
    expect(loginRes.authToken, 'tok_abc');
    expect(loginRes.user?.displayName, 'Alice');
    expect(loginBody?['clientDevice'], isA<Map>());

    await ServerConfigManager.instance.setServerUrl(origin);
    await ServerConfigManager.instance.setAuthSessionForOrigin(
      origin,
      authToken: loginRes.authToken,
      deviceCookie: loginRes.deviceCookie,
      user: loginRes.user,
    );

    final authed = await HttpClient.instance.testConnection(origin);
    expect(authed.ok, isTrue);
    expect(authed.needLogin, isFalse);
    expect(accountCookie, contains('ecohub_auth_token=tok_abc'));

    // 同源带 Cookie，外站不带 Cookie
    expect(ServerConfigManager.instance.authHeadersForUrl('$origin/api/hls/clean?u=1'), isNotEmpty);
    expect(ServerConfigManager.instance.authHeadersForUrl('https://cdn.example.com/a.jpg'), isEmpty);

    await server.close(force: true);
  });

  test('stale 401 response does not clear newly logged-in session token', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final releaseStale = Completer<void>();

    server.listen((req) async {
      if (req.uri.path == '/api/home') {
        await releaseStale.future;
        req.response.statusCode = 401;
        req.response.write(jsonEncode({
          'code': 1,
          'msg': '该站点已开启私有化访问，请登录账号',
          'data': {'private_access': true},
        }));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final origin = 'http://${server.address.host}:${server.port}';
    await ServerConfigManager.instance.setServerUrl(origin);

    // 未登录状态下发出旧请求
    final staleFuture = HttpClient.instance.get('/home');
    await Future<void>.delayed(const Duration(milliseconds: 30));

    // 用户在旧请求返回前完成登录，写入新 token
    await ServerConfigManager.instance.setAuthSessionForOrigin(
      origin,
      authToken: 'new_valid_tok',
    );

    // 放行旧 401 响应
    releaseStale.complete();
    await expectLater(staleFuture, throwsA(isA<HttpStatusException>()));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(ServerConfigManager.instance.authToken, 'new_valid_tok');
    await server.close(force: true);
  });

  test('checkPrivateAccessValid keeps token on generic gateway 403 but clears on 401', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var status = 403;

    server.listen((req) async {
      if (req.uri.path == '/api/account/info') {
        req.response.statusCode = status;
        req.response.write(status == 403 ? '<html>Forbidden</html>' : jsonEncode({'code': 1, 'msg': '请先登录'}));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    final origin = 'http://${server.address.host}:${server.port}';
    await ServerConfigManager.instance.setAuthSessionForOrigin(origin, authToken: 'tok_keep');
    await ServerConfigManager.instance.setServerUrl(origin);

    expect(await HttpClient.instance.checkPrivateAccessValid(), isTrue);
    expect(ServerConfigManager.instance.authToken, 'tok_keep');

    status = 401;
    expect(await HttpClient.instance.checkPrivateAccessValid(), isFalse);
    expect(ServerConfigManager.instance.authToken, isEmpty);

    await server.close(force: true);
  });

  test('SourceGuard.intercept returns false while skipping', () {
    SourceGuard.beginSkip();
    try {
      expect(SourceGuard.intercept(mode: 'login'), isFalse);
    } finally {
      SourceGuard.endSkip();
    }
  });
}
