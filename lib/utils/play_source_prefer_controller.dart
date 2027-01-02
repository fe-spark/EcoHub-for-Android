import 'package:flutter/foundation.dart';
import '../models/film_models.dart';
import '../services/play_source_probe.dart';

/// 播放页多线路静默测速控制器（自动后台测速，不自动切源，不因切源中断，支持切源单独重测）
class PlaySourcePreferController extends ChangeNotifier {
  bool _isProbing = false;
  int _filmEpoch = 0;
  int _totalTargets = 0;
  int _doneTargets = 0;
  ProbeCancelToken? _cancelToken;
  Map<String, SourceProbeResult> _probeBySourceId = {};
  Set<String> _probingSourceIds = {};
  final Set<String> _singleProbingIds = {};
  String _preferredSourceId = '';
  String _statusText = '';

  bool get isProbing => _isProbing;
  Map<String, SourceProbeResult> get probeBySourceId => _probeBySourceId;
  Set<String> get probingSourceIds => _probingSourceIds;
  String get preferredSourceId => _preferredSourceId;
  String get statusText => _statusText;

  /// 收集当前集数下具备有效播放链接的候选线路，并将指定优先线路排到首位
  static List<ProbeTarget> collectTargets(
    List<PlaySource> sources,
    int episodeIndex, {
    String? prioritySourceId,
  }) {
    final targets = <ProbeTarget>[];
    for (final source in sources) {
      if (episodeIndex < 0 || episodeIndex >= source.linkList.length) continue;
      final link = source.linkList[episodeIndex].link.trim();
      if (link.isEmpty) continue;
      targets.add(ProbeTarget(sourceId: source.id, url: link));
    }
    final priorityId = prioritySourceId?.trim() ?? '';
    if (priorityId.isNotEmpty) {
      final priorityIdx = targets.indexWhere((t) => t.sourceId == priorityId);
      // 将当前正在播放的源提前到测速队列首位，其余保持原顺序
      if (priorityIdx > 0) {
        final current = targets.removeAt(priorityIdx);
        targets.insert(0, current);
      }
    }
    return targets;
  }

  ProbeCancelToken _ensureToken() {
    final existing = _cancelToken;
    if (existing != null && !existing.isCancelled) return existing;
    final next = ProbeCancelToken();
    _cancelToken = next;
    return next;
  }

  void _refreshSummary(List<PlaySource> sources) {
    final best = pickBestProbeResult(_probeBySourceId.values.toList());
    _preferredSourceId = best?.sourceId ?? '';
    if (_isProbing) return;
    if (best == null) {
      _statusText = '暂无可用线路测速结果';
    } else {
      final bestName = sources.firstWhere(
        (s) => s.id == best.sourceId,
        orElse: () => PlaySource(id: best.sourceId, sourceId: best.sourceId, name: best.sourceId, linkList: const []),
      ).name;
      _statusText = '最快 · $bestName';
    }
  }

  /// 发起全量静默测速；已在测速中时忽略重复触发，不允许中途打断
  Future<void> startProbe({
    required List<PlaySource> sources,
    required int episodeIndex,
    String? prioritySourceId,
  }) async {
    if (_isProbing) return;
    final targets = collectTargets(sources, episodeIndex, prioritySourceId: prioritySourceId);
    final targetIds = targets.map((t) => t.sourceId).toSet();
    final initialMap = <String, SourceProbeResult>{};
    // 缺少当前集数或链接为空的线路直接标记 skipped，避免一直停留在「待测速」
    for (final s in sources) {
      if (!targetIds.contains(s.id)) {
        initialMap[s.id] = SourceProbeResult(sourceId: s.id, status: ProbeStatus.skipped);
      }
    }
    if (targets.isEmpty) {
      _probeBySourceId = initialMap;
      _probingSourceIds = {};
      _preferredSourceId = '';
      _statusText = '暂无可用线路测速结果';
      notifyListeners();
      return;
    }
    if (sources.length <= 1) {
      _clearResults();
      return;
    }

    final token = _ensureToken();
    final epoch = _filmEpoch;

    _isProbing = true;
    _totalTargets = targets.length;
    _doneTargets = 0;
    _probeBySourceId = initialMap;
    _probingSourceIds = Set<String>.from(_singleProbingIds);
    _preferredSourceId = '';
    _statusText = '测速中 0/$_totalTargets';
    notifyListeners();

    try {
      await probePlaySources(
        targets,
        cancelToken: token,
        onStart: (sourceId) {
          if (epoch != _filmEpoch || token.isCancelled) return;
          _probingSourceIds = {..._probingSourceIds, sourceId};
          notifyListeners();
        },
        onResult: (result) {
          if (epoch != _filmEpoch || token.isCancelled) return;
          _doneTargets++;
          final nextProbing = Set<String>.from(_probingSourceIds)..remove(result.sourceId);
          _probingSourceIds = nextProbing;
          _probeBySourceId = {..._probeBySourceId, result.sourceId: result};
          _statusText = '测速中 $_doneTargets/$_totalTargets';
          notifyListeners();
        },
      );

      if (epoch != _filmEpoch || token.isCancelled) return;
      for (final t in targets) {
        _probeBySourceId.putIfAbsent(
          t.sourceId,
          () => SourceProbeResult(sourceId: t.sourceId, status: ProbeStatus.unreachable),
        );
      }
      _isProbing = false;
      _probingSourceIds = Set<String>.from(_singleProbingIds);
      _refreshSummary(sources);
      notifyListeners();
    } finally {
      if (epoch == _filmEpoch) {
        _isProbing = false;
        _probingSourceIds = Set<String>.from(_singleProbingIds);
        notifyListeners();
      }
    }
  }

  /// 切换源时单独重新测试指定源，不中断正在进行的批量测速
  Future<void> probeSingle({
    required List<PlaySource> sources,
    required String sourceId,
    required int episodeIndex,
  }) async {
    if (sources.length <= 1) return;
    final cleanId = sourceId.trim();
    if (cleanId.isEmpty || _probingSourceIds.contains(cleanId) || _singleProbingIds.contains(cleanId)) {
      return;
    }
    PlaySource? targetSource;
    for (final s in sources) {
      if (s.id == cleanId) {
        targetSource = s;
        break;
      }
    }
    if (targetSource == null || episodeIndex < 0 || episodeIndex >= targetSource.linkList.length) {
      return;
    }
    final link = targetSource.linkList[episodeIndex].link.trim();
    if (link.isEmpty) return;

    final token = _ensureToken();
    final epoch = _filmEpoch;
    _singleProbingIds.add(cleanId);
    _probingSourceIds = {..._probingSourceIds, cleanId};
    notifyListeners();

    try {
      final results = await probePlaySources(
        [ProbeTarget(sourceId: cleanId, url: link)],
        cancelToken: token,
      );
      if (epoch != _filmEpoch || token.isCancelled || results.isEmpty) return;
      _probeBySourceId = {..._probeBySourceId, cleanId: results.first};
      _singleProbingIds.remove(cleanId);
      final nextProbing = Set<String>.from(_probingSourceIds)..remove(cleanId);
      _probingSourceIds = nextProbing;
      _refreshSummary(sources);
      notifyListeners();
    } finally {
      _singleProbingIds.remove(cleanId);
      if (epoch == _filmEpoch) {
        final nextProbing = Set<String>.from(_probingSourceIds)..remove(cleanId);
        _probingSourceIds = nextProbing;
        notifyListeners();
      }
    }
  }

  void _clearResults() {
    final had = _probeBySourceId.isNotEmpty || _preferredSourceId.isNotEmpty || _statusText.isNotEmpty;
    _probeBySourceId = {};
    _probingSourceIds = {};
    _singleProbingIds.clear();
    _preferredSourceId = '';
    _statusText = '';
    if (had) notifyListeners();
  }

  /// 切换影片时取消旧影片测速并清空结果
  void resetForFilm() {
    _filmEpoch++;
    _cancelToken?.cancel();
    _cancelToken = null;
    _isProbing = false;
    _probeBySourceId = {};
    _probingSourceIds = {};
    _singleProbingIds.clear();
    _preferredSourceId = '';
    _statusText = '';
    notifyListeners();
  }

  @override
  void dispose() {
    _filmEpoch++;
    _cancelToken?.cancel();
    super.dispose();
  }
}
