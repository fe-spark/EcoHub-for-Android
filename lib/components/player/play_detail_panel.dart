import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import 'danmaku_status.dart';
import 'film_detail_header.dart';
import 'play_episode_sheet.dart';
import 'play_group_bar.dart';
import 'play_related_section.dart';
import 'play_source_prefer_bar.dart';
import '../../services/play_source_probe.dart';

/// 播放页详情面板：紧凑头部 + 播放源条 + 横向单行速选 + 半屏抽屉 + 相关推荐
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
  final double rightInset;
  final double bottomInset;
  final bool canDanmaku;
  final bool danmakuEnabled;
  final DanmakuStatus? danmakuStatus;
  final bool canCast;
  final bool isCasting;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onCast;
  final List<MovieBasicInfo> related;
  final bool relateLoading;
  final String relatedTitle;
  final ValueChanged<MovieBasicInfo>? onOpenRelated;
  final VoidCallback? onViewAllRelated;
  final bool isProbing;
  final String probeStatusText;
  final Map<String, SourceProbeResult>? probeBySourceId;
  final Set<String>? probingSourceIds;
  final String preferredSourceId;
  final VoidCallback? onRetestPrefer;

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
    this.rightInset = 0,
    this.bottomInset = 0,
    this.canDanmaku = false,
    this.danmakuEnabled = true,
    this.danmakuStatus,
    this.canCast = false,
    this.isCasting = false,
    this.onToggleDanmaku,
    this.onCast,
    this.related = const [],
    this.relateLoading = false,
    this.relatedTitle = '相关推荐',
    this.onOpenRelated,
    this.onViewAllRelated,
    this.isProbing = false,
    this.probeStatusText = '',
    this.probeBySourceId,
    this.probingSourceIds,
    this.preferredSourceId = '',
    this.onRetestPrefer,
  });

  @override
  State<PlayDetailPanel> createState() => _PlayDetailPanelState();
}

class _PlayDetailPanelState extends State<PlayDetailPanel> {
  final ScrollController _sourceScroller = ScrollController();
  final ScrollController _episodeScroller = ScrollController();
  final Map<String, GlobalKey> _sourceKeys = {};
  final Map<int, GlobalKey> _episodeKeys = {};
  bool _isReversed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSourceBar(false);
      _syncEpisodeBar(false);
    });
  }

  @override
  void didUpdateWidget(covariant PlayDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filmId != widget.filmId) {
      _isReversed = false;
      _sourceKeys.clear();
      _episodeKeys.clear();
    }
    if (oldWidget.sources != widget.sources) {
      final validIds = widget.sources.map((s) => s.id).toSet();
      _sourceKeys.removeWhere((id, _) => !validIds.contains(id));
      _episodeKeys.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSourceBar(false);
        _syncEpisodeBar(false);
      });
    } else if (oldWidget.viewingSourceId != widget.viewingSourceId) {
      _episodeKeys.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncSourceBar(true);
        _syncEpisodeBar(true);
      });
    } else if (oldWidget.episodeIndex != widget.episodeIndex ||
        oldWidget.playingSourceId != widget.playingSourceId) {
      if (widget.viewingSourceId == widget.playingSourceId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _syncSourceBar(true);
          _syncEpisodeBar(true);
        });
      }
    }
  }

  @override
  void dispose() {
    _sourceScroller.dispose();
    _episodeScroller.dispose();
    super.dispose();
  }

  List<MovieUrlInfo> _episodeList() {
    return PlayEpisodeHelper.episodeListOf(widget.sources, widget.viewingSourceId);
  }

  /// 横向速选条仅渲染当前所在 100 集窗口，避免超大剧集一次性创建过多节点
  List<({MovieUrlInfo info, int origIndex})> _stripEpisodes() {
    final list = _episodeList();
    final total = list.length;
    if (total == 0) return const [];

    int start = 0;
    if (total > PlayEpisodeHelper.groupSize && widget.viewingSourceId == widget.playingSourceId) {
      final pos = PlayEpisodeHelper.displayPositionOf(widget.episodeIndex, total, _isReversed);
      start = (pos ~/ PlayEpisodeHelper.groupSize) * PlayEpisodeHelper.groupSize;
    }
    final end = min(total, start + PlayEpisodeHelper.groupSize);
    return List.generate(end - start, (i) {
      final pos = start + i;
      final origIndex = _isReversed ? (total - 1 - pos) : pos;
      return (info: list[origIndex], origIndex: origIndex);
    });
  }

  void _syncSourceBar(bool smooth, [bool allowRetry = true]) {
    if (widget.sources.isEmpty) return;
    final index = widget.sources.indexWhere((s) => s.id == widget.viewingSourceId);
    if (index < 0) return;
    for (final s in widget.sources) {
      _sourceKeys.putIfAbsent(s.id, () => GlobalKey());
    }
    PlayEpisodeHelper.syncHorizontalFocus(
      controller: _sourceScroller,
      targetKey: _sourceKeys[widget.viewingSourceId],
      fallbackOffset: () => _estimateSourceOffset(index),
      smooth: smooth,
      allowRetry: allowRetry,
      retry: () {
        if (mounted) _syncSourceBar(smooth, false);
      },
    );
  }

  double _estimateSourceOffset(int targetIndex) {
    double offset = 0.0;
    final textScaler = MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    for (int i = 0; i < targetIndex && i < widget.sources.length; i++) {
      final s = widget.sources[i];
      final tp = TextPainter(
        text: TextSpan(
          text: s.name,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: s.id == widget.viewingSourceId ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      offset += min(240.0, tp.width + 40.0) + 8.0;
      tp.dispose();
    }
    return offset;
  }

  void _syncEpisodeBar(bool smooth, [bool allowRetry = true]) {
    final strip = _stripEpisodes();
    if (strip.isEmpty) return;
    if (widget.viewingSourceId != widget.playingSourceId) {
      if (_episodeScroller.hasClients && _episodeScroller.offset > 0) {
        _episodeScroller.jumpTo(0.0);
      }
      return;
    }
    final posInStrip = strip.indexWhere((e) => e.origIndex == widget.episodeIndex);
    if (posInStrip < 0) return;

    PlayEpisodeHelper.syncHorizontalFocus(
      controller: _episodeScroller,
      targetKey: _episodeKeys[widget.episodeIndex],
      fallbackOffset: () => posInStrip * 84.0,
      smooth: smooth,
      allowRetry: allowRetry,
      retry: () {
        if (mounted) _syncEpisodeBar(smooth, false);
      },
    );
  }

  void _openEpisodeSheet() {
    PlayEpisodeSheet.show(
      context,
      sources: widget.sources,
      playingSourceId: widget.playingSourceId,
      viewingSourceId: widget.viewingSourceId,
      episodeIndex: widget.episodeIndex,
      isReversed: _isReversed,
      isSplit: widget.isSplit,
      remarks: widget.descriptor?.remarks ?? '',
      onSelectEpisode: widget.onSelectEpisode,
      onReversedChange: (rev) {
        if (mounted) {
          setState(() => _isReversed = rev);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _syncEpisodeBar(true);
          });
        }
      },
    );
  }

  Widget _buildEpisodeChip(MovieUrlInfo ep, int origIndex) {
    final active = widget.viewingSourceId == widget.playingSourceId &&
        widget.episodeIndex == origIndex;
    final key = _episodeKeys.putIfAbsent(origIndex, () => GlobalKey());

    return InkWell(
      key: key,
      onTap: () {
        if (active || widget.onSelectEpisode == null) {
          PlayEpisodeHelper.showEpisodeTitle(context, ep.episode);
          return;
        }
        widget.onSelectEpisode!(widget.viewingSourceId, origIndex);
      },
      onLongPress: () => PlayEpisodeHelper.showEpisodeTitle(context, ep.episode),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: 38,
        constraints: const BoxConstraints(minWidth: 68, maxWidth: 168),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: active ? Border.all(color: AppTheme.accent, width: 1.5) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                ep.episode,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.bold : FontWeight.w500,
                  color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEpisodeSection() {
    final total = _episodeList().length;
    final strip = _stripEpisodes();
    final status = PlayEpisodeHelper.statusLabel(widget.descriptor?.remarks ?? '', total);
    final hasOverflow = total > strip.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: total > 0 ? _openEpisodeSheet : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12 + widget.rightInset, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Text(
                          '选集',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        if (status.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              status,
                              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (total > 0) ...[
                    const SizedBox(width: 8),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '全部',
                          style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                        ),
                        SizedBox(width: 2),
                        Icon(Icons.chevron_right_rounded, size: 15, color: AppTheme.textMuted),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        if (strip.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12 + widget.rightInset, 16),
            child: const Center(
              child: Text('暂无数据', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            height: 38,
            child: SingleChildScrollView(
              controller: _episodeScroller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(left: 12, right: 16 + widget.rightInset),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < strip.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _buildEpisodeChip(strip[i].info, strip[i].origIndex),
                  ],
                  if (hasOverflow) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: _openEpisodeSheet,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      child: Container(
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppTheme.bgChip,
                          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        ),
                        child: Text(
                          '共$total集 >',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    for (final s in widget.sources) {
      _sourceKeys.putIfAbsent(s.id, () => GlobalKey());
    }

    return ListView(
      padding: EdgeInsets.only(bottom: max(16.0, widget.bottomInset + 8.0)),
      children: [
        FilmDetailHeader(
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
          danmakuStatus: widget.danmakuStatus,
          canCast: widget.canCast,
          isCasting: widget.isCasting,
          onToggleDanmaku: widget.onToggleDanmaku,
          onCast: widget.onCast,
        ),
        if (widget.sources.isNotEmpty || _episodeList().isNotEmpty) ...[
          const Divider(color: AppTheme.borderSolid, height: 1),
          if (widget.sources.isNotEmpty) ...[
            if (widget.sources.length > 1)
              PlaySourcePreferBar(
                sourceCount: widget.sources.length,
                isProbing: widget.isProbing,
                statusText: widget.probeStatusText,
                rightInset: widget.rightInset,
                onRetest: widget.onRetestPrefer,
              )
            else
              const SizedBox(height: 12),
            PlaySourceStrip(
              sources: widget.sources,
              viewingSourceId: widget.viewingSourceId,
              onViewSource: widget.onViewSource,
              scroller: _sourceScroller,
              rightInset: widget.rightInset,
              sourceKeys: _sourceKeys,
              probeBySourceId: widget.probeBySourceId,
              probingSourceIds: widget.probingSourceIds,
              preferredSourceId: widget.preferredSourceId,
              isProbing: widget.isProbing,
            ),
            const SizedBox(height: 8),
          ],
          _buildEpisodeSection(),
        ],
        PlayRelatedSection(
          related: widget.related,
          relateLoading: widget.relateLoading,
          relatedTitle: widget.relatedTitle,
          isSplit: widget.isSplit,
          rightInset: widget.rightInset,
          onOpenRelated: widget.onOpenRelated,
          onViewAllRelated: widget.onViewAllRelated,
        ),
      ],
    );
  }
}
