import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import 'play_episode_grid.dart';
import 'play_group_bar.dart';

/// 半屏全部选集面板（支持换源、正逆序切换、大集数分组与高密度网格）
class PlayEpisodeSheet extends StatefulWidget {
  final List<PlaySource> sources;
  final String playingSourceId;
  final String viewingSourceId;
  final int episodeIndex;
  final bool isReversed;
  final bool isSplit;
  final String remarks;
  final ValueChanged<String>? onViewSource;
  final void Function(String sourceId, int index)? onSelectEpisode;
  final ValueChanged<bool>? onReversedChange;

  const PlayEpisodeSheet({
    super.key,
    required this.sources,
    required this.playingSourceId,
    required this.viewingSourceId,
    required this.episodeIndex,
    this.isReversed = false,
    this.isSplit = false,
    this.remarks = '',
    this.onViewSource,
    this.onSelectEpisode,
    this.onReversedChange,
  });

  /// 从底部弹出贴合播放器下方的半屏选集抽屉
  static Future<void> show(
    BuildContext context, {
    required List<PlaySource> sources,
    required String playingSourceId,
    required String viewingSourceId,
    required int episodeIndex,
    bool isReversed = false,
    bool isSplit = false,
    String remarks = '',
    ValueChanged<String>? onViewSource,
    void Function(String sourceId, int index)? onSelectEpisode,
    ValueChanged<bool>? onReversedChange,
  }) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final useWide = isSplit || (size.width > size.height && size.height > 0);
    final playerBottom = media.viewPadding.top + size.width * 9 / 16;
    final maxH = size.height * 0.72;
    final minH = min(280.0, maxH);
    final sheetHeight = useWide
        ? size.height * 0.85
        : (size.height - playerBottom).clamp(minH, maxH);

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black45,
      builder: (ctx) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            constraints: BoxConstraints(maxWidth: useWide ? 540.0 : double.infinity, maxHeight: sheetHeight),
            height: sheetHeight,
            width: double.infinity,
            child: PlayEpisodeSheet(
                sources: sources,
                playingSourceId: playingSourceId,
                viewingSourceId: viewingSourceId,
                episodeIndex: episodeIndex,
                isReversed: isReversed,
                isSplit: isSplit,
                remarks: remarks,
                onViewSource: onViewSource,
                onSelectEpisode: onSelectEpisode,
              onReversedChange: onReversedChange,
            ),
          ),
        );
      },
    );
  }

  @override
  State<PlayEpisodeSheet> createState() => _PlayEpisodeSheetState();
}

class _PlayEpisodeSheetState extends State<PlayEpisodeSheet> {
  late String _viewingSourceId;
  late bool _isReversed;
  final Map<String, int> _groupIndexes = {};
  final ScrollController _listScroller = ScrollController();
  final ScrollController _groupScroller = ScrollController();
  final ScrollController _sourceScroller = ScrollController();
  final Map<String, GlobalKey> _sourceKeys = {};
  final Map<int, GlobalKey> _groupKeys = {};

  @override
  void initState() {
    super.initState();
    final initialId = widget.viewingSourceId.isNotEmpty ? widget.viewingSourceId : widget.playingSourceId;
    _viewingSourceId = PlayEpisodeHelper.findSource(widget.sources, initialId)?.id ?? '';
    _isReversed = widget.isReversed;
    _syncGroupFromPlayingEpisode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSourceBar(false);
      _syncGroupBar(false);
      _scrollToFocusedEpisode(false);
    });
  }

  @override
  void dispose() {
    _listScroller.dispose();
    _groupScroller.dispose();
    _sourceScroller.dispose();
    super.dispose();
  }

  List<MovieUrlInfo> _episodeList() {
    return PlayEpisodeHelper.episodeListOf(widget.sources, _viewingSourceId);
  }

  int _groupCount() {
    final total = _episodeList().length;
    if (total <= 0) return 0;
    return (total / PlayEpisodeHelper.groupSize).ceil();
  }

  bool _needsGrouping() {
    return _episodeList().length > PlayEpisodeHelper.groupSize;
  }

  int _groupOf(String sourceId) {
    return _groupIndexes[sourceId] ?? 0;
  }

  void _setGroup(String sourceId, int groupIndex, bool scrollReset) {
    if (sourceId.isEmpty) return;
    final count = _groupCount();
    final safe = count <= 0 ? 0 : groupIndex.clamp(0, count - 1);
    setState(() {
      _groupIndexes[sourceId] = safe;
    });
    if (scrollReset) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToFocusedEpisode(true);
      });
    }
  }

  void _syncGroupFromPlayingEpisode() {
    final list = _episodeList();
    if (_viewingSourceId == widget.playingSourceId && list.isNotEmpty) {
      final pos = PlayEpisodeHelper.displayPositionOf(
        widget.episodeIndex,
        list.length,
        _isReversed,
      );
      _groupIndexes[_viewingSourceId] = pos ~/ PlayEpisodeHelper.groupSize;
    } else {
      final count = _groupCount();
      final cur = _groupOf(_viewingSourceId);
      _groupIndexes[_viewingSourceId] = count <= 0 ? 0 : cur.clamp(0, count - 1);
    }
  }

  List<({MovieUrlInfo info, int origIndex})> _visibleEpisodes() {
    final list = _episodeList();
    final total = list.length;
    if (total == 0) return const [];
    final start = _needsGrouping()
        ? (_groupOf(_viewingSourceId) * PlayEpisodeHelper.groupSize).clamp(0, total)
        : 0;
    final end = _needsGrouping()
        ? (start + PlayEpisodeHelper.groupSize).clamp(start, total)
        : total;
    return List.generate(end - start, (i) {
      final pos = start + i;
      final origIndex = _isReversed ? (total - 1 - pos) : pos;
      return (info: list[origIndex], origIndex: origIndex);
    });
  }

  int _epCols(double panelWidth) {
    final isWide = PlayEpisodeHelper.usesWideTiles(
      _visibleEpisodes().map((e) => e.info).toList(),
    );
    return PlayEpisodeGrid.columnsOf(
      panelWidth: panelWidth,
      isSplit: widget.isSplit,
      isWide: isWide,
    );
  }

  void _toggleReverse() {
    final nextReversed = !_isReversed;
    final total = _episodeList().length;
    setState(() {
      _isReversed = nextReversed;
      if (_viewingSourceId == widget.playingSourceId && total > 0) {
        final pos = PlayEpisodeHelper.displayPositionOf(
          widget.episodeIndex,
          total,
          nextReversed,
        );
        _groupIndexes[_viewingSourceId] = pos ~/ PlayEpisodeHelper.groupSize;
      } else {
        _groupIndexes[_viewingSourceId] = 0;
      }
    });
    widget.onReversedChange?.call(nextReversed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncGroupBar(true);
      _scrollToFocusedEpisode(true);
    });
  }

  void _switchSource(String sourceId) {
    if (sourceId == _viewingSourceId) return;
    setState(() {
      _viewingSourceId = sourceId;
      _syncGroupFromPlayingEpisode();
    });
    widget.onViewSource?.call(sourceId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSourceBar(true);
      _syncGroupBar(true);
      _scrollToFocusedEpisode(true);
    });
  }

  void _syncSourceBar(bool smooth, [bool allowRetry = true]) {
    if (widget.sources.isEmpty) return;
    final index = widget.sources.indexWhere((s) => s.id == _viewingSourceId);
    if (index < 0) return;
    for (final s in widget.sources) {
      _sourceKeys.putIfAbsent(s.id, () => GlobalKey());
    }
    PlayEpisodeHelper.syncHorizontalFocus(
      controller: _sourceScroller,
      targetKey: _sourceKeys[_viewingSourceId],
      fallbackOffset: () => index * 120.0,
      smooth: smooth,
      allowRetry: allowRetry,
      retry: () {
        if (mounted) _syncSourceBar(smooth, false);
      },
    );
  }

  void _syncGroupBar(bool smooth, [bool allowRetry = true]) {
    if (!_needsGrouping()) return;
    final count = _groupCount();
    final g = _groupOf(_viewingSourceId);
    for (int i = 0; i < count; i++) {
      _groupKeys.putIfAbsent(i, () => GlobalKey());
    }
    PlayEpisodeHelper.syncHorizontalFocus(
      controller: _groupScroller,
      targetKey: _groupKeys[g],
      fallbackOffset: () => g * 88.0,
      smooth: smooth,
      allowRetry: allowRetry,
      retry: () {
        if (mounted) _syncGroupBar(smooth, false);
      },
    );
  }

  void _scrollToFocusedEpisode(bool smooth) {
    if (!_listScroller.hasClients) return;
    final list = _episodeList();
    if (list.isEmpty) return;

    final g = _groupOf(_viewingSourceId);
    final start = g * PlayEpisodeHelper.groupSize;
    final end = start + PlayEpisodeHelper.groupSize;
    final displayPos = PlayEpisodeHelper.displayPositionOf(
      widget.episodeIndex,
      list.length,
      _isReversed,
    );
    final inGroup = _viewingSourceId == widget.playingSourceId &&
        widget.episodeIndex >= 0 &&
        widget.episodeIndex < list.length &&
        displayPos >= start &&
        displayPos < end;

    if (!inGroup) {
      _listScroller.jumpTo(0);
      return;
    }

    final panelWidth = widget.isSplit
        ? min(540.0, MediaQuery.sizeOf(context).width)
        : MediaQuery.sizeOf(context).width;
    final cols = _epCols(panelWidth);
    final visibleEps = _visibleEpisodes();
    final isWide = PlayEpisodeHelper.usesWideTiles(visibleEps.map((e) => e.info).toList());
    final localIndex = displayPos - start;
    final targetRow = localIndex ~/ cols;
    final maxRow = max(0, (visibleEps.length / cols).ceil() - 1);
    final safeRow = min(targetRow, maxRow);
    final targetOffset = (safeRow * PlayEpisodeGrid.rowHeightOf(isWide))
        .clamp(0.0, _listScroller.position.maxScrollExtent);

    if (smooth) {
      _listScroller.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
      );
    } else {
      _listScroller.jumpTo(targetOffset);
    }
  }

  Widget _buildGroupChip(int index, int total) {
    final active = _groupOf(_viewingSourceId) == index;
    return InkWell(
      key: _groupKeys.putIfAbsent(index, () => GlobalKey()),
      onTap: () {
        _setGroup(_viewingSourceId, index, true);
        _syncGroupBar(true);
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accent : AppTheme.bgChip,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          PlayEpisodeHelper.groupLabelOf(index, total, _isReversed),
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _episodeList().length;
    final visibleEps = _visibleEpisodes();
    final status = PlayEpisodeHelper.statusLabel(widget.remarks, total);

    for (final s in widget.sources) {
      _sourceKeys.putIfAbsent(s.id, () => GlobalKey());
    }

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.bgElevated,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        children: [
          // 1. 顶部标题栏：全部选集 + 状态副文案 + 右侧正逆序切换与关闭
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const titleText = Text('全部选集', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary));
                      final titleMinWidth = MediaQuery.textScalerOf(context).scale(16) * 4 + 28;
                      final showStatus = status.isNotEmpty && constraints.maxWidth >= titleMinWidth;
                      return Row(
                        children: [
                          if (showStatus) titleText else const Flexible(child: titleText),
                          if (showStatus)
                            Flexible(
                              child: Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(status, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (total > 1) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: _toggleReverse,
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: _isReversed ? AppTheme.accentSoft : AppTheme.bgChip, borderRadius: BorderRadius.circular(AppTheme.radiusPill)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_isReversed ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: _isReversed ? AppTheme.accent : AppTheme.textSecondary),
                          const SizedBox(width: 3),
                          Text(_isReversed ? '逆序' : '正序', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _isReversed ? AppTheme.accent : AppTheme.textSecondary)),
                        ],
                      ),
                    ),
                  ),
                ],
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  visualDensity: VisualDensity.compact,
                  tooltip: '关闭',
                ),
              ],
            ),
          ),

          // 2. 抽屉内播放源切换（多源时支持直接换源）
          if (widget.sources.length > 1) ...[
            PlaySourceStrip(
              sources: widget.sources,
              viewingSourceId: _viewingSourceId,
              onViewSource: _switchSource,
              scroller: _sourceScroller,
              sourceKeys: _sourceKeys,
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            const SizedBox(height: 8),
          ],

          // 3. 大选集分段分组胶囊 (>100集时显示)
          if (_needsGrouping()) ...[
            SizedBox(
              height: 28,
              child: SingleChildScrollView(
                controller: _groupScroller,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < _groupCount(); i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _buildGroupChip(i, total),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          const Divider(color: AppTheme.borderSolid, height: 1),

          // 4. 高密度选集网格区
          Expanded(
            child: PlayEpisodeGrid(
              episodes: visibleEps,
              playingSourceId: widget.playingSourceId,
              viewingSourceId: _viewingSourceId,
              episodeIndex: widget.episodeIndex,
              isSplit: widget.isSplit,
              scroller: _listScroller,
              onSelectEpisode: widget.onSelectEpisode,
            ),
          ),
        ],
      ),
    );
  }
}
