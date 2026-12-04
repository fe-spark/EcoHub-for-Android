import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../utils/breakpoint.dart';
import '../film_card.dart';
import 'film_detail_header.dart';
import 'play_group_bar.dart';

const int _groupSize = 100;
const int _epNameWideLen = 6;
const double _epRowHeight = 54.0;
const double _epMinHeight = 44.0;

class _EpisodeEntry {
  final MovieUrlInfo info;
  final int origIndex;

  const _EpisodeEntry(this.info, this.origIndex);
}

/// 播放页选集与详情面板，全量对齐鸿蒙端 `PlayDetailPanel.ets`
class PlayDetailPanel extends StatefulWidget {
  final String filmId;
  final String picture;
  final String name;
  final String subTitle;
  final String actor;
  final String plot;
  final String sourceName;
  final MovieDescriptor? descriptor;
  final List<PlaySource> sources;
  final String playingSourceId;
  final String viewingSourceId;
  final int episodeIndex;
  final ValueChanged<String>? onViewSource;
  final void Function(String sourceId, int index)? onSelectEpisode;
  final bool isSplit;
  final int? episodeColumns;
  final double rightInset;
  final bool canDanmaku;
  final bool danmakuEnabled;
  final bool canCast;
  final bool isCasting;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onCast;
  final List<MovieBasicInfo> related;
  final bool relateLoading;
  final String relatedTitle;
  final ValueChanged<MovieBasicInfo>? onOpenRelated;
  final VoidCallback? onViewAllRelated;

  const PlayDetailPanel({
    super.key,
    required this.filmId,
    this.picture = '',
    required this.name,
    this.subTitle = '',
    this.actor = '',
    this.plot = '',
    this.sourceName = '',
    this.descriptor,
    required this.sources,
    required this.playingSourceId,
    required this.viewingSourceId,
    required this.episodeIndex,
    this.onViewSource,
    this.onSelectEpisode,
    this.isSplit = false,
    this.episodeColumns,
    this.rightInset = 0,
    this.canDanmaku = false,
    this.danmakuEnabled = true,
    this.canCast = false,
    this.isCasting = false,
    this.onToggleDanmaku,
    this.onCast,
    this.related = const [],
    this.relateLoading = false,
    this.relatedTitle = '相关推荐',
    this.onOpenRelated,
    this.onViewAllRelated,
  });

  @override
  State<PlayDetailPanel> createState() => _PlayDetailPanelState();
}

class _PlayDetailPanelState extends State<PlayDetailPanel> {
  final Map<String, int> _groupIndexes = {};
  final ScrollController _listScroller = ScrollController();
  final ScrollController _groupScroller = ScrollController();
  final ScrollController _sourceScroller = ScrollController();
  final GlobalKey _headerKey = GlobalKey();
  final GlobalKey _sourceRowKey = GlobalKey();
  final GlobalKey _groupRowKey = GlobalKey();
  final Map<String, GlobalKey> _sourceKeys = {};
  final Map<int, GlobalKey> _groupKeys = {};
  double _headerHeight = 64.0;
  bool _isReversed = false;

  @override
  void initState() {
    super.initState();
    _syncGroupFromPlayingEpisode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureHeader();
      _syncSourceBar(false);
      _syncGroupBar(false);
      _checkReadyAndScroll(false);
    });
  }

  @override
  void didUpdateWidget(covariant PlayDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sources != widget.sources) {
      _syncGroupFromPlayingEpisode();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureHeader();
        _checkReadyAndScroll(false);
        _syncSourceBar(false);
        _syncGroupBar(false);
      });
    } else if (oldWidget.viewingSourceId != widget.viewingSourceId) {
      _clampGroup(widget.viewingSourceId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncSourceBar(true);
        _syncGroupBar(true);
      });
    } else if (oldWidget.episodeIndex != widget.episodeIndex ||
        oldWidget.playingSourceId != widget.playingSourceId) {
      if (widget.viewingSourceId == widget.playingSourceId) {
        final pos = _displayPositionOf(widget.episodeIndex, _episodeList().length);
        _setGroup(widget.viewingSourceId, pos ~/ _groupSize, false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _measureHeader();
          _scrollToFocusedEpisode(true);
        });
      }
    }
  }

  @override
  void dispose() {
    _listScroller.dispose();
    _groupScroller.dispose();
    _sourceScroller.dispose();
    super.dispose();
  }

  void _measureHeader() {
    final ctx = _headerKey.currentContext;
    if (ctx != null) {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final h = box.size.height;
        if (h > 0 && (_headerHeight - h).abs() > 0.5) {
          _headerHeight = h;
        }
      }
    }
  }

  Map<String, GlobalKey> get _currentSourceKeys {
    for (final s in widget.sources) {
      _sourceKeys.putIfAbsent(s.id, () => GlobalKey());
    }
    return _sourceKeys;
  }

  Map<int, GlobalKey> get _currentGroupKeys {
    final count = _groupCount();
    for (int i = 0; i < count; i++) {
      _groupKeys.putIfAbsent(i, () => GlobalKey());
    }
    return _groupKeys;
  }

  PlaySource? _findSource(String id) {
    for (final s in widget.sources) {
      if (s.id == id) return s;
    }
    return widget.sources.isNotEmpty ? widget.sources.first : null;
  }

  List<MovieUrlInfo> _episodeList() {
    final source = _findSource(widget.viewingSourceId);
    return source?.linkList ?? [];
  }

  int _displayPositionOf(int origIndex, int total) {
    if (total <= 0) return 0;
    final safe = origIndex.clamp(0, total - 1);
    return _isReversed ? (total - 1 - safe) : safe;
  }

  int _groupOf(String sourceId) {
    return _groupIndexes[sourceId] ?? 0;
  }

  void _setGroup(String sourceId, int groupIndex, [bool scrollReset = true]) {
    if (sourceId.isEmpty) return;
    final count = _groupCount();
    final safe = count <= 0 ? 0 : groupIndex.clamp(0, count - 1);
    final oldGroup = _groupOf(sourceId);
    if (oldGroup == safe && _groupIndexes.containsKey(sourceId)) {
      if (scrollReset) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocusedEpisode(true));
      }
      return;
    }
    setState(() {
      _groupIndexes[sourceId] = safe;
    });
    if (scrollReset) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocusedEpisode(true));
    }
  }

  void _clampGroup(String sourceId) {
    _setGroup(sourceId, _groupOf(sourceId), false);
  }

  void _syncGroupFromPlayingEpisode() {
    if (widget.viewingSourceId == widget.playingSourceId) {
      final pos = _displayPositionOf(widget.episodeIndex, _episodeList().length);
      final targetGroup = pos ~/ _groupSize;
      _setGroup(widget.viewingSourceId, targetGroup, false);
    } else {
      _clampGroup(widget.viewingSourceId);
    }
  }

  void _toggleReverse() {
    final nextReversed = !_isReversed;
    final total = _episodeList().length;
    setState(() {
      _isReversed = nextReversed;
      if (widget.viewingSourceId == widget.playingSourceId && total > 0) {
        final safe = widget.episodeIndex.clamp(0, total - 1);
        final pos = nextReversed ? (total - 1 - safe) : safe;
        _groupIndexes[widget.viewingSourceId] = pos ~/ _groupSize;
      } else {
        _groupIndexes[widget.viewingSourceId] = 0;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureHeader();
      _scrollToFocusedEpisode(true);
    });
  }

  int _groupCount() {
    final total = _episodeList().length;
    if (total <= 0) return 0;
    return (total / _groupSize).ceil();
  }

  bool _needsGrouping() {
    return _episodeList().length > _groupSize;
  }

  int _groupStart() {
    return _groupOf(widget.viewingSourceId) * _groupSize;
  }

  List<_EpisodeEntry> _visibleEpisodes() {
    final list = _episodeList();
    final total = list.length;
    if (total == 0) return const [];
    final start = _needsGrouping() ? _groupStart() : 0;
    final end = _needsGrouping() ? (start + _groupSize).clamp(0, total) : total;
    final result = <_EpisodeEntry>[];
    for (int pos = start; pos < end; pos++) {
      final origIndex = _isReversed ? (total - 1 - pos) : pos;
      result.add(_EpisodeEntry(list[origIndex], origIndex));
    }
    return result;
  }

  String _groupLabel(int index) {
    final total = _episodeList().length;
    if (_isReversed) {
      final start = total - index * _groupSize;
      final end = max(1, total - (index + 1) * _groupSize + 1);
      return '$start-$end';
    }
    final start = index * _groupSize + 1;
    final end = ((index + 1) * _groupSize).clamp(0, total);
    return '$start-$end';
  }

  bool _usesWideTiles() {
    final list = _visibleEpisodes();
    for (final e in list) {
      if (e.info.episode.length > _epNameWideLen) return true;
    }
    return false;
  }

  int _epCols(double screenWidth) {
    if (widget.episodeColumns != null) {
      return widget.episodeColumns!;
    }
    final effectiveWidth = widget.isSplit ? screenWidth * (5 / 12) : screenWidth;
    final bp = Breakpoint.ofWidth(effectiveWidth);
    final isWide = _usesWideTiles();
    if (bp == 'lg' || bp == 'xl') {
      return isWide ? 3 : 5;
    }
    if (bp == 'md') {
      return isWide ? 3 : 4;
    }
    return isWide ? 2 : 3;
  }

  double _calculateSourceTargetOffset(int targetIndex) {
    if (targetIndex <= 0) return 0.0;
    if (targetIndex < widget.sources.length) {
      final targetSource = widget.sources[targetIndex];
      final itemCtx = _sourceKeys[targetSource.id]?.currentContext;
      final rowCtx = _sourceRowKey.currentContext;
      if (itemCtx != null && rowCtx != null) {
        final itemBox = itemCtx.findRenderObject() as RenderBox?;
        final rowBox = rowCtx.findRenderObject() as RenderBox?;
        if (itemBox != null && itemBox.hasSize && rowBox != null && rowBox.hasSize) {
          return itemBox.localToGlobal(Offset.zero, ancestor: rowBox).dx;
        }
      }
    }

    double offset = 0.0;
    final textScaler = MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    for (int i = 0; i < targetIndex && i < widget.sources.length; i++) {
      final s = widget.sources[i];
      final isCurrentViewing = s.id == widget.viewingSourceId;
      final tp = TextPainter(
        text: TextSpan(
          text: s.name,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isCurrentViewing ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      offset += tp.width + 44.0 + 8.0;
    }
    return offset;
  }

  double _calculateGroupTargetOffset(int targetGroup) {
    if (targetGroup <= 0) return 0.0;
    final count = _groupCount();
    if (targetGroup < count) {
      final itemCtx = _groupKeys[targetGroup]?.currentContext;
      final rowCtx = _groupRowKey.currentContext;
      if (itemCtx != null && rowCtx != null) {
        final itemBox = itemCtx.findRenderObject() as RenderBox?;
        final rowBox = rowCtx.findRenderObject() as RenderBox?;
        if (itemBox != null && itemBox.hasSize && rowBox != null && rowBox.hasSize) {
          return itemBox.localToGlobal(Offset.zero, ancestor: rowBox).dx;
        }
      }
    }

    double offset = 0.0;
    final textScaler = MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    for (int i = 0; i < targetGroup && i < count; i++) {
      final label = _groupLabel(i);
      final isCurrentGroup = _groupOf(widget.viewingSourceId) == i;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isCurrentGroup ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      offset += tp.width + 28.0 + 8.0;
    }
    return offset;
  }

  void _syncSourceBar(bool smooth) {
    if (widget.sources.isEmpty || !_sourceScroller.hasClients) return;
    final index = widget.sources.indexWhere((s) => s.id == widget.viewingSourceId);
    if (index < 0) return;

    final targetSource = widget.sources[index];
    final itemCtx = _sourceKeys[targetSource.id]?.currentContext;
    if (itemCtx != null) {
      final renderObject = itemCtx.findRenderObject();
      final scrollable = Scrollable.maybeOf(itemCtx);
      if (scrollable != null && renderObject != null) {
        scrollable.position.ensureVisible(
          renderObject,
          alignment: 0.5,
          duration: smooth ? const Duration(milliseconds: 250) : Duration.zero,
          curve: Curves.easeOutCubic,
        );
        return;
      }
    }

    final targetOffset = _calculateSourceTargetOffset(index);
    final maxExtent = _sourceScroller.position.maxScrollExtent;

    if (targetOffset > 0 && maxExtent <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncSourceBar(smooth);
      });
      return;
    }

    final clampedOffset = targetOffset.clamp(0.0, maxExtent);
    if ((_sourceScroller.offset - clampedOffset).abs() < 1.0) return;

    try {
      if (smooth) {
        _sourceScroller.animateTo(clampedOffset,
            duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
      } else {
        _sourceScroller.jumpTo(clampedOffset);
      }
    } catch (_) {}
  }

  void _syncGroupBar(bool smooth) {
    if (!_needsGrouping() || !_groupScroller.hasClients) return;
    final g = _groupOf(widget.viewingSourceId);

    final itemCtx = _groupKeys[g]?.currentContext;
    if (itemCtx != null) {
      final renderObject = itemCtx.findRenderObject();
      final scrollable = Scrollable.maybeOf(itemCtx);
      if (scrollable != null && renderObject != null) {
        scrollable.position.ensureVisible(
          renderObject,
          alignment: 0.5,
          duration: smooth ? const Duration(milliseconds: 250) : Duration.zero,
          curve: Curves.easeOutCubic,
        );
        return;
      }
    }

    final targetOffset = _calculateGroupTargetOffset(g);
    final maxExtent = _groupScroller.position.maxScrollExtent;

    if (targetOffset > 0 && maxExtent <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncGroupBar(smooth);
      });
      return;
    }

    final clampedOffset = targetOffset.clamp(0.0, maxExtent);
    if ((_groupScroller.offset - clampedOffset).abs() < 1.0) return;

    try {
      if (smooth) {
        _groupScroller.animateTo(clampedOffset,
            duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
      } else {
        _groupScroller.jumpTo(clampedOffset);
      }
    } catch (_) {}
  }

  void _checkReadyAndScroll(bool smooth) {
    _scrollToFocusedEpisode(smooth);
  }

  void _scrollToFocusedEpisode(bool smooth) {
    if (!_listScroller.hasClients) return;
    final list = _episodeList();
    if (list.isEmpty) return;

    final g = _groupOf(widget.viewingSourceId);
    final start = g * _groupSize;
    final end = start + _groupSize;
    final displayPos = _displayPositionOf(widget.episodeIndex, list.length);
    final inGroup = widget.viewingSourceId == widget.playingSourceId &&
        widget.episodeIndex >= 0 &&
        widget.episodeIndex < list.length &&
        displayPos >= start &&
        displayPos < end;

    // 1. 同步横向滚动分组栏与播放源栏
    _syncGroupBar(smooth);
    _syncSourceBar(smooth);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final cols = _epCols(screenWidth);

    // 2. 纵向列表定位
    try {
      if (inGroup) {
        final localIndex = displayPos - start;
        final targetRow = localIndex ~/ cols;
        final visibleCount = _visibleEpisodes().length;
        final maxRow = max(0, ((visibleCount / cols).ceil() - 1));
        final safeRow = min(targetRow, maxRow);

        if (!widget.isSplit && ((g == 0 && safeRow == 0) || (safeRow <= 1 && !_needsGrouping()))) {
          if (smooth) {
            _listScroller.animateTo(0.0,
                duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
          } else {
            _listScroller.jumpTo(0.0);
          }
          return;
        }

        final targetOffset = (_headerHeight + safeRow * _epRowHeight)
            .clamp(0.0, _listScroller.position.maxScrollExtent);
        if (smooth) {
          _listScroller.animateTo(targetOffset,
              duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
        } else {
          _listScroller.jumpTo(targetOffset);
        }
      } else {
        final targetOffset = _headerHeight.clamp(0.0, _listScroller.position.maxScrollExtent);
        if (smooth) {
          _listScroller.animateTo(targetOffset,
              duration: const Duration(milliseconds: 200), curve: Curves.easeInOut);
        } else {
          _listScroller.jumpTo(targetOffset);
        }
      }
    } catch (_) {}
  }

  void _showEpisodeTitle(String name) {
    final text = name.trim();
    if (text.isEmpty) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.bgElevated,
        title: const Text('剧集名称', style: TextStyle(fontSize: 16, color: AppTheme.textPrimary)),
        content: Text(text, style: const TextStyle(fontSize: 14, color: AppTheme.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了', style: TextStyle(color: AppTheme.accent)),
          ),
        ],
      ),
    );
  }

  bool _isEpisodeOn(int origIndex) {
    return widget.viewingSourceId == widget.playingSourceId && widget.episodeIndex == origIndex;
  }

  Widget _buildEpisodeTile(MovieUrlInfo ep, int origIndex, bool isWide) {
    final active = _isEpisodeOn(origIndex);
    return InkWell(
      onTap: () {
        if (active || widget.onSelectEpisode == null) {
          _showEpisodeTitle(ep.episode);
          return;
        }
        widget.onSelectEpisode!(widget.viewingSourceId, origIndex);
      },
      onLongPress: () => _showEpisodeTitle(ep.episode),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        constraints: const BoxConstraints(minHeight: _epMinHeight),
        padding: const EdgeInsets.symmetric(horizontal: AppTheme.spaceSm, vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: active ? Border.all(color: AppTheme.accent, width: 2) : null,
        ),
        child: Text(
          ep.episode,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
          ),
          maxLines: isWide ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildRelatedSection() {
    if (widget.related.isEmpty && !widget.relateLoading) {
      return const SizedBox.shrink();
    }
    final cardW = widget.isSplit ? 96.0 : 106.0;
    final rowHeight = cardW * 1.5 + 41;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12 + widget.rightInset, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.relatedTitle,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                if (widget.onViewAllRelated != null && widget.related.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onViewAllRelated,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8, top: 4, bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '全部',
                            style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                          ),
                          SizedBox(width: 2),
                          Icon(Icons.chevron_right_rounded, size: 14, color: AppTheme.textMuted),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.relateLoading && widget.related.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12, bottom: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accent),
                  ),
                  SizedBox(width: 8),
                  Text('加载中...', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                ],
              ),
            )
          else
            SizedBox(
              height: rowHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(left: 12, right: 12 + widget.rightInset),
                itemCount: widget.related.length,
                separatorBuilder: (context, index) => const SizedBox(width: AppTheme.spaceSm),
                itemBuilder: (context, index) {
                  return FilmCard(
                    film: widget.related[index],
                    cardWidth: cardW,
                    onClickCard: widget.onOpenRelated,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final visibleEps = _visibleEpisodes();
    final isWide = _usesWideTiles();
    final cols = _epCols(screenWidth);
    final rowCount = (visibleEps.length / cols).ceil();
    final totalEpCount = _episodeList().length;

    final hasGroupHeader = widget.sources.isNotEmpty || totalEpCount > 0;
    final groupBarHeight = hasGroupHeader
        ? PlayGroupBar.calculateHeight(
            hasSources: widget.sources.isNotEmpty,
            needsGrouping: _needsGrouping(),
          )
        : 0.0;

    return CustomScrollView(
      controller: _listScroller,
      slivers: [
        // Film Detail Header
        SliverToBoxAdapter(
          child: Container(
            key: _headerKey,
            child: FilmDetailHeader(
              filmId: widget.filmId,
              picture: widget.picture,
              name: widget.name,
              subTitle: widget.subTitle,
              actor: widget.actor,
              sourceName: widget.sourceName,
              plot: widget.plot,
              descriptor: widget.descriptor,
              rightInset: widget.rightInset,
              canDanmaku: widget.canDanmaku,
              danmakuEnabled: widget.danmakuEnabled,
              canCast: widget.canCast,
              isCasting: widget.isCasting,
              onToggleDanmaku: widget.onToggleDanmaku,
              onCast: widget.onCast,
            ),
          ),
        ),

        // 吸顶播放源、选集排序与分组控制栏
        if (groupBarHeight > 0)
          SliverPersistentHeader(
            pinned: true,
            delegate: StickyGroupBarDelegate(
              height: groupBarHeight,
              child: PlayGroupBar(
                sources: widget.sources,
                viewingSourceId: widget.viewingSourceId,
                onViewSource: widget.onViewSource,
                needsGrouping: _needsGrouping(),
                groupCount: _groupCount(),
                currentGroup: _groupOf(widget.viewingSourceId),
                episodeCount: totalEpCount,
                remarks: widget.descriptor?.remarks ?? '',
                isReversed: _isReversed,
                onToggleReverse: _toggleReverse,
                onSelectGroup: (index) {
                  _setGroup(widget.viewingSourceId, index, true);
                  _syncGroupBar(true);
                },
                groupLabel: _groupLabel,
                sourceScroller: _sourceScroller,
                groupScroller: _groupScroller,
                rightInset: widget.rightInset,
                sourceKeys: _currentSourceKeys,
                groupKeys: _currentGroupKeys,
                sourceRowKey: _sourceRowKey,
                groupRowKey: _groupRowKey,
              ),
            ),
          ),

        // 选集列表（固定 54dp 行高，44dp 净高）
        if (visibleEps.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 32, 12 + widget.rightInset, 32),
              child: const Center(
                child: Text('暂无数据', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
              ),
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, row) {
                return Container(
                  height: _epRowHeight,
                  padding: EdgeInsets.fromLTRB(12, 4, 12 + widget.rightInset, 6),
                  child: Row(
                    children: [
                      for (int col = 0; col < cols; col++) ...[
                        if (col > 0) const SizedBox(width: AppTheme.spaceSm),
                        Expanded(
                          child: (row * cols + col < visibleEps.length)
                              ? _buildEpisodeTile(
                                  visibleEps[row * cols + col].info,
                                  visibleEps[row * cols + col].origIndex,
                                  isWide,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                );
              },
              childCount: rowCount,
            ),
          ),

        // 相关推荐横向卡片流
        SliverToBoxAdapter(
          child: _buildRelatedSection(),
        ),

        // 底部留白，保证滑到底部时不贴边
        SliverToBoxAdapter(
          child: SizedBox(
            height: max(24.0, MediaQuery.paddingOf(context).bottom + 16.0),
          ),
        ),
      ],
    );
  }
}
