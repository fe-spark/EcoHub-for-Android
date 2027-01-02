import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../api/film_api.dart';
import '../../models/film_models.dart';
import '../../utils/app_settings_manager.dart';
import '../../utils/danmaku_selection_manager.dart';
import 'danmaku_engine.dart';
import 'danmaku_status.dart';
import 'player_danmaku_painter.dart';

export 'player_danmaku_painter.dart' show DanmakuLayerStats;

/// 弹幕渲染层组件（Flow + 固定槽位单条纹理缓存硬件位移版）：
/// - 预分配 56 个独立小尺寸 RepaintBoundary 槽位，飞行期间仅下发 Matrix4 平移
/// - 移除全屏 RepaintBoundary，消除每帧整屏离屏 RenderPass 与全量字形重建
class PlayerDanmakuLayer extends StatefulWidget {
  final String filmId;
  final int episode;
  final String filmTitle;
  final double currentTime;
  /// 可选高频进度源：由宿主播放器直接下发，避免正常播放期间反复 rebuild 弹幕组件树
  final ValueListenable<double>? currentTimeListenable;
  /// 可选视频推进信号：缓冲区停滞时无需等待 UI Loading 防抖即可立即停住弹幕
  final ValueListenable<bool>? advancingListenable;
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
    this.currentTimeListenable,
    this.advancingListenable,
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
  static const int _seekDebounceMs = 250;

  final DanmakuEngine _engine = DanmakuEngine();
  late final DanmakuFlowDelegate _flowDelegate;
  late final List<Widget> _slotWidgets;

  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  double? _pendingSeekTime;
  Timer? _seekDebounceTimer;
  String _loadKey = '';
  int _loadSeq = 0;
  String _lastFilmId = '';
  DanmakuMeta? _lastMeta;
  bool _lastHadSelection = false;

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
    _engine.currentVideoTime = widget.currentTimeListenable?.value ?? widget.currentTime;
    _flowDelegate = DanmakuFlowDelegate(
      activeList: _engine.activeList,
      getModesMask: () => AppSettingsManager.instance.danmakuModes,
      repaint: _engine,
    );
    _slotWidgets = List<Widget>.generate(
      DanmakuEngine.maxSlots,
      (i) => DanmakuSlotChip(notifier: _engine.slotNotifiers[i]),
      growable: false,
    );
    _ticker = createTicker(_onTick);
    widget.currentTimeListenable?.addListener(_onExternalClockTick);
    widget.advancingListenable?.addListener(_syncTickerState);

    final mgr = AppSettingsManager.instance;
    mgr.danmakuOpacityNotifier.addListener(_onOpacityConfigChanged);
    mgr.danmakuModesNotifier.addListener(_onRepaintConfigChanged);
    mgr.danmakuFontSizeNotifier.addListener(_onLayoutConfigChanged);
    mgr.danmakuAreaNotifier.addListener(_onLayoutConfigChanged);
    mgr.danmakuSpeedNotifier.addListener(_onSpeedConfigChanged);
    _loadDanmaku();
    _syncTickerState();
  }

  void _onExternalClockTick() {
    final t = widget.currentTimeListenable?.value;
    if (t == null) return;
    _syncVideoClock(t);
  }

  void _clearSeekTimer() {
    _seekDebounceTimer?.cancel();
    _seekDebounceTimer = null;
  }

  /// 对 Seek / 连点快进快退 / 恢复播放做防抖合并，仅在真实播放态执行重排
  void _scheduleSeek(double targetTime) {
    _pendingSeekTime = targetTime;
    _clearSeekTimer();
    if (!_isActuallyPlaying) {
      return;
    }
    _seekDebounceTimer = Timer(const Duration(milliseconds: _seekDebounceMs), () {
      _seekDebounceTimer = null;
      if (!mounted || !_isActuallyPlaying) return;
      final target = _pendingSeekTime;
      if (target == null) return;
      _pendingSeekTime = null;
      _engine.currentVideoTime = target;
      _engine.seek(target, enabled: widget.enabled);
    });
  }

  void _syncVideoClock(double nextTime) {
    final baseTime = _pendingSeekTime ?? _engine.currentVideoTime;
    final drift = (nextTime - baseTime).abs();
    if (drift > 2.0) {
      _scheduleSeek(nextTime);
    } else if (drift > 0.4) {
      if (_pendingSeekTime != null) {
        _pendingSeekTime = nextTime;
      } else {
        _engine.currentVideoTime = nextTime;
      }
    }
  }

  void _onOpacityConfigChanged() {
    if (mounted) _engine.refreshVisualOpacity();
  }

  void _onRepaintConfigChanged() {
    if (mounted) _engine.requestRepaint();
  }

  void _onLayoutConfigChanged() {
    _engine.invalidateLayoutCache();
    if (!mounted) return;
    _engine.seek(_engine.currentVideoTime, enabled: widget.enabled);
  }

  void _onSpeedConfigChanged() {
    if (!mounted) return;
    _engine.applySpeedConfig();
  }

  @override
  void didUpdateWidget(covariant PlayerDanmakuLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentTimeListenable != widget.currentTimeListenable) {
      oldWidget.currentTimeListenable?.removeListener(_onExternalClockTick);
      widget.currentTimeListenable?.addListener(_onExternalClockTick);
    }
    if (oldWidget.advancingListenable != widget.advancingListenable) {
      oldWidget.advancingListenable?.removeListener(_syncTickerState);
      widget.advancingListenable?.addListener(_syncTickerState);
      _syncTickerState();
    }

    final keyChanged = oldWidget.filmId != widget.filmId ||
        oldWidget.episode != widget.episode ||
        oldWidget.reloadToken != widget.reloadToken ||
        cleanTitle(oldWidget.filmTitle) != cleanTitle(widget.filmTitle);

    if (keyChanged) {
      _loadDanmaku();
    }

    if (widget.currentTimeListenable == null) {
      _syncVideoClock(widget.currentTime);
    }

    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.isBuffering != widget.isBuffering ||
        oldWidget.enabled != widget.enabled) {
      _syncTickerState();
    }
  }

  @override
  void dispose() {
    _clearSeekTimer();
    widget.currentTimeListenable?.removeListener(_onExternalClockTick);
    widget.advancingListenable?.removeListener(_syncTickerState);
    final mgr = AppSettingsManager.instance;
    mgr.danmakuOpacityNotifier.removeListener(_onOpacityConfigChanged);
    mgr.danmakuModesNotifier.removeListener(_onRepaintConfigChanged);
    mgr.danmakuFontSizeNotifier.removeListener(_onLayoutConfigChanged);
    mgr.danmakuAreaNotifier.removeListener(_onLayoutConfigChanged);
    mgr.danmakuSpeedNotifier.removeListener(_onSpeedConfigChanged);
    _ticker?.dispose();
    _ticker = null;
    _engine.dispose();
    super.dispose();
  }

  bool get _isActuallyPlaying =>
      widget.enabled &&
      widget.isPlaying &&
      !widget.isBuffering &&
      (widget.advancingListenable?.value ?? true);

  void _syncTickerState() {
    if (_isActuallyPlaying) {
      final pending = _pendingSeekTime;
      if (pending != null) {
        _scheduleSeek(pending);
      }
      if (_ticker != null && !_ticker!.isActive) {
        _lastTick = Duration.zero;
        _ticker!.start();
      }
    } else {
      _clearSeekTimer();
      if (_ticker != null && _ticker!.isActive) {
        _ticker!.stop();
      }
    }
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

    _clearSeekTimer();
    _engine.clearAll();
    _pendingSeekTime = null;

    final injected = widget.debugComments;
    if (injected == null && widget.filmId.trim().isEmpty) {
      _lastFilmId = '';
      _lastMeta = null;
      _lastHadSelection = false;
      _emitLoadState(const DanmakuLoadState());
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
    _engine.setComments(list, enabled: widget.enabled && _isActuallyPlaying);
    if (!_isActuallyPlaying) {
      _pendingSeekTime = widget.currentTimeListenable?.value ?? widget.currentTime;
    }
    _syncTickerState();
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !_isActuallyPlaying) return;

    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }

    final dt = (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;

    if (dt <= 0 || dt > 0.1) return;

    _engine.tick(dt, widget.playbackSpeed, enabled: widget.enabled);

    final report = widget.debugOnFrame;
    if (report != null) {
      report(DanmakuRenderUtil.computeStats(_engine.activeList, _engine.pendingCount));
    }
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
          _engine.updateSize(newSize, enabled: widget.enabled);

          return IgnorePointer(
            child: Flow(
              delegate: _flowDelegate,
              children: _slotWidgets,
            ),
          );
        },
      ),
    );
  }
}
