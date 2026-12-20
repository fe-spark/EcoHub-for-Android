import 'dart:async';

import 'package:flutter/material.dart';

import '../common/app_theme.dart';
import '../components/empty_state.dart';
import '../components/live/live_channel_panel.dart';
import '../components/live/live_feed_controller.dart';
import '../components/loading_view.dart';
import '../models/live_models.dart';
import '../utils/source_guard.dart';
import 'live_play_page.dart';

/// 电视直播一级频道大厅（点击频道进入二级 `LivePlayPage`）
class LiveTab extends StatefulWidget {
  const LiveTab({super.key});

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  final TextEditingController _searchController = TextEditingController();
  final LiveFeedController _feed = LiveFeedController();

  String _lastChannelKey = '';
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _feed.addListener(_onStateChanged);
    SourceGuard.onReconnect(_onReconnect);
    _feed.loadPage(1, append: false, group: _feed.activeGroup, keyword: '');
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _feed.removeListener(_onStateChanged);
    _feed.dispose();
    SourceGuard.offReconnect(_onReconnect);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onReconnect() {
    _lastChannelKey = '';
    _feed.refresh();
  }

  Future<void> _openChannel(LiveChannelItem ch) async {
    setState(() => _lastChannelKey = ch.key);
    final result = await Navigator.pushNamed(
      context,
      '/live_play',
      arguments: LivePlayArgs(
        initialChannel: ch,
        groups: _feed.groups,
        channels: _feed.channels,
        activeGroup: _feed.activeGroup,
        keyword: _feed.debouncedKeyword,
        totalChannels: _feed.totalChannels,
        filteredTotal: _feed.filteredTotal,
        page: _feed.page,
        hasMore: _feed.hasMore,
      ),
    );
    if (!mounted) return;
    if (result is String && result.isNotEmpty && result != _lastChannelKey) {
      setState(() => _lastChannelKey = result);
    }
  }

  void _selectGroup(String group) {
    if (_feed.activeGroup == group) return;
    _feed.setActiveGroup(group);
    _feed.loadPage(1, append: false, group: group, keyword: _feed.debouncedKeyword);
  }

  void _onKeywordChange(String value) {
    setState(() {});
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 220), () {
      final kw = value.trim();
      if (!mounted || kw == _feed.debouncedKeyword) return;
      _feed.setDebouncedKeyword(kw);
      _feed.loadPage(1, append: false, group: _feed.activeGroup, keyword: kw);
    });
  }

  Widget _buildEmptyOverlay(String title, String subtitle, String actionLabel) {
    return ColoredBox(
      color: AppTheme.bg,
      child: Center(
        child: EmptyState(
          title: title,
          subtitle: subtitle,
          icon: Icons.live_tv_rounded,
          action: ElevatedButton(onPressed: () => _feed.refresh(), child: Text(actionLabel)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final media = MediaQuery.of(context);
    final isLandscape = media.size.width > media.size.height && media.size.height > 0;

    if (_feed.loading && _feed.totalChannels == 0) {
      return const ColoredBox(color: AppTheme.bg, child: LoadingView(label: '正在加载直播频道'));
    }
    if (_feed.errorText.isNotEmpty && _feed.totalChannels == 0) {
      return _buildEmptyOverlay('直播加载失败', _feed.errorText, '重试');
    }
    if (_feed.totalChannels == 0) {
      return _buildEmptyOverlay('暂无可用直播频道', '请先在站点后台配置并启用直播源', '刷新');
    }

    return ColoredBox(
      color: AppTheme.bg,
      child: Padding(
        padding: EdgeInsets.only(top: topInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(AppTheme.spaceLg, 12, AppTheme.spaceLg, 2),
              child: Text(
                '电视直播',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
            Expanded(
              child: LiveChannelPanel(
                groups: _feed.groups,
                activeGroup: _feed.activeGroup,
                channels: _feed.channels,
                activeChannelKey: _lastChannelKey,
                searchController: _searchController,
                totalChannels: _feed.totalChannels,
                filteredTotal: _feed.filteredTotal,
                loading: _feed.loading,
                loadingMore: _feed.loadingMore,
                hasMore: _feed.hasMore,
                compact: isLandscape,
                onSelectGroup: _selectGroup,
                onKeywordChange: _onKeywordChange,
                onSelectChannel: _openChannel,
                onRefresh: () => _feed.refresh(),
                onLoadMore: () => _feed.loadPage(
                  _feed.page + 1,
                  append: true,
                  group: _feed.activeGroup,
                  keyword: _feed.debouncedKeyword,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
