import 'dart:math' as math;

/// 移动端单层弹幕排版模型：
/// - 统一字号、统一滚动速度、统一透明度
/// - 从上往下规整排布，严格防重叠与防追尾
class DanmakuParallaxTarget {
  final int mode;
  final int layer;
  final double x;
  final double y;
  final double width;
  final double height;
  final double speed;
  final double remainSec;

  const DanmakuParallaxTarget({
    required this.mode,
    required this.layer,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.speed,
    required this.remainSec,
  });
}

class DanmakuParallax {
  static bool isColored(String? rawColor) {
    final c = (rawColor ?? '').trim().toLowerCase();
    if (c.isEmpty) return false;
    return c != '#ffffff' && c != '#fff' && c != '#ffffffff' && c != 'white';
  }

  /// 绘制层级权重：白色(0) < 彩色(1) < 高亮框(2)
  static int layerRank({required bool border, String? color}) {
    if (border) return 2;
    return isColored(color) ? 1 : 0;
  }

  /// 为滚动弹幕寻找可用 Y 坐标（单层严格防重叠+防追尾，同时避开固定弹幕）
  static double? findScrollY({
    required Iterable<DanmakuParallaxTarget> activeItems,
    required double startX,
    required double width,
    required double speed,
    required double remainSec,
    required double height,
    required double minTop,
    required double maxBottom,
    required double laneGap,
  }) {
    if (height <= 0 || maxBottom - minTop < height) return null;
    final gap = math.max(2, (height * 0.16).round()).toDouble();
    final rowStep = math.max(height + gap, 1.0);

    final peers = <DanmakuParallaxTarget>[];
    for (final item in activeItems) {
      if (item.y > maxBottom) continue;
      peers.add(item);
    }
    peers.sort((a, b) => a.y.compareTo(b.y));

    var cursorTop = minTop;
    while (cursorTop + height <= maxBottom + 0.5) {
      var hasOverlap = false;
      var canFit = true;
      var lowestBottom = cursorTop;

      for (final item in peers) {
        if (item.y >= cursorTop + height + gap - 0.5) break;
        if (item.y + item.height + gap <= cursorTop + 0.5) continue;
        hasOverlap = true;
        if (item.y + item.height > lowestBottom) lowestBottom = item.y + item.height;
        if (item.mode != 0) {
          canFit = false;
        } else if (canFit) {
          final itemRight = item.x + item.width;
          final newRight = startX + width;
          if (startX < itemRight + laneGap && item.x < newRight + laneGap) {
            canFit = false;
          }
        }
      }

      if (!hasOverlap || canFit) return cursorTop;
      final nextTop = lowestBottom + gap;
      cursorTop = nextTop > cursorTop ? nextTop : cursorTop + rowStep;
    }
    return null;
  }
}
