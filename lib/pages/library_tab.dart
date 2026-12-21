import 'package:flutter/material.dart';
import '../api/film_api.dart';
import '../api/http_client.dart';
import '../common/app_theme.dart';
import '../components/category_filter_pane.dart';
import '../components/empty_state.dart';
import '../components/loading_view.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import '../utils/favorite_manager.dart';
import '../utils/nav_util.dart';
import '../utils/source_guard.dart';

class _LibraryTabChip {
  final int pid;
  final String name;

  const _LibraryTabChip({required this.pid, required this.name});
}

/// 片库 Tab：专注全站一级分类与多维筛选（默认选中首个可用分类）
class LibraryTab extends StatefulWidget {
  final VoidCallback? onOpenSearch;
  final int targetPid;
  final String targetCategory;
  final int targetToken;
  final double bottomClearance;
  final Future<List<CategoryItem>> Function()? navLoader;

  const LibraryTab({
    super.key,
    this.onOpenSearch,
    this.targetPid = 0,
    this.targetCategory = '',
    this.targetToken = 0,
    this.bottomClearance = 0,
    this.navLoader,
  });

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  List<_LibraryTabChip> _tabs = const [];
  int _selectedPid = 0;
  String _selectedCategory = '';
  int _filterTotal = 0;
  bool _loading = true;
  bool _ready = false;
  bool _fetchLock = false;
  String _errorText = '';
  int _reloadToken = 0;
  int _queryToken = 0;
  bool _tabsCollapsed = false;
  final ScrollController _chipsScroller = ScrollController();
  List<GlobalKey> _chipKeys = const [];

  @override
  void initState() {
    super.initState();
    FavoriteManager.preload();
    _applyTarget(initial: true);
    SourceGuard.onReconnect(_onReconnect);
    _loadCategories();
  }

  @override
  void didUpdateWidget(covariant LibraryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetToken != widget.targetToken && widget.targetToken > 0) {
      _applyTarget();
    }
  }

  @override
  void dispose() {
    _chipsScroller.dispose();
    SourceGuard.offReconnect(_onReconnect);
    super.dispose();
  }

  void _onReconnect() {
    FavoriteManager.preload();
    _loadCategories();
  }

  void _syncChipKeys(int count) {
    _chipKeys = List<GlobalKey>.generate(count, (_) => GlobalKey());
  }

  void _focusSelectedChip({bool smooth = true}) {
    final idx = _tabs.indexWhere((t) => t.pid == _selectedPid);
    if (idx < 0 || idx >= _chipKeys.length) return;
    final ctx = _chipKeys[idx].currentContext;
    if (ctx == null) return;
    final renderObject = ctx.findRenderObject();
    final scrollable = Scrollable.maybeOf(ctx);
    if (scrollable == null || renderObject == null) return;
    scrollable.position.ensureVisible(
      renderObject,
      alignment: 0.5,
      duration: smooth ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOut,
    );
  }

  void _scheduleFocusChip({bool smooth = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusSelectedChip(smooth: smooth);
      }
    });
  }

  void _applyTarget({bool initial = false}) {
    if (widget.targetToken <= 0 || widget.targetPid <= 0) return;
    setState(() {
      _selectedPid = widget.targetPid;
      _selectedCategory = widget.targetCategory;
      _queryToken++;
      _filterTotal = 0;
      _tabsCollapsed = false;
    });
    if (!initial && _ready) {
      _scheduleFocusChip(smooth: true);
    }
  }

  List<_LibraryTabChip> _resolveCategories(
    List<CategoryItem> navCats,
    List<DailyUpdateCategory> dailyCats,
  ) {
    final out = <_LibraryTabChip>[];
    final seen = <int>{};
    for (final item in navCats) {
      if (item.id > 0 && item.show && seen.add(item.id)) {
        out.add(_LibraryTabChip(pid: item.id, name: item.name));
      }
    }
    if (out.isEmpty) {
      for (final c in dailyCats) {
        if (c.pid > 0 && seen.add(c.pid)) {
          out.add(_LibraryTabChip(pid: c.pid, name: c.name));
        }
      }
    }
    return out;
  }

  Future<void> _loadCategories() async {
    if (_fetchLock) return;
    _fetchLock = true;
    if (!_ready) {
      setState(() {
        _loading = true;
        _errorText = '';
      });
    }
    try {
      final navCats = widget.navLoader != null
          ? await widget.navLoader!()
          : await FilmApi.getNavCategory().catchError((_) => <CategoryItem>[]);
      var dailyCats = <DailyUpdateCategory>[];
      if (navCats.isEmpty && widget.navLoader == null) {
        final dailyRes = await FilmApi.getDailyUpdates(0, 1, pageSize: 1);
        dailyCats = dailyRes.categories;
      }
      if (!mounted) return;
      final nextTabs = _resolveCategories(navCats, dailyCats);
      _syncChipKeys(nextTabs.length);
      setState(() {
        _tabs = nextTabs;
        if (nextTabs.isNotEmpty && !nextTabs.any((t) => t.pid == _selectedPid)) {
          _selectedPid = nextTabs.first.pid;
          _selectedCategory = '';
        }
        _reloadToken++;
        _ready = true;
        _loading = false;
        _errorText = '';
      });
      _scheduleFocusChip(smooth: false);
    } catch (e) {
      if (!mounted) return;
      if (!_ready) {
        setState(() {
          _loading = false;
          _errorText = '$e';
        });
      }
    } finally {
      _fetchLock = false;
    }
  }

  void _selectChip(int pid) {
    if (_selectedPid == pid && _selectedCategory.isEmpty) return;
    setState(() {
      _selectedPid = pid;
      _selectedCategory = '';
      _queryToken++;
      _filterTotal = 0;
      _tabsCollapsed = false;
    });
    _scheduleFocusChip(smooth: true);
    if (pid > 0) {
      HttpClient.instance.trackView('classify', '$pid', 'LibraryTab');
    }
  }

  Widget _buildHeader(double topInset, double leftInset, double rightInset, bool wide) {
    final subCount = (_ready && _selectedPid > 0 && _filterTotal > 0) ? '· 共 $_filterTotal 部' : '';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(top: topInset, bottom: _tabsCollapsed ? 6 : 8),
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
                      GestureDetector(
                        onTap: () {
                          if (_tabsCollapsed) setState(() => _tabsCollapsed = false);
                        },
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.video_library_rounded, size: 20, color: AppTheme.accent),
                            SizedBox(width: 6),
                            Text(
                              '片库',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                            ),
                          ],
                        ),
                      ),
                      if (subCount.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            subCount,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                          ),
                        ),
                      ] else
                        const Spacer(),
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
                          label: '搜影片',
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
              if (_tabs.isNotEmpty)
                ClipRect(
                  child: AnimatedAlign(
                    alignment: Alignment.topCenter,
                    heightFactor: _tabsCollapsed ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: _tabsCollapsed ? 0.0 : 1.0,
                      child: SizedBox(
                        height: wide ? 38 : 34,
                        child: SingleChildScrollView(
                          controller: _chipsScroller,
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.only(
                            left: AppTheme.spaceLg + leftInset,
                            right: AppTheme.spaceLg + rightInset,
                          ),
                          child: Row(
                            children: [
                              for (var index = 0; index < _tabs.length; index++) ...[
                                if (index > 0) SizedBox(width: wide ? 8 : AppTheme.spaceSm),
                                GestureDetector(
                                  key: _chipKeys[index],
                                  onTap: () => _selectChip(_tabs[index].pid),
                                  child: Container(
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    decoration: BoxDecoration(
                                      color: _tabs[index].pid == _selectedPid ? AppTheme.accent : const Color(0x0FFFFFFF),
                                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                                      border: Border.all(
                                        width: 0.6,
                                        color: _tabs[index].pid == _selectedPid ? AppTheme.accent : const Color(0x17FFFFFF),
                                      ),
                                    ),
                                    child: Text(
                                      _tabs[index].name,
                                      style: TextStyle(
                                        fontSize: wide ? 13.5 : 13,
                                        fontWeight: _tabs[index].pid == _selectedPid ? FontWeight.bold : FontWeight.normal,
                                        color: _tabs[index].pid == _selectedPid ? Colors.white : AppTheme.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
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
    final wide = Breakpoint.isWideWidth(media.size.width);

    Widget body;
    if (_loading && !_ready) {
      body = const LoadingView(label: '正在加载片库');
    } else if (!_ready && _errorText.isNotEmpty) {
      body = Center(
        child: EmptyState(
          title: '加载失败',
          subtitle: _errorText,
          icon: Icons.info_outline_rounded,
          action: ElevatedButton(
            onPressed: _loadCategories,
            child: const Text('重试'),
          ),
        ),
      );
    } else if (_tabs.isEmpty || _selectedPid <= 0) {
      body = Center(
        child: EmptyState(
          title: '暂无片库分类',
          subtitle: '当前软件源尚未配置片库分类',
          icon: Icons.movie_outlined,
          action: ElevatedButton(
            onPressed: _loadCategories,
            child: const Text('刷新'),
          ),
        ),
      );
    } else {
      body = CategoryFilterPane(
        pid: '$_selectedPid',
        category: _selectedCategory,
        queryToken: _queryToken,
        reloadToken: _reloadToken,
        headerHeight: 0,
        embedded: true,
        bottomClearance: widget.bottomClearance,
        onReset: () {
          if (mounted) {
            setState(() {
              _selectedCategory = '';
              _tabsCollapsed = false;
            });
          }
        },
        onTabsCollapseChange: (collapsed) {
          if (mounted && _tabsCollapsed != collapsed) {
            setState(() => _tabsCollapsed = collapsed);
          }
        },
        onTotalChange: (total) {
          if (mounted && _filterTotal != total) {
            setState(() => _filterTotal = total);
          }
        },
      );
    }

    return Column(
      children: [
        _buildHeader(topInset, leftInset, rightInset, wide),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: body,
          ),
        ),
      ],
    );
  }
}
