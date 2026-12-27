import 'dart:ui';
import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import '../utils/nav_util.dart';
import '../utils/source_guard.dart';
import '../api/film_api.dart';
import '../components/loading_view.dart';
import '../components/empty_state.dart';
import '../components/film_row.dart';
import '../components/home_category_capsules.dart';
import '../components/home_daily_strip.dart';
import '../components/home_live_fab.dart';
import '../components/home_banner.dart';
import '../utils/app_settings_manager.dart';
import '../utils/app_toast.dart';
import '../utils/favorite_manager.dart';

/// 首页推荐 Tab，对齐 OHOS `RecommendTab.ets`
class RecommendTab extends StatefulWidget {
  final String siteName;
  final double bottomClearance;
  final VoidCallback? onOpenSearch;
  final void Function(int pid, String category)? onOpenLibrary;
  final VoidCallback? onOpenCharts;

  const RecommendTab({
    super.key,
    required this.siteName,
    this.bottomClearance = 0,
    this.onOpenSearch,
    this.onOpenLibrary,
    this.onOpenCharts,
  });

  @override
  State<RecommendTab> createState() => _RecommendTabState();
}

class _RecommendTabState extends State<RecommendTab> {
  static const _verticalPhysics = AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());

  List<BannerItem> _banners = [];
  List<HomeSection> _sections = [];
  List<MovieBasicInfo> _dailyFilms = [];
  int _dailyBatchIndex = 0;
  bool _loading = true;
  bool _fetchLock = false;
  bool _liveEnabled = FilmApi.currentSiteConfig?.liveEnabled ?? true;
  String _errorText = '';
  double _headerAlpha = 0;
  int _reloadToken = 0;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    FavoriteManager.preload();
    _scrollController.addListener(_onScroll);
    SourceGuard.onReconnect(_onReconnect);
    FilmApi.onConfigChange(_onSiteConfigChange);
    final cachedCfg = FilmApi.currentSiteConfig;
    if (cachedCfg != null) _liveEnabled = cachedCfg.liveEnabled;
    _loadHome(fromPull: false);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    SourceGuard.offReconnect(_onReconnect);
    FilmApi.offConfigChange(_onSiteConfigChange);
    super.dispose();
  }

  void _onSiteConfigChange(BasicConfig cfg) {
    if (mounted && _liveEnabled != cfg.liveEnabled) {
      setState(() => _liveEnabled = cfg.liveEnabled);
    }
  }

  void _onReconnect() {
    FavoriteManager.preload();
    _loadHome(fromPull: false);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final y = _scrollController.offset;
    final alpha = y <= 0 ? 0.0 : (y / 160.0).clamp(0.0, 1.0);
    // 金标：差值 > 0.01，或到顶/到底必须写入，否则 0.01 阈值会把毛玻璃卡死
    if ((alpha - _headerAlpha).abs() > 0.01 || alpha == 0.0 || alpha == 1.0) {
      if (alpha == _headerAlpha) return;
      setState(() {
        _headerAlpha = alpha;
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message, duration: const Duration(milliseconds: 1400));
  }

  Future<void> _loadHome({required bool fromPull, bool showHint = false}) async {
    if (_fetchLock) return;
    _fetchLock = true;
    if (!fromPull) {
      setState(() {
        _banners = [];
        _sections = [];
        _dailyFilms = [];
        _loading = true;
        _errorText = '';
      });
    }
    var ok = false;
    try {
      final homeFuture = FilmApi.getHome();
      final dailyFuture = FilmApi.getDailyUpdates(0, 1, pageSize: 18).then((r) => r.list).catchError((_) => <MovieBasicInfo>[]);
      final home = await homeFuture;
      final daily = await dailyFuture;
      if (!mounted) return;
      setState(() {
        _banners = home.banners;
        _sections = home.content;
        _dailyFilms = daily;
        _dailyBatchIndex = 0;
        _loading = false;
        _errorText = '';
        _reloadToken = DateTime.now().millisecondsSinceEpoch;
      });
      ok = true;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = '$e';
      });
    } finally {
      _fetchLock = false;
    }
    if (showHint && ok) {
      _toast('已更新');
    } else if (showHint && !ok && _errorText.isNotEmpty) {
      _toast(_errorText);
    }
  }

  List<HomeSection> _visibleSections() {
    final categories = _sections.where((s) {
      if (!s.isCategory || !s.nav.show) return false;
      final films = s.movies.isNotEmpty ? s.movies : s.hot;
      return films.isNotEmpty;
    }).toList();
    if (categories.isNotEmpty) return categories;
    return _sections.where((s) => (s.movies.isNotEmpty ? s.movies : s.hot).isNotEmpty).toList();
  }

  List<MovieBasicInfo> _dailyBatchFilms() {
    if (_dailyFilms.isEmpty) return const [];
    final batchSize = _dailyFilms.length < 8 ? _dailyFilms.length : 8;
    final start = (_dailyBatchIndex * batchSize) % _dailyFilms.length;
    return List<MovieBasicInfo>.generate(batchSize, (i) => _dailyFilms[(start + i) % _dailyFilms.length]);
  }

  List<HomeSection> _categoryCapsules() {
    return _sections.where((s) => s.isCategory && s.nav.show).toList();
  }

  double _effectiveHeaderAlpha(bool wide) {
    if (_banners.isEmpty) return 1.0;
    if (wide) return (0.76 + 0.16 * _headerAlpha).clamp(0.0, 0.92);
    return _headerAlpha;
  }

  void _openSearch() {
    if (widget.onOpenSearch != null) {
      widget.onOpenSearch!();
    } else {
      Navigator.pushNamed(context, '/search');
    }
  }

  void _openFilter(int pid, [String category = '']) {
    if (widget.onOpenLibrary != null) {
      widget.onOpenLibrary!(pid, category);
      return;
    }
    if (pid > 0) {
      Navigator.pushNamed(context, '/filter', arguments: {'Pid': '$pid', 'Category': category});
    }
  }

  Widget _stateActions({required String label, required VoidCallback onTap}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _pillButton(icon: Icons.link_rounded, label: '更换软件源', accent: true, onTap: () => Navigator.pushNamed(context, '/server_config')),
        const SizedBox(height: 12),
        _pillButton(icon: Icons.refresh_rounded, label: label, accent: false, onTap: onTap),
      ],
    );
  }

  Widget _pillButton({
    required IconData icon,
    required String label,
    required bool accent,
    required VoidCallback onTap,
  }) {
    return Material(
      color: accent ? AppTheme.accent : AppTheme.bgCard,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        child: Container(
          width: 148,
          height: 38,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: AppTheme.textPrimary),
              const SizedBox(width: 6),
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppTheme.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }

  /// 指示器从顶栏底边往下出现，对齐 OHOS `topInset + 48 + pullDistance - 38`。
  Widget _wrapRefresh({required double topInset, required Widget child}) {
    return RefreshIndicator(
      onRefresh: () => _loadHome(fromPull: true, showHint: true),
      color: AppTheme.accent,
      backgroundColor: AppTheme.bgCard,
      edgeOffset: topInset + 48,
      displacement: 16,
      child: child,
    );
  }

  Widget _scrollableState({
    required double topInset,
    required double leftInset,
    required double rightInset,
    required Widget child,
  }) {
    return _wrapRefresh(
      topInset: topInset,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return ListView(
            physics: _verticalPhysics,
            padding: EdgeInsets.only(left: leftInset, right: rightInset),
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Padding(
                  padding: EdgeInsets.only(top: 48 + topInset),
                  child: Center(child: child),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(double topInset, double leftInset, double rightInset, bool wide) {
    final alpha = _effectiveHeaderAlpha(wide);
    final searchBg = Color.fromRGBO(
      (22 * alpha).round(),
      (23 * alpha).round(),
      (31 * alpha).round(),
      0.36 + 0.64 * alpha,
    );
    final searchBorder = Color.fromRGBO(255, 255, 255, 0.16 * (1 - alpha) + 0.08 * alpha);
    final bar = Container(
      height: 48 + topInset,
      padding: EdgeInsets.only(
        top: topInset,
        left: AppTheme.spaceLg + leftInset,
        right: AppTheme.spaceLg + rightInset,
      ),
      decoration: BoxDecoration(
        color: AppTheme.bg.withValues(alpha: alpha),
        border: Border(
          bottom: BorderSide(
            width: (wide || _headerAlpha > 0.5) ? 0.5 : 0,
            color: Color.fromRGBO(255, 255, 255, wide ? 0.08 : ((_headerAlpha - 0.5) * 0.16).clamp(0.0, 1.0)),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.subscriptions_rounded, size: 20, color: AppTheme.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              widget.siteName,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.textPrimary,
                shadows: [Shadow(blurRadius: 8, color: Color(0xD9000000), offset: Offset(0, 1))],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          GestureDetector(
            onTap: _openSearch,
            child: Container(
              height: 34,
              padding: const EdgeInsets.only(left: 12, right: 14),
              decoration: BoxDecoration(
                color: searchBg,
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                border: Border.all(color: searchBorder),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_rounded, size: 14, color: Color(0xBFFFFFFF)),
                  SizedBox(width: 6),
                  Text('搜影片', style: TextStyle(fontSize: 12, color: Color(0x8CFFFFFF))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (!wide && _headerAlpha <= 0) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: bar,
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
    final sections = _visibleSections();
    final capsules = _categoryCapsules();

    Widget body;
    if (_loading) {
      body = Padding(
        padding: EdgeInsets.only(top: 48 + topInset, left: leftInset, right: rightInset),
        child: const LoadingView(label: '正在加载推荐'),
      );
    } else if (_errorText.isNotEmpty) {
      body = Padding(
        padding: EdgeInsets.only(top: 48 + topInset, left: leftInset, right: rightInset),
        child: Center(
          child: SingleChildScrollView(
            child: EmptyState(
              title: '加载失败',
              subtitle: _errorText,
              icon: Icons.error_outline_rounded,
              action: _stateActions(label: '刷新', onTap: () => _loadHome(fromPull: false, showHint: true)),
            ),
          ),
        ),
      );
    } else if (_banners.isEmpty && sections.isEmpty) {
      body = _scrollableState(
        topInset: topInset,
        leftInset: leftInset,
        rightInset: rightInset,
        child: EmptyState(
          title: '暂无影片数据',
          subtitle: '当前软件源内暂无影片或尚未采集，可下拉刷新或更换软件源',
          icon: Icons.movie_outlined,
          action: _stateActions(label: '刷新', onTap: () => _loadHome(fromPull: true, showHint: true)),
        ),
      );
    } else {
      final topSpace = wide
          ? (48 + topInset + 8)
          : (_banners.isEmpty ? (48 + topInset + 12) : 0.0);
      body = _wrapRefresh(
        topInset: topInset,
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: _verticalPhysics,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (topSpace > 0) SizedBox(height: topSpace),
              HomeBanner(key: ValueKey(_reloadToken), banners: _banners),
              HomeCategoryCapsules(
                sections: capsules,
                wide: wide,
                leftInset: leftInset,
                rightInset: rightInset,
                onSelect: (pid) => _openFilter(pid),
              ),
              HomeDailyStrip(
                films: _dailyBatchFilms(),
                allCount: _dailyFilms.length,
                leftInset: leftInset,
                rightInset: rightInset,
                onNextBatch: () => setState(() => _dailyBatchIndex++),
                onMore: () => NavUtil.openDailyUpdates(context),
              ),
              ...sections.map((section) {
                final movies = section.movies.isNotEmpty ? section.movies : section.hot;
                final isCat = section.isCategory;
                return FilmRow(
                  title: section.displayTitle,
                  films: movies,
                  subCategories: isCat ? section.nav.children : const [],
                  pid: isCat ? section.nav.id : 0,
                  leftInset: leftInset,
                  rightInset: rightInset,
                  onMore: isCat ? () => _openFilter(section.nav.id) : null,
                  onSelectSubCategory: isCat ? (cat) => _openFilter(section.nav.id, '${cat.id}') : null,
                );
              }),
              SizedBox(height: AppTheme.spaceSm + widget.bottomClearance),
            ],
          ),
        ),
      );
    }

    final showLiveFab = _liveEnabled && !_loading && _errorText.isEmpty && (_banners.isNotEmpty || sections.isNotEmpty);

    return Stack(
      children: [
        body,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: _header(topInset, leftInset, rightInset, wide),
        ),
        if (showLiveFab)
          Positioned(
            right: AppTheme.spaceLg + rightInset,
            bottom: AppTheme.spaceLg + widget.bottomClearance,
            child: ValueListenableBuilder<bool>(
              valueListenable: AppSettingsManager.instance.showHomeLiveFabNotifier,
              builder: (_, enabled, _) => enabled
                  ? HomeLiveFab(onTap: () => NavUtil.openLive(context))
                  : const SizedBox.shrink(),
            ),
          ),
      ],
    );
  }
}
