import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../api/film_api.dart';
import '../../models/film_models.dart';
import '../../services/server_compat.dart';
import '../../utils/app_settings_manager.dart';
import '../../utils/danmaku_selection_manager.dart';
import 'danmaku_parallax.dart';
import 'danmaku_status.dart';
import 'player_danmaku_painter.dart';

export 'player_danmaku_painter.dart' show DanmakuLayerStats;

/// 弹幕渲染层组件，对齐 Web 端 `danmakuParallax.ts` 与鸿蒙端 `PlayerDanmakuLayer.ets`：
/// - 四档错落字号 + 近快远慢视差速度 + 近实远虚透明度 + 垂直微错位
/// - 滚动弹幕同视差层内防重叠与防追尾，跨层自由交错并按景深排序绘制（保密度且有层次）
/// - 顶部/底部固定弹幕居中占行，滚动弹幕避开在屏固定弹幕
class PlayerDanmakuLayer extends StatefulWidget {
  final String filmId;
  final int episode;
  final String filmTitle;
  final double currentTime;
  final bool isPlaying;
  final bool isBuffering;
  final double playbackSpeed;
  final bool enabled;
  final int reloadToken;

  /// 弹幕加载状态变化（加载中 / 装载完成 / 失败），由控制条显示，不画在视频上
  final ValueChanged<DanmakuStatus>? onStatus;

  /// 完整弹幕状态快照变化（包含服务端 meta、候选列表及手动选片标记）
  final ValueChanged<DanmakuLoadState>? onLoadState;

  /// 仅测试用：直接注入弹幕列表，跳过网络请求
  @visibleForTesting
  final List<DanmakuComment>? debugComments;

  /// 仅测试用：每帧回报在屏弹幕统计
  @visibleForTesting
  final void Function(DanmakuLayerStats stats)? debugOnFrame;

  const PlayerDanmakuLayer({
    super.key,
    required this.filmId,
    required this.episode,
    required this.filmTitle,
    required this.currentTime,
    required this.isPlaying,
    this.isBuffering = false,
    this.playbackSpeed = 1.0,
    this.enabled = true,
    this.reloadToken = 0,
    this.onStatus,
    this.onLoadState,
    this.debugComments,
    this.debugOnFrame,
  });

  @override
  State<PlayerDanmakuLayer> createState() => _PlayerDanmakuLayerState();
}

class _PlayerDanmakuLayerState extends State<PlayerDanmakuLayer>
    with SingleTickerProviderStateMixin {
  static const double _shadowExtent = 2.0; // 阴影偏移 1 + 模糊 2 向上下各溢出约 2
  static const double _borderExtent = 1.5; // 高亮圆角框比文字上下各多出 1.5
  static const double _rowGap = 2.0; // 相邻两行之间额外留白
  static const double _fixedDuration = 4.0; // 固定弹幕停留 4 秒
  static const double _laneGap = 20.0; // 同一行前后两条弹幕的最小间距
  static const double _maxWaitSec = 2.0; // 行满时最多排队等待的视频时长
  static const double _catchUpWindow = 2.0; // 时钟对齐跳跃后，仍然补发的最大滞后
  static const int _maxPending = 300;
  static const int _maxSpawnPerTick = 16;
  static const double _topPad = 6.0;
  static const double _bottomPad = 10.0;

  /// 实测行高（字体度量 + 阴影 + 高亮框 + 间隙），首次使用时计算一次
  double? _rowHeightCache;
  double _textHeightCache = 0;

  double get _baseFontSize => AppSettingsManager.instance.danmakuFontSize;
  double get _scrollDurationSec => AppSettingsManager.instance.danmakuSpeed;
  double get _layerOpacity => AppSettingsManager.instance.danmakuOpacity;
  int get _modesMask => AppSettingsManager.instance.danmakuModes;
  double _lastSpeedSec = AppSettingsManager.instance.danmakuSpeed;

  double get _rowHeight {
    final cached = _rowHeightCache;
    if (cached != null) return cached;
    final baseFs = _baseFontSize;
    // 用中英混排样本测量（CJK 回退字体行高明显大于 Latin），并用最粗的高亮字重
    final tp = TextPainter(
      text: TextSpan(
        text: '国Ag弹幕',
        style: TextStyle(fontSize: baseFs, fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _textHeightCache = tp.height;
    tp.dispose();
    final h = (_textHeightCache + 2 * math.max(_shadowExtent, _borderExtent) + _rowGap).ceilToDouble();
    _rowHeightCache = h;
    return h;
  }

  List<DanmakuComment> _allComments = [];
  final List<ActiveDanmaku> _activeList = [];
  final List<DanmakuComment> _pending = [];
  final List<ActiveDanmaku> _retired = [];

  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  double _currentVideoTime = 0.0;
  int _nextIndex = 0;
  String _loadKey = '';
  int _loadSeq = 0;
  String _lastFilmId = '';
  DanmakuMeta? _lastMeta;
  bool _lastHadSelection = false;
  bool _flushScheduled = false;
  Size _layoutSize = Size.zero;

  static String cleanTitle(String raw) {
    var s = raw.trim();
    final dotIdx = s.indexOf('·');
    if (dotIdx > 0) {
      s = s.substring(0, dotIdx).trim();
    }
    return s;
  }

  @override
  void initState() {
    super.initState();
    _currentVideoTime = widget.currentTime;
    _ticker = createTicker(_onTick);
    final mgr = AppSettingsManager.instance;
    mgr.danmakuOpacityNotifier.addListener(_onLayoutConfigChanged);
    mgr.danmakuModesNotifier.addListener(_onRepaintConfigChanged);
    mgr.danmakuFontSizeNotifier.addListener(_onLayoutConfigChanged);
    mgr.danmakuAreaNotifier.addListener(_onLayoutConfigChanged);
    mgr.danmakuSpeedNotifier.addListener(_onSpeedConfigChanged);
    _loadDanmaku();
    _syncTickerState();
  }

  void _onRepaintConfigChanged() {
    if (mounted) setState(() {});
  }

  void _onLayoutConfigChanged() {
    _rowHeightCache = null;
    if (!mounted) return;
    _handleSeek(_currentVideoTime);
    setState(() {});
  }

  void _onSpeedConfigChanged() {
    final nextSec = _scrollDurationSec;
    final prevSec = _lastSpeedSec > 0 ? _lastSpeedSec : nextSec;
    _lastSpeedSec = nextSec;
    if ((nextSec - prevSec).abs() > 0.01) {
      final ratio = prevSec / nextSec;
      for (final item in _activeList) {
        if (item.mode == 0 && item.speed > 0) {
          item.speed *= ratio;
          item.remainSec /= ratio;
        }
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant PlayerDanmakuLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keyChanged = oldWidget.filmId != widget.filmId ||
        oldWidget.episode != widget.episode ||
        oldWidget.reloadToken != widget.reloadToken ||
        cleanTitle(oldWidget.filmTitle) != cleanTitle(widget.filmTitle);

    if (keyChanged) {
      _loadDanmaku();
    }

    // 播放器时间大跨度漂移（快进/快退/切集偏差大于 2.0 秒）时才全量重排游标与在屏弹幕
    final drift = (widget.currentTime - _currentVideoTime).abs();
    if (drift > 2.0) {
      _currentVideoTime = widget.currentTime;
      _handleSeek(_currentVideoTime);
    } else if (drift > 0.4) {
      _currentVideoTime = widget.currentTime;
    }

    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.isBuffering != widget.isBuffering ||
        oldWidget.enabled != widget.enabled) {
      _syncTickerState();
    }
  }

  @override
  void dispose() {
    final mgr = AppSettingsManager.instance;
    mgr.danmakuOpacityNotifier.removeListener(_onLayoutConfigChanged);
    mgr.danmakuModesNotifier.removeListener(_onRepaintConfigChanged);
    mgr.danmakuFontSizeNotifier.removeListener(_onLayoutConfigChanged);
    mgr.danmakuAreaNotifier.removeListener(_onLayoutConfigChanged);
    mgr.danmakuSpeedNotifier.removeListener(_onSpeedConfigChanged);
    _ticker?.dispose();
    _ticker = null;
    _retireAll();
    _flushRetired();
    super.dispose();
  }

  bool get _isActuallyPlaying =>
      widget.enabled && widget.isPlaying && !widget.isBuffering;

  void _syncTickerState() {
    if (_isActuallyPlaying) {
      if (_ticker != null && !_ticker!.isActive) {
        _lastTick = Duration.zero;
        _ticker!.start();
      }
    } else {
      if (_ticker != null && _ticker!.isActive) {
        _ticker!.stop();
      }
    }
  }

  /// 已移出屏幕的弹幕延后一帧再释放 TextPainter：本帧的 CustomPainter 可能还引用着它
  void _retireAll() {
    if (_activeList.isEmpty) return;
    _retired.addAll(_activeList);
    _activeList.clear();
    if (!_flushScheduled) {
      _flushScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _flushScheduled = false;
        _flushRetired();
      });
    }
  }

  void _flushRetired() {
    for (final item in _retired) {
      item.painter.dispose();
    }
    _retired.clear();
  }

  void _emitLoadState(DanmakuLoadState loadState) {
    final s = loadState.status;
    if (s != null) {
      widget.onStatus?.call(s);
    }
    widget.onLoadState?.call(loadState);
  }

  Future<void> _loadDanmaku() async {
    final title = cleanTitle(widget.filmTitle);
    final curKey = '${widget.filmId}_${widget.episode}_${widget.reloadToken}_$title';
    if (_loadKey == curKey) return;
    _loadKey = curKey;
    final seq = ++_loadSeq;

    _retireAll();
    _pending.clear();
    _nextIndex = 0;
    _allComments = [];

    final injected = widget.debugComments;
    if (injected == null &&
        (!ServerCompat.instance.canDanmaku || widget.filmId.trim().isEmpty)) {
      _lastFilmId = '';
      _lastMeta = null;
      _lastHadSelection = false;
      _emitLoadState(const DanmakuLoadState());
      if (mounted) setState(() {});
      return;
    }

    final sameFilm = _lastFilmId == widget.filmId;
    _lastFilmId = widget.filmId;
    if (!sameFilm) {
      _lastMeta = null;
      _lastHadSelection = false;
    }
    final prevMeta = _lastMeta;
    final selection = injected == null
        ? await DanmakuSelectionManager.instance.load(widget.filmId)
        : null;
    if (!mounted || seq != _loadSeq) return;

    final DanmakuAnimeRef? loadingTarget = selection != null
        ? DanmakuAnimeRef(animeId: selection.animeId, animeTitle: selection.animeTitle)
        : (!_lastHadSelection && prevMeta != null && (prevMeta.matchedAnimeId > 0 || prevMeta.matchedAnime.isNotEmpty))
            ? DanmakuAnimeRef(animeId: prevMeta.matchedAnimeId, animeTitle: prevMeta.matchedAnime)
            : null;
    _lastHadSelection = selection != null;

    _emitLoadState(DanmakuLoadState(
      loading: true,
      loadingTarget: loadingTarget,
      hasManualSelection: _lastHadSelection,
      meta: prevMeta,
      status: DanmakuStatus.loading,
    ));

    List<DanmakuComment> list = [];
    DanmakuMeta? nextMeta = prevMeta;
    DanmakuStatus status;
    try {
      if (injected != null) {
        list = List<DanmakuComment>.of(injected);
        nextMeta = null;
        status = DanmakuStatus.loaded(list.length, null);
      } else {
        final res = await FilmApi.getDanmaku(
          widget.filmId,
          widget.episode,
          title,
          animeId: selection?.animeId ?? 0,
          animeTitle: selection?.animeTitle ?? '',
        );
        list = res.list;
        nextMeta = res.meta;
        status = DanmakuStatus.loaded(list.length, nextMeta);
      }
    } on TimeoutException {
      nextMeta = DanmakuStatus.buildErrorMeta('请求超时', prevMeta, loadingTarget);
      status = DanmakuStatus.requestFailed('请求超时');
    } catch (e) {
      final msg = '$e'.replaceFirst('Exception: ', '').trim();
      nextMeta = DanmakuStatus.buildErrorMeta(msg, prevMeta, loadingTarget);
      status = DanmakuStatus.requestFailed(msg);
    }
    if (!mounted || seq != _loadSeq) return;
    _lastMeta = nextMeta;
    _emitLoadState(DanmakuLoadState(
      loading: false,
      hasManualSelection: _lastHadSelection,
      meta: nextMeta,
      status: status,
    ));

    list.sort((a, b) => a.time.compareTo(b.time));
    setState(() {
      _allComments = list;
      _handleSeek(_currentVideoTime);
    });
    _syncTickerState();
  }

  bool get _isLandscape => _layoutSize.width > _layoutSize.height;

  double _getScrollSpeed() {
    return math.max(60.0, (_layoutSize.width + 160.0) / _scrollDurationSec);
  }

  /// 整个可用高度上的行数
  int get _totalRows {
    final usable = _layoutSize.height - _topPad - _bottomPad;
    return math.max(1, usable ~/ _rowHeight);
  }

  /// 滚动弹幕显示区域按用户配置比例（1/4 / 半屏 / 3/4 / 满屏）
  double get _scrollAreaRatio => AppSettingsManager.instance.danmakuArea;

  int get _scrollRows {
    final total = _totalRows;
    final rows = (total * _scrollAreaRatio).floor();
    return math.min(total, math.max(math.min(2, total), rows));
  }

  /// 顶部、底部固定弹幕各自最多占几行
  int get _fixedRows => math.max(1, math.min(4, _totalRows ~/ 3));

  int get _maxActive => _isLandscape ? 150 : 80;

  double _rowY(int row) => _topPad + row * _rowHeight;

  double get _scrollMaxBottom => _topPad + _scrollRows * _rowHeight;

  void _handleSeek(double seekTime) {
    _retireAll();
    _pending.clear();

    if (_allComments.isEmpty) {
      _nextIndex = 0;
      return;
    }

    // 1. 二分查找第一个 time >= seekTime 的弹幕索引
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

    if (!widget.enabled || _layoutSize.width <= 0 || _layoutSize.height <= 0) return;

    // 2. 回填最近滚动窗口内本应在屏的弹幕（按各自已飞行时长摆位，排不下的直接跳过，不进队列）
    final scrollDur = _scrollDurationSec;
    final minTime = seekTime - scrollDur;
    var startIdx = low - 1;
    while (startIdx >= 0 && _allComments[startIdx].time >= minTime) {
      startIdx--;
    }
    startIdx = math.max(0, startIdx + 1);

    final maxActive = _maxActive;
    for (var i = startIdx; i < low; i++) {
      if (_activeList.length >= maxActive) break;
      final c = _allComments[i];
      final elapsed = seekTime - c.time;
      if (elapsed < 0 || elapsed >= scrollDur) continue;
      _spawnSingleComment(c, elapsed: elapsed);
    }
    _sortActiveList();
  }

  void _spawnBetween(double fromTime, double toTime) {
    if (!widget.enabled || _layoutSize.width <= 0 || _layoutSize.height <= 0) return;

    final maxActive = _maxActive;
    var spawnedThisTick = 0;
    // 按视差层与固定模式分桶标记已满，避免大字层满载阻断小字层上屏
    final full = <int>{};

    bool trySpawn(DanmakuComment c, double elapsed) {
      final mode = _modeOf(c);
      if ((_modesMask & (1 << mode)) == 0) return true;
      final bucket = _bucketOf(c);
      if (full.contains(bucket) || spawnedThisTick >= _maxSpawnPerTick || _activeList.length >= maxActive) {
        return false;
      }
      if (_spawnSingleComment(c, elapsed: elapsed)) {
        spawnedThisTick++;
        return true;
      }
      full.add(bucket);
      return false;
    }

    // 1. 先处理排队中的弹幕（先来先上），超过等待上限的丢弃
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

    // 2. 时间轴上新到点的弹幕
    while (_nextIndex < _allComments.length) {
      final c = _allComments[_nextIndex];
      if (c.time > toTime) break;
      _nextIndex++;

      // 时钟对齐跳跃造成的滞后在 2 秒内仍补发（按已飞行时长摆位），更早的视为过期
      if (toTime - c.time > _catchUpWindow) continue;

      if (!trySpawn(c, math.max(0.0, toTime - c.time))) _enqueue(c);
    }
    if (spawnedThisTick > 0) _sortActiveList();
  }

  void _sortActiveList() {
    if (_activeList.length > 1) {
      _activeList.sort((a, b) {
        if (a.rank != b.rank) return a.rank.compareTo(b.rank);
        return a.fontSize.compareTo(b.fontSize);
      });
    }
  }

  static int _modeOf(DanmakuComment c) => c.mode == 1 ? 1 : (c.mode == 2 ? 2 : 0);

  static int _bucketOf(DanmakuComment c) {
    final mode = _modeOf(c);
    if (mode != 0) return 3 + mode;
    final scale = c.border ? 1.0 : DanmakuParallax.fontScaleForText(c.text);
    return DanmakuParallax.depthLayer(scale);
  }

  void _enqueue(DanmakuComment c) {
    if (_pending.length >= _maxPending) {
      _pending.removeAt(0);
    }
    _pending.add(c);
  }

  /// 为固定弹幕挑一条空闲的固定行（顶部从上往下、底部从下往上），没有时返回 -1
  int _pickFixedLane(int mode) {
    final maxFixed = _fixedRows;
    for (var t = 0; t < maxFixed; t++) {
      var busy = false;
      for (final act in _activeList) {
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

    final baseFs = _baseFontSize;
    final scale = c.border ? 1.0 : DanmakuParallax.fontScaleForText(c.text);
    final fontSize = (baseFs * scale * 2).round() / 2.0;
    final layer = mode == 0 ? DanmakuParallax.depthLayer(scale) : 2;
    final baseSpeed = _getScrollSpeed();
    final speed = mode == 0 ? baseSpeed * DanmakuParallax.speedFactor(scale) : 0.0;
    final startX = _layoutSize.width - (speed * elapsed);
    final totalRows = _totalRows;
    final rowH = _rowHeight;

    var fixedLane = -1;
    if (mode != 0) {
      fixedLane = _pickFixedLane(mode);
      if (fixedLane < 0) return false;
    }

    final color = DanmakuRenderUtil.parseColor(c.color);
    final alpha = DanmakuParallax.depthAlpha(border: c.border, color: c.color, fontScale: scale);
    final rank = DanmakuParallax.layerRank(border: c.border, color: c.color);
    final tp = DanmakuRenderUtil.buildTextPainter(c, color, fontSize, alpha: alpha * _layerOpacity);
    final pad = c.border ? 4.0 : 0.0;
    final itemWidth = tp.width + 6.0 + pad * 2;
    final itemHeight = tp.height;

    if (mode == 0 && startX + itemWidth < -10) {
      tp.dispose();
      return false;
    }

    final remainSec = mode == 0
        ? math.max(0.1, (startX + itemWidth + 10) / math.max(1.0, speed))
        : math.max(0.1, _fixedDuration - elapsed);

    int lane;
    int row;
    double y;

    if (mode == 0) {
      final scrollY = DanmakuParallax.findScrollY(
        activeItems: _activeList,
        layer: layer,
        startX: startX,
        width: itemWidth,
        speed: speed,
        remainSec: remainSec,
        height: itemHeight,
        minTop: _topPad,
        maxBottom: _scrollMaxBottom,
        baseFontSize: baseFs,
        laneGap: _laneGap,
      );
      if (scrollY == null) {
        tp.dispose();
        return false;
      }
      lane = layer;
      row = 0;
      y = scrollY;
    } else {
      lane = fixedLane;
      row = mode == 1 ? lane : math.max(0, totalRows - 1 - lane);
      y = _rowY(row) + (rowH - itemHeight) / 2;
    }

    final x = mode == 0 ? startX : math.max(0.0, (_layoutSize.width - itemWidth) / 2);
    _activeList.add(ActiveDanmaku(
      painter: tp,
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

  void _onTick(Duration elapsed) {
    if (!mounted || !_isActuallyPlaying) return;

    // 上一帧移除的弹幕已经不在当前 CustomPainter 里，可以安全释放
    _flushRetired();

    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }

    final dt = (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;

    if (dt <= 0 || dt > 0.1) return;

    final speedFactor = math.max(0.2, widget.playbackSpeed);
    final lastTime = _currentVideoTime;
    _currentVideoTime += dt * speedFactor;

    // 每一帧在时间线上发射新出现的弹幕（对齐 Web 与鸿蒙时钟引擎）
    _spawnBetween(lastTime, _currentVideoTime);

    for (var i = _activeList.length - 1; i >= 0; i--) {
      final item = _activeList[i];
      var remove = false;
      if (item.mode == 0) {
        item.x -= item.speed * dt * speedFactor;
        remove = item.x + item.width < -10;
      } else {
        item.remainSec -= dt * speedFactor;
        remove = item.remainSec <= 0;
      }
      if (remove) {
        _retired.add(_activeList.removeAt(i));
      }
    }

    setState(() {});
    final report = widget.debugOnFrame;
    if (report != null) report(DanmakuRenderUtil.computeStats(_activeList, _pending.length));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return const SizedBox.shrink();
    }

    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final newSize = Size(constraints.maxWidth, constraints.maxHeight);
          final resized = _layoutSize != Size.zero &&
              (_layoutSize.height != newSize.height || _layoutSize.width != newSize.width);
          _layoutSize = newSize;
          if (resized) {
            // 方向或尺寸发生变换：清空旧尺寸下的悬浮弹幕与轨道，以当前视频进度按新尺寸重排
            _handleSeek(_currentVideoTime);
          }

          return IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: _layoutSize,
                painter: DanmakuPainter(
                  danmakuList: List.of(_activeList),
                  modesMask: _modesMask,
                  layerOpacity: _layerOpacity,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
