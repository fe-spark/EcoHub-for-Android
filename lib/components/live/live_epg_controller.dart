import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api/live_api.dart';
import '../../models/live_models.dart';

/// 直播 EPG 当前节目与节目单状态控制器（分批拉取 + 定时静默刷新）
class LiveEpgController extends ChangeNotifier {
  static const int _batchSize = 50;
  static const Duration _refreshInterval = Duration(seconds: 60);

  final Map<String, LiveEpgNow> _nowMap = {};
  final Set<String> _requestedKeys = {};
  final Set<String> _channelKeys = {};
  List<LiveEpgProgram> _programs = const [];
  String _activeKey = '';
  bool _programsLoading = false;
  int _programSeq = 0;
  int _nowSeq = 0;
  bool _disposed = false;
  Timer? _timer;

  Map<String, LiveEpgNow> get nowMap => _nowMap;
  List<LiveEpgProgram> get programs => _programs;
  bool get programsLoading => _programsLoading;

  LiveEpgNow? nowOf(String key) => key.isEmpty ? null : _nowMap[key];

  LiveEpgController() {
    _timer = Timer.periodic(_refreshInterval, (_) {
      if (_channelKeys.isNotEmpty) {
        loadNowForKeys(_channelKeys.toList(), force: true);
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void reset() {
    _nowSeq++;
    _programSeq++;
    _nowMap.clear();
    _requestedKeys.clear();
    _channelKeys.clear();
    _programs = const [];
    _activeKey = '';
    _programsLoading = false;
    _notify();
  }

  Future<void> loadNowForKeys(List<String> keys, {bool force = false}) async {
    final unique = <String>[];
    final seen = <String>{};
    for (final raw in keys) {
      final k = raw.trim();
      if (k.isNotEmpty && seen.add(k)) {
        unique.add(k);
      }
    }
    _channelKeys.addAll(unique);
    if (unique.isEmpty) return;
    final target = force ? unique : unique.where((k) => !_requestedKeys.contains(k)).toList();
    if (target.isEmpty) return;
    _requestedKeys.addAll(target);
    final seq = _nowSeq;

    for (var i = 0; i < target.length; i += _batchSize) {
      if (_disposed || seq != _nowSeq) return;
      final end = (i + _batchSize < target.length) ? i + _batchSize : target.length;
      final chunk = target.sublist(i, end);
      try {
        final fetched = await LiveApi.getEpgNow(chunk);
        if (_disposed || seq != _nowSeq) return;
        var changed = false;
        for (final k in chunk) {
          final nextItem = fetched[k];
          if (nextItem != null) {
            _nowMap[k] = nextItem;
            changed = true;
          } else if (force && _nowMap.containsKey(k)) {
            _nowMap.remove(k);
            changed = true;
          }
        }
        if (changed) _notify();
      } catch (_) {
        if (!force) {
          for (final k in chunk) {
            _requestedKeys.remove(k);
          }
        }
      }
    }
  }

  Future<void> loadPrograms(String key, {bool force = false}) async {
    final trimmed = key.trim();
    if (!force && trimmed == _activeKey && (_programsLoading || _programs.isNotEmpty)) {
      return;
    }
    _activeKey = trimmed;
    final seq = ++_programSeq;
    if (trimmed.isEmpty) {
      _programs = const [];
      _programsLoading = false;
      _notify();
      return;
    }
    _programsLoading = true;
    _notify();
    try {
      final list = await LiveApi.getChannelEpg(trimmed);
      if (_disposed || seq != _programSeq) return;
      _programs = list;
    } catch (_) {
      if (_disposed || seq != _programSeq) return;
      _programs = const [];
    } finally {
      if (!_disposed && seq == _programSeq) {
        _programsLoading = false;
        _notify();
      }
    }
  }
}
