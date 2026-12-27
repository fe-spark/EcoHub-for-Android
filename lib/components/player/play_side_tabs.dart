import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../empty_state.dart';
import '../film_grid.dart';
import '../loading_view.dart';
import 'danmaku_status.dart';
import 'play_detail_panel.dart';
import '../../services/play_source_probe.dart';

/// 播放页面侧边/底部切换面板（影视详情与相关推荐）
class PlaySideTabs extends StatelessWidget {
  final int activeTab;
  final ValueChanged<int> onTabChange;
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
  final bool isSplit;
  final double rightInset;
  final double bottomInset;
  final ValueChanged<String> onViewSource;
  final void Function(String sourceId, int index) onSelectEpisode;
  final bool relateLoading;
  final List<MovieBasicInfo> related;
  final int columns;
  final ValueChanged<MovieBasicInfo> onOpenRelated;
  final String relatedTitle;
  final bool canDanmaku;
  final bool danmakuEnabled;
  final DanmakuStatus? danmakuStatus;
  final bool canCast;
  final bool isCasting;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onCast;
  final bool isProbing;
  final String probeStatusText;
  final Map<String, SourceProbeResult>? probeBySourceId;
  final Set<String>? probingSourceIds;
  final String preferredSourceId;
  final VoidCallback? onRetestPrefer;

  const PlaySideTabs({
    super.key,
    required this.activeTab,
    required this.onTabChange,
    required this.filmId,
    required this.picture,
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
    this.isSplit = false,
    this.rightInset = 0,
    this.bottomInset = 0,
    required this.onViewSource,
    required this.onSelectEpisode,
    required this.relateLoading,
    required this.related,
    required this.columns,
    required this.onOpenRelated,
    this.relatedTitle = '相关推荐',
    this.canDanmaku = false,
    this.danmakuEnabled = true,
    this.danmakuStatus,
    this.canCast = false,
    this.isCasting = false,
    this.onToggleDanmaku,
    this.onCast,
    this.isProbing = false,
    this.probeStatusText = '',
    this.probeBySourceId,
    this.probingSourceIds,
    this.preferredSourceId = '',
    this.onRetestPrefer,
  });

  Widget _buildTabItem(String title, int index) {
    final active = activeTab == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTabChange(index),
      child: Padding(
        padding: const EdgeInsets.only(right: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: active ? AppTheme.textPrimary : AppTheme.textMuted,
              ),
            ),
            Container(
              width: 18,
              height: 3,
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: active ? AppTheme.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRelatedTab() {
    if (relateLoading) {
      return LoadingView(label: '加载$relatedTitle');
    }
    if (related.isEmpty) {
      return EmptyState(
        title: '暂无$relatedTitle',
        subtitle: relatedTitle == '同类推荐' ? '当前采集源该分类下暂无其它片源' : '换一部片子再看看',
        icon: Icons.movie_outlined,
      );
    }
    return FilmGrid(
      films: related,
      columns: columns,
      padding: EdgeInsets.fromLTRB(12, 4, 12 + rightInset, bottomInset > 0 ? bottomInset + 8.0 : 12.0),
      onClickFilm: onOpenRelated,
    );
  }

  Widget _buildDetailPanel({required bool enableTabJump}) {
    return PlayDetailPanel(
      filmId: filmId,
      picture: picture,
      name: name,
      subTitle: subTitle,
      actor: actor,
      plot: plot,
      sourceName: sourceName,
      descriptor: descriptor,
      sources: sources,
      playingSourceId: playingSourceId,
      viewingSourceId: viewingSourceId,
      episodeIndex: episodeIndex,
      isSplit: isSplit,
      rightInset: rightInset,
      bottomInset: bottomInset,
      canDanmaku: canDanmaku,
      danmakuEnabled: danmakuEnabled,
      danmakuStatus: danmakuStatus,
      canCast: canCast,
      isCasting: isCasting,
      related: related,
      relateLoading: relateLoading,
      relatedTitle: relatedTitle,
      onViewSource: onViewSource,
      onSelectEpisode: onSelectEpisode,
      onToggleDanmaku: onToggleDanmaku,
      onCast: onCast,
      onOpenRelated: onOpenRelated,
      onViewAllRelated: enableTabJump ? () => onTabChange(1) : null,
      isProbing: isProbing,
      probeStatusText: probeStatusText,
      probeBySourceId: probeBySourceId,
      probingSourceIds: probingSourceIds,
      preferredSourceId: preferredSourceId,
      onRetestPrefer: onRetestPrefer,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 竖屏下隐藏顶部 Tab 栏以释放首屏高度，推荐流直接内嵌于面板底部
    if (!isSplit) {
      return _buildDetailPanel(enableTabJump: false);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tab Switcher（仅横屏分屏侧边栏保留）
        Container(
          height: 44,
          padding: EdgeInsets.only(left: 12, right: 12 + rightInset),
          child: Row(
            children: [
              _buildTabItem('影视', 0),
              _buildTabItem(relatedTitle, 1),
            ],
          ),
        ),
        // Tab Contents
        Expanded(
          child: activeTab == 0
              ? _buildDetailPanel(enableTabJump: true)
              : _buildRelatedTab(),
        ),
      ],
    );
  }
}
