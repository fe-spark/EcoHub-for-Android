import 'package:flutter/foundation.dart';

import '../../models/live_models.dart';
import '../../services/play_source_probe.dart';

typedef LiveProbeRunnerFn = Future<List<SourceProbeResult>> Function(
  List<ProbeTarget> targets, {
  required int timeoutMs,
  required int concurrency,
  ProbeCancelToken? cancelToken,
  void Function(String sourceId)? onStart,
  void Function(SourceProbeResult result)? onResult,
});

/// 直播多线路并发测速与自动优选控制器（对齐 Web 端 `useLiveProbe.ts`）
class LiveProbeController extends ChangeNotifier {
  static const int liveProbeTimeoutMs = 3200;
  static const int liveProbeConcurrency = 6;

  final LiveProbeRunnerFn _runner;
  bool _preferEnabled = true;
  bool _isProbing = false;
  int _runId = 0;
  ProbeCancelToken? _cancelToken;
  Map<int, SourceProbeResult> _probeByIndex = {};
  Set<int> _probingIndexes = {};
  int? _bestIndex;
  bool _manualLock = false;
  bool _playing = false;

  LiveProbeController({LiveProbeRunnerFn? runner}) : _runner = runner ?? probePlaySources;

  bool get preferEnabled => _preferEnabled;
  bool get isProbing => _isProbing;
  Map<int, SourceProbeResult> get probeByIndex => _probeByIndex;
  Set<int> get probingIndexes => _probingIndexes;
  int? get bestIndex => _bestIndex;

  void setPreferEnabled(bool enabled) {
    if (_preferEnabled == enabled) return;
    _preferEnabled = enabled;
    if (!enabled) {
      abortProbe();
    }
    notifyListeners();
  }

  void abortProbe() {
    _runId++;
    _cancelToken?.cancel();
    _cancelToken = null;
    if (_isProbing || _probingIndexes.isNotEmpty) {
      _isProbing = false;
      _probingIndexes = {};
      notifyListeners();
    }
  }

  void resetForChannel() {
    _runId++;
    _cancelToken?.cancel();
    _cancelToken = null;
    _isProbing = false;
    _probingIndexes = {};
    _probeByIndex = {};
    _bestIndex = null;
    _manualLock = false;
    _playing = false;
    notifyListeners();
  }

  void markManualLock() {
    _manualLock = true;
  }

  void markPlaying() {
    _playing = true;
  }

  Future<void> runProbe({
    required List<LiveStreamItem> streams,
    required int Function() getCurrentIndex,
    bool forceAutoSelect = false,
    void Function(int nextIndex, String label)? onSelectBest,
  }) async {
    if (streams.isEmpty) return;
    _runId++;
    _cancelToken?.cancel();
    final token = ProbeCancelToken();
    _cancelToken = token;
    final runId = _runId;

    _isProbing = true;
    _probeByIndex = {};
    _probingIndexes = {};
    _bestIndex = null;
    notifyListeners();

    final targets = [
      for (var i = 0; i < streams.length; i++)
        ProbeTarget(sourceId: '$i', url: streams[i].url),
    ];

    try {
      final results = await _runner(
        targets,
        timeoutMs: liveProbeTimeoutMs,
        concurrency: liveProbeConcurrency,
        cancelToken: token,
        onStart: (sourceId) {
          if (runId != _runId) return;
          final idx = int.tryParse(sourceId);
          if (idx == null) return;
          _probingIndexes = {..._probingIndexes, idx};
          notifyListeners();
        },
        onResult: (result) {
          if (runId != _runId) return;
          final idx = int.tryParse(result.sourceId);
          if (idx == null) return;
          final nextProbing = Set<int>.from(_probingIndexes)..remove(idx);
          _probingIndexes = nextProbing;
          _probeByIndex = {..._probeByIndex, idx: result};
          notifyListeners();
        },
      );
      if (runId != _runId || token.isCancelled) return;

      final best = pickBestProbeResult(results);
      if (best == null) {
        _bestIndex = null;
        return;
      }
      final nextBestIdx = int.tryParse(best.sourceId);
      if (nextBestIdx == null) return;
      _bestIndex = nextBestIdx;

      final activeIndex = getCurrentIndex();
      final shouldAutoSelect = forceAutoSelect || !_manualLock;
      if (!shouldAutoSelect || nextBestIdx == activeIndex) return;

      final currentResult = (activeIndex >= 0 && activeIndex < results.length)
          ? results[activeIndex]
          : null;
      final currentOk = currentResult?.status == ProbeStatus.ok;
      if (!_playing || !currentOk || best.score > (currentResult?.score ?? -1)) {
        onSelectBest?.call(nextBestIdx, formatProbeLabel(best));
      }
    } catch (_) {
      // 取消或网络异常静默收尾
    } finally {
      if (runId == _runId) {
        _isProbing = false;
        _probingIndexes = {};
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _runId++;
    _cancelToken?.cancel();
    _cancelToken = null;
    super.dispose();
  }
}
