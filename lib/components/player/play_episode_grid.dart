import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../utils/breakpoint.dart';
import 'play_group_bar.dart';

/// 抽屉内高密度选集网格组件（支持自适应多列与长剧名比例保护）
class PlayEpisodeGrid extends StatelessWidget {
  static const double rowHeight = 46.0;
  static const double wideRowHeight = 56.0;
  static const double tileMinHeight = 38.0;

  static double rowHeightOf(bool isWide) => isWide ? wideRowHeight : rowHeight;

  final List<({MovieUrlInfo info, int origIndex})> episodes;
  final String playingSourceId;
  final String viewingSourceId;
  final int episodeIndex;
  final bool isSplit;
  final ScrollController scroller;
  final void Function(String sourceId, int index)? onSelectEpisode;

  const PlayEpisodeGrid({
    super.key,
    required this.episodes,
    required this.playingSourceId,
    required this.viewingSourceId,
    required this.episodeIndex,
    required this.isSplit,
    required this.scroller,
    this.onSelectEpisode,
  });

  /// 根据面板宽度与长剧名占比计算自适应列数（常规竖屏 4 列）
  static int columnsOf({
    required double panelWidth,
    required bool isSplit,
    required bool isWide,
  }) {
    final bp = Breakpoint.ofWidth(panelWidth);
    if (isSplit) {
      return isWide ? 2 : 3;
    }
    if (bp == 'lg' || bp == 'xl') {
      return isWide ? 4 : 6;
    }
    if (bp == 'md') {
      return isWide ? 3 : 5;
    }
    return isWide ? 2 : 4;
  }

  Widget _buildEpisodeTile(BuildContext context, MovieUrlInfo ep, int origIndex, bool isWide) {
    final active = viewingSourceId == playingSourceId && episodeIndex == origIndex;
    return InkWell(
      onTap: () {
        if (active || onSelectEpisode == null) {
          PlayEpisodeHelper.showEpisodeTitle(context, ep.episode);
          return;
        }
        Navigator.pop(context);
        onSelectEpisode!(viewingSourceId, origIndex);
      },
      onLongPress: () => PlayEpisodeHelper.showEpisodeTitle(context, ep.episode),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        constraints: BoxConstraints(minHeight: isWide ? 48.0 : tileMinHeight),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: active ? Border.all(color: AppTheme.accent, width: 1.5) : null,
        ),
        child: Text(
          ep.episode,
          style: TextStyle(
            fontSize: 12.5,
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

  @override
  Widget build(BuildContext context) {
    if (episodes.isEmpty) {
      return const Center(
        child: Text('暂无数据', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
      );
    }

    final isWide = PlayEpisodeHelper.usesWideTiles(episodes.map((e) => e.info).toList());
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fallbackWidth = isSplit
            ? min(540.0, MediaQuery.sizeOf(context).width)
            : MediaQuery.sizeOf(context).width;
        final panelWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : fallbackWidth;
        final cols = columnsOf(panelWidth: panelWidth, isSplit: isSplit, isWide: isWide);
        final rowCount = (episodes.length / cols).ceil();

        return ListView.builder(
          controller: scroller,
          padding: EdgeInsets.fromLTRB(12, 8, 12, max(16.0, bottomInset + 8.0)),
          itemCount: rowCount,
          itemExtent: rowHeightOf(isWide),
          itemBuilder: (context, row) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  for (int col = 0; col < cols; col++) ...[
                    if (col > 0) const SizedBox(width: 8),
                    Expanded(
                      child: (row * cols + col < episodes.length)
                          ? _buildEpisodeTile(
                              context,
                              episodes[row * cols + col].info,
                              episodes[row * cols + col].origIndex,
                              isWide,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}
