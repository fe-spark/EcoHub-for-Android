import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'danmaku_parallax.dart';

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

/// 单个弹幕槽位的不可变视觉快照，仅在槽位分配新弹幕或透明度调整时更新
class DanmakuSlotVisual {
  final String text;
  final Color color;
  final Color shadowColor;
  final bool border;
  final double fontSize;
  final double alpha;

  const DanmakuSlotVisual({
    required this.text,
    required this.color,
    required this.shadowColor,
    required this.border,
    required this.fontSize,
    required this.alpha,
  });
}

class ActiveDanmaku implements DanmakuParallaxTarget {
  final int slotIndex;
  final String text;
  final Color color;
  final bool border;
  @override
  final int mode; // 0: 滚动, 1: 顶部固定, 2: 底部固定
  final double time;
  final int lane; // 滚动：视差层号；固定：固定行序号
  @override
  final int layer; // 视差景深层 0..3
  final int row; // 固定弹幕行序号
  final int rowSpan;
  final double fontSize;
  final double alpha;
  final int rank; // 绘制层序：白色(0) < 彩色(1) < 高亮框(2)
  @override
  final double width;
  @override
  final double height;
  @override
  double x;
  @override
  double y;
  @override
  double speed;
  @override
  double remainSec;

  ActiveDanmaku({
    required this.slotIndex,
    required this.text,
    required this.color,
    required this.border,
    required this.mode,
    required this.time,
    required this.lane,
    required this.layer,
    required this.row,
    required this.rowSpan,
    required this.fontSize,
    required this.alpha,
    required this.rank,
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

  static Color shadowColorFor(Color color) {
    return color.computeLuminance() < 0.18
        ? const Color(0xCCFFFFFF)
        : const Color(0xBF000000);
  }

  /// 快速估算文本宽度（供轨道试探前置过滤，避免轨道已满时无谓触发 TextPainter.layout）
  static double estimateWidth(String text, double fontSize, {required bool border}) {
    var w = 0.0;
    for (var i = 0; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      w += code > 255 ? fontSize * 1.05 : fontSize * 0.62;
    }
    final pad = border ? 6.0 : 0.0;
    return w + 8.0 + pad * 2;
  }

  /// 仅用于进场瞬间一次性测量精确文本宽高，用完立即 dispose，不驻留到每帧绘制
  static Size measureText(String text, double fontSize, {required bool border}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: border ? FontWeight.w800 : FontWeight.w600,
          height: 1.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final size = Size(tp.width, tp.height);
    tp.dispose();
    return size;
  }

  static DanmakuSlotVisual buildVisual({
    required String text,
    required Color color,
    required bool border,
    required double fontSize,
    required double effectiveAlpha,
  }) {
    final baseShadow = shadowColorFor(color);
    return DanmakuSlotVisual(
      text: text,
      color: color.withValues(alpha: color.a * effectiveAlpha),
      shadowColor: baseShadow.withValues(alpha: baseShadow.a * effectiveAlpha),
      border: border,
      fontSize: fontSize,
      alpha: effectiveAlpha,
    );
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

/// 单个弹幕槽位组件：各自包裹独立小尺寸 RepaintBoundary 纹理缓存，
/// 仅在分配到新弹幕时重建并光栅化一次，飞行期间只由 Flow 修改 GPU 矩阵位移
class DanmakuSlotChip extends StatelessWidget {
  final ValueNotifier<DanmakuSlotVisual?> notifier;

  const DanmakuSlotChip({super.key, required this.notifier});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ValueListenableBuilder<DanmakuSlotVisual?>(
        valueListenable: notifier,
        builder: (context, visual, _) {
          if (visual == null) {
            return const SizedBox.shrink();
          }
          final textWidget = Text(
            visual.text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: TextStyle(
              fontSize: visual.fontSize,
              fontWeight: visual.border ? FontWeight.w800 : FontWeight.w600,
              color: visual.color,
              height: 1.2,
              shadows: [
                Shadow(color: visual.shadowColor, offset: const Offset(1.0, 1.0)),
              ],
            ),
          );
          if (!visual.border) {
            return textWidget;
          }
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 1.5),
            decoration: BoxDecoration(
              color: Color.fromRGBO(0, 0, 0, 0.25 * visual.alpha),
              borderRadius: BorderRadius.circular(99.0),
              border: Border.all(
                color: visual.color.withValues(alpha: math.min(1.0, 0.95 * visual.alpha)),
                width: 1.2,
              ),
            ),
            child: textWidget,
          );
        },
      ),
    );
  }
}

/// GPU 硬件矩阵位移委托：每帧仅对活跃槽位下发整像素 Matrix4 平移，
/// 零全屏离屏 RenderPass、零每帧文字重排与字形重建
class DanmakuFlowDelegate extends FlowDelegate {
  final List<ActiveDanmaku> activeList;
  final int Function() getModesMask;

  DanmakuFlowDelegate({
    required this.activeList,
    required this.getModesMask,
    required super.repaint,
  });

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    return BoxConstraints.loose(Size(double.infinity, constraints.maxHeight));
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    if (activeList.isEmpty) return;
    final modesMask = getModesMask();
    final maxH = context.size.height;
    for (var i = 0; i < activeList.length; i++) {
      final item = activeList[i];
      if ((modesMask & (1 << item.mode)) == 0) continue;
      if (item.y + item.height > maxH) continue;
      context.paintChild(
        item.slotIndex,
        transform: Matrix4.translationValues(
          item.x.roundToDouble(),
          item.y.roundToDouble(),
          0.0,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant DanmakuFlowDelegate oldDelegate) =>
      !identical(activeList, oldDelegate.activeList);
}
