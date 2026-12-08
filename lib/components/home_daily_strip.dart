import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import 'film_card.dart';

/// 首页紧凑「今日更新」横滑速递条
class HomeDailyStrip extends StatelessWidget {
  final List<MovieBasicInfo> films;
  final int allCount;
  final double leftInset;
  final double rightInset;
  final VoidCallback? onNextBatch;
  final VoidCallback? onMore;

  const HomeDailyStrip({
    super.key,
    required this.films,
    this.allCount = 0,
    this.leftInset = 0,
    this.rightInset = 0,
    this.onNextBatch,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    if (films.isEmpty) return const SizedBox.shrink();
    final windowWidth = MediaQuery.sizeOf(context).width;
    final cardW = Breakpoint.cardWidthOf(
      windowWidth,
      horizontalPadding: (AppTheme.spaceLg * 2) + leftInset + rightInset,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(AppTheme.spaceLg + leftInset, 0, AppTheme.spaceLg + rightInset, AppTheme.spaceSm),
          child: Row(
            children: [
              const Icon(Icons.access_time_filled_rounded, size: 16, color: AppTheme.accent),
              const SizedBox(width: 6),
              const Text('今日更新', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
              if (allCount > 8 && onNextBatch != null)
                GestureDetector(
                  onTap: onNextBatch,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    margin: const EdgeInsets.only(left: 8),
                    decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(999)),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_rounded, size: 12, color: AppTheme.textSecondary),
                        SizedBox(width: 3),
                        Text('换一批', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ),
              const Spacer(),
              if (onMore != null)
                GestureDetector(
                  onTap: onMore,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('全部', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 14, color: AppTheme.textMuted),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Container(
          height: cardW * 1.5 + 41,
          margin: const EdgeInsets.only(bottom: AppTheme.spaceMd),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.only(left: AppTheme.spaceLg + leftInset, right: AppTheme.spaceLg + rightInset),
            itemCount: films.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppTheme.spaceSm),
            itemBuilder: (context, idx) => FilmCard(film: films[idx], cardWidth: cardW),
          ),
        ),
      ],
    );
  }
}
