import 'dart:async';

import 'package:flutter/material.dart';

import '../api/http_client.dart';
import '../common/app_theme.dart';
import '../components/empty_state.dart';
import '../components/live/live_channel_panel.dart';
import '../components/live/live_control_panel.dart';
import '../components/live/live_epg_controller.dart';
import '../components/live/live_feed_controller.dart';
import '../components/live/live_probe_controller.dart';
import '../components/live/live_stream_switch.dart';
import '../components/loading_view.dart';
import '../components/player/live_play_body.dart';
import '../components/player/video_player_widget.dart';
import '../models/live_models.dart';
import '../utils/app_orientation.dart';
import '../utils/app_toast.dart';
import '../utils/cutout_insets.dart';
import '../utils/source_guard.dart';

/// 电视直播二级播放页（进入即加载频道并起播；退出即销毁播放器与测速任务）
class LivePlayPage extends StatefulWidget {
  const LivePlayPage({super.key});

  @override
  State<LivePlayPage> createState() => _LivePlayPageState();
}

class _LivePlayPageState extends State<LivePlayPage> {
  final TextEditingController _searchController = TextEditingController();
  final LiveFeedController _feed = LiveFeedController();
  final LiveProbeController _probe = LiveProbeController();
  final LiveEpgController _epg = LiveEpgController();
  final GlobalKey _playerKey = GlobalKey();
  final Set<int> _failedStreams = {};

  LiveChannelItem? _activeChannel;
  int _streamIndex = 0;
  int _reloadToken = 0;
  int _castTrigger = 0;
  bool _isCasting = false;
  bool _isFullscreen = false;
  int _channelFocusToken = 0;
  String _lastTrackedKey = '';
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _feed.addListener(_onStateChanged);
    _probe.addListener(_onStateChanged);
    _epg.addListener(_onStateChanged);
    SourceGuard.onReconnect(_onReconnect);
    _loadInitial();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _feed.removeListener(_onStateChanged);
    _feed.dispose();
    _probe.removeListener(_onStateChanged);
    _probe.dispose();
    _epg.removeListener(_onStateChanged);
    _epg.dispose();
    SourceGuard.offReconnect(_onReconnect);
    if (_isFullscreen) {
      AppOrientation.setFullscreen(false, context: context);
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _loadInitial() {
    _feed.loadPage(
      1,
      append: false,
      group: _feed.activeGroup,
      keyword: '',
      onApplied: _syncActiveChannelFromPayload,
    );
  }

  void _onReconnect() {
    _activeChannel = null;
    _lastTrackedKey = '';
    _probe.resetForChannel();
    _epg.reset();
    _feed.refresh(onApplied: _syncActiveChannelFromPayload);
  }

  void _syncActiveChannelFromPayload(LiveChannelsPage data, bool append) {
    _epg.loadNowForKeys(_feed.channels.map((e) => e.key).toList());
    if (append) return;
    final current = _activeChannel;
    final matched = current == null
        ? null
        : data.channels.where((e) => e.key == current.key).firstOrNull;
    if (matched != null) {
      _activeChannel = matched;
    } else if (current == null && data.channels.isNotEmpty) {
      _selectChannelInternal(data.channels.first);
    } else if (data.totalChannels == 0) {
      _activeChannel = null;
    }
  }

  LiveStreamItem? get _currentStream {
    final ch = _activeChannel;
    if (ch == null || ch.streams.isEmpty) return null;
    return (_streamIndex >= 0 && _streamIndex < ch.streams.length) ? ch.streams[_streamIndex] : ch.streams.first;
  }

  void _setFullscreen(bool full, {bool isPortrait = false}) {
    if (_isFullscreen == full) return;
    setState(() => _isFullscreen = full);
    AppOrientation.setFullscreen(full, isPortraitVideo: isPortrait, context: context);
  }

  void _handleBack() {
    if (_isFullscreen) {
      _setFullscreen(false);
    } else {
      Navigator.pop(context);
    }
  }

  void _startProbe(List<LiveStreamItem> streams, {bool forceAutoSelect = false}) {
    if (streams.length <= 1) return;
    _probe.runProbe(
      streams: streams,
      getCurrentIndex: () => _streamIndex,
      forceAutoSelect: forceAutoSelect,
      onSelectBest: (nextIdx, label) {
        if (!mounted || _failedStreams.contains(nextIdx)) return;
        setState(() {
          _streamIndex = nextIdx;
          _reloadToken++;
        });
        AppToast.show(context, label.isNotEmpty ? '已切换至线路 ${nextIdx + 1}（$label）' : '已切换至线路 ${nextIdx + 1}');
      },
    );
  }

  void _selectChannelInternal(LiveChannelItem ch) {
    _failedStreams.clear();
    _probe.resetForChannel();
    _activeChannel = ch;
    _streamIndex = 0;
    _reloadToken++;
    _epg.loadPrograms(ch.key, force: true);
    if (_probe.preferEnabled && ch.streams.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeChannel?.key == ch.key) {
          _startProbe(ch.streams, forceAutoSelect: false);
        }
      });
    }
  }

  void _selectChannel(LiveChannelItem ch) {
    if (_activeChannel?.key == ch.key) return;
    setState(() => _selectChannelInternal(ch));
  }

  int get _activeListIndex {
    final key = _activeChannel?.key ?? '';
    return _feed.channels.indexWhere((e) => e.key == key);
  }

  void _prevChannel() {
    final idx = _activeListIndex;
    if (idx <= 0) return;
    final target = _feed.channels[idx - 1];
    setState(() {
      if (_activeChannel?.key != target.key) {
        _selectChannelInternal(target);
      }
      _channelFocusToken++;
    });
  }

  void _nextChannel() {
    if (_feed.channels.isEmpty) return;
    final idx = _activeListIndex;
    final LiveChannelItem? target = idx < 0
        ? _feed.channels.first
        : (idx < _feed.channels.length - 1 ? _feed.channels[idx + 1] : null);
    if (target == null) return;
    setState(() {
      if (_activeChannel?.key != target.key) {
        _selectChannelInternal(target);
      }
      _channelFocusToken++;
    });
  }

  void _locateActiveChannel() {
    final ch = _activeChannel;
    if (ch == null) return;
    final targetGroup = (_feed.activeGroup == LiveFeedController.allGroupKey || _feed.activeGroup == ch.groupName)
        ? _feed.activeGroup
        : (ch.groupName.isNotEmpty ? ch.groupName : LiveFeedController.allGroupKey);
    final kw = _feed.debouncedKeyword.trim().toLowerCase();
    final matchesKw = kw.isEmpty ||
        ch.name.toLowerCase().contains(kw) ||
        ch.groupName.toLowerCase().contains(kw);
    final targetKw = matchesKw ? _feed.debouncedKeyword : '';
    final needReload = targetGroup != _feed.activeGroup || targetKw != _feed.debouncedKeyword;

    if (!needReload) {
      _feed
          .ensureChannelLoaded(
            targetKey: ch.key,
            group: targetGroup,
            keyword: targetKw,
          )
          .then((_) {
            if (mounted) setState(() => _channelFocusToken++);
          });
      return;
    }

    if (targetKw.isEmpty && _searchController.text.isNotEmpty) {
      _debounceTimer?.cancel();
      _searchController.clear();
      _feed.setDebouncedKeyword('');
    }
    _feed.setActiveGroup(targetGroup);
    _feed
        .loadPage(
          1,
          append: false,
          group: targetGroup,
          keyword: targetKw,
          onApplied: _syncActiveChannelFromPayload,
        )
        .then((ok) {
          if (!mounted || !ok || _activeChannel == null) return;
          _feed
              .ensureChannelLoaded(
                targetKey: _activeChannel!.key,
                group: targetGroup,
                keyword: targetKw,
              )
              .then((_) {
                if (mounted) setState(() => _channelFocusToken++);
              });
        });
  }

  void _selectGroup(String group) {
    if (_feed.activeGroup == group) return;
    final ch = _activeChannel;
    final focusPlaying = ch != null && (group == LiveFeedController.allGroupKey || ch.groupName == group);
    final keyword = _feed.debouncedKeyword;
    _feed.setActiveGroup(group);
    _feed
        .loadPage(
          1,
          append: false,
          group: group,
          keyword: keyword,
          onApplied: _syncActiveChannelFromPayload,
        )
        .then((ok) {
          if (!mounted || !ok || !focusPlaying || _activeChannel == null) return;
          _feed.ensureChannelLoaded(targetKey: _activeChannel!.key, group: group, keyword: keyword).then((_) {
            if (mounted) setState(() => _channelFocusToken++);
          });
        });
  }

  void _onKeywordChange(String value) {
    setState(() {});
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 220), () {
      final kw = value.trim();
      if (!mounted || kw == _feed.debouncedKeyword) return;
      _feed.setDebouncedKeyword(kw);
      _feed.loadPage(
        1,
        append: false,
        group: _feed.activeGroup,
        keyword: kw,
        onApplied: _syncActiveChannelFromPayload,
      );
    });
  }

  void _handleStreamError(String _) {
    final ch = _activeChannel;
    if (ch == null || ch.streams.length <= 1) return;
    _failedStreams.add(_streamIndex);
    final nextIdx = pickNextFallbackStreamIndex(
      streamCount: ch.streams.length,
      currentIndex: _streamIndex,
      bestIndex: _probe.bestIndex,
      probeByIndex: _probe.probeByIndex,
      failedIndexes: _failedStreams,
    );
    if (nextIdx != null) {
      setState(() {
        _streamIndex = nextIdx;
        _reloadToken++;
      });
      AppToast.show(context, '已自动切换至线路 ${nextIdx + 1}');
      return;
    }
    AppToast.show(context, '暂无可用线路');
  }

  void _handlePlayStart() {
    _probe.markPlaying();
    final ch = _activeChannel;
    if (ch == null || _lastTrackedKey == ch.key) return;
    _lastTrackedKey = ch.key;
    HttpClient.instance.trackView('live', ch.name, '/live', '', ch.groupName, ch.name);
  }

  Future<void> _handleRefresh() => _feed.refresh(onApplied: _syncActiveChannelFromPayload);

  Widget _buildStateScaffold(EdgeInsets viewPadding, Widget body) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Padding(
        padding: EdgeInsets.only(
          top: viewPadding.top,
          left: viewPadding.left,
          right: viewPadding.right,
          bottom: viewPadding.bottom,
        ),
        child: Column(
          children: [
            SizedBox(
              height: 46,
              child: Padding(
                padding: const EdgeInsets.only(left: 4, right: AppTheme.spaceLg),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: AppTheme.textPrimary),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const Text(
                      '电视直播',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayer(EdgeInsets viewPadding) {
    final ch = _activeChannel;
    final idx = _activeListIndex;
    final canPrev = idx > 0;
    final canNext = _feed.channels.isNotEmpty && (idx < 0 || idx < _feed.channels.length - 1);

    return VideoPlayerWidget(
      key: _playerKey,
      videoUrl: _currentStream?.url ?? '',
      title: ch?.name ?? '电视直播',
      isLive: true,
      allowDanmaku: false,
      allowAdFilter: false,
      pageActive: true,
      isFull: _isFullscreen,
      showBack: true,
      hasPrev: canPrev,
      hasNext: canNext,
      reloadToken: _reloadToken,
      castTrigger: _castTrigger,
      topInset: _isFullscreen ? viewPadding.top : 0,
      leftInset: _isFullscreen ? viewPadding.left : 0,
      rightInset: _isFullscreen ? viewPadding.right : 0,
      bottomInset: _isFullscreen ? viewPadding.bottom : 0,
      onBack: _handleBack,
      onPrev: canPrev ? _prevChannel : null,
      onNext: canNext ? _nextChannel : null,
      onFullscreenChange: _setFullscreen,
      onPlayStart: _handlePlayStart,
      onPlaybackError: _handleStreamError,
      onCastStateChange: (casting) {
        if (mounted && _isCasting != casting) {
          setState(() => _isCasting = casting);
        }
      },
      onReconnect: () {
        _failedStreams.remove(_streamIndex);
        setState(() => _reloadToken++);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CutoutInsets.instance,
      builder: (context, _) => _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final media = MediaQuery.of(context);
    final rawViewPadding = media.viewPadding;
    final viewPadding = _isFullscreen
        ? rawViewPadding
        : CutoutInsets.instance.resolve(rawViewPadding, media.size);

    if (_feed.loading && _feed.totalChannels == 0) {
      return _buildStateScaffold(viewPadding, const LoadingView(label: '正在加载直播频道'));
    }
    if (_feed.errorText.isNotEmpty && _feed.totalChannels == 0) {
      return _buildStateScaffold(
        viewPadding,
        Center(
          child: EmptyState(
            title: '直播加载失败',
            subtitle: _feed.errorText,
            icon: Icons.live_tv_rounded,
            action: ElevatedButton(onPressed: _handleRefresh, child: const Text('重试')),
          ),
        ),
      );
    }
    if (_feed.totalChannels == 0) {
      return _buildStateScaffold(
        viewPadding,
        Center(
          child: EmptyState(
            title: '暂无可用直播频道',
            subtitle: '请先在站点后台配置并启用直播源',
            icon: Icons.live_tv_rounded,
            action: ElevatedButton(onPressed: _handleRefresh, child: const Text('刷新')),
          ),
        ),
      );
    }

    final isLandscape = media.size.width > media.size.height && media.size.height > 0;
    final idx = _activeListIndex;
    final canPrev = idx > 0;
    final canNext = _feed.channels.isNotEmpty && (idx < 0 || idx < _feed.channels.length - 1);

    final controlPanel = LiveControlPanel(
      channel: _activeChannel,
      epgNow: _activeChannel == null ? null : _epg.nowOf(_activeChannel!.key),
      epg: _epg,
      streamIndex: _streamIndex,
      preferEnabled: _probe.preferEnabled,
      isProbing: _probe.isProbing,
      probingIndexes: _probe.probingIndexes,
      probeByIndex: _probe.probeByIndex,
      bestIndex: _probe.bestIndex,
      canPrev: canPrev,
      canNext: canNext,
      isCasting: _isCasting,
      compact: isLandscape,
      leftInset: isLandscape ? viewPadding.left : 0,
      bottomInset: isLandscape ? viewPadding.bottom : 0,
      onPrev: _prevChannel,
      onNext: _nextChannel,
      onReconnect: () {
        _failedStreams.remove(_streamIndex);
        setState(() => _reloadToken++);
      },
      onCast: () => setState(() => _castTrigger++),
      onSelectStream: (streamIdx) {
        _failedStreams.remove(streamIdx);
        _probe.markManualLock();
        setState(() {
          _streamIndex = streamIdx;
          _reloadToken++;
        });
      },
      onTogglePrefer: (next) {
        _probe.setPreferEnabled(next);
        if (next && _activeChannel != null && _activeChannel!.streams.length > 1) {
          _startProbe(_activeChannel!.streams, forceAutoSelect: true);
        }
      },
      onManualProbe: () {
        if (_activeChannel == null) return;
        _failedStreams.clear();
        _startProbe(_activeChannel!.streams, forceAutoSelect: _probe.preferEnabled);
      },
    );

    final channelPanel = LiveChannelPanel(
      groups: _feed.groups,
      activeGroup: _feed.activeGroup,
      channels: _feed.channels,
      activeChannelKey: _activeChannel?.key ?? '',
      epgNowMap: _epg.nowMap,
      searchController: _searchController,
      totalChannels: _feed.totalChannels,
      filteredTotal: _feed.filteredTotal,
      loading: _feed.loading,
      loadingMore: _feed.loadingMore,
      hasMore: _feed.hasMore,
      compact: isLandscape,
      bottomClearance: viewPadding.bottom,
      focusToken: _channelFocusToken,
      onSelectGroup: _selectGroup,
      onKeywordChange: _onKeywordChange,
      onSelectChannel: _selectChannel,
      onRefresh: _handleRefresh,
      onLocateActive: _activeChannel == null ? null : _locateActiveChannel,
      onLoadMore: () => _feed.loadPage(
        _feed.page + 1,
        append: true,
        group: _feed.activeGroup,
        keyword: _feed.debouncedKeyword,
        onApplied: _syncActiveChannelFromPayload,
      ),
    );

    final player = _buildPlayer(viewPadding);

    return PopScope(
      canPop: !_isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFullscreen) _setFullscreen(false);
      },
      child: Scaffold(
        backgroundColor: _isFullscreen ? Colors.black : AppTheme.bg,
        body: _isFullscreen
            ? SizedBox.expand(child: player)
            : isLandscape
                ? Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: Container(
                                color: Colors.black,
                                padding: EdgeInsets.only(top: viewPadding.top, left: viewPadding.left),
                                child: SizedBox.expand(child: player),
                              ),
                            ),
                            controlPanel,
                          ],
                        ),
                      ),
                      Container(
                        width: LivePlayBody.sidebarWidthOf(media.size.width),
                        decoration: const BoxDecoration(
                          color: AppTheme.bgElevated,
                          border: Border(left: BorderSide(color: AppTheme.borderSolid, width: 0.6)),
                        ),
                        padding: EdgeInsets.only(top: viewPadding.top, right: viewPadding.right),
                        child: channelPanel,
                      ),
                    ],
                  )
                : Padding(
                    padding: EdgeInsets.only(top: viewPadding.top),
                    child: Column(
                      children: [
                        AspectRatio(aspectRatio: 16 / 9, child: player),
                        controlPanel,
                        Expanded(child: channelPanel),
                      ],
                    ),
                  ),
      ),
    );
  }
}
