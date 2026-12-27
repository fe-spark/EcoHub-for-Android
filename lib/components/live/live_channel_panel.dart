import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';
import '../empty_state.dart';
import 'live_channel_card.dart';

/// 直播分组与频道列表面板（无硬边框卡片 + 当前节目进度条 + 定位当前台）
class LiveChannelPanel extends StatefulWidget {
  static const String allGroupKey = '__all__';

  final List<LiveGroupItem> groups;
  final String activeGroup;
  final List<LiveChannelItem> channels;
  final String activeChannelKey;
  final Map<String, LiveEpgNow> epgNowMap;
  final TextEditingController searchController;
  final int totalChannels;
  final int filteredTotal;
  final bool loading;
  final bool loadingMore;
  final bool hasMore;
  final bool compact;
  final double bottomClearance;
  final ValueChanged<String> onSelectGroup;
  final ValueChanged<String> onKeywordChange;
  final ValueChanged<LiveChannelItem> onSelectChannel;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final VoidCallback? onLocateActive;
  final int focusToken;

  const LiveChannelPanel({
    super.key,
    required this.groups,
    required this.activeGroup,
    required this.channels,
    required this.activeChannelKey,
    this.epgNowMap = const {},
    required this.searchController,
    required this.totalChannels,
    required this.filteredTotal,
    required this.loading,
    required this.loadingMore,
    required this.hasMore,
    this.compact = false,
    this.bottomClearance = 0,
    required this.onSelectGroup,
    required this.onKeywordChange,
    required this.onSelectChannel,
    required this.onRefresh,
    required this.onLoadMore,
    this.onLocateActive,
    this.focusToken = 0,
  });

  @override
  State<LiveChannelPanel> createState() => _LiveChannelPanelState();
}

class _LiveChannelPanelState extends State<LiveChannelPanel> {
  final ScrollController _groupScroller = ScrollController();
  final ScrollController _listScroller = ScrollController();
  final FocusNode _searchFocus = FocusNode();
  final Map<String, GlobalKey> _groupKeys = {};
  bool _searchFocused = false;
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    _searchOpen = widget.searchController.text.isNotEmpty;
    _searchFocus.addListener(_onSearchFocusChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(false));
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    if (widget.searchController.text.isNotEmpty) {
      widget.searchController.clear();
      widget.onKeywordChange('');
    }
    setState(() => _searchOpen = false);
  }

  void _onSearchFocusChange() {
    if (mounted && _searchFocused != _searchFocus.hasFocus) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  @override
  void didUpdateWidget(LiveChannelPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeGroup != widget.activeGroup || oldWidget.groups != widget.groups) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(true));
    }
    if (oldWidget.activeGroup != widget.activeGroup && _listScroller.hasClients) {
      _listScroller.jumpTo(0);
    }
    if (oldWidget.focusToken != widget.focusToken && widget.focusToken > 0) {
      if (_searchOpen && widget.searchController.text.trim().isEmpty) {
        _searchOpen = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _focusActiveGroup(true);
        _focusPlayingChannel();
      });
    }
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocusChange);
    _searchFocus.dispose();
    _groupScroller.dispose();
    _listScroller.dispose();
    super.dispose();
  }

  void _focusPlayingChannel() {
    if (!mounted || widget.focusToken <= 0 || !_listScroller.hasClients) return;
    final index = widget.channels.indexWhere((ch) => ch.key == widget.activeChannelKey);
    if (index < 0) return;
    const rowStride = 68.0;
    final cols = widget.compact ? 1 : 2;
    final row = index ~/ cols;
    final target = (row * rowStride).clamp(0.0, _listScroller.position.maxScrollExtent);
    _listScroller.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  GlobalKey _keyOf(String key) => _groupKeys.putIfAbsent(key, GlobalKey.new);

  void _focusActiveGroup(bool smooth, {bool allowRetry = true}) {
    if (!mounted) return;
    if (!_groupScroller.hasClients) {
      if (allowRetry) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(smooth, allowRetry: false));
      }
      return;
    }
    final itemCtx = _groupKeys[widget.activeGroup]?.currentContext;
    final renderObject = itemCtx?.findRenderObject();
    final scrollable = itemCtx == null ? null : Scrollable.maybeOf(itemCtx);
    if (scrollable == null || renderObject == null) {
      if (allowRetry) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(smooth, allowRetry: false));
      }
      return;
    }
    scrollable.position.ensureVisible(
      renderObject,
      alignment: 0.5,
      duration: smooth ? const Duration(milliseconds: 250) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final canLocate = widget.activeChannelKey.isNotEmpty && widget.onLocateActive != null;
    final keyword = widget.searchController.text.trim();
    final isFilteredGroup = widget.activeGroup != LiveChannelPanel.allGroupKey;
    final showSearchBar = _searchOpen || keyword.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 10, AppTheme.spaceLg, 8),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.03, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: showSearchBar
                ? _buildExpandedSearchBar(keyword)
                : _buildCompactHeaderBar(canLocate),
          ),
        ),
        if (showSearchBar && keyword.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppTheme.spaceLg, 0, AppTheme.spaceLg, 8),
            child: Row(
              children: [
                Text(
                  isFilteredGroup
                      ? '「${widget.activeGroup}」匹配 ${widget.filteredTotal} 台'
                      : '匹配 ${widget.filteredTotal} 台',
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                ),
                if (isFilteredGroup) ...[
                  const Spacer(),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onSelectGroup(LiveChannelPanel.allGroupKey),
                    child: const Text(
                      '搜全部',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.accent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        Expanded(child: _buildChannelBody(context)),
      ],
    );
  }

  Widget _buildCompactHeaderBar(bool canLocate) {
    return SizedBox(
      key: const ValueKey('compact-bar'),
      height: 36,
      child: Row(
        children: [
          Expanded(
            child: widget.groups.isNotEmpty
                ? ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                      stops: [0.0, 0.05, 0.90, 1.0],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: SingleChildScrollView(
                      controller: _groupScroller,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: AppTheme.spaceLg, right: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildGroupChip(LiveChannelPanel.allGroupKey, '全部', widget.totalChannels),
                          for (final g in widget.groups) ...[
                            const SizedBox(width: 6),
                            _buildGroupChip(g.name, g.name, g.count),
                          ],
                        ],
                      ),
                    ),
                  )
                : const Padding(
                    padding: EdgeInsets.only(left: AppTheme.spaceLg),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '频道列表',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  ),
          ),
          if (canLocate) ...[
            const SizedBox(width: 6),
            _buildRoundIconButton(
              icon: Icons.my_location_rounded,
              tooltip: '定位当前',
              onTap: widget.onLocateActive!,
            ),
          ],
          const SizedBox(width: 6),
          _buildRoundIconButton(
            icon: Icons.search_rounded,
            tooltip: '搜索',
            onTap: _openSearch,
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedSearchBar(String keyword) {
    return Padding(
      key: const ValueKey('search-bar'),
      padding: const EdgeInsets.only(left: AppTheme.spaceLg),
      child: SizedBox(
        height: 36,
        child: Row(
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: 36,
              padding: const EdgeInsets.only(left: 13, right: 6),
              decoration: BoxDecoration(
                color: _searchFocused ? const Color(0x14FFFFFF) : const Color(0x0DFFFFFF),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _searchFocused
                      ? AppTheme.accent.withValues(alpha: 0.55)
                      : const Color(0x14FFFFFF),
                  width: 0.8,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 16,
                    color: _searchFocused ? AppTheme.accent : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: widget.searchController,
                      focusNode: _searchFocus,
                      onChanged: widget.onKeywordChange,
                      textInputAction: TextInputAction.search,
                      textAlignVertical: TextAlignVertical.center,
                      cursorColor: AppTheme.accent,
                      style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                      decoration: const InputDecoration(
                        hintText: '输入频道或分组',
                        hintStyle: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
                        border: InputBorder.none,
                        isCollapsed: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  if (keyword.isNotEmpty)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        widget.searchController.clear();
                        widget.onKeywordChange('');
                      },
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(
                          color: Color(0x1AFFFFFF),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          size: 13,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeSearch,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Text(
                '取消',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildRoundIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0x0DFFFFFF),
        shape: const CircleBorder(
          side: BorderSide(color: Color(0x12FFFFFF), width: 0.8),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 16, color: AppTheme.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupChip(String key, String label, int count) {
    final active = key == widget.activeGroup;
    return GestureDetector(
      key: _keyOf(key),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        widget.onSelectGroup(key);
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(true));
      },
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? AppTheme.accent : AppTheme.textSecondary,
              ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 10.5,
                  color: active ? AppTheme.accent.withValues(alpha: 0.78) : AppTheme.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChannelBody(BuildContext context) {
    if (widget.loading && widget.channels.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.accent, strokeWidth: 2.2),
      );
    }
    if (widget.channels.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: widget.bottomClearance),
        child: Center(
          child: EmptyState(
            title: '未找到匹配频道',
            subtitle: '切换分组或清空搜索词',
            icon: Icons.live_tv_rounded,
            action: ElevatedButton(
              onPressed: () {
                if (widget.activeGroup != LiveChannelPanel.allGroupKey) {
                  widget.onSelectGroup(LiveChannelPanel.allGroupKey);
                } else {
                  _closeSearch();
                }
              },
              child: Text(widget.activeGroup != LiveChannelPanel.allGroupKey ? '搜全部' : '清空搜索'),
            ),
          ),
        ),
      );
    }

    final cols = widget.compact ? 1 : 2;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: widget.onRefresh,
          color: AppTheme.accent,
          backgroundColor: AppTheme.bgCard,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (widget.hasMore &&
                  !widget.loadingMore &&
                  !widget.loading &&
                  notification.metrics.pixels >= notification.metrics.maxScrollExtent - 200) {
                widget.onLoadMore();
              }
              return false;
            },
            child: CustomScrollView(
              controller: _listScroller,
              physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    AppTheme.spaceLg,
                    2,
                    AppTheme.spaceLg,
                    widget.bottomClearance + 10,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisExtent: 60,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, index) {
                        final ch = widget.channels[index];
                        return LiveChannelCard(
                          channel: ch,
                          active: ch.key == widget.activeChannelKey,
                          epg: widget.epgNowMap[ch.key],
                          onTap: () => widget.onSelectChannel(ch),
                        );
                      },
                      childCount: widget.channels.length,
                    ),
                  ),
                ),
                if (widget.loadingMore)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: widget.bottomClearance + 12),
                      child: const Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: AppTheme.accent, strokeWidth: 2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (widget.loading)
          Positioned.fill(
            child: AbsorbPointer(
              child: ColoredBox(
                color: const Color(0xB810121A),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppTheme.accent, strokeWidth: 2.2),
                      SizedBox(height: 8),
                      Text('加载中...', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
