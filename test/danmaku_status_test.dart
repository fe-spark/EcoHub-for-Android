import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ecohub_android/components/player/danmaku_candidate_sheet.dart';
import 'package:ecohub_android/components/player/danmaku_status.dart';
import 'package:ecohub_android/components/player/film_detail_header.dart';
import 'package:ecohub_android/components/player/play_episode_sheet.dart';
import 'package:ecohub_android/components/player/player_bars.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/utils/app_settings_manager.dart';
import 'package:ecohub_android/utils/danmaku_selection_manager.dart';

Widget _bar(double width, DanmakuStatus? status, {bool isFull = true}) {
  return MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: width,
          child: PlayerBottomBar(
            isReady: true,
            isOpening: false,
            showHud: true,
            errorText: '',
            cinemaHud: false,
            isFull: isFull,
            isPlaying: true,
            muted: false,
            currentPosition: const Duration(seconds: 10),
            totalDuration: const Duration(seconds: 100),
            currentSpeed: 1.0,
            scaleLabel: '适应',
            canDanmaku: true,
            danmakuStatus: status,
            onTogglePlay: () {},
            onToggleFull: () {},
            onToggleMute: () {},
            onSpeed: () {},
            onSeekTo: (_) {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => DanmakuSelectionManager.instance.resetCache());

  group('DanmakuStatus 客观状态文案', () {
    test('加载中', () {
      expect(DanmakuStatus.loading.placeholder, '弹幕加载中…');
      expect(DanmakuStatus.loading.tone, DanmakuStatusTone.loading);
    });

    test('正常', () {
      final s = DanmakuStatus.loaded(120, const DanmakuMeta(local: 20, network: 100, networkStatus: 'ok'));
      expect(s.placeholder, '共 120 条弹幕');
      expect(s.title, '已加载 120 条弹幕（全网 100 条）');
      expect(s.tone, DanmakuStatusTone.ok);
    });

    test('没有全网弹幕', () {
      final s = DanmakuStatus.loaded(3, const DanmakuMeta(local: 3, networkStatus: 'empty', networkReason: '未匹配到剧集'));
      expect(s.placeholder, '共 3 条弹幕，未找到全网弹幕');
      expect(s.title, '已加载 3 条弹幕，未找到全网弹幕：未匹配到剧集');
      expect(s.tone, DanmakuStatusTone.warn);
      expect(DanmakuStatus.loaded(0, const DanmakuMeta(networkStatus: 'empty')).placeholder, '未找到全网弹幕');
    });

    test('全网失败时注明已加载本站条数', () {
      final s = DanmakuStatus.loaded(12, const DanmakuMeta(local: 12, networkStatus: 'error', networkReason: '请求超时'));
      expect(s.placeholder, '全网弹幕加载失败：请求超时');
      expect(s.title, '全网弹幕加载失败：请求超时（已加载本站 12 条）');
      expect(s.tone, DanmakuStatusTone.error);
      expect(DanmakuStatus.loaded(0, const DanmakuMeta(networkStatus: 'error')).title, '全网弹幕加载失败：未知原因');
    });

    test('接口失败', () {
      expect(DanmakuStatus.requestFailed('HTTP 502').placeholder, '弹幕加载失败：HTTP 502');
      expect(DanmakuStatus.requestFailed().placeholder, '弹幕加载失败：未知原因');
    });

    test('未开全网弹幕只报本站条数、不显示状态点', () {
      final s = DanmakuStatus.loaded(0, null);
      expect(s.placeholder, '暂无弹幕');
      expect(s.title, '');
      expect(s.tone, DanmakuStatusTone.none);
    });

    test('解析接口 meta', () {
      final m = DanmakuMeta.fromJson({'local': 2, 'network': 5, 'networkStatus': 'ok'})!;
      expect([m.local, m.network, m.networkStatus], [2, 5, 'ok']);
      expect(DanmakuMeta.fromJson(null), isNull);
      final s = DanmakuMeta.fromJson({'local': '3', 'network': '12', 'networkStatus': 'ok'})!;
      expect([s.local, s.network], [3, 12]);
      final bad = DanmakuMeta.fromJson({'local': 'abc', 'network': null})!;
      expect([bad.local, bad.network], [0, 0]);
    });
  });

  testWidgets('宽控制条显示状态文字和状态点，控制栏无弹幕开关点', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final status = DanmakuStatus.loaded(12, const DanmakuMeta(networkStatus: 'error', networkReason: '请求超时'));
    await tester.pumpWidget(_bar(800, status));
    expect(find.text('全网弹幕加载失败：请求超时'), findsOneWidget);
    expect(find.byKey(const ValueKey('danmaku-status')), findsOneWidget);
    expect(find.byKey(const ValueKey('danmaku-status-dot')), findsNothing);
  });

  testWidgets('窄控制条收起状态文字且不再渲染弹幕开关与状态点', (tester) async {
    tester.view.physicalSize = const Size(480, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(480, DanmakuStatus.loaded(5, const DanmakuMeta(networkStatus: 'empty')), isFull: false));
    expect(find.text('共 5 条弹幕，未找到全网弹幕'), findsNothing);
    expect(find.text('弹幕'), findsNothing);
    expect(find.byKey(const ValueKey('danmaku-status-dot')), findsNothing);
  });

  testWidgets('未开全网弹幕时窄控制条不画点', (tester) async {
    tester.view.physicalSize = const Size(480, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_bar(480, DanmakuStatus.loaded(5, null), isFull: false));
    expect(find.byKey(const ValueKey('danmaku-status-dot')), findsNothing);
  });

  group('弹幕选片与状态展示对齐 Web', () {
    test('DanmakuMeta 解析 matchedAnime 与 candidates，并区分多同名候选状态', () {
      final meta = DanmakuMeta.fromJson({
        'local': 1,
        'network': 0,
        'networkStatus': 'empty',
        'networkReason': '存在多个同名候选，请手动选择',
        'matchedAnimeId': 100,
        'matchedAnime': '凡人修仙传',
        'candidates': [
          {
            'animeId': 100,
            'animeTitle': '凡人修仙传',
            'episodeId': 10001,
            'episodeTitle': '第1集',
            'episodeCount': 205,
          },
          {
            'animeId': 200,
            'animeTitle': '凡人修仙传（重制版）',
            'episodeId': 20001,
            'episodeTitle': '第1话',
            'episodeCount': 24,
          },
        ],
      })!;

      expect(meta.matchedAnimeId, 100);
      expect(meta.matchedAnime, '凡人修仙传');
      expect(meta.candidates.length, 2);
      expect(meta.candidates.first.episodeCount, 205);

      final s = DanmakuStatus.loaded(1, meta);
      expect(s.shortLabel, '多候选');
      expect(s.tone, DanmakuStatusTone.warn);
      expect(DanmakuStatus.compactReason('全网弹幕请求超时 (10s)'), '请求超时');
    });

    test('DanmakuSelectionManager 按 filmId 持久化保存与清除选片', () async {
      SharedPreferences.setMockInitialValues({});
      final mgr = DanmakuSelectionManager.instance;
      expect(await mgr.load('film_88'), isNull);

      await mgr.save('film_88', animeId: 301, animeTitle: '凡人修仙传 外传');
      final loaded = await mgr.load('film_88');
      expect(loaded, isNotNull);
      expect(loaded!.animeId, 301);
      expect(loaded.animeTitle, '凡人修仙传 外传');

      await mgr.clear('film_88');
      expect(await mgr.load('film_88'), isNull);
    });

    testWidgets('DanmakuCandidateSheet 支持开关、选片切换与自动匹配重置', (tester) async {
      SharedPreferences.setMockInitialValues({});
      var reloadCount = 0;
      var toggledCount = 0;
      final stateNotifier = ValueNotifier(
        DanmakuLoadState(
          loading: false,
          hasManualSelection: true,
          meta: const DanmakuMeta(
            local: 2,
            network: 300,
            networkStatus: 'ok',
            matchedAnimeId: 100,
            matchedAnime: '凡人修仙传',
            candidates: [
              DanmakuCandidate(
                animeId: 100,
                animeTitle: '凡人修仙传',
                episodeId: 10001,
                episodeTitle: '第1集',
                episodeCount: 205,
              ),
              DanmakuCandidate(
                animeId: 200,
                animeTitle: '凡人修仙传 剧场版',
                episodeId: 20001,
                episodeTitle: '全1集',
                episodeCount: 1,
              ),
            ],
          ),
          status: DanmakuStatus.loaded(
            302,
            const DanmakuMeta(
              local: 2,
              network: 300,
              networkStatus: 'ok',
              matchedAnimeId: 100,
              matchedAnime: '凡人修仙传',
            ),
          ),
        ),
      );
      final enabledNotifier = ValueNotifier(true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DanmakuCandidateSheet(
              filmId: 'film_99',
              episode: 1,
              stateListenable: stateNotifier,
              enabledListenable: enabledNotifier,
              onToggleEnabled: () => toggledCount++,
              onReload: () => reloadCount++,
            ),
          ),
        ),
      );

      expect(find.text('弹幕设置与选片'), findsOneWidget);
      expect(find.text('凡人修仙传'), findsOneWidget);
      expect(find.text('凡人修仙传 剧场版'), findsOneWidget);
      expect(find.text('自动匹配'), findsOneWidget);

      await tester.tap(find.text('凡人修仙传 剧场版'));
      await tester.pumpAndSettle();
      expect(reloadCount, 1);
      final saved = await DanmakuSelectionManager.instance.load('film_99');
      expect(saved?.animeId, 200);

      await tester.tap(find.text('自动匹配'));
      await tester.pumpAndSettle();
      expect(reloadCount, 2);
      expect(await DanmakuSelectionManager.instance.load('film_99'), isNull);

      await tester.tap(find.byType(Switch));
      expect(toggledCount, 1);
    });

    test('DanmakuStatus.formatCompactCount 支持千(k+)/万(w+)向下缩略格式化', () {
      expect(DanmakuStatus.formatCompactCount(0), '');
      expect(DanmakuStatus.formatCompactCount(256), '256');
      expect(DanmakuStatus.formatCompactCount(1000), '1k');
      expect(DanmakuStatus.formatCompactCount(1284), '1.2k+');
      expect(DanmakuStatus.formatCompactCount(1720), '1.7k+');
      expect(DanmakuStatus.formatCompactCount(2000), '2k');
      expect(DanmakuStatus.formatCompactCount(2598), '2.5k+');
      expect(DanmakuStatus.formatCompactCount(10000), '1w');
      expect(DanmakuStatus.formatCompactCount(12598), '1.2w+');
    });

    testWidgets('FilmDetailHeader 展示紧跟文字的弹幕上标与状态点', (tester) async {
      final status = DanmakuStatus.loaded(
        1284,
        const DanmakuMeta(local: 4, network: 1280, networkStatus: 'ok', matchedAnime: '凡人修仙传'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FilmDetailHeader(
              filmId: '1',
              name: '凡人修仙传',
              canDanmaku: true,
              danmakuEnabled: true,
              danmakuStatus: status,
            ),
          ),
        ),
      );
      expect(find.text('弹幕'), findsOneWidget);
      expect(find.text('1.2k+'), findsOneWidget);
      expect(find.byType(DanmakuStatusDot), findsOneWidget);
    });

    testWidgets('窄窗口下 PlayEpisodeSheet 与 DanmakuCandidateSheet 顶部标题栏不溢出', (tester) async {
      final sources = [
        PlaySource(
          id: 's1',
          sourceId: 'src_1',
          name: '金鹰线路',
          linkList: List.generate(12, (i) => MovieUrlInfo(episode: '第${i + 1}集', link: 'https://example.com/$i.m3u8')),
        ),
      ];

      // 复现 617px / 3.0 DPR ≈ 205.7dp 窄窗口
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 205,
                height: 360,
                child: PlayEpisodeSheet(
                  sources: sources,
                  playingSourceId: 's1',
                  viewingSourceId: 's1',
                  episodeIndex: 0,
                  remarks: '更新至第1282集（超长状态副文案测试）',
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('全部选集'), findsOneWidget);
      expect(find.text('正序'), findsOneWidget);

      final stateNotifier = ValueNotifier(
        DanmakuLoadState(
          loading: false,
          hasManualSelection: true,
          meta: const DanmakuMeta(local: 2, network: 300, networkStatus: 'ok'),
          status: DanmakuStatus.loaded(302, const DanmakuMeta(local: 2, network: 300, networkStatus: 'ok')),
        ),
      );
      final enabledNotifier = ValueNotifier(true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 205,
                height: 360,
                child: DanmakuCandidateSheet(
                  filmId: 'film_narrow',
                  episode: 1,
                  stateListenable: stateNotifier,
                  enabledListenable: enabledNotifier,
                  onToggleEnabled: () {},
                  onReload: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('弹幕设置与选片'), findsOneWidget);
      expect(find.text('自动匹配'), findsOneWidget);
    });

    test('DanmakuStatus.buildErrorMeta 不混配旧 animeId 且失败时 local 归零', () {
      const prev = DanmakuMeta(
        local: 15,
        network: 200,
        networkStatus: 'ok',
        matchedAnimeId: 100,
        matchedAnime: '旧作品',
        candidates: [
          DanmakuCandidate(animeId: 100, animeTitle: '旧作品', episodeId: 1, episodeTitle: '第1集', episodeCount: 12),
        ],
      );
      final meta = DanmakuStatus.buildErrorMeta(
        '请求超时',
        prev,
        const DanmakuAnimeRef(animeId: 0, animeTitle: '纯标题目标'),
      );
      expect(meta.local, 0);
      expect(meta.matchedAnimeId, 0);
      expect(meta.matchedAnime, '纯标题目标');
      expect(meta.candidates.length, 1);
      expect(DanmakuStatus.requestFailed('超时').shortLabel, '失败');
    });

    test('DanmakuSelectionManager 并发保存互不覆盖且支持缓存重置与坏数据恢复', () async {
      SharedPreferences.setMockInitialValues({'ecohub:danmaku-selection': '{broken-json'});
      final mgr = DanmakuSelectionManager.instance;
      expect(await mgr.load('f1'), isNull);

      await Future.wait([
        mgr.save('f1', animeId: 11, animeTitle: '作品1'),
        mgr.save('f2', animeId: 22, animeTitle: '作品2'),
      ]);
      expect((await mgr.load('f1'))?.animeId, 11);
      expect((await mgr.load('f2'))?.animeId, 22);

      SharedPreferences.setMockInitialValues({});
      mgr.resetCache();
      expect(await mgr.load('f1'), isNull);
    });

    testWidgets('DanmakuCandidateSheet 显示设置可调整类型/区域/速度并支持恢复默认', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettingsManager.instance.init();
      final stateNotifier = ValueNotifier(const DanmakuLoadState());
      final enabledNotifier = ValueNotifier(true);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DanmakuCandidateSheet(
              filmId: 'film_cfg',
              episode: 1,
              stateListenable: stateNotifier,
              enabledListenable: enabledNotifier,
              onToggleEnabled: () {},
              onReload: () {},
            ),
          ),
        ),
      );

      await tester.tap(find.text('显示设置'));
      await tester.pumpAndSettle();

      expect(find.text('弹幕类型'), findsOneWidget);
      expect(find.text('显示区域'), findsOneWidget);
      expect(find.text('滚动速度'), findsOneWidget);
      expect(find.text('不透明度'), findsOneWidget);
      expect(find.text('弹幕字号'), findsOneWidget);

      await tester.tap(find.text('顶部'));
      await tester.pump();
      expect(AppSettingsManager.instance.danmakuModes, 5); // 7 & ~(1 << 1)

      await tester.tap(find.text('3/4'));
      await tester.pump();
      expect(AppSettingsManager.instance.danmakuArea, 0.75);

      await tester.tap(find.text('极快'));
      await tester.pump();
      expect(AppSettingsManager.instance.danmakuSpeed, 4.0);

      await tester.tap(find.text('恢复默认'));
      await tester.pump();
      expect(AppSettingsManager.instance.danmakuModes, AppSettingsManager.defaultDanmakuModes);
      expect(AppSettingsManager.instance.danmakuArea, AppSettingsManager.defaultDanmakuArea);
      expect(AppSettingsManager.instance.danmakuSpeed, AppSettingsManager.defaultDanmakuSpeed);
    });
  });
}
