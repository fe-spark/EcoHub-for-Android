import 'dart:async';
import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../api/film_api.dart';
import '../api/http_client.dart';
import '../utils/app_toast.dart';
import '../utils/source_guard.dart';
import '../utils/favorite_manager.dart';
import '../utils/breakpoint.dart';
import '../utils/filter_params.dart';
import '../components/category_filter_chrome.dart';
import '../components/film_card.dart';
import '../components/loading_view.dart';
import '../components/empty_state.dart';
import '../components/scroll_fab.dart';
import '../components/filter_bar.dart';
import '../components/sticky_appbar.dart';
import '../components/dynamic_sliver_appbar.dart';

const int _pageSize = 21;

/// 可复用片库分类筛选网格面板（支持二级 `FilterPage` 与一级 `LibraryTab` 共用）
class CategoryFilterPane extends StatefulWidget {
  final String pid;
  final String category;
  final String sort;
  final int queryToken;
  final int reloadToken;
  final int resetToken;
  final double headerHeight;
  final bool embedded;
  final double bottomClearance;
  final ValueChanged<int>? onTotalChange;
  final VoidCallback? onReset;
  final ValueChanged<bool>? onTabsCollapseChange;

  const CategoryFilterPane({
    super.key,
    required this.pid,
    this.category = '',
    this.sort = '',
    this.queryToken = 0,
    this.reloadToken = 0,
    this.resetToken = 0,
    this.headerHeight = 0,
    this.embedded = false,
    this.bottomClearance = 0,
    this.onTotalChange,
    this.onReset,
    this.onTabsCollapseChange,
  });

  @override
  State<CategoryFilterPane> createState() => _CategoryFilterPaneState();
}

class _CategoryFilterPaneState extends State<CategoryFilterPane> {
  static const _verticalPhysics = AlwaysScrollableScrollPhysics(
    parent: ClampingScrollPhysics(),
  );

  String _pid = '';
  String _titleName = '片库';
  List<MovieBasicInfo> _films = [];
  int _total = 0, _current = 1, _pageCount = 1;
  bool _loading = true, _listLoading = false, _loadingMore = false, _fetchLock = false;
  String _errorText = '';

  List<String> _sortList = [], _titleKeys = [], _titles = [], _tagKeys = [];
  List<List<String>> _tagNames = [], _tagValues = [];

  final Map<String, String> _selected = {};
  final ScrollController _scrollController = ScrollController();
  int _loadSeq = 0;
  bool _showTopFab = false;
  double _lastCollapseScrollY = 0;
  double _filterBarHeight = 0;
  bool _tabsCollapsed = false;
  DateTime _lastCollapseAt = DateTime.fromMillisecondsSinceEpoch(0);
  Completer<void>? _pullCompleter;

  @override
  void initState() {
    super.initState();
    FavoriteManager.preload();
    _syncPropsAndLoad(resetMeta: false);
    _scrollController.addListener(_onScroll);
    SourceGuard.onReconnect(_onReconnect);
  }

  @override
  void didUpdateWidget(covariant CategoryFilterPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pid != widget.pid ||
        oldWidget.category != widget.category ||
        oldWidget.sort != widget.sort ||
        oldWidget.queryToken != widget.queryToken) {
      _syncPropsAndLoad(resetMeta: true);
    } else if (oldWidget.resetToken != widget.resetToken && widget.resetToken > 0) {
      _handleReset(notify: false);
    } else if (oldWidget.reloadToken != widget.reloadToken) {
      _loadData(true);
    }
  }

  @override
  void dispose() {
    _completePullRefresh();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    SourceGuard.offReconnect(_onReconnect);
    super.dispose();
  }

  void _completePullRefresh() {
    final completer = _pullCompleter;
    _pullCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  void _syncPropsAndLoad({required bool resetMeta}) {
    _pid = widget.pid;
    _selected.clear();
    if (widget.category.isNotEmpty) _selected['Category'] = widget.category;
    if (widget.sort.isNotEmpty) _selected['Sort'] = widget.sort;
    if (resetMeta) {
      _sortList = []; _titleKeys = []; _titles = []; _tagKeys = []; _tagNames = []; _tagValues = [];
      _films = []; _total = 0; _showTopFab = false; _filterBarHeight = 0; _lastCollapseScrollY = 0;
      _setTabsCollapsed(false, force: true);
      widget.onTotalChange?.call(0);
    }
    if (_pid.isNotEmpty) {
      HttpClient.instance.trackView(
        'classify',
        _pid,
        widget.embedded ? 'LibraryTab' : 'FilterPage',
        '',
        widget.category,
      );
    }
    _loadData(true);
  }

  void _handleReset({bool notify = true}) {
    setState(() => _selected.clear());
    _setTabsCollapsed(false, force: true);
    _scrollToTop();
    _loadData(true);
    if (notify) {
      widget.onReset?.call();
    }
  }

  void _onReconnect() => _loadData(true);

  void _setTabsCollapsed(bool collapsed, {bool force = false}) {
    if (_tabsCollapsed == collapsed) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastCollapseAt).inMilliseconds < 260) return;
    _tabsCollapsed = collapsed;
    _lastCollapseAt = now;
    widget.onTabsCollapseChange?.call(collapsed);
  }

  void _syncTabsCollapse(double y) {
    if (!widget.embedded || widget.onTabsCollapseChange == null) return;
    final delta = y - _lastCollapseScrollY;
    _lastCollapseScrollY = y;
    final threshold = _filterBarHeight > 0 ? _filterBarHeight : 24.0;
    if (y <= threshold) {
      _setTabsCollapsed(false, force: true);
      return;
    }
    if (!_tabsCollapsed && delta > 0 && y >= threshold + 8) {
      _setTabsCollapsed(true);
    } else if (_tabsCollapsed && delta < -12) {
      _setTabsCollapsed(false);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final y = _scrollController.offset;
    final viewH = _scrollController.position.viewportDimension;
    final showFab = viewH > 0 && y > viewH;
    if (showFab != _showTopFab) {
      setState(() => _showTopFab = showFab);
    }
    _syncTabsCollapse(y);
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (!_loadingMore && _current < _pageCount) {
        _loadData(false);
      }
    }
  }

  Map<String, dynamic> _buildQuery(int page) {
    final query = <String, dynamic>{
      'Pid': _pid,
      'current': page,
      'pageSize': _pageSize,
    };
    FilterParams.fold(_selected).forEach((k, v) {
      query[k] = v;
    });
    return query;
  }

  String _selectedOf(String key) => _selected[key] ?? '';

  String _selectedFor(String key) {
    final value = _selectedOf(key);
    return (key == 'Sort' && value.isEmpty) ? 'update_stamp' : value;
  }

  bool _isChipOn(String key, String value) => _selectedFor(key) == value;

  void _pick(String key, String value) {
    if (_isChipOn(key, value)) return;
    setState(() {
      final canon = FilterParams.canonical(key);
      _selected.removeWhere((k, _) => FilterParams.canonical(k) == canon);
      if (value.trim().isNotEmpty) _selected[canon] = value.trim();
    });
    if (key == 'Category') {
      HttpClient.instance.trackView(
        'classify',
        _pid,
        widget.embedded ? 'LibraryTab' : 'FilterPage',
        '',
        value,
      );
    }
    _loadData(true);
    _scrollToTop();
  }

  void _scrollToTop() {
    setState(() => _showTopFab = false);
    _lastCollapseScrollY = 0;
    _setTabsCollapsed(false, force: true);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  void _applyParams(List<String> keys, List<String> values) {
    final next = FilterParams.applyEcho(_selected, keys, values);
    _selected
      ..clear()
      ..addAll(next);
  }

  Future<void> _loadData(bool reset, {bool fromPull = false}) async {
    if (_pid.isEmpty) {
      setState(() {
        _errorText = '缺少分类信息';
        _loading = false;
        _listLoading = false;
      });
      return;
    }
    final page = reset ? 1 : _current + 1;
    if ((!reset && (_loadingMore || page > _pageCount || _fetchLock)) || (fromPull && _fetchLock)) return;

    final seq = ++_loadSeq;
    _fetchLock = true;
    if (reset) {
      if (fromPull) {
        setState(() => _listLoading = false);
      } else {
        _completePullRefresh();
        if (_sortList.isEmpty) {
          setState(() { _films = []; _loading = true; _listLoading = false; _errorText = ''; });
        } else {
          setState(() { _listLoading = true; _loading = false; _errorText = ''; });
        }
      }
    } else {
      setState(() => _loadingMore = true);
    }

    var ok = false;
    try {
      final res = await FilmApi.getFilter(_buildQuery(page));
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _titleName = res.titleName.isNotEmpty ? res.titleName : '片库';
        _total = res.page.total;
        _current = res.page.current;
        _pageCount = res.page.pageCount;
        _films = reset ? res.list : [..._films, ...res.list];
        _sortList = res.search.sortList;
        _titleKeys = res.search.titleKeys;
        _titles = res.search.titles;
        _tagKeys = res.search.tagKeys;
        _tagNames = res.search.tagNames;
        _tagValues = res.search.tagValues;
        if (reset) _applyParams(res.paramKeys, res.params);
        _errorText = _titleName.isNotEmpty ? '' : '当前分类已失效';
        ok = _errorText.isEmpty;
      });
      widget.onTotalChange?.call(_total);
      if (reset) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) _scrollController.jumpTo(0);
        });
      }
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (reset) {
        setState(() => _errorText = '$e');
      }
    } finally {
      if (seq == _loadSeq) {
        _fetchLock = false;
        if (mounted) {
          setState(() {
            _loading = false;
            _listLoading = false;
            _loadingMore = false;
          });
        }
        if (fromPull && ok && mounted) {
          AppToast.show(context, '已更新');
        }
      }
    }
  }

  String _titleOf(String key) {
    final index = _titleKeys.indexOf(key);
    return index >= 0 ? _titles[index] : key;
  }

  List<String> _namesOf(String key) {
    final index = _tagKeys.indexOf(key);
    return index >= 0 ? _tagNames[index] : [];
  }

  List<String> _valuesOf(String key) {
    final index = _tagKeys.indexOf(key);
    return index >= 0 ? _tagValues[index] : [];
  }

  String _labelOf(String key, String value) {
    if (value.isEmpty) return '';
    final values = _valuesOf(key);
    final names = _namesOf(key);
    final index = values.indexOf(value);
    if (index >= 0 && index < names.length) return names[index];
    return value;
  }

  List<String> _selectedTagKeys() {
    final keys = <String>[];
    for (final key in _rowKeys()) {
      final label = _labelOf(key, _selectedFor(key));
      if (label.isNotEmpty && label != '全部') keys.add(key);
    }
    return keys;
  }

  List<String> _rowKeys() {
    final available = {for (final k in [..._tagKeys, ..._sortList]) if (_namesOf(k).isNotEmpty) k};
    final keys = <String>[];
    void add(String k) { if (available.contains(k) && !keys.contains(k)) keys.add(k); }
    for (final k in [..._sortList, 'Category', 'Plot', 'Area', 'Language', 'Year', 'Sort', ...available]) {
      add(k);
    }
    return keys;
  }

  @override
  Widget build(BuildContext context) {
    final rowKeys = _rowKeys();
    if (_loading) {
      return Column(
        children: [
          if (widget.headerHeight > 0) SizedBox(height: widget.headerHeight),
          if (!widget.embedded) const FilterNavBar(labels: [], total: 0),
          const Expanded(child: LoadingView(label: '加载中')),
        ],
      );
    }

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        RefreshIndicator(
          notificationPredicate: (n) => n.depth == 0 && _errorText.isEmpty,
          onRefresh: () {
            if (_fetchLock || _errorText.isNotEmpty) return Future.value();
            _completePullRefresh();
            final completer = Completer<void>();
            _pullCompleter = completer;
            _loadData(true, fromPull: true).whenComplete(() {
              if (identical(_pullCompleter, completer)) {
                _completePullRefresh();
              }
            });
            return completer.future;
          },
          edgeOffset: widget.headerHeight,
          color: AppTheme.accent,
          backgroundColor: AppTheme.bgCard,
          child: CustomScrollView(
            controller: _scrollController,
            physics: _verticalPhysics,
            slivers: [
              if (widget.headerHeight > 0)
                SliverToBoxAdapter(child: SizedBox(height: widget.headerHeight)),
              if (rowKeys.isNotEmpty)
                DynamicSliverAppBar(
                  maxHeight: MediaQuery.sizeOf(context).height,
                  onHeightListener: (h) {
                    _filterBarHeight = h;
                  },
                  child: FilterBar(
                    keys: rowKeys,
                    titleOf: _titleOf,
                    namesOf: _namesOf,
                    valuesOf: _valuesOf,
                    selectedOf: _selectedFor,
                    onPick: _pick,
                  ),
                ),
              if (!widget.embedded || _selectedTagKeys().isNotEmpty)
                SliverPersistentHeader(
                  pinned: true,
                  floating: !widget.embedded,
                  delegate: StickyAppbar(
                    height: widget.embedded ? 46 : 48,
                    child: widget.embedded
                        ? EmbeddedFilterPillsBar(
                            labels: _selectedTagKeys().map((k) => _labelOf(k, _selectedFor(k))).toList(),
                            onReset: () => _handleReset(),
                          )
                        : FilterNavBar(
                            labels: _selectedTagKeys().map((k) => _labelOf(k, _selectedFor(k))).toList(),
                            total: _total,
                          ),
                  ),
                ),
              ..._bodySlivers(),
            ],
          ),
        ),
        ScrollFab(
          visible: _showTopFab,
          onClickFab: _scrollToTop,
          bottomPadding: widget.bottomClearance > 0 ? widget.bottomClearance : AppTheme.spaceLg,
        ),
      ],
    );
  }

  List<Widget> _bodySlivers() {
    if (_listLoading) {
      return const [SliverFillRemaining(child: LoadingView(label: '列表加载中'))];
    }
    if (_errorText.isNotEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: FilterErrorStateView(
            errorText: _errorText,
            onSwitchSource: () => Navigator.pushNamed(context, '/server_config'),
            onRetry: () => _loadData(true),
          ),
        ),
      ];
    }
    if (_films.isEmpty) {
      return const [SliverFillRemaining(hasScrollBody: false, child: EmptyState(title: '没有符合条件的影片'))];
    }
    final padding = MediaQuery.paddingOf(context);
    final w = MediaQuery.sizeOf(context).width;
    final cols = Breakpoint.gridColsOf(w);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          AppTheme.spaceMd + padding.left,
          AppTheme.spaceXs,
          AppTheme.spaceMd + padding.right,
          AppTheme.spaceMd,
        ),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            childAspectRatio: Breakpoint.gridAspectRatio(
              width: w,
              columns: cols,
              horizontalPadding: AppTheme.spaceMd * 2 + padding.left + padding.right,
            ),
            crossAxisSpacing: AppTheme.spaceSm,
            mainAxisSpacing: AppTheme.spaceMd,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) => FilmCard(film: _films[index]),
            childCount: _films.length,
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 40 + widget.bottomClearance,
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _loadingMore ? '加载中...' : (_current >= _pageCount ? '没有更多了' : ''),
                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              ),
            ),
          ),
        ),
      ),
    ];
  }
}
