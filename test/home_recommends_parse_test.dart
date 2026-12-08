import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ecohub_android/components/chart_leaderboard.dart';
import 'package:ecohub_android/components/film_row.dart';
import 'package:ecohub_android/components/home_daily_strip.dart';
import 'package:ecohub_android/models/api_parser.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/pages/charts_tab.dart';

void main() {
  test('parses unified recommends with both recommend and category sections', () {
    final home = ApiParser.parseHome({
      'banners': [],
      'recommends': [
        {
          'id': 'rec_1',
          'kind': 'recommend',
          'title': '院线热映',
          'autoSync': true,
          'syncChartKey': 'douban_hot_movie',
          'items': [
            {'id': 101, 'name': '热映甲', 'doubanScore': '8.6', 'rank': 1},
          ],
        },
        {
          'id': 'cat_1',
          'kind': 'category',
          'title': '电影',
          'nav': {
            'id': 1,
            'pid': 0,
            'name': '电影',
            'show': true,
            'children': [
              {'id': 11, 'pid': 1, 'name': '科幻', 'show': true},
            ],
          },
          'items': [
            {'id': 102, 'name': '电影乙'},
          ],
          'hot': [
            {'id': 103, 'name': '热播丙'},
          ],
        },
      ],
      'content': [
        {
          'nav': {'id': 1, 'pid': 0, 'name': '电影', 'show': true},
          'movies': [
            {'id': 102, 'name': '电影乙'},
          ],
          'hot': [],
        },
      ],
    });

    expect(home.content.length, 2);
    expect(home.content[0].isCategory, isFalse);
    expect(home.content[0].displayTitle, '院线热映');
    expect(home.content[0].autoSync, isTrue);
    expect(home.content[0].syncChartKey, 'douban_hot_movie');
    expect(home.content[0].movies.map((m) => m.id), [101]);
    expect(home.content[0].movies.first.doubanScore, '8.6');
    expect(home.content[0].movies.first.rank, 1);

    expect(home.content[1].isCategory, isTrue);
    expect(home.content[1].displayTitle, '电影');
    expect(home.content[1].nav.id, 1);
    expect(home.content[1].nav.children.map((c) => c.name), ['科幻']);
    expect(home.content[1].movies.map((m) => m.id), [102]);
    expect(home.content[1].hot.map((m) => m.id), [103]);
  });

  test('falls back to legacy content on v3.1.6 server without recommends', () {
    final home = ApiParser.parseHome({
      'banners': [],
      'content': [
        {
          'nav': {'id': 2, 'pid': 0, 'name': '剧集', 'show': true},
          'movies': [
            {'id': 201, 'name': '剧集甲'},
          ],
          'hot': [],
        },
      ],
    });

    expect(home.content.length, 1);
    expect(home.content[0].isCategory, isTrue);
    expect(home.content[0].displayTitle, '剧集');
    expect(home.content[0].movies.map((m) => m.id), [201]);
  });

  test('combines v3.1.7 recommends and legacy content categories', () {
    final home = ApiParser.parseHome({
      'banners': [],
      'recommends': [
        {
          'id': 'rec_old',
          'title': '豆瓣高分',
          'items': [
            {'id': 301, 'name': '高分甲'},
          ],
        },
      ],
      'content': [
        {
          'nav': {'id': 3, 'pid': 0, 'name': '动漫', 'show': true},
          'movies': [
            {'id': 302, 'name': '动漫乙'},
          ],
          'hot': [],
        },
      ],
    });

    expect(home.content.length, 2);
    expect(home.content[0].isCategory, isFalse);
    expect(home.content[0].displayTitle, '豆瓣高分');
    expect(home.content[1].isCategory, isTrue);
    expect(home.content[1].displayTitle, '动漫');
  });

  test('ApiParser.parseMovie strips placeholder remarks like 播放 while preserving real status', () {
    expect(ApiParser.parseMovie({'id': 1, 'name': '体育', 'remarks': '播放'}).remarks, '');
    expect(ApiParser.parseMovie({'id': 2, 'name': '体育', 'remarks': '立即播放'}).remarks, '');
    expect(ApiParser.parseMovie({'id': 3, 'name': '电影', 'remarks': 'HD'}).remarks, 'HD');
    expect(ApiParser.parseMovie({'id': 4, 'name': '剧集', 'remarks': '第12集'}).remarks, '更新至12集');
  });

  testWidgets('ChartLeaderboard renders top 3 podium and compact rank rows on mobile', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    int? openedPid;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChartLeaderboard(
              title: '热播电影',
              badgeText: '站内热播',
              isHotStyle: true,
              pid: 1,
              onOpenLibrary: (pid) => openedPid = pid,
              films: [
                MovieBasicInfo(id: 1, name: '榜首影片', doubanScore: '9.1', rank: 1, year: '2026', area: '中国', remarks: 'HD'),
                MovieBasicInfo(id: 2, name: '榜二影片', doubanScore: '8.7', rank: 2, year: '2025'),
                MovieBasicInfo(id: 3, name: '榜三影片', rank: 3),
                MovieBasicInfo(id: 4, name: '榜四影片', rank: 4, year: '2024'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('热播电影'), findsOneWidget);
    expect(find.text('站内热播'), findsOneWidget);
    expect(find.text('共 4 部作品上榜'), findsOneWidget);
    expect(find.text('TOP 1'), findsOneWidget);
    expect(find.text('TOP 2'), findsOneWidget);
    expect(find.text('TOP 3'), findsOneWidget);
    expect(find.text('★ 9.1'), findsOneWidget);
    expect(find.text('其余上榜'), findsOneWidget);
    expect(find.text('榜四影片'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);

    await tester.tap(find.text('进片库'));
    expect(openedPid, 1);
  });

  testWidgets('ChartsTab focuses one chart at a time and switches via pill chips', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChartsTab(
            homeLoader: () async => HomeData(
              banners: const [],
              content: [
                HomeSection(
                  id: 'rec_1',
                  kind: 'recommend',
                  title: '豆瓣高分榜',
                  syncChartKey: 'douban_movie',
                  nav: CategoryItem(id: 0, pid: 0, name: '豆瓣高分榜', show: true),
                  movies: [MovieBasicInfo(id: 101, name: '口碑甲', doubanScore: '9.3', rank: 1)],
                  hot: const [],
                ),
                HomeSection(
                  id: 'cat_1',
                  kind: 'category',
                  title: '电影',
                  nav: CategoryItem(id: 1, pid: 0, name: '电影', show: true),
                  movies: const [],
                  hot: [MovieBasicInfo(id: 102, name: '热播乙', year: '2026')],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('豆瓣高分榜').first).dx, lessThan(tester.getTopLeft(find.text('电影热播')).dx));
    expect(find.text('口碑甲'), findsOneWidget);
    expect(find.text('豆瓣口碑'), findsOneWidget);
    expect(find.text('热播乙'), findsNothing);

    await tester.tap(find.text('电影热播'));
    await tester.pumpAndSettle();

    expect(find.text('热播乙'), findsOneWidget);
    expect(find.text('站内热播'), findsOneWidget);
    expect(find.text('口碑甲'), findsNothing);
  });

  testWidgets('FilmRow category supports sub-categories and mobile recommend/hot toggle', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    CategoryItem? tappedSub;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilmRow(
            title: '电影',
            pid: 1,
            films: [MovieBasicInfo(id: 10, name: '精选电影甲', year: '2026')],
            hotFilms: [MovieBasicInfo(id: 20, name: '热播电影乙', remarks: 'HD')],
            subCategories: [
              CategoryItem(id: 11, pid: 1, name: '科幻', show: true),
              CategoryItem(id: 12, pid: 1, name: '动作', show: true),
            ],
            onSelectSubCategory: (cat) => tappedSub = cat,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('精选电影甲'), findsOneWidget);
    expect(find.text('热播电影乙'), findsNothing);
    expect(find.text('科幻'), findsOneWidget);
    expect(find.text('动作'), findsOneWidget);

    await tester.tap(find.text('科幻'));
    expect(tappedSub?.id, 11);

    await tester.tap(find.text('热播'));
    await tester.pumpAndSettle();
    expect(find.text('热播电影乙'), findsOneWidget);
    expect(find.text('精选电影甲'), findsNothing);
  });

  testWidgets('FilmRow hides sub-categories when only 1 visible child exists', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FilmRow(
            title: 'AI制作',
            pid: 9,
            films: [MovieBasicInfo(id: 30, name: 'AI作品甲', year: '2026')],
            subCategories: [CategoryItem(id: 91, pid: 9, name: 'AI漫剧', show: true)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI制作'), findsOneWidget);
    expect(find.text('AI漫剧'), findsNothing);
  });

  testWidgets('FilmRow wide layout displays both category films and hot panel', (tester) async {
    tester.view.physicalSize = const Size(960, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FilmRow(
              title: '剧集',
              pid: 2,
              films: [MovieBasicInfo(id: 10, name: '精选剧集甲')],
              hotFilms: [MovieBasicInfo(id: 20, name: '热播剧集乙', remarks: '更新至12集')],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('精选剧集甲'), findsOneWidget);
    expect(find.text('热播剧集'), findsOneWidget);
    expect(find.text('热播剧集乙'), findsOneWidget);
  });

  testWidgets('HomeDailyStrip renders batch films, next-batch and all callbacks', (tester) async {
    var nextTapped = false;
    var moreTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeDailyStrip(
            films: [
              MovieBasicInfo(id: 21, name: '今日新片甲', year: '2026'),
              MovieBasicInfo(id: 22, name: '今日新片乙', year: '2026'),
            ],
            allCount: 12,
            onNextBatch: () => nextTapped = true,
            onMore: () => moreTapped = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日更新'), findsOneWidget);
    expect(find.text('今日新片甲'), findsOneWidget);
    await tester.tap(find.text('换一批'));
    await tester.tap(find.text('全部'));
    expect(nextTapped, isTrue);
    expect(moreTapped, isTrue);
  });
}
