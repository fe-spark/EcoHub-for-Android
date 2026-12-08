import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ecohub_android/common/app_theme.dart';
import 'package:ecohub_android/components/category_filter_chrome.dart';
import 'package:ecohub_android/components/dynamic_sliver_appbar.dart';
import 'package:ecohub_android/components/sticky_appbar.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/pages/library_tab.dart';
import 'package:ecohub_android/utils/filter_params.dart';

void main() {
  test('v3 lowercase echo updates the v2 chip key and does not keep both', () {
    final selected = {'Category': '9', 'category': '9'};
    final next = FilterParams.applyEcho(
      selected,
      ['pid', 'category', 'plot', 'area', 'language', 'year', 'sort'],
      ['2', '14', '', '', '', '', ''],
    );
    expect(next, {'Category': '14'});
    expect(FilterParams.fold(next).keys, ['Category']);
  });

  test('chip key wins over a stale lowercase alias', () {
    final folded = FilterParams.fold({
      'category': '9',
      'Category': '14',
      'Plot': '喜剧',
    });
    expect(folded, {'Category': '14', 'Plot': '喜剧'});
  });

  test('empty echo clears that dimension', () {
    final next = FilterParams.applyEcho(
      {'Category': '14', 'Plot': '喜剧'},
      ['Category', 'Plot'],
      ['', '喜剧'],
    );
    expect(next, {'Plot': '喜剧'});
  });

  testWidgets('embedded filter selected pill bar stays pinned at top after scrolling past FilterBar', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    double? measuredHeight;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.only(top: 59)),
          child: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 59),
                Expanded(
                  child: Builder(
                    builder: (context) => MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: CustomScrollView(
                        controller: controller,
                        slivers: [
                          DynamicSliverAppBar(
                            maxHeight: 200,
                            onHeightListener: (h) => measuredHeight = h,
                            child: const SizedBox(height: 120, child: Text('FilterRows')),
                          ),
                          SliverPersistentHeader(
                            pinned: true,
                            floating: false,
                            delegate: StickyAppbar(
                              height: 40,
                              child: const ColoredBox(
                                key: Key('sticky_bar'),
                                color: AppTheme.bg,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FilterSelectedPill(label: '喜剧'),
                                ),
                              ),
                            ),
                          ),
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, index) => SizedBox(height: 80, child: Text('Film $index')),
                              childCount: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(measuredHeight, 120);
    expect(tester.getTopLeft(find.byKey(const Key('sticky_bar'))).dy, 179);

    controller.jumpTo(300);
    await tester.pumpAndSettle();

    expect(find.text('喜剧'), findsOneWidget);
    // 吸顶紧贴外层头部底边（y = 59），不额外残留 59px 状态栏空隙
    expect(tester.getTopLeft(find.byKey(const Key('sticky_bar'))).dy, 59);
  });

  testWidgets('DynamicSliverAppBar never pins top safe-area gap even without removePadding', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.only(top: 59)),
          child: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                const DynamicSliverAppBar(
                  maxHeight: 200,
                  child: SizedBox(height: 120, child: Text('FilterRows')),
                ),
                SliverPersistentHeader(
                  pinned: true,
                  floating: false,
                  delegate: StickyAppbar(
                    height: 40,
                    child: const ColoredBox(
                      color: AppTheme.bg,
                      child: FilterSelectedPill(label: '动作片'),
                    ),
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, index) => SizedBox(height: 80, child: Text('Item $index')),
                    childCount: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    controller.jumpTo(300);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.byType(FilterSelectedPill)).dy, 0);
  });

  testWidgets('EmbeddedFilterPillsBar renders selected labels and reset action in same bar', (tester) async {
    var resetCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmbeddedFilterPillsBar(
            labels: const ['动作片', '喜剧', '最近更新'],
            onReset: () => resetCalled = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('动作片'), findsOneWidget);
    expect(find.text('喜剧'), findsOneWidget);
    expect(find.text('最近更新'), findsOneWidget);
    expect(find.text('重置'), findsOneWidget);

    await tester.tap(find.text('重置'));
    expect(resetCalled, isTrue);
  });

  testWidgets('LibraryTab auto-centers off-screen category chip when jumped to via targetToken', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final navCats = [
      CategoryItem(id: 1, pid: 0, name: '电影', show: true),
      CategoryItem(id: 2, pid: 0, name: '电视剧', show: true),
      CategoryItem(id: 3, pid: 0, name: '伦理片', show: true),
      CategoryItem(id: 4, pid: 0, name: '动漫', show: true),
      CategoryItem(id: 5, pid: 0, name: '综艺', show: true),
      CategoryItem(id: 6, pid: 0, name: '短剧', show: true),
      CategoryItem(id: 7, pid: 0, name: '体育赛事', show: true),
      CategoryItem(id: 8, pid: 0, name: 'AI制作', show: true),
    ];

    Widget buildApp(int targetPid, int token) => MaterialApp(
          home: Scaffold(
            body: LibraryTab(
              targetPid: targetPid,
              targetToken: token,
              navLoader: () async => navCats,
            ),
          ),
        );

    await tester.pumpWidget(buildApp(0, 0));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('AI制作')).dx, greaterThan(390));

    await tester.pumpWidget(buildApp(8, 1));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.text('AI制作'));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(390));
  });
}
