import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ecohub_android/components/player/danmaku_candidate_sheet.dart';
import 'package:ecohub_android/components/player/danmaku_status.dart';
import 'package:ecohub_android/components/player/film_detail_header.dart';
import 'package:ecohub_android/components/player/play_episode_grid.dart';
import 'package:ecohub_android/components/player/play_episode_sheet.dart';
import 'package:ecohub_android/models/film_models.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('横屏全屏 800x360 弹出选片与选集抽屉不抛 ArgumentError 且不溢出', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final stateNotifier = ValueNotifier(
      DanmakuLoadState(
        loading: false,
        meta: const DanmakuMeta(networkStatus: 'error', networkReason: '请求超时'),
        status: DanmakuStatus.requestFailed('请求超时'),
      ),
    );
    final enabledNotifier = ValueNotifier(true);
    final sources = [
      PlaySource(
        id: 's1',
        sourceId: 'src_1',
        name: '线路1',
        linkList: List.generate(8, (i) => MovieUrlInfo(episode: '第${i + 1}集', link: 'u$i')),
      ),
    ];

    late BuildContext rootCtx;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              rootCtx = ctx;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );

    DanmakuCandidateSheet.show(
      rootCtx,
      filmId: 'f1',
      episode: 1,
      stateListenable: stateNotifier,
      enabledListenable: enabledNotifier,
      onToggleEnabled: () {},
      onReload: () {},
      isSplit: false,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('弹幕设置与选片'), findsOneWidget);

    Navigator.of(rootCtx).pop();
    await tester.pumpAndSettle();

    PlayEpisodeSheet.show(
      rootCtx,
      sources: sources,
      playingSourceId: 's1',
      viewingSourceId: 's1',
      episodeIndex: 0,
      isSplit: false,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('全部选集'), findsOneWidget);
  });

  testWidgets('FilmDetailHeader 在 280dp 侧边栏含 rightInset 与长后缀下不溢出', (tester) async {
    for (final label in ['失败', '多候选', '12.5w+']) {
      final status = DanmakuStatus(
        placeholder: label,
        title: label,
        shortLabel: label,
        tone: DanmakuStatusTone.error,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: FilmDetailHeader(
                  filmId: '1',
                  name: '名侦探柯南',
                  rightInset: 40,
                  canDanmaku: true,
                  danmakuEnabled: true,
                  danmakuStatus: status,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'suffix=$label 不应溢出');
    }
  });

  testWidgets('PlayEpisodeGrid 宽卡片 2 行文本预留足够行高', (tester) async {
    expect(PlayEpisodeGrid.rowHeightOf(false), 46.0);
    expect(PlayEpisodeGrid.rowHeightOf(true), 56.0);

    final episodes = List.generate(
      4,
      (i) => (
        info: MovieUrlInfo(episode: '第0${i + 1}集 特别加长标题用于验证两行折行展示', link: 'u$i'),
        origIndex: i,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 240,
            child: PlayEpisodeGrid(
              episodes: episodes,
              playingSourceId: 's1',
              viewingSourceId: 's1',
              episodeIndex: 0,
              isSplit: false,
              scroller: ScrollController(),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
