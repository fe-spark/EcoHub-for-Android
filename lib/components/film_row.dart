import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/breakpoint.dart';
import '../utils/format_util.dart';
import '../utils/nav_util.dart';
import 'film_card.dart';

/// 首页分类横向影片展示行（支持子分类快捷入口、站内热播切换与宽屏并列热播榜）
class FilmRow extends StatefulWidget {
  final String title;
  final List<MovieBasicInfo> films;
  final List<MovieBasicInfo> hotFilms;
  final List<CategoryItem> subCategories;
  final String moreText;
  final int pid;
  final VoidCallback? onMore;
  final ValueChanged<CategoryItem>? onSelectSubCategory;
  final double? leftInset;
  final double? rightInset;

  const FilmRow({
    super.key,
    required this.title,
    required this.films,
    this.hotFilms = const [],
    this.subCategories = const [],
    this.moreText = '查看全部',
    this.pid = 0,
    this.onMore,
    this.onSelectSubCategory,
    this.leftInset,
    this.rightInset,
  });

  @override
  State<FilmRow> createState() => _FilmRowState();
}

class _FilmRowState extends State<FilmRow> {
  int _activeTab = 0; // 0: 推荐, 1: 热播

  void _openMore(BuildContext context) {
    if (widget.onMore != null) {
      widget.onMore!();
    } else if (widget.pid > 0) {
      Navigator.pushNamed(context, '/filter', arguments: {'Pid': '${widget.pid}'});
    }
  }

  void _openSubCategory(BuildContext context, CategoryItem child) {
    if (widget.onSelectSubCategory != null) {
      widget.onSelectSubCategory!(child);
    } else if (widget.pid > 0) {
      NavUtil.openFilter(context, '${widget.pid}', category: '${child.id}');
    }
  }

  void _openFilm(BuildContext context, MovieBasicInfo film) {
    NavUtil.openPlay(
      context,
      FormatUtil.filmId(film),
      sourceId: film.sourceId,
      sourceMid: film.sourceMid > 0 ? '${film.sourceMid}' : '',
      title: film.name,
    );
  }

  Widget _buildModeSwitch(bool hasMore) {
    return Container(
      margin: EdgeInsets.only(right: hasMore ? 8 : 0),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x1AFFFFFF), width: 0.6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => setState(() => _activeTab = 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: _activeTab == 0 ? AppTheme.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '推荐',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: _activeTab == 0 ? FontWeight.bold : FontWeight.w500,
                  color: _activeTab == 0 ? AppTheme.accent : AppTheme.textMuted,
                ),
              ),
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _activeTab = 1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _activeTab == 1 ? AppTheme.dangerSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 11,
                    color: _activeTab == 1 ? AppTheme.danger : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '热播',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: _activeTab == 1 ? FontWeight.bold : FontWeight.w500,
                      color: _activeTab == 1 ? AppTheme.danger : AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHotRankItem(BuildContext context, MovieBasicInfo film, int rank) {
    final top3 = rank <= 3;
    final sub = film.remarks.isNotEmpty ? film.remarks : film.year;
    return Material(
      color: const Color(0x08FFFFFF),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _openFilm(context, film),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: top3 ? AppTheme.dangerSoft : const Color(0x0FFFFFFF),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '$rank',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: top3 ? AppTheme.danger : AppTheme.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  film.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
              if (sub.isNotEmpty) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 84),
                  child: Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.films.isEmpty) {
      return const SizedBox.shrink();
    }
    final padding = MediaQuery.paddingOf(context);
    final left = widget.leftInset ?? padding.left;
    final right = widget.rightInset ?? padding.right;
    final windowWidth = MediaQuery.sizeOf(context).width;
    final wide = Breakpoint.isWideWidth(windowWidth);
    final horizontalPadding = (AppTheme.spaceLg * 2) + left + right;
    final cardW = Breakpoint.cardWidthOf(
      windowWidth,
      horizontalPadding: horizontalPadding,
    );
    // 海报 2:3 + 标题上距 6 / 高 18 + 副标上距 2 / 高 15
    final rowHeight = cardW * 1.5 + 41;
    final hasMore = widget.onMore != null || widget.pid > 0;
    final hasHot = widget.hotFilms.isNotEmpty;
    final hotCap = widget.hotFilms.length > 12 ? 12 : widget.hotFilms.length;
    final visibleSubs = widget.subCategories.where((c) => c.show).toList();
    final subCap = visibleSubs.length > 1 ? (visibleSubs.length > 10 ? 10 : visibleSubs.length) : 0;
    final wideHotCols = windowWidth >= Breakpoint.lg ? 3 : 2;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppTheme.spaceSm),
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spaceMd),
      decoration: const BoxDecoration(
        color: AppTheme.bgCard,
        border: Border(
          top: BorderSide(color: Color(0x0FFFFFFF), width: 0.5),
          bottom: BorderSide(color: Color(0x0FFFFFFF), width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppTheme.spaceLg + left,
              0,
              AppTheme.spaceLg + right,
              subCap > 0 ? 10 : AppTheme.spaceMd,
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: hasMore ? () => _openMore(context) : null,
                    child: Row(
                      children: [
                        Container(
                          width: 3.5,
                          height: 15,
                          decoration: BoxDecoration(
                            color: AppTheme.accent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!wide && hasHot) _buildModeSwitch(hasMore),
                if (hasMore)
                  GestureDetector(
                    onTap: () => _openMore(context),
                    child: Padding(
                      padding: const EdgeInsets.only(left: AppTheme.spaceSm),
                      child: SizedBox(
                        height: 28,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.moreText,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textMuted,
                              ),
                            ),
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 14,
                              color: AppTheme.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (subCap > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spaceMd),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(
                  left: AppTheme.spaceLg + left,
                  right: AppTheme.spaceLg + right,
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < subCap; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => _openSubCategory(context, visibleSubs[i]),
                        child: Container(
                          height: 26,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: const Color(0x0DFFFFFF),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: const Color(0x17FFFFFF), width: 0.6),
                          ),
                          child: Text(
                            visibleSubs[i].name,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (!wide && _activeTab == 1 && hasHot)
            Padding(
              padding: EdgeInsets.only(
                left: AppTheme.spaceLg + left,
                right: AppTheme.spaceLg + right,
              ),
              child: Column(
                children: [
                  for (var i = 0; i < hotCap; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    _buildHotRankItem(context, widget.hotFilms[i], i + 1),
                  ],
                ],
              ),
            )
          else ...[
            SizedBox(
              height: rowHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(
                  left: AppTheme.spaceLg + left,
                  right: AppTheme.spaceLg + right,
                ),
                itemCount: widget.films.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: AppTheme.spaceSm),
                itemBuilder: (context, index) {
                  return FilmCard(
                    film: widget.films[index],
                    cardWidth: cardW,
                  );
                },
              ),
            ),
            if (wide && hasHot)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.spaceLg + left,
                  AppTheme.spaceMd,
                  AppTheme.spaceLg + right,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 14,
                          color: AppTheme.danger,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '热播${widget.title}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            height: 0.6,
                            color: const Color(0x14FFFFFF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var rowStart = 0; rowStart < hotCap; rowStart += wideHotCols) ...[
                      if (rowStart > 0) const SizedBox(height: 6),
                      Row(
                        children: [
                          for (var c = 0; c < wideHotCols; c++) ...[
                            if (c > 0) const SizedBox(width: 10),
                            Expanded(
                              child: (rowStart + c < hotCap)
                                  ? _buildHotRankItem(
                                      context,
                                      widget.hotFilms[rowStart + c],
                                      rowStart + c + 1,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
