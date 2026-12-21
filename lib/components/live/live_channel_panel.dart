import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';
import '../empty_state.dart';
import 'live_control_panel.dart';

/// 直播分组与频道列表面板（分组条点击后居中聚焦）
class LiveChannelPanel extends StatefulWidget {
  static const String allGroupKey = '__all__';

  final List<LiveGroupItem> groups;
  final String activeGroup;
  final List<LiveChannelItem> channels;
  final String activeChannelKey;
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
  final int focusToken;

  const LiveChannelPanel({
    super.key,
    required this.groups,
    required this.activeGroup,
    required this.channels,
    required this.activeChannelKey,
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

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_onSearchFocusChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(false));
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
    if (oldWidget.focusToken != widget.focusToken && widget.focusToken > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusPlayingChannel());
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
    const rowStride = 66.0;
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

  void _focusActiveGroup(bool smooth) {
    if (!mounted || !_groupScroller.hasClients) return;
    final itemCtx = _groupKeys[widget.activeGroup]?.currentContext;
    final renderObject = itemCtx?.findRenderObject();
    final scrollable = itemCtx == null ? null : Scrollable.maybeOf(itemCtx);
    if (scrollable == null || renderObject == null) return;
    scrollable.position.ensureVisible(
      renderObject,
      alignment: 0.5,
      duration: smooth ? const Duration(milliseconds: 250) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppTheme.spaceLg, 8, AppTheme.spaceLg, 10),
          child: Container(
            height: 40,
            padding: const EdgeInsets.only(left: 13, right: 6),
            decoration: BoxDecoration(
              color: AppTheme.bgCard,
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              border: Border.all(
                color: _searchFocused ? AppTheme.accent.withValues(alpha: 0.55) : AppTheme.border,
                width: _searchFocused ? 0.9 : 0.6,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 17,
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
                    style: const TextStyle(fontSize: 13.5, color: AppTheme.textPrimary),
                    decoration: const InputDecoration(
                      hintText: '搜索频道名或分组',
                      hintStyle: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (widget.searchController.text.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      widget.searchController.clear();
                      widget.onKeywordChange('');
                      _searchFocus.unfocus();
                    },
                    child: const SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(Icons.cancel_rounded, size: 17, color: AppTheme.textMuted),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (widget.groups.isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            height: 32,
            child: SingleChildScrollView(
              controller: _groupScroller,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceLg),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildGroupChip(LiveChannelPanel.allGroupKey, '全部', widget.totalChannels),
                  for (final g in widget.groups) ...[
                    const SizedBox(width: 8),
                    _buildGroupChip(g.name, g.name, g.count),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: _buildChannelBody(context),
        ),
      ],
    );
  }

  Widget _buildGroupChip(String key, String label, int count) {
    final active = key == widget.activeGroup;
    return GestureDetector(
      key: _keyOf(key),
      onTap: () {
        widget.onSelectGroup(key);
        WidgetsBinding.instance.addPostFrameCallback((_) => _focusActiveGroup(true));
      },
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          border: Border.all(
            color: active ? AppTheme.accent : AppTheme.border,
            width: 0.7,
          ),
        ),
        child: Text(
          count > 0 ? '$label $count' : label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? AppTheme.accent : AppTheme.textSecondary,
          ),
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
            subtitle: '尝试切换分组或清空搜索词',
            icon: Icons.live_tv_rounded,
            action: ElevatedButton(
              onPressed: () {
                widget.searchController.clear();
                widget.onKeywordChange('');
                widget.onSelectGroup(LiveChannelPanel.allGroupKey);
              },
              child: const Text('重置筛选'),
            ),
          ),
        ),
      );
    }

    final cols = widget.compact ? 1 : 2;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      color: AppTheme.accent,
      backgroundColor: AppTheme.bgCard,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (widget.hasMore &&
              !widget.loadingMore &&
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
                widget.bottomClearance + 8,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisExtent: 58,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, index) => _buildChannelCard(widget.channels[index]),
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
    );
  }

  Widget _buildChannelCard(LiveChannelItem ch) {
    final active = ch.key == widget.activeChannelKey;
    return Material(
      color: active ? AppTheme.accentSoft : AppTheme.bgCard,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        onTap: () => widget.onSelectChannel(ch),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(
              color: active ? AppTheme.accent : AppTheme.border,
              width: active ? 0.9 : 0.5,
            ),
          ),
          child: Row(
            children: [
              LiveChannelLogo(name: ch.name, logoUrl: ch.logo, size: 34),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ch.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.bold : FontWeight.w500,
                        color: active ? AppTheme.accent : AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${ch.streams.length} 条线路',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              if (active)
                const Icon(Icons.equalizer_rounded, size: 16, color: AppTheme.accent),
            ],
          ),
        ),
      ),
    );
  }
}
