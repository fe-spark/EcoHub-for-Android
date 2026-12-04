import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../utils/favorite_manager.dart';
import '../../utils/format_util.dart';
import '../film_detail_dialog.dart';

/// 播放页影片详情头部，对齐 OHOS `FilmDetailHeader`
class FilmDetailHeader extends StatefulWidget {
  final String filmId;
  final String picture;
  final String name;
  final String subTitle;
  final String actor;
  final String plot;
  final String sourceName;
  final MovieDescriptor? descriptor;
  final double rightInset;
  final bool canDanmaku;
  final bool danmakuEnabled;
  final bool canCast;
  final bool isCasting;
  final VoidCallback? onToggleDanmaku;
  final VoidCallback? onCast;

  const FilmDetailHeader({
    super.key,
    required this.filmId,
    this.picture = '',
    required this.name,
    this.subTitle = '',
    this.actor = '',
    this.plot = '',
    this.sourceName = '',
    this.descriptor,
    this.rightInset = 0,
    this.canDanmaku = false,
    this.danmakuEnabled = true,
    this.canCast = false,
    this.isCasting = false,
    this.onToggleDanmaku,
    this.onCast,
  });

  @override
  State<FilmDetailHeader> createState() => _FilmDetailHeaderState();
}

class _FilmDetailHeaderState extends State<FilmDetailHeader> {
  bool _isFav = false;

  @override
  void initState() {
    super.initState();
    FavoriteManager.onFavoriteChange(_syncFav);
    _syncFav();
  }

  @override
  void didUpdateWidget(covariant FilmDetailHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filmId != widget.filmId) {
      _syncFav();
    }
  }

  @override
  void dispose() {
    FavoriteManager.offFavoriteChange(_syncFav);
    super.dispose();
  }

  Future<void> _syncFav() async {
    final id = widget.filmId;
    if (id.isEmpty) {
      if (mounted) setState(() => _isFav = false);
      return;
    }
    final fav = await FavoriteManager.isFavorite(id);
    if (mounted && widget.filmId == id) {
      setState(() => _isFav = fav);
    }
  }

  String _scoreText() {
    final s = widget.descriptor?.dbScore.trim() ?? '';
    if (s.isEmpty || s == '0' || s == '0.0') return '';
    return s;
  }

  String _cleanPlot() {
    final raw = widget.plot.isNotEmpty
        ? widget.plot
        : (widget.descriptor?.content.isNotEmpty == true
            ? widget.descriptor!.content
            : (widget.descriptor?.blurb ?? ''));
    return FormatUtil.cleanPlot(raw);
  }

  List<String> _metaTags() {
    final tags = <String>[];
    final year = widget.descriptor?.year.trim() ?? '';
    if (year.isNotEmpty) tags.add(year);
    final area = widget.descriptor?.area.trim() ?? '';
    if (area.isNotEmpty && !tags.contains(area)) tags.add(area);
    final cat = (widget.descriptor?.classTag.isNotEmpty == true)
        ? widget.descriptor!.classTag
        : (widget.descriptor?.cName ?? '');
    if (cat.trim().isNotEmpty) {
      for (final part in cat.trim().split(RegExp(r'[,/，\s]+'))) {
        final p = part.trim();
        if (p.isNotEmpty && !tags.contains(p) && tags.length < 5) tags.add(p);
      }
    }
    final lang = widget.descriptor?.language.trim() ?? '';
    if (lang.isNotEmpty && !tags.contains(lang) && tags.length < 5) tags.add(lang);
    return tags;
  }

  String _directorText() {
    final raw = widget.descriptor?.director.trim() ?? '';
    if (raw.isEmpty) return '';
    return raw.replaceAll(RegExp(r'\s*[，,、]\s*'), ' / ');
  }

  String _actorText() {
    final raw = (widget.descriptor?.actor.isNotEmpty == true)
        ? widget.descriptor!.actor.trim()
        : widget.actor.trim();
    if (raw.isEmpty) return '';
    return raw.replaceAll(RegExp(r'\s*[，,、]\s*'), ' / ');
  }

  String _summaryPreview() {
    final plot = _cleanPlot();
    if (plot.isNotEmpty) return plot.replaceAll(RegExp(r'\s+'), ' ').trim();
    final actor = _actorText();
    if (actor.isNotEmpty) return '主演：$actor';
    final director = _directorText();
    if (director.isNotEmpty) return '导演：$director';
    return '';
  }

  Future<void> _toggleFavorite() async {
    if (widget.filmId.isEmpty || widget.name.isEmpty) return;
    final desc = widget.descriptor;
    final next = await FavoriteManager.toggle(FavoriteItem(
      id: widget.filmId,
      name: widget.name,
      picture: widget.picture,
      cName: desc?.cName ?? '',
      remarks: desc?.remarks ?? '',
      year: desc?.year ?? '',
      area: desc?.area ?? '',
      subTitle: widget.subTitle,
      actor: widget.actor,
      director: desc?.director ?? '',
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
    if (!mounted) return;
    setState(() => _isFav = next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(next ? '已加入收藏' : '已取消收藏')),
    );
  }

  void _openDialog() {
    FilmDetailDialog.show(
      context,
      name: widget.name,
      scoreText: _scoreText(),
      sourceName: widget.sourceName,
      tags: _metaTags(),
      director: _directorText(),
      actor: _actorText(),
      plot: _cleanPlot(),
    );
  }

  Widget _buildActionItem({
    required IconData icon,
    required String label,
    required bool active,
    required bool enabled,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: InkWell(
            onTap: enabled ? onTap : null,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              decoration: BoxDecoration(
                color: active ? AppTheme.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: active
                    ? Border.all(width: 0.5, color: const Color(0x59FA8C16))
                    : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: active ? AppTheme.accent : AppTheme.textPrimary,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.bold : FontWeight.normal,
                      color: active ? AppTheme.accent : AppTheme.textSecondary,
                    ),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final score = _scoreText();
    final tags = _metaTags();
    final preview = _summaryPreview();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. 片名与详情入口行
        Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 12 + widget.rightInset, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  widget.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                    height: 24 / 18,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                onTap: _openDialog,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 2, 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (score.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.accentSoft,
                            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('★', style: TextStyle(fontSize: 10, color: AppTheme.accent)),
                              const SizedBox(width: 2),
                              Text(
                                '$score分',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Text(
                        '详情',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppTheme.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // 2. 元数据标签胶囊行
        if (tags.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(12, 2, 12 + widget.rightInset, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags.map((tag) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.bgCard,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(width: 0.5, color: AppTheme.border),
                  ),
                  child: Text(
                    tag,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

        // 3. 剧情简介预览
        if (preview.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(12, 2, 12 + widget.rightInset, 10),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openDialog,
              child: Text(
                preview,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 20 / 13,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

        // 4. 快捷操作卡片（弹幕、收藏、投屏）
        Padding(
          padding: EdgeInsets.fromLTRB(12, 2, 12 + widget.rightInset, 12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.bgCard,
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              border: Border.all(width: 0.5, color: AppTheme.border),
            ),
            child: Row(
              children: [
                if (widget.canDanmaku)
                  _buildActionItem(
                    icon: Icons.subtitles_outlined,
                    label: '弹幕',
                    active: widget.danmakuEnabled,
                    enabled: true,
                    onTap: widget.onToggleDanmaku,
                  ),
                _buildActionItem(
                  icon: _isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  label: _isFav ? '已收藏' : '收藏',
                  active: _isFav,
                  enabled: true,
                  onTap: _toggleFavorite,
                ),
                _buildActionItem(
                  icon: Icons.cast_rounded,
                  label: widget.isCasting ? '投屏中' : '投屏',
                  active: widget.isCasting,
                  enabled: widget.canCast,
                  onTap: widget.onCast,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
