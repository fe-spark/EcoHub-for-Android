import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../models/film_models.dart';

/// 首页片库分类快捷导航胶囊条
class HomeCategoryCapsules extends StatelessWidget {
  final List<HomeSection> sections;
  final bool wide;
  final double leftInset;
  final double rightInset;
  final ValueChanged<int> onSelect;

  const HomeCategoryCapsules({
    super.key,
    required this.sections,
    required this.wide,
    required this.leftInset,
    required this.rightInset,
    required this.onSelect,
  });

  static const _iconSize = 17.0, _tagHeight = 32.0, _glyphSize = 10.0, _labelSize = 13.0;
  static const _iconBg = Color(0x1FFA8C16), _iconBorder = Color(0x47FA8C16);
  static const _chipBg = Color(0x0DFFFFFF), _chipBorder = Color(0x1AFFFFFF);

  String _categoryGlyph(String name) {
    final text = name.trim();
    if (text.isEmpty) return '';
    return String.fromCharCodes(text.runes.take(1));
  }

  @override
  Widget build(BuildContext context) {
    if (sections.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: wide ? 14 : AppTheme.spaceLg),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(
          left: AppTheme.spaceLg + leftInset,
          right: AppTheme.spaceLg + rightInset,
        ),
        child: Row(
          children: sections.map((section) {
            final glyph = _categoryGlyph(section.nav.name);
            return Padding(
              padding: EdgeInsets.only(right: wide ? 8 : AppTheme.spaceSm),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => onSelect(section.nav.id),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  child: Container(
                    height: wide ? 35 : _tagHeight,
                    padding: EdgeInsets.only(
                      left: wide ? 8 : (AppTheme.spaceSm - 2),
                      right: wide ? 13 : (AppTheme.spaceMd - 1),
                    ),
                    decoration: BoxDecoration(
                      color: wide ? const Color(0x0FFFFFFF) : _chipBg,
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        width: 0.8,
                        color: wide ? const Color(0x1FFFFFFF) : _chipBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (glyph.isNotEmpty) ...[
                          Container(
                            width: wide ? 19 : _iconSize,
                            height: wide ? 19 : _iconSize,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: wide ? const Color(0x24FA8C16) : _iconBg,
                              borderRadius: BorderRadius.circular(wide ? 9.5 : _iconSize / 2),
                              border: Border.all(
                                width: wide ? 0.7 : 0.6,
                                color: wide ? const Color(0x52FA8C16) : _iconBorder,
                              ),
                            ),
                            child: Text(
                              glyph,
                              style: TextStyle(
                                fontFamily: AppTheme.calligraphyFont,
                                fontSize: wide ? 11 : _glyphSize,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.accent,
                                height: 1,
                              ),
                            ),
                          ),
                          SizedBox(width: wide ? 6 : (AppTheme.spaceSm - 2)),
                        ],
                        Text(
                          section.nav.name,
                          style: TextStyle(
                            fontSize: wide ? 13.5 : _labelSize,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
