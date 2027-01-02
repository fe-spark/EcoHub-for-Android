import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../models/film_models.dart';
import '../../utils/app_settings_manager.dart';
import 'danmaku_parallax.dart';
import 'player_danmaku_painter.dart';

/// 弹幕时间轴调度与槽位池引擎：
/// - 预分配固定槽位池（maxSlots = 56），配合 Flow + 单条 RepaintBoundary 缓存实现 GPU 矩阵位移
/// - 单拍限流（_maxSpawnPerTick = 1）配合稳态匀速节拍，避免密集时段 UI 线程同步排版尖刺
class DanmakuEngine extends ChangeNotifier {
  static const int maxSlots = 56;
  static const double _shadowExtent = 2.0;
  static const double _borderExtent = 2.0;
  static const double _rowGap = 2.0;
  static const double _fixedDuration = 4.0;
  static const double _laneGap = 20.0;
  static const double _maxWaitSec = 1.6;
  static const double _catchUpWindow = 2.0;
  static const int _maxPending = 64;
  static const int _maxSpawnPerTick = 1;
  static const double _topPad = 6.0;
  static const double _bottomPad = 10.0;

  late final List<ValueNotifier<DanmakuSlotVisual?>> slotNotifiers;
  final List<int> _freeSlots = [];
  final List<ActiveDanmaku> activeList = [];
  final List<DanmakuComment> _pending = [];
  List<DanmakuComment> _allComments = [];

  double currentVideoTime = 0.0;
  double _lastScrollSpawnTime = -999.0;
  int _nextIndex = 0;
  Size _layoutSize = Size.zero;
  double? _rowHeightCache;
  double _textHeightCache = 0;
  double _lastSpeedSec = AppSettingsManager.instance.danmakuSpeed;
  bool _resizeSeekScheduled = false;
  bool _disposed = false;

  DanmakuEngine() {
    slotNotifiers = List<ValueNotifier<DanmakuSlotVisual?>>.generate(
      maxSlots,
      (_) => ValueNotifier<DanmakuSlotVisual?>(null),
    );
    for (var i = 0; i < maxSlots; i++) {
      _freeSlots.add(i);
    }
  }

  int get pendingCount => _pending.length;
  Size get layoutSize => _layoutSize;

  double get _baseFontSize => AppSettingsManager.instance.danmakuFontSize;
  double get _scrollDurationSec => AppSettingsManager.instance.danmakuSpeed;
  double get _layerOpacity => AppSettingsManager.instance.danmakuOpacity;
  int get _modesMask => AppSettingsManager.instance.danmakuModes;
  double get _scrollAreaRatio => AppSettingsManager.instance.danmakuArea;

  bool get _isLandscape => _layoutSize.width > _layoutSize.height;
  int get _maxActive => _isLandscape ? maxSlots : math.min(32, maxSlots);

  double get _rowHeight {
    final cached = _rowHeightCache;
    if (cached != null) return cached;
    final baseFs = _baseFontSize;
    final measured = DanmakuRenderUtil.measureText('国Ag弹幕', baseFs, border: true);
    _textHeightCache = measured.height;
    final h = (_textHeightCache + 2 * math.max(_shadowExtent, _borderExtent) + _rowGap).ceilToDouble();
    _rowHeightCache = h;
    return h;
  }

  double _estimatedTextHeight(double fontSize) {
    final baseH = _textHeightCache > 0
        ? _textHeightCache
        : (_rowHeight - 2 * math.max(_shadowExtent, _borderExtent) - _rowGap);
    return (baseH * (fontSize / _baseFontSize)).ceilToDouble();
  }

  double _getScrollSpeed() => math.max(60.0, (_layoutSize.width + 160.0) / _scrollDurationSec);

  int get _totalRows {
    final usable = _layoutSize.height - _topPad - _bottomPad;
    return math.max(1, usable ~/ _rowHeight);
  }

  int get _fixedRows => math.max(1, math.min(4, _totalRows ~/ 3));
  double _rowY(int row) => _topPad + row * _rowHeight;
  double get _scrollMaxBottom => _topPad + (_layoutSize.height - _topPad - _bottomPad) * _scrollAreaRatio;

  void requestRepaint() {
    notifyListeners();
  }

  void invalidateLayoutCache() {
    _rowHeightCache = null;
  }

  /// 仅调整透明度时原地更新活跃槽位颜色，无需清屏重排
  void refreshVisualOpacity() {
    final layerOp = _layerOpacity;
    for (final item in activeList) {
      slotNotifiers[item.slotIndex].value = DanmakuRenderUtil.buildVisual(
        text: item.text,
        color: item.color,
        border: item.border,
        fontSize: item.fontSize,
        effectiveAlpha: item.alpha * layerOp,
      );
    }
    requestRepaint();
  }

  void updateSize(Size newSize, {required bool enabled}) {
    final wasZero = _layoutSize == Size.zero;
    final resized = !wasZero &&
        ((_layoutSize.height - newSize.height).abs() >= 2.0 ||
            (_layoutSize.width - newSize.width).abs() >= 2.0);
    if (!wasZero && !resized) return;
    _layoutSize = newSize;
    if (resized && !_resizeSeekScheduled) {
      // 推迟到帧末重排，避免在 LayoutBuilder build 阶段同步修改槽位 ValueNotifier
      _resizeSeekScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _resizeSeekScheduled = false;
        if (_disposed) return;
        seek(currentVideoTime, enabled: enabled);
      });
    }
  }

  void setComments(List<DanmakuComment> list, {required bool enabled}) {
    _allComments = list;
    seek(currentVideoTime, enabled: enabled);
  }

  void clearAll() {
    _releaseAllSlots();
    _pending.clear();
    _nextIndex = 0;
    _lastScrollSpawnTime = -999.0;
    _allComments = [];
    requestRepaint();
  }

  void applySpeedConfig() {
    final nextSec = _scrollDurationSec;
    final prevSec = _lastSpeedSec > 0 ? _lastSpeedSec : nextSec;
    _lastSpeedSec = nextSec;
    if ((nextSec - prevSec).abs() > 0.01) {
      final ratio = prevSec / nextSec;
      for (final item in activeList) {
        if (item.mode == 0 && item.speed > 0) {
          item.speed *= ratio;
          item.remainSec /= ratio;
        }
      }
    }
    requestRepaint();
  }

  int _acquireSlot() {
    if (_freeSlots.isEmpty) return -1;
    // FIFO 队列复用，避免刚释放的槽位在相邻帧立刻重用
    return _freeSlots.removeAt(0);
  }

  void _releaseSlot(int slotIndex) {
    slotNotifiers[slotIndex].value = null;
    _freeSlots.add(slotIndex);
  }

  void _releaseAllSlots() {
    if (activeList.isEmpty) return;
    for (final item in activeList) {
      slotNotifiers[item.slotIndex].value = null;
      _freeSlots.add(item.slotIndex);
    }
    activeList.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _releaseAllSlots();
    for (final n in slotNotifiers) {
      n.dispose();
    }
    super.dispose();
  }

  void seek(double seekTime, {required bool enabled, bool notify = true}) {
    _releaseAllSlots();
    _pending.clear();
    _lastScrollSpawnTime = -999.0;

    if (_allComments.isEmpty) {
      _nextIndex = 0;
      if (notify) requestRepaint();
      return;
    }

    var low = 0;
    var high = _allComments.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_allComments[mid].time < seekTime) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _nextIndex = low;

    if (!enabled || _layoutSize.width <= 0 || _layoutSize.height <= 0) {
      if (notify) requestRepaint();
      return;
    }

    final scrollDur = _scrollDurationSec;
    final minTime = seekTime - scrollDur;
    var startIdx = low - 1;
    while (startIdx >= 0 && _allComments[startIdx].time >= minTime) {
      startIdx--;
    }
    startIdx = math.max(0, startIdx + 1);

    final maxActive = _maxActive;
    for (var i = startIdx; i < low; i++) {
      if (activeList.length >= maxActive || _freeSlots.isEmpty) break;
      final c = _allComments[i];
      final elapsed = seekTime - c.time;
      if (elapsed < 0 || elapsed >= scrollDur) continue;
      _spawnSingleComment(c, elapsed: elapsed);
    }
    _sortActiveList();
    if (notify) requestRepaint();
  }

  void tick(double dt, double playbackSpeed, {required bool enabled}) {
    final speedFactor = math.max(0.2, playbackSpeed);
    final lastTime = currentVideoTime;
    currentVideoTime += dt * speedFactor;

    // 先推进并回收已离屏槽位，再补充新弹幕，提高槽位利用率
    for (var i = activeList.length - 1; i >= 0; i--) {
      final item = activeList[i];
      var remove = false;
      if (item.mode == 0) {
        item.x -= item.speed * dt * speedFactor;
        remove = item.x + item.width < -10;
      } else {
        item.remainSec -= dt * speedFactor;
        remove = item.remainSec <= 0;
      }
      if (remove) {
        final expired = activeList.removeAt(i);
        _releaseSlot(expired.slotIndex);
      }
    }

    _spawnBetween(lastTime, currentVideoTime, enabled: enabled);
    requestRepaint();
  }

  void _spawnBetween(double fromTime, double toTime, {required bool enabled}) {
    if (!enabled || _layoutSize.width <= 0 || _layoutSize.height <= 0) return;

    final maxActive = _maxActive;
    var spawnedThisTick = 0;
    final full = <int>{};

    double calcMinScrollInterval() {
      // 稳态匀速节拍（Little's Law）：使进场速率 ≈ 离屏速率，消除“塞满-空窗-再塞满”的拥塞震荡
      final steady = _scrollDurationSec / math.max(1, maxActive);
      final activeRatio = activeList.length / math.max(1, maxActive);
      final raw = activeRatio < 0.35 ? steady * 0.65 : steady;
      return math.min(0.45, math.max(0.10, raw));
    }

    bool trySpawn(DanmakuComment c, double elapsed) {
      final mode = _modeOf(c);
      if ((_modesMask & (1 << mode)) == 0) return true;
      final bucket = _bucketOf(c);
      if (mode == 0 && (currentVideoTime - _lastScrollSpawnTime) < calcMinScrollInterval()) {
        return false;
      }
      if (full.contains(bucket) ||
          (mode == 0 && spawnedThisTick >= _maxSpawnPerTick) ||
          activeList.length >= maxActive ||
          _freeSlots.isEmpty) {
        return false;
      }
      // 实时发射的滚动弹幕统一从右沿滑入
      final effectiveElapsed = mode == 0 ? 0.0 : elapsed;
      if (_spawnSingleComment(c, elapsed: effectiveElapsed)) {
        if (mode == 0) {
          spawnedThisTick++;
          _lastScrollSpawnTime = currentVideoTime;
        }
        return true;
      }
      full.add(bucket);
      return false;
    }

    if (_pending.isNotEmpty) {
      final keep = <DanmakuComment>[];
      for (final c in _pending) {
        if (toTime - c.time > _maxWaitSec) continue;
        if (!trySpawn(c, 0.0)) keep.add(c);
      }
      _pending
        ..clear()
        ..addAll(keep);
    }

    while (_nextIndex < _allComments.length) {
      final c = _allComments[_nextIndex];
      if (c.time > toTime) break;
      _nextIndex++;

      if (toTime - c.time > _catchUpWindow) continue;
      if (!trySpawn(c, math.max(0.0, toTime - c.time))) _enqueue(c);
    }
    if (spawnedThisTick > 0) _sortActiveList();
  }

  void _sortActiveList() {
    if (activeList.length > 1) {
      activeList.sort((a, b) {
        if (a.rank != b.rank) return a.rank.compareTo(b.rank);
        return a.fontSize.compareTo(b.fontSize);
      });
    }
  }

  static int _modeOf(DanmakuComment c) => c.mode == 1 ? 1 : (c.mode == 2 ? 2 : 0);

  static int _bucketOf(DanmakuComment c) => _modeOf(c);

  void _enqueue(DanmakuComment c) {
    if (_pending.length >= _maxPending) {
      _pending.removeAt(0);
    }
    if (c.border) {
      _pending.insert(0, c);
    } else {
      _pending.add(c);
    }
  }

  int _pickFixedLane(int mode) {
    final maxFixed = _fixedRows;
    for (var t = 0; t < maxFixed; t++) {
      var busy = false;
      for (final act in activeList) {
        if (act.mode == mode && act.lane == t) {
          busy = true;
          break;
        }
      }
      if (!busy) return t;
    }
    return -1;
  }

  bool _spawnSingleComment(DanmakuComment c, {double elapsed = 0.0}) {
    final mode = _modeOf(c);
    if ((_modesMask & (1 << mode)) == 0) return false;
    if (mode != 0 && elapsed >= _fixedDuration) return false;
    if (_freeSlots.isEmpty) return false;

    final baseFs = _baseFontSize;
    final fontSize = baseFs;
    final layer = mode == 0 ? 0 : 2;
    final baseSpeed = _getScrollSpeed();
    final speed = mode == 0 ? baseSpeed : 0.0;
    final startX = _layoutSize.width - (speed * elapsed);
    final totalRows = _totalRows;
    final rowH = _rowHeight;

    var fixedLane = -1;
    if (mode != 0) {
      fixedLane = _pickFixedLane(mode);
      if (fixedLane < 0) return false;
    }

    double? probeScrollY(double w, double h, double remain) => DanmakuParallax.findScrollY(
          activeItems: activeList,
          startX: startX,
          width: w,
          speed: speed,
          remainSec: remain,
          height: h,
          minTop: _topPad,
          maxBottom: _scrollMaxBottom,
          laneGap: _laneGap,
        );

    // 先以估算尺寸探位，满载时零排版直接返回
    double? scrollY;
    final estWidth = DanmakuRenderUtil.estimateWidth(c.text, fontSize, border: c.border);
    final estHeight = _estimatedTextHeight(fontSize);
    if (mode == 0) {
      if (startX + estWidth < -10) return false;
      scrollY = probeScrollY(estWidth, estHeight, math.max(0.1, (startX + estWidth + 10) / math.max(1.0, speed)));
      if (scrollY == null) return false;
    }

    final measured = DanmakuRenderUtil.measureText(c.text, fontSize, border: c.border);
    final pad = c.border ? 6.0 : 0.0;
    final itemWidth = measured.width + 6.0 + pad * 2;
    // 高亮框包含上下 padding(1.5*2) 与 border(1.2*2) 合计 5.4px
    final itemHeight = measured.height + (c.border ? 5.4 : 0.0);

    if (mode == 0 && startX + itemWidth < -10) return false;

    final remainSec = mode == 0
        ? math.max(0.1, (startX + itemWidth + 10) / math.max(1.0, speed))
        : math.max(0.1, _fixedDuration - elapsed);

    int lane;
    int row;
    double y;

    if (mode == 0) {
      if (itemWidth > estWidth || itemHeight > estHeight) {
        scrollY = probeScrollY(itemWidth, itemHeight, remainSec);
        if (scrollY == null) return false;
      }
      lane = 0;
      row = 0;
      y = scrollY!;
    } else {
      lane = fixedLane;
      row = mode == 1 ? lane : math.max(0, totalRows - 1 - lane);
      y = _rowY(row) + (rowH - itemHeight) / 2;
    }

    final slotIndex = _acquireSlot();
    if (slotIndex < 0) return false;

    final color = DanmakuRenderUtil.parseColor(c.color);
    const alpha = 1.0;
    final rank = DanmakuParallax.layerRank(border: c.border, color: c.color);
    final x = mode == 0 ? startX : math.max(0.0, (_layoutSize.width - itemWidth) / 2);

    slotNotifiers[slotIndex].value = DanmakuRenderUtil.buildVisual(
      text: c.text,
      color: color,
      border: c.border,
      fontSize: fontSize,
      effectiveAlpha: alpha * _layerOpacity,
    );

    activeList.add(ActiveDanmaku(
      slotIndex: slotIndex,
      text: c.text,
      color: color,
      border: c.border,
      mode: mode,
      time: c.time,
      lane: lane,
      layer: layer,
      row: row,
      rowSpan: 1,
      fontSize: fontSize,
      alpha: alpha,
      rank: rank,
      width: itemWidth,
      height: itemHeight,
      x: x,
      y: y,
      speed: speed,
      remainSec: remainSec,
    ));
    return true;
  }
}
