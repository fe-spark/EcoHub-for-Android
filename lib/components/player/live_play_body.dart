import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../components/player/danmaku_status.dart';
import '../../components/player/play_side_tabs.dart';
import '../../models/film_models.dart';
import '../../services/play_source_probe.dart';
import '../../utils/breakpoint.dart';
import '../../utils/cutout_insets.dart';

/// 播放页主体布局（分屏与非分屏）
class LivePlayBody extends StatelessWidget {
  final bool isSplit;
  final bool isFull;
  final Widget playerWidget;
  final int activeTab;
  final ValueChanged<int> onTabChange;
  final String filmId;
  final String picture;
  final String name;
  final String subTitle;
  final String actor;
  final String plot;
  final MovieDescriptor? descriptor;
  final List<PlaySource> sources;
  final String playingSourceId;
  final String viewingSourceId;
  final int episodeIndex;
  final ValueChanged<String> onViewSource;
  final void Function(String sourceId, int index) onSelectEpisode;
  final bool relateLoading;
  final List<MovieBasicInfo> related;
  final void Function(MovieBasicInfo film) onOpenRelated;
  final String sourceName;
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

  const LivePlayBody({
    super.key,
    this.isSplit = false,
    this.isFull = false,
    required this.playerWidget,
    required this.activeTab,
    required this.onTabChange,
    required this.filmId,
    required this.picture,
    required this.name,
    this.subTitle = '',
    this.actor = '',
    this.plot = '',
    this.descriptor,
    required this.sources,
    required this.playingSourceId,
    required this.viewingSourceId,
    required this.episodeIndex,
    required this.onViewSource,
    required this.onSelectEpisode,
    required this.relateLoading,
    required this.related,
    required this.onOpenRelated,
    required this.sourceName,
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

  /// 横屏/平板专属侧边栏宽度计算，对齐 OHOS: min(360, max(280, windowWidth * 0.38))
  static double sidebarWidthOf(double screenWidth) {
    if (screenWidth <= 0) return 280.0;
    return (screenWidth * 0.38).clamp(280.0, 360.0);
  }

  Widget _buildSideTabs(
    BuildContext context, {
    required int columns,
    bool split = false,
    double rightInset = 0,
    double bottomInset = 0,
  }) {
    return PlaySideTabs(
      activeTab: activeTab,
      onTabChange: onTabChange,
      filmId: filmId,
      picture: picture,
      name: name,
      subTitle: subTitle,
      actor: actor,
      plot: plot,
      descriptor: descriptor,
      sources: sources,
      playingSourceId: playingSourceId,
      viewingSourceId: viewingSourceId,
      episodeIndex: episodeIndex,
      isSplit: split,
      rightInset: rightInset,
      bottomInset: bottomInset,
      onViewSource: onViewSource,
      onSelectEpisode: onSelectEpisode,
      relateLoading: relateLoading,
      related: related,
      columns: columns,
      onOpenRelated: onOpenRelated,
      sourceName: sourceName,
      relatedTitle: relatedTitle,
      canDanmaku: canDanmaku,
      danmakuEnabled: danmakuEnabled,
      danmakuStatus: danmakuStatus,
      canCast: canCast,
      isCasting: isCasting,
      onToggleDanmaku: onToggleDanmaku,
      onCast: onCast,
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
    return ListenableBuilder(
      listenable: CutoutInsets.instance,
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final media = MediaQuery.of(context);
    final isLandscape = media.size.width > media.size.height && media.size.height > 0;
    final viewPadding = CutoutInsets.instance.resolve(media.viewPadding, media.size);
    final topInset = viewPadding.top;
    final bottomInset = viewPadding.bottom;
    final leftInset = viewPadding.left;
    final rightInset = viewPadding.right;
    final showSplit = (isSplit || isLandscape) && !isFull;

    return Row(
      children: [
        // 1. 左侧主区域 (所有模式下单例常驻播放器；竖屏或平板横屏时下方自适应内容)
        Expanded(
          child: Container(
            height: double.infinity,
            color: (isFull || isLandscape) ? Colors.black : AppTheme.bg,
            padding: EdgeInsets.only(
              top: isFull ? 0.0 : topInset,
              left: (!isFull && isLandscape) ? leftInset : 0.0,
            ),
            child: Column(
              children: [
                (isFull || isLandscape)
                    ? Expanded(child: SizedBox.expand(child: playerWidget))
                    : AspectRatio(aspectRatio: 16 / 9, child: playerWidget),
                if (!isLandscape && !isFull) ...[
                  Container(height: 8, color: AppTheme.bgElevated),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: leftInset,
                        right: rightInset,
                      ),
                      child: _buildSideTabs(
                        context,
                        columns: Breakpoint.gridColsOf(media.size.width),
                        split: false,
                        bottomInset: bottomInset,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // 2. 右侧全高侧边栏 (仅在横屏且未全屏时出现，对齐 OHOS)
        if (showSplit)
          Container(
            width: sidebarWidthOf(media.size.width),
            height: double.infinity,
            decoration: const BoxDecoration(
              color: AppTheme.bgElevated,
              border: Border(
                left: BorderSide(width: 0.5, color: Color(0x1AFFFFFF)),
              ),
            ),
            padding: EdgeInsets.only(
              top: topInset,
              right: rightInset,
            ),
            child: _buildSideTabs(
              context,
              columns: 2,
              split: true,
              rightInset: 0,
              bottomInset: bottomInset,
            ),
          ),
      ],
    );
  }
}
