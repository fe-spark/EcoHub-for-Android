import 'dart:async';

import 'package:flutter/material.dart';

import '../api/http_client.dart';
import '../common/app_theme.dart';
import '../components/live/live_channel_panel.dart';
import '../components/live/live_control_panel.dart';
import '../components/live/live_feed_controller.dart';
import '../components/live/live_probe_controller.dart';
import '../components/live/live_stream_switch.dart';
import '../components/player/live_play_body.dart';
import '../components/player/video_player_widget.dart';
import '../models/live_models.dart';
import '../utils/app_orientation.dart';
import '../utils/app_toast.dart';

/// 二级直播播放页入参（直接复用一级列表快照实现零等待起播）
class LivePlayArgs {
  final LiveChannelItem initialChannel;
  final List<LiveGroupItem> groups;
  final List<LiveChannelItem> channels;
  final String activeGroup;
  final String keyword;
  final int totalChannels;
  final int filteredTotal;
  final int page;
  final bool hasMore;

  const LivePlayArgs({
    required this.initialChannel,
    required this.groups,
    required this.channels,
    required this.activeGroup,
    this.keyword = '',
    required this.totalChannels,
    required this.filteredTotal,
    this.page = 1,
    this.hasMore = false,
  });
}

/// 电视直播二级播放页（复用 PlayPage 风格：退出即销毁播放器与测速任务）
class LivePlayPage extends StatefulWidget {
  final LivePlayArgs args;

  const LivePlayPage({super.key, required this.args});

  @override
  State<LivePlayPage> createState() => _LivePlayPageState();
}

class _LivePlayPageState extends State<LivePlayPage> {
  final TextEditingController _searchController = TextEditingController();
  final LiveFeedController _feed = LiveFeedController();
  final LiveProbeController _probe = LiveProbeController();
  final GlobalKey _playerKey = GlobalKey();
  final Set<int> _failedStreams = {};

  late LiveChannelItem _activeChannel;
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
    final a = widget.args;
    _activeChannel = a.initialChannel;
    _searchController.text = a.keyword;
    _feed.seedSnapshot(
      groups: a.groups,
      channels: a.channels,
      activeGroup: a.activeGroup,
      keyword: a.keyword,
      totalChannels: a.totalChannels,
      filteredTotal: a.filteredTotal,
      page: a.page,
      hasMore: a.hasMore,
    );
    _feed.addListener(_onStateChanged);
    _probe.addListener(_onStateChanged);

    if (_probe.preferEnabled && _activeChannel.streams.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startProbe(_activeChannel.streams, forceAutoSelect: false);
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _feed.removeListener(_onStateChanged);
    _feed.dispose();
    _probe.removeListener(_onStateChanged);
    _probe.dispose();
    if (_isFullscreen) {
      AppOrientation.setFullscreen(false, context: context);
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  LiveStreamItem? get _currentStream {
    final streams = _activeChannel.streams;
    if (streams.isEmpty) return null;
    return (_streamIndex >= 0 && _streamIndex < streams.length) ? streams[_streamIndex] : streams.first;
  }

  void _setFullscreen(bool full, {bool isPortrait = false}) {
    if (_isFullscreen == full) return;
    setState(() => _isFullscreen = full);
    AppOrientation.setFullscreen(full, isPortraitVideo: isPortrait, context: context);
  }

  void _popWithLastKey() {
    Navigator.pop(context, _activeChannel.key);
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

  void _selectChannel(LiveChannelItem ch) {
    if (_activeChannel.key == ch.key) return;
    _failedStreams.clear();
    _probe.resetForChannel();
    setState(() {
      _activeChannel = ch;
      _streamIndex = 0;
      _reloadToken++;
    });
    if (_probe.preferEnabled && ch.streams.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeChannel.key == ch.key) {
          _startProbe(ch.streams, forceAutoSelect: false);
        }
      });
    }
  }

  int get _activeListIndex => _feed.channels.indexWhere((e) => e.key == _activeChannel.key);

  void _prevChannel() {
    final idx = _activeListIndex;
    if (idx > 0) _selectChannel(_feed.channels[idx - 1]);
  }

  void _nextChannel() {
    if (_feed.channels.isEmpty) return;
    final idx = _activeListIndex;
    if (idx < 0) {
      _selectChannel(_feed.channels.first);
    } else if (idx < _feed.channels.length - 1) {
      _selectChannel(_feed.channels[idx + 1]);
    }
  }

  void _selectGroup(String group) {
    if (_feed.activeGroup == group) return;
    final focusPlaying = group == LiveFeedController.allGroupKey || _activeChannel.groupName == group;
    final keyword = _feed.debouncedKeyword;
    _feed.setActiveGroup(group);
    _feed.loadPage(1, append: false, group: group, keyword: keyword).then((ok) {
      if (!mounted || !ok || !focusPlaying) return;
      _feed.ensureChannelLoaded(targetKey: _activeChannel.key, group: group, keyword: keyword).then((_) {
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
      _feed.loadPage(1, append: false, group: _feed.activeGroup, keyword: kw);
    });
  }

  void _handleStreamError(String _) {
    final streams = _activeChannel.streams;
    if (streams.length <= 1) return;
    _failedStreams.add(_streamIndex);
    final nextIdx = pickNextFallbackStreamIndex(
      streamCount: streams.length,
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
    if (_lastTrackedKey == _activeChannel.key) return;
    _lastTrackedKey = _activeChannel.key;
    HttpClient.instance.trackView('live', _activeChannel.name, '/live', '', _activeChannel.groupName, _activeChannel.name);
  }

  Widget _buildPlayer(EdgeInsets viewPadding) {
    final idx = _activeListIndex;
    final canPrev = idx > 0;
    final canNext = _feed.channels.isNotEmpty && (idx < 0 || idx < _feed.channels.length - 1);

    return VideoPlayerWidget(
      key: _playerKey,
      videoUrl: _currentStream?.url ?? '',
      title: _activeChannel.name,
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
      onBack: () {
        if (_isFullscreen) {
          _setFullscreen(false);
        } else {
          _popWithLastKey();
        }
      },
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
    final media = MediaQuery.of(context);
    final viewPadding = media.viewPadding;
    final isLandscape = media.size.width > media.size.height && media.size.height > 0;
    final idx = _activeListIndex;
    final canPrev = idx > 0;
    final canNext = _feed.channels.isNotEmpty && (idx < 0 || idx < _feed.channels.length - 1);

    final controlPanel = LiveControlPanel(
      channel: _activeChannel,
      streamIndex: _streamIndex,
      preferEnabled: _probe.preferEnabled,
      isProbing: _probe.isProbing,
      probingIndexes: _probe.probingIndexes,
      probeByIndex: _probe.probeByIndex,
      bestIndex: _probe.bestIndex,
      canPrev: canPrev,
      canNext: canNext,
      isCasting: _isCasting,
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
        if (next && _activeChannel.streams.length > 1) {
          _startProbe(_activeChannel.streams, forceAutoSelect: true);
        }
      },
      onManualProbe: () {
        _failedStreams.clear();
        _startProbe(_activeChannel.streams, forceAutoSelect: _probe.preferEnabled);
      },
    );

    final channelPanel = LiveChannelPanel(
      groups: _feed.groups,
      activeGroup: _feed.activeGroup,
      channels: _feed.channels,
      activeChannelKey: _activeChannel.key,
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
      onRefresh: () => _feed.refresh(),
      onLoadMore: () => _feed.loadPage(
        _feed.page + 1,
        append: true,
        group: _feed.activeGroup,
        keyword: _feed.debouncedKeyword,
      ),
    );

    final player = _buildPlayer(viewPadding);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isFullscreen) {
          _setFullscreen(false);
        } else {
          _popWithLastKey();
        }
      },
      child: Scaffold(
        backgroundColor: _isFullscreen ? Colors.black : AppTheme.bg,
        body: _isFullscreen
            ? SizedBox.expand(child: player)
            : isLandscape
                ? Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: viewPadding.top, left: viewPadding.left, bottom: viewPadding.bottom),
                          child: Column(
                            children: [
                              Expanded(child: SizedBox.expand(child: player)),
                              controlPanel,
                            ],
                          ),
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
