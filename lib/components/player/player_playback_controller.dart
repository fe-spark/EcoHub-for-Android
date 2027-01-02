import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'player_gesture_handler.dart';
import 'player_speed.dart';
import 'player_scale.dart';
import 'player_stall_watcher.dart';
import 'player_device_control_mixin.dart';
import 'player_hud_tip_mixin.dart';
import 'player_view_fallback.dart';
import '../../services/hls_clean_url.dart';
import '../../utils/app_settings_manager.dart';

typedef CloudHlsPlanner = CloudHlsPlay Function(
  String rawUrl, {
  required bool enabled,
  required bool allowAdFilter,
});

typedef CloudHlsSummaryReader = Future<String?> Function(String cleanUrl);

/// 播放器会话与播放状态控制器，管理生命周期、缓冲检测与控制指令
class PlayerPlaybackController extends ChangeNotifier
    with PlayerDeviceControlMixin, PlayerHudTipMixin {
  final VideoControllerFactory _controllerFactory;
  final CloudHlsPlanner _cloudPlanner;
  final CloudHlsSummaryReader _summaryReader;

  PlayerPlaybackController({
    @visibleForTesting VideoControllerFactory? controllerFactory,
    @visibleForTesting CloudHlsPlanner? cloudPlanner,
    @visibleForTesting CloudHlsSummaryReader? summaryReader,
  })  : _controllerFactory = controllerFactory ?? PlayerViewFallback.defaultFactory,
        _cloudPlanner = cloudPlanner ?? planCloudHlsPlay,
        _summaryReader = summaryReader ?? readCloudAdFilterSummary;

  VideoPlayerController? _controller;
  VideoPlayerController? get controller => _controller;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;
  bool _isBuffering = false;
  bool _isStalled = false;
  bool get isBuffering => _isBuffering || _isStalled;
  bool _isOpening = true;
  bool get isOpening => _isOpening;
  bool _isCompleted = false;
  bool get isCompleted => _isCompleted;
  bool _isSeeking = false;
  bool get isSeeking => _isSeeking;
  bool _playRequested = false;
  bool get playRequested => _playRequested;
  String _errorText = '';
  String get errorText => _errorText;

  Duration _currentPosition = Duration.zero;
  Duration get currentPosition => _currentPosition;
  double get currentPositionSec => _currentPosition.inMilliseconds / 1000.0;

  /// 高频进度秒数通知（供弹幕层同步时钟，不触发视频层与弹幕层 Widget 树重建）
  final ValueNotifier<double> positionSecNotifier = ValueNotifier<double>(0.0);
  /// 视频画面实际推进状态（独立于 2s UI 转圈防抖，停顿超过 1200ms 时暂停弹幕，避免回调抖动误停）
  final ValueNotifier<bool> danmakuAdvancing = ValueNotifier<bool>(false);
  Timer? _advancingTimer;
  /// 低频结构状态版本（播放/暂停/缓冲/倍速/比例/HUD/错误等变化时递增）
  final ValueNotifier<int> structureRevision = ValueNotifier<int>(0);
  bool _positionOnlyUpdate = false;

  void _setDanmakuAdvancing(bool advancing) {
    _advancingTimer?.cancel();
    _advancingTimer = null;
    if (advancing) {
      danmakuAdvancing.value = true;
      _advancingTimer = Timer(const Duration(milliseconds: 1200), () {
        _advancingTimer = null;
        danmakuAdvancing.value = false;
      });
    } else {
      danmakuAdvancing.value = false;
    }
  }

  @override
  void notifyListeners() {
    positionSecNotifier.value = currentPositionSec;
    if (!_positionOnlyUpdate) {
      structureRevision.value++;
    }
    super.notifyListeners();
  }

  Duration _totalDuration = Duration.zero;
  Duration get totalDuration => _totalDuration;
  double get totalDurationSec => _totalDuration.inMilliseconds / 1000.0;

  Duration get displayPosition => dragPreviewPosition ?? _currentPosition;

  double _currentSpeed = PlayerSpeed.defaultRate;
  double get currentSpeed => _currentSpeed;
  PlayerScaleMode _scaleMode = PlayerScale.defaultMode;
  PlayerScaleMode get scaleMode => _scaleMode;

  int _initSessionId = 0;
  int get initSessionId => _initSessionId;
  bool _hasSeekedInitial = false;
  int _lastPersistMs = 0;
  Duration? _lastProgressPos;
  String _lastVideoUrl = '';
  double _lastInitialTime = 0;
  bool _allowAdFilter = true;
  bool _isLive = false;
  bool _emittedPlayStart = false;
  bool _openedViaAdFilter = false;
  bool _adFilterFallbackTried = false;
  VideoViewType _activeViewType = VideoViewType.textureView;
  @visibleForTesting
  VideoViewType get activeViewType => _activeViewType;

  VoidCallback? onEnded;
  VoidCallback? onPlayStart;
  void Function(String error)? onPlaybackError;
  void Function(double current, double duration)? onProgress;
  VoidCallback? onStateChanged;
  VoidCallback? onAdFilterFallback;
  void Function(String message)? onAdFiltered;

  void setAllowAdFilter(bool allow) {
    _allowAdFilter = allow;
  }

  void setIsLive(bool live) {
    _isLive = live;
  }

  bool get isReady => _controller != null && _controller!.value.isInitialized && !_isOpening;

  @override
  bool get isPlayingAndActive => _isPlaying && !_isCompleted;

  @override
  bool get canAutoHideHud => _isPlaying && !_isCompleted && _errorText.isEmpty && !isDragging;

  void _safeSetWakelock(bool enable) => safeSetWakelock(enable);

  Future<void> _detachAndDisposeController({
    bool pauseFirst = true,
    bool awaitDispose = false,
  }) async {
    final stale = _controller;
    _controller = null;
    if (stale == null) return;
    stale.removeListener(_onControllerUpdate);
    if (awaitDispose) {
      if (pauseFirst) {
        try { await stale.pause(); } catch (_) {}
      }
      try { await stale.dispose(); } catch (_) {}
    } else {
      if (pauseFirst) stale.pause().catchError((_) {});
      stale.dispose().catchError((_) {});
    }
  }

  void _clearStallWatch() {
    watcher.clearStallWatch();
    _isStalled = false;
    _lastProgressPos = null;
    _setDanmakuAdvancing(false);
  }

  void _onProgressStalled(VideoPlayerController c) {
    if (c != _controller ||
        !_playRequested ||
        _isOpening ||
        _isCompleted ||
        isDragging ||
        _isSeeking ||
        _isBuffering ||
        _isStalled) {
      return;
    }
    _isStalled = true;
    notifyListeners();
    onStateChanged?.call();
  }

  void _updateStallWatch(
    VideoPlayerController c, {
    required bool buffering,
    required Duration pos,
    required Duration dur,
    required bool completed,
  }) {
    final nearEnd = dur > Duration.zero && pos >= dur - const Duration(milliseconds: 300);
    if (!_playRequested || _isOpening || completed || isDragging || _isSeeking || buffering || nearEnd) {
      watcher.clearStallWatch();
      _isStalled = false;
      _lastProgressPos = pos;
      _setDanmakuAdvancing(false);
      return;
    }
    final advanced = _lastProgressPos == null ? pos > Duration.zero : pos != _lastProgressPos!;
    if (advanced) {
      _lastProgressPos = pos;
      _isStalled = false;
      _setDanmakuAdvancing(true);
      watcher.armStallWatch(() => _onProgressStalled(c), active: true);
    } else if (!_isStalled) {
      watcher.armStallWatch(() => _onProgressStalled(c), active: true, reset: false);
    }
  }

  void _handleOpenTimeout(int sessionId) {
    if (sessionId != _initSessionId || !_isOpening) return;
    watcher.clearOpenWatch();
    _clearStallWatch();
    _detachAndDisposeController(pauseFirst: false);
    if (_tryAdFilterFallback(sessionId)) return;
    _initSessionId++;
    _isOpening = false;
    _isBuffering = false;
    _playRequested = false;
    _errorText = '视频打开超时(${PlayerStallWatcher.openTimeoutMs ~/ 1000}s)';
    notifyListeners();
    onStateChanged?.call();
    onPlaybackError?.call(_errorText);
  }

  void _handleInitFailure(int sessionId, Object e) {
    if (sessionId != _initSessionId) return;
    _isOpening = false;
    _isBuffering = false;
    _isPlaying = false;
    _playRequested = false;
    _errorText = '视频加载失败: $e';
    notifyListeners();
    onStateChanged?.call();
    onPlaybackError?.call(_errorText);
  }

  @visibleForTesting
  void debugArmOpeningSession() {
    _initSessionId++;
    _isOpening = true;
    _isBuffering = true;
    _clearStallWatch();
    _isPlaying = false;
    _playRequested = true;
    _isCompleted = false;
    _errorText = '';
    notifyListeners();
  }

  @visibleForTesting
  void debugExpireOpenWatch() {
    _handleOpenTimeout(_initSessionId);
  }

  @visibleForTesting
  void debugLateInitFailure(int sessionId, Object error) {
    _handleInitFailure(sessionId, error);
  }

  Future<void> initPlayer(
    String videoUrl, {
    double initialTime = 0,
    bool autoPlay = true,
    bool? useAdFilter,
  }) async {
    final sessionId = ++_initSessionId;
    watcher.dispose();

    await _detachAndDisposeController(awaitDispose: true);

    if (sessionId != _initSessionId) return;
    _hasSeekedInitial = false;

    final url = videoUrl.trim();
    _lastVideoUrl = url;
    _lastInitialTime = initialTime;
    _emittedPlayStart = false;
    final allowThisOpen = !_isLive && (useAdFilter ?? _allowAdFilter);
    if (allowThisOpen) {
      _adFilterFallbackTried = false;
    }
    _openedViaAdFilter = false;
    if (url.isEmpty) {
      watcher.clearOpenWatch();
      _clearStallWatch();
      _isOpening = false;
      _isBuffering = false;
      _isPlaying = false;
      _playRequested = false;
      _errorText = '';
      notifyListeners();
      onStateChanged?.call();
      return;
    }

    _isOpening = true;
    _isBuffering = true;
    _clearStallWatch();
    _isPlaying = false;
    _playRequested = autoPlay;
    _isCompleted = false;
    _errorText = '';
    setShowHudInternal(true);
    notifyListeners();
    onStateChanged?.call();

    watcher.armOpenWatch(() {
      _handleOpenTimeout(sessionId);
    }, isOpening: true);

    try {
      final planned = _cloudPlanner(
        url,
        enabled: AppSettingsManager.instance.adFilterEnabled,
        allowAdFilter: allowThisOpen,
      );
      if (sessionId != _initSessionId) return;
      _openedViaAdFilter = planned.viaCloud;
      if (planned.viaCloud) {
        unawaited(_emitCleanSummary(sessionId, planned.playUrl));
      }
      final opened = await PlayerViewFallback.openController(
        uri: Uri.parse(planned.playUrl),
        factory: _controllerFactory,
        isStale: () => sessionId != _initSessionId,
      );
      if (opened == null || sessionId != _initSessionId) return;

      final newController = opened.controller;
      if (sessionId != _initSessionId) {
        try {
          await newController.dispose();
        } catch (_) {}
        return;
      }
      _activeViewType = opened.viewType;
      watcher.clearOpenWatch();
      newController.addListener(_onControllerUpdate);
      _controller = newController;

      if (initialTime > 0 && !_isLive && !_hasSeekedInitial) {
        _hasSeekedInitial = true;
        await newController.seekTo(Duration(seconds: initialTime.toInt()));
      }

      if (!_isLive) {
        await newController.setPlaybackSpeed(_currentSpeed);
      }
      await newController.setVolume(muted ? 0.0 : 1.0);
      if (sessionId != _initSessionId) {
        newController.removeListener(_onControllerUpdate);
        if (identical(_controller, newController)) _controller = null;
        try {
          await newController.dispose();
        } catch (_) {}
        return;
      }
      if (autoPlay) {
        await newController.play();
        safeSetWakelock(true);
      } else {
        await newController.pause();
        safeSetWakelock(false);
      }

      if (sessionId == _initSessionId) {
        _isOpening = false;
        _isBuffering = newController.value.isBuffering;
        _errorText = '';
        _totalDuration = newController.value.duration;
        _isPlaying = autoPlay;
        _playRequested = autoPlay;
        _lastProgressPos = newController.value.position;
        if (autoPlay && !_isBuffering) {
          watcher.armStallWatch(() => _onProgressStalled(newController), active: true);
        }
        if (autoPlay && !_emittedPlayStart) {
          _emittedPlayStart = true;
          onPlayStart?.call();
        }
        armHideHud();
        notifyListeners();
        onStateChanged?.call();
      }
    } catch (e) {
      watcher.clearOpenWatch();
      await _detachAndDisposeController(pauseFirst: false);
      if (_tryAdFilterFallback(sessionId)) return;
      _handleInitFailure(sessionId, e);
    }
  }

  Future<void> _emitCleanSummary(int sessionId, String cleanUrl) async {
    final summary = await _summaryReader(cleanUrl);
    if (summary == null || summary.isEmpty || sessionId != _initSessionId || _adFilterFallbackTried) {
      return;
    }
    onAdFiltered?.call(summary);
  }

  bool _tryAdFilterFallback(int sessionId) {
    if (sessionId != _initSessionId || !_openedViaAdFilter || _adFilterFallbackTried) {
      return false;
    }
    _adFilterFallbackTried = true;
    final shouldPlay = _playRequested || _isPlaying;
    final resumeSec = _currentPosition.inSeconds > 0
        ? _currentPosition.inSeconds.toDouble()
        : _lastInitialTime;
    onAdFilterFallback?.call();
    initPlayer(_lastVideoUrl, initialTime: resumeSec, autoPlay: shouldPlay, useAdFilter: false);
    return true;
  }

  void _handleRuntimePlayerError(String desc) {
    if (_lastVideoUrl.isNotEmpty &&
        PlayerViewFallback.shouldFallback(desc, currentViewType: _activeViewType)) {
      PlayerViewFallback.markPreferPlatformView();
      final resumeSec = _currentPosition.inSeconds > 0
          ? _currentPosition.inSeconds.toDouble()
          : _lastInitialTime;
      final shouldPlay = _playRequested || _isPlaying;
      initPlayer(_lastVideoUrl, initialTime: resumeSec, autoPlay: shouldPlay);
      return;
    }
    if (_tryAdFilterFallback(_initSessionId)) return;
    watcher.clearOpenWatch();
    watcher.clearSeekWatch();
    _clearStallWatch();
    watcher.clearHide();
    _safeSetWakelock(false);
    _isOpening = false;
    _isBuffering = false;
    _isPlaying = false;
    _playRequested = false;
    _errorText = '视频加载失败: $desc';
    notifyListeners();
    onStateChanged?.call();
    onPlaybackError?.call(_errorText);
  }

  void _onControllerUpdate() {
    final c = _controller;
    if (c == null) return;
    final value = c.value;
    if (value.hasError) {
      _handleRuntimePlayerError(value.errorDescription ?? '播放异常');
      return;
    }
    final playing = value.isPlaying;
    final buffering = value.isBuffering;
    final pos = value.position;
    final dur = value.duration;
    final completed = !_isLive && dur.inSeconds > 0 && pos >= dur && !buffering;

    if ((playing || pos > Duration.zero) && _isOpening) {
      _isOpening = false;
    }
    if (playing && !_emittedPlayStart) {
      _emittedPlayStart = true;
      onPlayStart?.call();
    }
    if (isDragging || _isSeeking) {
      watcher.clearStallWatch();
      _isStalled = false;
      if (dur != _totalDuration || buffering != _isBuffering) {
        _totalDuration = dur;
        _isBuffering = buffering;
        notifyListeners();
      }
      return;
    }

    if (playing != _isPlaying || buffering != _isBuffering || pos != _currentPosition || dur != _totalDuration || completed != _isCompleted) {
      final wasPlaying = _isPlaying;
      final wasBuffering = _isBuffering;
      final wasDuration = _totalDuration;
      final wasCompleted = _isCompleted;
      final wasOpening = _isOpening;
      final wasStalled = _isStalled;
      final justCompleted = completed && !_isCompleted;
      if (!playing && !buffering && !_isOpening) {
        _isPlaying = false;
        _playRequested = false;
      } else if (playing) {
        _isPlaying = true;
        _playRequested = true;
      }
      _isBuffering = buffering;
      _currentPosition = pos;
      _totalDuration = dur;
      _isCompleted = completed;
      if (completed) {
        _playRequested = false;
        _isPlaying = false;
      }
      _updateStallWatch(c, buffering: buffering, pos: pos, dur: dur, completed: completed);
      watcher.clearSeekWatch();

      final structureChanged = wasPlaying != _isPlaying ||
          wasBuffering != _isBuffering ||
          wasDuration != _totalDuration ||
          wasCompleted != _isCompleted ||
          wasOpening != _isOpening ||
          wasStalled != _isStalled;

      final now = DateTime.now().millisecondsSinceEpoch;
      if (!_isLive && onProgress != null && dur.inSeconds > 0 && dragPreviewPosition == null) {
        if (completed || now - _lastPersistMs >= PlayerStallWatcher.progressPersistMs) {
          _lastPersistMs = now;
          onProgress!(pos.inSeconds.toDouble(), dur.inSeconds.toDouble());
        }
      }
      _positionOnlyUpdate = !structureChanged;
      try {
        notifyListeners();
      } finally {
        _positionOnlyUpdate = false;
      }
      onStateChanged?.call();
      if (justCompleted) onEnded?.call();
    }
  }

  void togglePlay() {
    if (_isLive) {
      final c = _controller;
      if (c == null || !c.value.isInitialized || (!_isPlaying && !c.value.isPlaying)) {
        if (_lastVideoUrl.isNotEmpty) {
          initPlayer(_lastVideoUrl, initialTime: 0, autoPlay: true);
        }
        return;
      }
      _playRequested = false;
      c.pause();
      _safeSetWakelock(false);
      _isPlaying = false;
      _isBuffering = false;
      _clearStallWatch();
      setShowHudInternal(true);
      watcher.clearHide();
      notifyListeners();
      return;
    }
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (_isCompleted) {
      seekTo(Duration.zero);
      c.play();
      _safeSetWakelock(true);
      _isCompleted = false;
      _playRequested = true;
      _isPlaying = true;
      setShowHudInternal(true);
      armHideHud();
      notifyListeners();
      return;
    }
    if (_isPlaying || c.value.isPlaying) {
      _playRequested = false;
      c.pause();
      _safeSetWakelock(false);
      _isPlaying = false;
      _isBuffering = false;
      _clearStallWatch();
      setShowHudInternal(true);
      watcher.clearHide();
    } else {
      _playRequested = true;
      c.play();
      _safeSetWakelock(true);
      _isPlaying = true;
      _lastProgressPos = c.value.position;
      watcher.armStallWatch(() => _onProgressStalled(c), active: true);
      armHideHud();
    }
    notifyListeners();
  }

  void play() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (_isCompleted) {
      seekTo(Duration.zero);
      _isCompleted = false;
    }
    _playRequested = true;
    c.play();
    _safeSetWakelock(true);
    _isPlaying = true;
    _lastProgressPos = c.value.position;
    watcher.armStallWatch(() => _onProgressStalled(c), active: true);
    notifyListeners();
  }

  void pause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _playRequested = false;
    c.pause();
    _safeSetWakelock(false);
    _isPlaying = false;
    _isBuffering = false;
    _clearStallWatch();
    _setDanmakuAdvancing(false);
    watcher.clearHide();
    notifyListeners();
  }

  void stopForInactive() {
    _initSessionId++;
    watcher.clearOpenWatch();
    watcher.clearSeekWatch();
    _clearStallWatch();
    watcher.clearHide();
    _safeSetWakelock(false);
    _isPlaying = false;
    _playRequested = false;
    _isBuffering = false;
    _isOpening = false;
    _isCompleted = false;
    _errorText = '';
    _detachAndDisposeController();
    notifyListeners();
  }

  void parkForCast() {
    _initSessionId++;
    watcher.clearOpenWatch();
    watcher.clearSeekWatch();
    _clearStallWatch();
    watcher.clearHide();
    _safeSetWakelock(false);
    _isPlaying = false;
    _playRequested = false;
    _isBuffering = false;
    _isOpening = false;
    _isCompleted = false;
    _errorText = '';
    _detachAndDisposeController();
    notifyListeners();
  }

  void pauseLocal() {
    _controller?.pause().catchError((_) {});
    _safeSetWakelock(false);
    _isPlaying = false;
    _playRequested = false;
    _isBuffering = false;
    _clearStallWatch();
    setShowHudInternal(true);
    watcher.clearHide();
    notifyListeners();
  }

  void resumeLocal(double targetSec, bool wasPlaying) {
    _isOpening = false;
    _playRequested = wasPlaying;
    seekTo(Duration(seconds: targetSec.toInt()));
    if (wasPlaying) {
      _controller?.play().catchError((_) {});
      _safeSetWakelock(true);
      _isPlaying = true;
    } else {
      _controller?.pause().catchError((_) {});
      _safeSetWakelock(false);
      _isPlaying = false;
    }
    notifyListeners();
  }

  void remountCompleted(double positionSec, double durationSec) {
    _initSessionId++;
    watcher.clearOpenWatch();
    watcher.clearSeekWatch();
    _clearStallWatch();
    watcher.clearHide();
    _safeSetWakelock(false);
    _detachAndDisposeController();
    _isPlaying = false;
    _playRequested = false;
    _isBuffering = false;
    _isOpening = false;
    _isCompleted = true;
    _errorText = '';
    _currentPosition = Duration(seconds: positionSec.toInt());
    if (durationSec > 0) _totalDuration = Duration(seconds: durationSec.toInt());
    notifyListeners();
  }

  Future<void> seekTo(Duration target) async {
    if (_isLive) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final wasPlaying = _isPlaying || _playRequested;
    clearDragPreviewInternal();
    _currentPosition = target;
    _isSeeking = true;
    _clearStallWatch();

    if (_isCompleted && target < _totalDuration) {
      _isCompleted = false;
    }

    if (wasPlaying) {
      _isPlaying = true;
      _playRequested = true;
    }

    watcher.armSeekWatch(() {
      _isSeeking = false;
      showTransient(const PlayerPanState(kind: PlayerTipKind.seekFwd, text: 'Seek超时'));
    }, isSeeking: true);

    armHideHud();
    notifyListeners();

    try {
      await c.seekTo(target);
      if (wasPlaying && _playRequested) {
        await c.play();
        _safeSetWakelock(true);
        _isPlaying = true;
      }
    } catch (_) {
    } finally {
      _isSeeking = false;
      watcher.clearSeekWatch();
      if (_playRequested && c == _controller && !_isCompleted && !_isBuffering) {
        _lastProgressPos = c.value.position;
        watcher.armStallWatch(() => _onProgressStalled(c), active: true);
      }
      notifyListeners();
    }
  }

  void setSpeed(double speed) {
    _currentSpeed = speed;
    _controller?.setPlaybackSpeed(speed);
    armHideHud();
    notifyListeners();
  }

  void setScale(PlayerScaleMode mode) {
    _scaleMode = mode;
    notifyListeners();
  }

  void toggleMute({bool showTip = true}) {
    final next = !muted;
    setMutedInternal(next);
    _controller?.setVolume(next ? 0.0 : 1.0);
    if (showTip) {
      showTransient(PlayerPanState(kind: PlayerTipKind.volume, text: next ? '静音' : '音量 100%'));
    }
  }

  @override
  void dispose() {
    _initSessionId++;
    _advancingTimer?.cancel();
    _advancingTimer = null;
    watcher.dispose();
    resetDeviceControl();
    _detachAndDisposeController(pauseFirst: false);
    positionSecNotifier.dispose();
    danmakuAdvancing.dispose();
    structureRevision.dispose();
    super.dispose();
  }
}
