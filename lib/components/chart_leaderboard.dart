import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import '../utils/nav_util.dart';
import 'chart_rank_cards.dart';

/// 统一榜单视图（Top 3 视觉突出 + No.4 起紧凑统一排版）
class ChartLeaderboard extends StatelessWidget {
  final String title;
  final String badgeText;
  final bool isHotStyle;
  final int pid;
  final List<MovieBasicInfo> films;
  final double leftInset;
  final double rightInset;
  final ValueChanged<int>? onOpenLibrary;

  const ChartLeaderboard({
    super.key,
    required this.title,
    this.badgeText = '站内热播',
    this.isHotStyle = true,
    this.pid = 0,
    required this.films,
    this.leftInset = 0,
    this.rightInset = 0,
    this.onOpenLibrary,
  });

  static const Color _goldColor = Color(0xFFFAAD14);

  @override
  Widget build(BuildContext context) {
    if (films.isEmpty) return const SizedBox.shrink();
    final windowWidth = MediaQuery.sizeOf(context).width;
    final wide = Breakpoint.isWideWidth(windowWidth);
    final accentColor = isHotStyle ? AppTheme.danger : _goldColor;
    final accentSoft = isHotStyle ? AppTheme.dangerSoft : const Color(0x24FAAD14);
    final accentBorder = isHotStyle ? const Color(0x52FF4D4F) : const Color(0x57FAAD14);

    final entries = List<RankedChartEntry>.generate(
      films.length,
      (i) => RankedChartEntry(films[i], films[i].rank > 0 ? films[i].rank : i + 1),
    );
    final topEntries = entries.take(3).toList();
    final restEntries = entries.skip(3).toList();
    final restCols = windowWidth >= 1000 ? 3 : (wide ? 2 : 1);
    final fallbackMeta = isHotStyle ? '站内热映' : '口碑佳作';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTheme.spaceLg + leftInset,
        AppTheme.spaceXs,
        AppTheme.spaceLg + rightInset,
        AppTheme.spaceLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  isHotStyle ? const Color(0x1AFF4D4F) : const Color(0x1AFAAD14),
                  const Color(0x08FFFFFF),
                ],
              ),
              border: Border.all(color: const Color(0x17FFFFFF), width: 0.7),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.local_fire_department_rounded, size: 17, color: accentColor),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: accentSoft,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: accentBorder, width: 0.6),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: accentColor),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '共 ${films.length} 部作品上榜',
                        style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
                if (pid > 0) ...[
                  const SizedBox(width: 10),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (onOpenLibrary != null) {
                        onOpenLibrary!(pid);
                      } else {
                        NavUtil.openFilter(context, '$pid');
                      }
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '进片库',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.textSecondary),
                          ),
                          SizedBox(width: 2),
                          Icon(Icons.chevron_right_rounded, size: 15, color: AppTheme.textMuted),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(
                    child: i < topEntries.length
                        ? ChartPodiumCard(entry: topEntries[i], fallbackMeta: fallbackMeta, compact: false)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            )
          else ...[
            if (topEntries.isNotEmpty) ChartHeroTopCard(entry: topEntries.first, fallbackMeta: fallbackMeta),
            if (topEntries.length > 1) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 1; i < topEntries.length; i++) ...[
                    if (i > 1) const SizedBox(width: 10),
                    Expanded(
                      child: ChartPodiumCard(entry: topEntries[i], fallbackMeta: fallbackMeta, compact: true),
                    ),
                  ],
                ],
              ),
            ],
          ],
          if (restEntries.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.only(left: 2, bottom: 8),
              child: Text(
                '其余上榜',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textMuted),
              ),
            ),
            for (var start = 0; start < restEntries.length; start += restCols) ...[
              if (start > 0) const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c < restCols; c++) ...[
                    if (c > 0) const SizedBox(width: 10),
                    Expanded(
                      child: (start + c < restEntries.length)
                          ? ChartCompactRankRow(entry: restEntries[start + c], fallbackMeta: fallbackMeta)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
