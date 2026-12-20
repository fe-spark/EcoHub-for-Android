import 'package:flutter/material.dart';
import '../api/film_api.dart';
import '../common/app_theme.dart';
import '../components/chart_leaderboard.dart';
import '../components/empty_state.dart';
import '../components/loading_view.dart';
import '../models/film_models.dart';
import '../utils/app_toast.dart';
import '../utils/breakpoint.dart';
import '../utils/favorite_manager.dart';
import '../utils/nav_util.dart';
import '../utils/source_guard.dart';

class _ChartTabGroup {
  final String id;
  final String chipLabel;
  final String title;
  final String badgeText;
  final bool isHotStyle;
  final int pid;
  final List<MovieBasicInfo> films;

  const _ChartTabGroup({
    required this.id,
    required this.chipLabel,
    required this.title,
    required this.badgeText,
    required this.isHotStyle,
    required this.pid,
    required this.films,
  });
}

/// 榜单 Tab（按具体榜单胶囊切换焦点，统一呈现 Top 3 突出与后续紧凑排行）
class ChartsTab extends StatefulWidget {
  final VoidCallback? onOpenSearch;
  final ValueChanged<int>? onOpenLibrary;
  final double bottomClearance;
  final Future<HomeData> Function()? homeLoader;

  const ChartsTab({
    super.key,
    this.onOpenSearch,
    this.onOpenLibrary,
    this.bottomClearance = 0,
    this.homeLoader,
  });

  @override
  State<ChartsTab> createState() => _ChartsTabState();
}

class _ChartsTabState extends State<ChartsTab> {
  static const _verticalPhysics = AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());
  List<HomeSection> _sections = [];
  bool _loading = true;
  bool _fetchLock = false;
  String _errorText = '';
  String _activeChartId = '';
  final ScrollController _scroller = ScrollController();

  @override
  void initState() {
    super.initState();
    FavoriteManager.preload();
    SourceGuard.onReconnect(_onReconnect);
    _loadCharts(fromPull: false);
  }

  @override
  void dispose() {
    _scroller.dispose();
    SourceGuard.offReconnect(_onReconnect);
    super.dispose();
  }

  void _onReconnect() {
    FavoriteManager.preload();
    _loadCharts(fromPull: false);
  }

  List<_ChartTabGroup> _buildChartGroups(List<HomeSection> list) {
    final groups = <_ChartTabGroup>[];
    for (var i = 0; i < list.length; i++) {
      final s = list[i];
      if (s.isCategory) {
        if (s.nav.show && s.hot.isNotEmpty) {
          final baseName = s.displayTitle.trim().isNotEmpty ? s.displayTitle.trim() : '分类${s.nav.id}';
          groups.add(
            _ChartTabGroup(
              id: 'hot_${s.nav.id}',
              chipLabel: '$baseName热播',
              title: '热播$baseName',
              badgeText: '站内热播',
              isHotStyle: true,
              pid: s.nav.id,
              films: s.hot,
            ),
          );
        }
      } else if (s.movies.isNotEmpty) {
        final recTitle = s.displayTitle.trim().isNotEmpty ? s.displayTitle.trim() : '精选榜单';
        groups.add(
          _ChartTabGroup(
            id: 'rec_${s.id.isNotEmpty ? s.id : i}',
            chipLabel: recTitle,
            title: recTitle,
            badgeText: s.syncChartKey.isNotEmpty ? '豆瓣口碑' : '精选推荐',
            isHotStyle: false,
            pid: 0,
            films: s.movies,
          ),
        );
      }
    }
    return groups;
  }

  _ChartTabGroup? _resolveActiveGroup(List<_ChartTabGroup> groups) {
    if (groups.isEmpty) return null;
    for (final g in groups) {
      if (g.id == _activeChartId) return g;
    }
    return groups.first;
  }

  Future<void> _loadCharts({required bool fromPull, bool showHint = false}) async {
    if (_fetchLock) return;
    _fetchLock = true;
    if (!fromPull && _sections.isEmpty) {
      setState(() {
        _loading = true;
        _errorText = '';
      });
    }
    var ok = false;
    try {
      final loader = widget.homeLoader ?? FilmApi.getHome;
      final home = await loader();
      if (!mounted) return;
      final groups = _buildChartGroups(home.content);
      setState(() {
        _sections = home.content;
        if (groups.isNotEmpty && !groups.any((g) => g.id == _activeChartId)) {
          _activeChartId = groups.first.id;
        }
        _loading = false;
        _errorText = '';
      });
      ok = true;
    } catch (e) {
      if (!mounted) return;
      if (_sections.isEmpty) {
        setState(() {
          _loading = false;
          _errorText = '$e';
        });
      }
    } finally {
      _fetchLock = false;
    }
    if (showHint && ok && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      AppToast.show(context, '已更新', duration: const Duration(milliseconds: 1200));
    }
  }

  Widget _chartChip(_ChartTabGroup group, bool active, bool wide) {
    return GestureDetector(
      onTap: () {
        setState(() => _activeChartId = group.id);
        if (_scroller.hasClients) {
          _scroller.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
        }
      },
      child: Container(
        height: wide ? 33 : 30,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accent : const Color(0x0FFFFFFF),
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          border: Border.all(
            width: 0.6,
            color: active ? AppTheme.accent : const Color(0x17FFFFFF),
          ),
        ),
        child: Text(
          group.chipLabel,
          style: TextStyle(
            fontSize: wide ? 13.5 : 13,
            fontWeight: active ? FontWeight.bold : FontWeight.normal,
            color: active ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    List<_ChartTabGroup> groups,
    _ChartTabGroup? activeGroup,
    double topInset,
    double leftInset,
    double rightInset,
    bool wide,
  ) {
    return Container(
      padding: EdgeInsets.only(top: topInset, bottom: 6),
      decoration: const BoxDecoration(
        color: AppTheme.bg,
        border: Border(bottom: BorderSide(color: AppTheme.borderSolid, width: 1)),
      ),
      child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 44,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: AppTheme.spaceLg + leftInset,
                    right: AppTheme.spaceLg + rightInset,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded, size: 20, color: Color(0xFFFADB14)),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          '榜单',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (widget.onOpenSearch != null) {
                            widget.onOpenSearch!();
                          } else {
                            NavUtil.openSearch(context);
                          }
                        },
                        child: Semantics(
                          button: true,
                          label: '搜索',
                          child: const SizedBox(
                            width: 36,
                            height: 36,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Icon(Icons.search_rounded, size: 21, color: Color(0xD9FFFFFF)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (groups.isNotEmpty)
                Container(
                  height: wide ? 40 : 36,
                  margin: const EdgeInsets.only(top: 2, bottom: 4),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(
                      left: AppTheme.spaceLg + leftInset,
                      right: AppTheme.spaceLg + rightInset,
                    ),
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => SizedBox(width: wide ? 8 : AppTheme.spaceSm),
                    itemBuilder: (_, idx) {
                      final g = groups[idx];
                      return Center(child: _chartChip(g, g.id == activeGroup?.id, wide));
                    },
                  ),
                ),
            ],
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final leftInset = media.padding.left;
    final rightInset = media.padding.right;
    final windowWidth = media.size.width;
    final wide = Breakpoint.isWideWidth(windowWidth);
    final groups = _buildChartGroups(_sections);
    final activeGroup = _resolveActiveGroup(groups);
    final headerHeight = topInset + 44 + 6 + (groups.isNotEmpty ? (wide ? 46 : 42) : 0);

    Widget body;
    if (_loading) {
      body = Padding(
        padding: EdgeInsets.only(top: headerHeight),
        child: const LoadingView(label: '正在加载榜单'),
      );
    } else if (_errorText.isNotEmpty) {
      body = Padding(
        padding: EdgeInsets.only(top: headerHeight),
        child: Center(
          child: EmptyState(
            title: '榜单加载失败',
            subtitle: _errorText,
            icon: Icons.info_outline_rounded,
            action: ElevatedButton(
              onPressed: () => _loadCharts(fromPull: false, showHint: true),
              child: const Text('刷新'),
            ),
          ),
        ),
      );
    } else if (activeGroup == null) {
      body = Padding(
        padding: EdgeInsets.only(top: headerHeight),
        child: Center(
          child: EmptyState(
            title: '暂无榜单数据',
            subtitle: '当前软件源尚未配置推荐榜单或热播数据',
            icon: Icons.local_fire_department_outlined,
            action: ElevatedButton(
              onPressed: () => _loadCharts(fromPull: true, showHint: true),
              child: const Text('刷新'),
            ),
          ),
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => _loadCharts(fromPull: true, showHint: true),
        color: AppTheme.accent,
        backgroundColor: AppTheme.bgCard,
        edgeOffset: headerHeight,
        child: ListView(
          controller: _scroller,
          physics: _verticalPhysics,
          padding: EdgeInsets.only(top: headerHeight + 14, bottom: widget.bottomClearance),
          children: [
            ChartLeaderboard(
              title: activeGroup.title,
              badgeText: activeGroup.badgeText,
              isHotStyle: activeGroup.isHotStyle,
              pid: activeGroup.pid,
              films: activeGroup.films,
              leftInset: leftInset,
              rightInset: rightInset,
              onOpenLibrary: widget.onOpenLibrary,
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        body,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _buildHeader(groups, activeGroup, topInset, leftInset, rightInset, wide),
        ),
      ],
    );
  }
}
