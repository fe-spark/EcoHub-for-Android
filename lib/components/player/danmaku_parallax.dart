import 'dart:math' as math;

/// 移动端弹幕视差排版模型，对齐 Web 端 `danmakuParallax.ts` / `danmakuPlacement.ts`：
/// - 四档字号比例错落分布（同一句弹幕永远落在同一档）
/// - 近快远慢、近实远虚、垂直微错位、同层防重叠而跨层自由交错
const List<double> _danmakuSizeScales = [0.88, 0.88, 0.88, 1.0, 1.0, 1.0, 1.1, 1.2];
const List<double> _layerOffsetFactors = [0.0, 0.38, 0.2, 0.55];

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
  static double fontScaleForText(String text) {
    var h = 0;
    for (var i = 0; i < text.length; i++) {
      h = ((h * 31) + text.codeUnitAt(i)) & 0xFFFFFFFF;
    }
    return _danmakuSizeScales[h % _danmakuSizeScales.length];
  }

  static double normalizeFontScale(double? fontScale) {
    final s = fontScale ?? 1.0;
    return s.isFinite && s > 0 ? s : 1.0;
  }

  static int depthLayer(double? fontScale) {
    final s = normalizeFontScale(fontScale);
    if (s < 0.94) return 0;
    if (s < 1.05) return 1;
    if (s < 1.15) return 2;
    return 3;
  }

  /// 近快远慢：大字前景敏捷、小字远景从容
  static double speedFactor(double? fontScale) {
    final s = normalizeFontScale(fontScale);
    return math.min(1.42, math.max(0.78, 0.32 + s * 0.72));
  }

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

  /// 近实远虚：远景白色小字适度降透明度退作氛围层
  static double depthAlpha({required bool border, String? color, double? fontScale}) {
    if (border) return 1.0;
    final layer = depthLayer(fontScale);
    if (isColored(color)) {
      return layer == 0 ? 0.92 : 1.0;
    }
    switch (layer) {
      case 0:
        return 0.68;
      case 1:
        return 0.82;
      case 2:
        return 0.94;
      default:
        return 1.0;
    }
  }

  /// 各视差平面在垂直方向错位，打破单一水平网格感
  static double layerOffset(int layer, double baseFontSize) {
    final factor = (layer >= 0 && layer < _layerOffsetFactors.length) ? _layerOffsetFactors[layer] : 0.0;
    return (math.max(0.0, baseFontSize) * factor).roundToDouble();
  }

  /// 为滚动弹幕寻找可用 Y 坐标（按视差同层防重叠+防追尾，跨层可交错掠过；同时避开固定弹幕）
  static double? findScrollY({
    required Iterable<DanmakuParallaxTarget> activeItems,
    required int layer,
    required double startX,
    required double width,
    required double speed,
    required double remainSec,
    required double height,
    required double minTop,
    required double maxBottom,
    required double baseFontSize,
    required double laneGap,
  }) {
    if (height <= 0 || maxBottom - minTop < height) return null;
    final offset = layerOffset(layer, baseFontSize);
    final startTop = minTop + offset + height <= maxBottom + 0.5 ? minTop + offset : minTop;
    final gap = math.max(2, (height * 0.16).round()).toDouble();

    final peers = <DanmakuParallaxTarget>[];
    for (final item in activeItems) {
      if (item.y > maxBottom) continue;
      if (item.mode == 0 && item.layer != layer) continue;
      peers.add(item);
    }
    peers.sort((a, b) => a.y.compareTo(b.y));

    var cursorTop = startTop;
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
          if (startX >= itemRight + laneGap) {
            if (speed > item.speed) {
              final gapRight = startX - itemRight - laneGap;
              if (gapRight <= 0 || gapRight / (speed - item.speed) <= item.remainSec) {
                canFit = false;
              }
            }
          } else if (item.x >= newRight + laneGap) {
            if (item.speed > speed) {
              final gapLeft = item.x - newRight - laneGap;
              if (gapLeft <= 0 || gapLeft / (item.speed - speed) <= remainSec) {
                canFit = false;
              }
            }
          } else {
            canFit = false;
          }
        }
      }

      if (!hasOverlap || canFit) return cursorTop;
      final nextTop = lowestBottom + gap;
      cursorTop = nextTop > cursorTop ? nextTop : cursorTop + math.max(height + gap, 1.0);
    }
    return null;
  }
}
