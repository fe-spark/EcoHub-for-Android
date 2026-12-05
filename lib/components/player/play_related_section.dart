import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../utils/breakpoint.dart';
import '../film_grid.dart';

/// 播放页底部内嵌相关推荐多列网格
class PlayRelatedSection extends StatelessWidget {
  final List<MovieBasicInfo> related;
  final bool relateLoading;
  final String relatedTitle;
  final bool isSplit;
  final double rightInset;
  final ValueChanged<MovieBasicInfo>? onOpenRelated;
  final VoidCallback? onViewAllRelated;

  const PlayRelatedSection({
    super.key,
    required this.related,
    this.relateLoading = false,
    this.relatedTitle = '相关推荐',
    this.isSplit = false,
    this.rightInset = 0,
    this.onOpenRelated,
    this.onViewAllRelated,
  });

  @override
  Widget build(BuildContext context) {
    if (related.isEmpty && !relateLoading) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12 + rightInset, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    relatedTitle,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                if (onViewAllRelated != null && related.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onViewAllRelated,
                    child: const Padding(
                      padding: EdgeInsets.only(left: 8, top: 4, bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('全部', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                          SizedBox(width: 2),
                          Icon(Icons.chevron_right_rounded, size: 14, color: AppTheme.textMuted),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (relateLoading && related.isEmpty)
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
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth.isFinite && constraints.maxWidth > 0
                    ? constraints.maxWidth
                    : MediaQuery.sizeOf(context).width;
                final cols = isSplit ? 3 : Breakpoint.gridColsOf(w);
                return FilmGrid(
                  films: related,
                  columns: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(12, 0, 12 + rightInset, 8),
                  onClickFilm: onOpenRelated,
                );
              },
            ),
        ],
      ),
    );
  }
}
