import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';
import '../utils/format_util.dart';
import '../utils/nav_util.dart';
import '../utils/server_config_manager.dart';

class RankedChartEntry {
  final MovieBasicInfo film;
  final int rank;

  const RankedChartEntry(this.film, this.rank);
}

const Color _goldText = Color(0xFFFFD666);
const Color _silverColor = Color(0xFFCBD5E1);
const Color _bronzeText = Color(0xFFFDBA74);
const Color _scoreGold = Color(0xFFFFC53D);

Color _podiumTextColor(int rank) {
  if (rank == 1) return const Color(0xFF1A1200);
  if (rank == 2) return _silverColor;
  return _bronzeText;
}

Color _podiumBorderColor(int rank) {
  if (rank == 1) return const Color(0x6BFAAD14);
  if (rank == 2) return const Color(0x47CBD5E1);
  return const Color(0x4DD97745);
}

Color _podiumBgColor(int rank) {
  if (rank == 1) return _goldText;
  if (rank == 2) return const Color(0x1ACBD5E1);
  return const Color(0x1FD97745);
}

String _initialChar(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '影';
  return String.fromCharCodes(trimmed.runes.take(1)).toUpperCase();
}

String _metaLabel(MovieBasicInfo film, String fallback) {
  final text = FormatUtil.joinMeta([film.year, film.area, film.cName]);
  return text.isNotEmpty ? text : fallback;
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

class _ChartPosterBox extends StatelessWidget {
  final MovieBasicInfo film;
  final double width;
  final double height;
  final double radius;
  final double fallbackFontSize;

  const _ChartPosterBox({
    required this.film,
    required this.width,
    required this.height,
    required this.radius,
    required this.fallbackFontSize,
  });

  @override
  Widget build(BuildContext context) {
    final url = ServerConfigManager.instance.resolveMediaUrl(FormatUtil.poster(film));
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0x0FFFFFFF),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0x1AFFFFFF), width: 0.6),
      ),
      child: url.isEmpty
          ? Center(
              child: Text(
                _initialChar(film.name),
                style: TextStyle(
                  fontSize: fallbackFontSize,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xCCFFFFFF),
                ),
              ),
            )
          : CachedNetworkImage(
              imageUrl: url,
              httpHeaders: FormatUtil.imageHeaders(url),
              fit: BoxFit.cover,
              placeholder: (_, _) => const ColoredBox(color: Color(0x0AFFFFFF)),
              errorWidget: (_, _, _) => Center(
                child: Text(
                  _initialChar(film.name),
                  style: TextStyle(
                    fontSize: fallbackFontSize,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xCCFFFFFF),
                  ),
                ),
              ),
            ),
    );
  }
}

/// 榜单第一名焦点主卡（移动端全宽突出展示）
class ChartHeroTopCard extends StatelessWidget {
  final RankedChartEntry entry;
  final String fallbackMeta;

  const ChartHeroTopCard({
    super.key,
    required this.entry,
    required this.fallbackMeta,
  });

  @override
  Widget build(BuildContext context) {
    final film = entry.film;
    final rank = entry.rank;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => _openFilm(context, film),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x29FAAD14), Color(0xF5161822), Color(0xFA12131B)],
              stops: [0.0, 0.68, 1.0],
            ),
            border: Border.all(color: _podiumBorderColor(rank), width: 0.8),
          ),
          child: Stack(
            children: [
              Positioned(
                right: 10,
                bottom: -10,
                child: IgnorePointer(
                  child: Text(
                    '$rank',
                    style: const TextStyle(
                      fontSize: 72,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      height: 0.9,
                      color: Color(0x1AFAAD14),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    _ChartPosterBox(film: film, width: 80, height: 110, radius: 10, fallbackFontSize: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: _goldText,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'TOP $rank',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF1A1200),
                                  ),
                                ),
                              ),
                              if (film.doubanScore.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0x24FAAD14),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0x5CFAAD14), width: 0.6),
                                  ),
                                  child: Text(
                                    '★ ${film.doubanScore}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: _scoreGold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            film.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _metaLabel(film, fallbackMeta),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                          if (FormatUtil.remarks(film.remarks).isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: const Color(0x14FFFFFF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                FormatUtil.remarks(film.remarks),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: Color(0xC7FFFFFF)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 榜单领奖台次卡（移动端第 2/3 名及宽屏 Top 3 并排使用）
class ChartPodiumCard extends StatelessWidget {
  final RankedChartEntry entry;
  final String fallbackMeta;
  final bool compact;

  const ChartPodiumCard({
    super.key,
    required this.entry,
    required this.fallbackMeta,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final film = entry.film;
    final rank = entry.rank;
    return Material(
      color: rank == 1 ? const Color(0x14FAAD14) : const Color(0x0BFFFFFF),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => _openFilm(context, film),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: EdgeInsets.all(compact ? 9 : 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _podiumBorderColor(rank), width: 0.7),
          ),
          child: Row(
            children: [
              _ChartPosterBox(
                film: film,
                width: compact ? 52 : 66,
                height: compact ? 72 : 92,
                radius: 8,
                fallbackFontSize: compact ? 16 : 19,
              ),
              SizedBox(width: compact ? 9 : 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _podiumBgColor(rank),
                            borderRadius: BorderRadius.circular(999),
                            border: rank == 1 ? null : Border.all(color: _podiumBorderColor(rank), width: 0.6),
                          ),
                          child: Text(
                            'TOP $rank',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: _podiumTextColor(rank),
                            ),
                          ),
                        ),
                        if (film.doubanScore.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '★ ${film.doubanScore}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: _scoreGold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      film.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 14,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _metaLabel(film, fallbackMeta),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    if (!compact && FormatUtil.remarks(film.remarks).isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        FormatUtil.remarks(film.remarks),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 第 4 名及以后的紧凑统一榜单行
class ChartCompactRankRow extends StatelessWidget {
  final RankedChartEntry entry;
  final String fallbackMeta;

  const ChartCompactRankRow({
    super.key,
    required this.entry,
    required this.fallbackMeta,
  });

  @override
  Widget build(BuildContext context) {
    final film = entry.film;
    final rank = entry.rank;
    return Material(
      color: const Color(0x09FFFFFF),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: () => _openFilm(context, film),
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 7, 12, 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const Color(0x14FFFFFF), width: 0.6),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _ChartPosterBox(film: film, width: 44, height: 60, radius: 7, fallbackFontSize: 15),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      film.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (film.doubanScore.isNotEmpty) ...[
                          Text(
                            '★ ${film.doubanScore}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _scoreGold,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            _metaLabel(film, fallbackMeta),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                    if (FormatUtil.remarks(film.remarks).isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        FormatUtil.remarks(film.remarks),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
