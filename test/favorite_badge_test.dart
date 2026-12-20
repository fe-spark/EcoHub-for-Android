import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ecohub_android/api/http_client.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/utils/auth_cookie_util.dart';
import 'package:ecohub_android/utils/favorite_manager.dart';
import 'package:ecohub_android/utils/format_util.dart';
import 'package:ecohub_android/utils/history_manager.dart';
import 'package:ecohub_android/utils/play_resume.dart';
import 'package:ecohub_android/utils/server_config_manager.dart';
import 'package:ecohub_android/components/film_card.dart';
import 'package:ecohub_android/components/search_result_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpServer mockServer;
  late String serverUrl;
  final Set<String> cloudFavorites = {};
  final Map<String, Map<String, dynamic>> cloudHistory = {};
  int historyPutCount = 0;
  bool forceConflictOnce = false;
  final List<String> historyListQueries = [];

  setUp(() async {
    HttpOverrides.global = null;
    cloudFavorites.clear();
    cloudHistory.clear();
    historyPutCount = 0;
    forceConflictOnce = false;
    historyListQueries.clear();

    mockServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    serverUrl = 'http://${mockServer.address.host}:${mockServer.port}';
    mockServer.listen((HttpRequest req) async {
      final path = req.uri.path;
      req.response.headers.contentType = ContentType.json;
      if (path.startsWith('/api/account/favorites')) {
        if (req.method == 'GET') {
          if (req.uri.queryParameters['statusOnly'] == '1') {
            final mid = req.uri.queryParameters['mid'] ?? '';
            req.response.write(jsonEncode({'code': 0, 'data': {'saved': cloudFavorites.contains(mid)}}));
          } else {
            final list = cloudFavorites
                .map((id) => {'id': id, 'name': '云端影片$id', 'picture': '', 'createdAt': '2026-12-20T08:00:00Z'})
                .toList();
            req.response.write(jsonEncode({'code': 0, 'data': {'list': list, 'total': list.length}}));
          }
        } else if (req.method == 'PUT') {
          final mid = path.split('/').last;
          cloudFavorites.add(mid);
          req.response.write(jsonEncode({'code': 0, 'msg': '已更新'}));
        } else if (req.method == 'DELETE') {
          final mid = path.split('/').last;
          cloudFavorites.remove(mid);
          req.response.write(jsonEncode({'code': 0, 'msg': '已更新'}));
        } else if (req.method == 'POST' && path.endsWith('/remove')) {
          cloudFavorites.clear();
          req.response.write(jsonEncode({'code': 0, 'msg': '已移除'}));
        }
      } else if (path.startsWith('/api/account/history')) {
        if (req.method == 'GET') {
          final mid = req.uri.queryParameters['mid'];
          if (mid != null && mid.isNotEmpty) {
            final row = cloudHistory[mid];
            final visible = row != null && row['unavailable'] != true;
            req.response.write(jsonEncode({'code': 0, 'data': visible ? [row] : []}));
          } else if (req.uri.queryParameters['current'] != null) {
            historyListQueries.add(req.uri.query);
            final page = int.tryParse(req.uri.queryParameters['current'] ?? '1') ?? 1;
            final pageSize = int.tryParse(req.uri.queryParameters['pageSize'] ?? '100') ?? 100;
            final all = cloudHistory.values.toList();
            final start = (page - 1) * pageSize;
            final slice = start >= all.length ? <Map<String, dynamic>>[] : all.skip(start).take(pageSize).toList();
            req.response.write(jsonEncode({'code': 0, 'data': {'list': slice, 'total': all.length}}));
          } else {
            final available = cloudHistory.values.where((r) => r['unavailable'] != true).toList();
            req.response.write(jsonEncode({'code': 0, 'data': available}));
          }
        } else if (req.method == 'PUT') {
          historyPutCount++;
          final mid = path.split('/').last;
          final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          if (forceConflictOnce) {
            forceConflictOnce = false;
            cloudHistory[mid] = {
              'id': mid,
              'name': '云端剧集',
              'sourceId': 'ty',
              'episodeIndex': 2,
              'episode': '第3集',
              'currentTime': 50.0,
              'duration': 900.0,
              'revision': 'rev-server-2',
              'updatedAt': '2026-12-20T08:01:00Z',
            };
            req.response.statusCode = 409;
            req.response.write(jsonEncode({'code': 409, 'msg': '观看进度已在其他设备更新'}));
          } else {
            final nextRev = 'rev-$historyPutCount';
            final row = {
              'id': mid,
              'name': '云端剧集',
              'sourceId': body['sourceId'],
              'episodeIndex': body['episodeIndex'],
              'episode': body['episode'],
              'currentTime': body['currentTime'],
              'duration': body['duration'],
              'revision': nextRev,
              'updatedAt': '2026-12-20T08:02:00Z',
            };
            cloudHistory[mid] = row;
            req.response.write(jsonEncode({'code': 0, 'data': row}));
          }
        } else if (req.method == 'DELETE') {
          if (path == '/api/account/history') {
            cloudHistory.clear();
          } else {
            cloudHistory.remove(path.split('/').last);
          }
          req.response.write(jsonEncode({'code': 0, 'msg': '已删除'}));
        }
      } else {
        req.response.write(jsonEncode({'code': 0, 'msg': 'ok'}));
      }
      await req.response.close();
    });

    SharedPreferences.setMockInitialValues({});
    await ServerConfigManager.instance.init();
    await ServerConfigManager.instance.setServerUrl(serverUrl);
    await ServerConfigManager.instance.setAuthSessionForOrigin(
      serverUrl,
      authToken: 'tok123456',
      deviceCookie: 'dev123',
      user: const AuthUser(id: 7, userName: 'spark'),
    );
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
  });

  tearDown(() async {
    FavoriteManager.resetCache();
    HistoryManager.resetCache();
    await mockServer.close(force: true);
  });

  test('FavoriteManager stays empty and blocks writes when logged out', () async {
    await ServerConfigManager.instance.clearAuthToken();
    FavoriteManager.resetCache();

    expect(FavoriteManager.isCloud, isFalse);
    expect(FavoriteManager.isFavoriteSync('1001'), isFalse);
    expect(await FavoriteManager.isFavorite('1001'), isFalse);
    expect(await FavoriteManager.list(), isEmpty);
    await expectLater(
      () => FavoriteManager.save(FavoriteItem(id: '1001', name: '测试', createdAt: 1)),
      throwsStateError,
    );
  });

  test('FavoriteManager in-memory sync check and version notifier via cloud API', () async {
    expect(FavoriteManager.isFavoriteSync('1001'), isFalse);
    final initialVersion = FavoriteManager.favoriteVersion.value;

    final item = FavoriteItem(
      id: '1001',
      name: '测试影片',
      picture: 'https://example.com/poster.jpg',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    await FavoriteManager.save(item);
    expect(cloudFavorites.contains('1001'), isTrue);
    expect(FavoriteManager.isFavoriteSync('1001'), isTrue);
    expect(FavoriteManager.favoriteVersion.value, greaterThan(initialVersion));

    await FavoriteManager.remove('1001');
    expect(cloudFavorites.contains('1001'), isFalse);
    expect(FavoriteManager.isFavoriteSync('1001'), isFalse);
  });

  testWidgets('FilmCard displays favorite badge reactively', (tester) async {
    final film = MovieBasicInfo(id: 2002, name: '收藏电影', cName: '科幻片', remarks: '超清');

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FilmCard(film: film))));
    expect(find.text('超清'), findsOneWidget);
    expect(find.text('已收藏'), findsNothing);

    await tester.runAsync(() => FavoriteManager.save(FavoriteItem(id: '2002', name: '收藏电影', createdAt: 1)));
    await tester.pump();
    expect(find.text('已收藏'), findsOneWidget);
    expect(find.text('超清'), findsOneWidget);
    final favRect = tester.getRect(find.text('已收藏'));
    final remarksRect = tester.getRect(find.text('超清'));
    expect(remarksRect.top, greaterThan(favRect.bottom));

    await tester.runAsync(() => FavoriteManager.remove('2002'));
    await tester.pump();
    expect(find.text('已收藏'), findsNothing);
  });

  testWidgets('SearchResultItem displays favorite badge reactively', (tester) async {
    final film = MovieBasicInfo(id: 3003, name: '搜索收藏片', cName: '喜剧片', remarks: '国语');

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SearchResultItem(film: film))));
    expect(find.text('已收藏'), findsNothing);

    await tester.runAsync(() => FavoriteManager.save(FavoriteItem(id: '3003', name: '搜索收藏片', createdAt: 1)));
    await tester.pump();
    expect(find.text('已收藏'), findsOneWidget);

    await tester.runAsync(() => FavoriteManager.remove('3003'));
    await tester.pump();
    expect(find.text('已收藏'), findsNothing);
  });

  testWidgets('FilmCard and SearchResultItem display favorite badge via FormatUtil.filmId', (tester) async {
    final film = MovieBasicInfo(id: 0, name: '影片甲', sourceId: 'ffm', sourceMid: 8888);
    expect(FormatUtil.filmId(film), '8888');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [FilmCard(film: film), SearchResultItem(film: film)]),
          ),
        ),
      ),
    );
    expect(find.text('已收藏'), findsNothing);

    await tester.runAsync(() => FavoriteManager.save(FavoriteItem(id: '8888', name: '影片甲', createdAt: 1)));
    await tester.pump();
    expect(find.text('已收藏'), findsNWidgets(2));
  });

  test('HistoryManager lists cloud history via pagination including unavailable items', () async {
    for (var i = 1; i <= 105; i++) {
      cloudHistory['$i'] = {
        'id': '$i',
        'name': '影片$i',
        'sourceId': 'ty',
        'episodeIndex': 0,
        'episode': '第1集',
        'currentTime': 10.0,
        'duration': 600.0,
        'revision': 'rev-$i',
        'updatedAt': '2026-12-20T08:00:00Z',
      };
    }
    cloudHistory['999'] = {
      'id': '999',
      'name': '影片已下架',
      'unavailable': true,
      'updatedAt': '2026-12-20T09:00:00Z',
    };

    final items = await HistoryManager.list();
    expect(historyListQueries, ['current=1&pageSize=100', 'current=2&pageSize=100']);
    expect(items.length, 106);
    expect(items.first.id, '999');
    expect(items.first.unavailable, isTrue);
    expect(items.first.name, '影片已下架');
    // 下架记录不应被缓存到可播放进度缓存中
    expect(await HistoryManager.find('999'), isNull);
  });

  test('HistoryManager retries once on 409 revision conflict when logged in', () async {
    forceConflictOnce = true;
    await HistoryManager.save(HistoryItem(
      id: '5005',
      name: '云端剧集',
      sourceId: 'ty',
      episodeIndex: 2,
      episode: '第3集',
      currentTime: 88.0,
      duration: 900.0,
      timeStamp: DateTime.now().millisecondsSinceEpoch,
    ));

    expect(historyPutCount, 2);
    expect(cloudHistory['5005']?['currentTime'], 88.0);
    final resume = await PlayResume.fromHistory('5005');
    expect(resume.sourceId, 'ty');
    expect(resume.episodeIndex, 2);
    expect(resume.currentTime, 88.0);
  });

  test('History resume retains episodeIndex locally when logged out', () async {
    await ServerConfigManager.instance.clearAuthToken();
    HistoryManager.resetCache();

    await HistoryManager.save(HistoryItem(
      id: '5005',
      name: '多集连续剧',
      sourceId: 'ty',
      sourceName: '通用源',
      episodeIndex: 9,
      episode: '第10集',
      currentTime: 120.0,
      duration: 2400.0,
      timeStamp: DateTime.now().millisecondsSinceEpoch,
    ));

    expect(cloudHistory, isEmpty);
    final resume = await PlayResume.fromHistory('5005');
    expect(resume.sourceId, 'ty');
    expect(resume.episodeIndex, 9);
    expect(resume.currentTime, 120.0);
  });

  test('HttpClient trackView includes Cookie header when session exists', () async {
    await ServerConfigManager.instance.setAuthSessionForOrigin(
      serverUrl,
      authToken: 'tok123',
      deviceCookie: 'dev123456789012345678901234567890',
    );
    String? receivedCookie;
    final trackServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    trackServer.listen((HttpRequest req) async {
      receivedCookie = req.headers.value('Cookie');
      req.response.statusCode = 200;
      req.response.write('{"code":0,"msg":"ok"}');
      await req.response.close();
    });
    final trackUrl = 'http://${trackServer.address.host}:${trackServer.port}';
    await ServerConfigManager.instance.setServerUrl(trackUrl);
    await ServerConfigManager.instance.setAuthSessionForOrigin(
      trackUrl,
      authToken: 'tok123',
      deviceCookie: 'dev123456789012345678901234567890',
    );

    HttpClient.instance.trackView('classify', '1', 'DailyUpdatesTab', '', '电影', '测试片');
    for (int i = 0; i < 20; i++) {
      if (receivedCookie != null) break;
      await Future.delayed(const Duration(milliseconds: 50));
    }
    expect(receivedCookie, contains('ecohub_auth_token=tok123'));
    expect(receivedCookie, contains('ecohub_browser_device=dev123456789012345678901234567890'));
    await trackServer.close(force: true);
  });
}
