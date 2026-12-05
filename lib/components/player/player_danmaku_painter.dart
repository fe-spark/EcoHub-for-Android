import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/film_models.dart';

/// 在屏弹幕统计（测试与调试用）
class DanmakuLayerStats {
  final int scroll;
  final int top;
  final int bottom;
  final int highlighted;
  final int pending;
  final int colored;
  /// 同类弹幕之间是否有两条文字矩形相互重叠（上下或左右）
  final bool hasOverlap;
  /// 在屏滚动弹幕的最小 / 最大左边 x（相对弹幕层，即播放器容器），没有滚动弹幕时为 null
  final double? minScrollX;
  final double? maxScrollX;

  const DanmakuLayerStats({
    required this.scroll,
    required this.top,
    required this.bottom,
    required this.highlighted,
    required this.pending,
    required this.colored,
    required this.hasOverlap,
    this.minScrollX,
    this.maxScrollX,
  });
}

class ActiveDanmaku {
  final TextPainter painter;
  final Color color;
  final bool border;
  final int mode; // 0: 滚动, 1: 顶部固定, 2: 底部固定
  final double time;
  final int lane; // 滚动：layer * 100 + row；固定：固定行序号
  final int row; // 在统一行网格里的起始行
  final int rowSpan; // 占几行（第二层滚动弹幕跨两行）
  final double width;
  final double height;
  double x;
  double y;
  final double speed;
  double remainSec;

  ActiveDanmaku({
    required this.painter,
    required this.color,
    required this.border,
    required this.mode,
    required this.time,
    required this.lane,
    required this.row,
    required this.rowSpan,
    required this.width,
    required this.height,
    required this.x,
    required this.y,
    required this.speed,
    required this.remainSec,
  });
}

class DanmakuRenderUtil {
  static Color parseColor(String raw) {
    var hex = raw.replaceAll('#', '').trim();
    if (hex.length == 6) {
      hex = 'FF$hex';
    } else if (hex.length == 8) {
      hex = 'FF${hex.substring(2)}';
    } else {
      return Colors.white;
    }
    final val = int.tryParse(hex, radix: 16);
    return val != null ? Color(val) : Colors.white;
  }

  static TextPainter buildTextPainter(DanmakuComment c, Color color, double fontSize) {
    final isDark = color.computeLuminance() < 0.18;
    final shadowColor = isDark ? const Color(0xCCFFFFFF) : const Color(0xB3000000);
    return TextPainter(
      text: TextSpan(
        text: c.text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: c.border ? FontWeight.w800 : FontWeight.w600,
          color: color,
          shadows: [
            Shadow(color: shadowColor, offset: const Offset(1.0, 1.0), blurRadius: 2.0),
            Shadow(color: shadowColor, offset: const Offset(-1.0, -1.0), blurRadius: 2.0),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  static DanmakuLayerStats computeStats(List<ActiveDanmaku> activeList, int pendingCount) {
    var scroll = 0, top = 0, bottom = 0, highlighted = 0, colored = 0;
    var overlap = false;
    double? minX;
    double? maxX;
    for (var i = 0; i < activeList.length; i++) {
      final a = activeList[i];
      if (a.mode == 0) {
        scroll++;
        minX = minX == null ? a.x : math.min(minX, a.x);
        maxX = maxX == null ? a.x : math.max(maxX, a.x);
      } else if (a.mode == 1) {
        top++;
      } else {
        bottom++;
      }
      if (a.border) highlighted++;
      if (a.color.toARGB32() != 0xFFFFFFFF) colored++;
      for (var j = i + 1; j < activeList.length; j++) {
        final b = activeList[j];
        if (a.mode != b.mode) continue;
        final vertical = a.y < b.y + b.height && b.y < a.y + a.height;
        final horizontal = a.x < b.x + b.width && b.x < a.x + a.width;
        if (vertical && horizontal) overlap = true;
      }
    }
    return DanmakuLayerStats(
      scroll: scroll,
      top: top,
      bottom: bottom,
      highlighted: highlighted,
      pending: pendingCount,
      colored: colored,
      hasOverlap: overlap,
      minScrollX: minX,
      maxScrollX: maxX,
    );
  }
}

class DanmakuPainter extends CustomPainter {
  final List<ActiveDanmaku> danmakuList;

  DanmakuPainter({required this.danmakuList});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    Paint? borderPaint;
    Paint? fillPaint;
    for (final item in danmakuList) {
      if (item.y + item.height > size.height) continue;
      if (item.border) {
        borderPaint ??= Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        fillPaint ??= Paint()..color = const Color(0x40000000);
        borderPaint.color = item.color.withValues(alpha: 0.95);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(item.x, item.y - 1.5, item.width - 2.0, item.height + 3.0),
          Radius.circular((item.height + 3.0) / 2),
        );
        canvas.drawRRect(rect, fillPaint);
        canvas.drawRRect(rect, borderPaint);
        item.painter.paint(canvas, Offset(item.x + 6.0, item.y));
      } else {
        item.painter.paint(canvas, Offset(item.x, item.y));
      }
    }
  }

  @override
  bool shouldRepaint(covariant DanmakuPainter oldDelegate) =>
      danmakuList.isNotEmpty || oldDelegate.danmakuList.isNotEmpty;
}
