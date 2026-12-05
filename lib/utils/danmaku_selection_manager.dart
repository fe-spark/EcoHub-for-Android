import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'server_config_manager.dart';

/// 观看者手动确认的全网弹幕作品绑定记录
class DanmakuSelection {
  final int animeId;
  final String animeTitle;
  final int updatedAt;

  const DanmakuSelection({
    this.animeId = 0,
    required this.animeTitle,
    this.updatedAt = 0,
  });

  Map<String, dynamic> toJson() => {
        if (animeId > 0) 'animeId': animeId,
        'animeTitle': animeTitle,
        'updatedAt': updatedAt,
      };

  static DanmakuSelection? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final title = '${raw['animeTitle'] ?? ''}'.trim();
    final idRaw = raw['animeId'];
    final id = (idRaw is num) ? idRaw.toInt() : (int.tryParse('$idRaw') ?? 0);
    if (title.isEmpty && id <= 0) return null;
    final tsRaw = raw['updatedAt'];
    final ts = (tsRaw is num) ? tsRaw.toInt() : (int.tryParse('$tsRaw') ?? 0);
    return DanmakuSelection(
      animeId: id > 0 ? id : 0,
      animeTitle: title,
      updatedAt: ts,
    );
  }
}

/// 按影片 ID 本地记住手动确认的全网弹幕作品（对齐 Web `danmakuSelection.ts`）
class DanmakuSelectionManager {
  DanmakuSelectionManager._();

  static final DanmakuSelectionManager instance = DanmakuSelectionManager._();
  static const String _prefPrefix = 'ecohub:danmaku-selection';
  static const int _maxEntries = 200;

  final Map<String, Map<String, DanmakuSelection>> _cache = {};
  final Map<String, Future<Map<String, DanmakuSelection>>> _inFlight = {};
  final Map<String, Future<void>> _writeChains = {};

  @visibleForTesting
  void resetCache() {
    _cache.clear();
    _inFlight.clear();
    _writeChains.clear();
  }

  String _storageKey() {
    final scope = ServerConfigManager.instance.storageScope();
    return scope.isEmpty ? _prefPrefix : '${_prefPrefix}_$scope';
  }

  Future<Map<String, DanmakuSelection>> _loadMap(String storageKey) {
    final hit = _cache[storageKey];
    if (hit != null) return Future.value(Map<String, DanmakuSelection>.of(hit));

    final existing = _inFlight[storageKey];
    if (existing != null) {
      return existing.then((m) => Map<String, DanmakuSelection>.of(m));
    }

    final future = _readFromDisk(storageKey).whenComplete(() {
      _inFlight.remove(storageKey);
    });
    _inFlight[storageKey] = future;
    return future.then((m) => Map<String, DanmakuSelection>.of(m));
  }

  Future<Map<String, DanmakuSelection>> _readFromDisk(String storageKey) async {
    final out = <String, DanmakuSelection>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final item = DanmakuSelection.fromJson(v);
            if (item != null) {
              out['$k'] = item;
            }
          });
        }
      }
      _cache[storageKey] = out;
    } catch (_) {}
    return out;
  }

  Future<void> _enqueueWrite(String storageKey, Future<void> Function() task) {
    final prev = _writeChains[storageKey] ?? Future.value();
    final next = prev.catchError((_) {}).then((_) => task());
    _writeChains[storageKey] = next;
    return next.whenComplete(() {
      if (identical(_writeChains[storageKey], next)) {
        _writeChains.remove(storageKey);
      }
    });
  }

  Future<void> _persistMap(String storageKey, Map<String, DanmakuSelection> map) async {
    if (map.length > _maxEntries) {
      final entries = map.entries.toList()
        ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
      map
        ..clear()
        ..addEntries(entries.take(_maxEntries));
    }
    _cache[storageKey] = map;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = map.map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(storageKey, jsonEncode(payload));
    } catch (_) {}
  }

  Future<DanmakuSelection?> load(String filmId) async {
    final id = filmId.trim();
    if (id.isEmpty) return null;
    final map = await _loadMap(_storageKey());
    return map[id];
  }

  Future<void> save(String filmId, {int animeId = 0, required String animeTitle}) {
    final id = filmId.trim();
    final cleanTitle = animeTitle.trim();
    if (id.isEmpty || (cleanTitle.isEmpty && animeId <= 0)) return Future.value();
    final key = _storageKey();
    return _enqueueWrite(key, () async {
      final map = await _loadMap(key);
      map[id] = DanmakuSelection(
        animeId: animeId > 0 ? animeId : 0,
        animeTitle: cleanTitle,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await _persistMap(key, map);
    });
  }

  Future<void> clear(String filmId) {
    final id = filmId.trim();
    if (id.isEmpty) return Future.value();
    final key = _storageKey();
    return _enqueueWrite(key, () async {
      final map = await _loadMap(key);
      if (!map.containsKey(id)) return;
      map.remove(id);
      await _persistMap(key, map);
    });
  }
}
