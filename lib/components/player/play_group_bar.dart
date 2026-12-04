import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';

/// 播放源切换、选集排序与大选集分组控制栏组件
class PlayGroupBar extends StatelessWidget {
  static const double dividerHeight = 1.0;
  static const double sourceTitleTop = 10.0;
  static const double sourceTitleHeight = 20.0;
  static const double sourceTitleBottom = 8.0;
  static const double sourceRowHeight = 38.0;
  static const double episodeHeaderHeight = 30.0;
  static const double groupRowMarginTop = 6.0;
  static const double groupRowHeight = 30.0;
  static const double bottomSpacing = 8.0;

  static double calculateHeight({
    required bool hasSources,
    required bool needsGrouping,
  }) {
    double h = dividerHeight;
    if (hasSources) {
      h += sourceTitleTop + sourceTitleHeight + sourceTitleBottom + sourceRowHeight;
    }
    h += (hasSources ? 12.0 : 10.0) + episodeHeaderHeight;
    if (needsGrouping) {
      h += groupRowMarginTop + groupRowHeight;
    }
    h += bottomSpacing;
    return h;
  }

  final List<PlaySource> sources;
  final String viewingSourceId;
  final ValueChanged<String>? onViewSource;
  final bool needsGrouping;
  final int groupCount;
  final int currentGroup;
  final int episodeCount;
  final String remarks;
  final bool isReversed;
  final VoidCallback? onToggleReverse;
  final ValueChanged<int> onSelectGroup;
  final String Function(int index) groupLabel;
  final ScrollController? sourceScroller;
  final ScrollController? groupScroller;
  final double rightInset;
  final Map<String, GlobalKey>? sourceKeys;
  final Map<int, GlobalKey>? groupKeys;
  final GlobalKey? sourceRowKey;
  final GlobalKey? groupRowKey;

  const PlayGroupBar({
    super.key,
    required this.sources,
    required this.viewingSourceId,
    this.onViewSource,
    required this.needsGrouping,
    required this.groupCount,
    required this.currentGroup,
    this.episodeCount = 0,
    this.remarks = '',
    this.isReversed = false,
    this.onToggleReverse,
    required this.onSelectGroup,
    required this.groupLabel,
    this.sourceScroller,
    this.groupScroller,
    this.rightInset = 0,
    this.sourceKeys,
    this.groupKeys,
    this.sourceRowKey,
    this.groupRowKey,
  });

  String _statusLabel() {
    final cleanRemarks = remarks.trim();
    if (cleanRemarks.isNotEmpty) return cleanRemarks;
    return episodeCount > 0 ? '共$episodeCount集' : '';
  }

  Widget _buildSourceChip(PlaySource source) {
    final active = viewingSourceId == source.id;
    return InkWell(
      key: sourceKeys?[source.id],
      onTap: () => onViewSource?.call(source.id),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: sourceRowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? AppTheme.accent : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: active ? null : Border.all(width: 0.5, color: AppTheme.border),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              source.name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
              ),
              maxLines: 1,
            ),
            if (source.linkList.isNotEmpty) ...[
              const SizedBox(width: 3),
              Transform.translate(
                offset: const Offset(0, -3),
                child: Text(
                  '${source.linkList.length}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    color: active ? const Color(0xD9FFFFFF) : AppTheme.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildGroupChip(int index) {
    final active = currentGroup == index;
    return InkWell(
      key: groupKeys?[index],
      onTap: () => onSelectGroup(index),
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: groupRowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accent : AppTheme.bgChip,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          groupLabel(index),
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSources = sources.isNotEmpty;
    if (!hasSources && episodeCount == 0) {
      return const SizedBox.shrink();
    }
    final status = _statusLabel();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: AppTheme.borderSolid, height: dividerHeight),

        // 1. 播放源区块
        if (hasSources) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(12, sourceTitleTop, 12 + rightInset, sourceTitleBottom),
            child: const SizedBox(
              height: sourceTitleHeight,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '播放源',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: sourceRowHeight,
            child: SingleChildScrollView(
              controller: sourceScroller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(left: 12, right: 16 + rightInset),
              child: Row(
                key: sourceRowKey,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < sources.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _buildSourceChip(sources[i]),
                  ],
                ],
              ),
            ),
          ),
        ],

        // 2. 选集标题与正/逆序切换行
        Container(
          height: episodeHeaderHeight,
          margin: EdgeInsets.only(top: hasSources ? 12.0 : 10.0),
          padding: EdgeInsets.only(left: 12, right: 12 + rightInset),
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
              if (episodeCount > 1) ...[
                const SizedBox(width: 10),
                InkWell(
                  onTap: onToggleReverse,
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isReversed ? AppTheme.accentSoft : AppTheme.bgChip,
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isReversed ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                          size: 13,
                          color: isReversed ? AppTheme.accent : AppTheme.textSecondary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          isReversed ? '逆序' : '正序',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isReversed ? AppTheme.accent : AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (status.isNotEmpty)
                Flexible(
                  child: Text(
                    status,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),

        // 3. 选集分组横滑栏 (>100集时显示)
        if (needsGrouping)
          Container(
            height: groupRowHeight,
            margin: const EdgeInsets.only(top: groupRowMarginTop),
            child: SingleChildScrollView(
              controller: groupScroller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(left: 12, right: 16 + rightInset),
              child: Row(
                key: groupRowKey,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < groupCount; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _buildGroupChip(i),
                  ],
                ],
              ),
            ),
          ),

        const SizedBox(height: bottomSpacing),
      ],
    );
  }
}

/// 选集控制栏吸顶 Delegate
class StickyGroupBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;

  StickyGroupBarDelegate({required this.child, required this.height});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      width: double.infinity,
      color: AppTheme.bg,
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant StickyGroupBarDelegate oldDelegate) {
    return oldDelegate.height != height || oldDelegate.child != child;
  }
}
