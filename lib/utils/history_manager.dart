import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../api/http_client.dart';
import '../models/film_models.dart';
import 'server_config_manager.dart';

const String _keyHistory = 'film_history';
const int _maxHistory = 200;

/// 观看历史记录管理器：已登录时走服务端账号接口，未登录时走本地按源隔离存储（对齐 Web 端）
class HistoryManager {
  static Map<String, HistoryItem?> _cloudCache = {};
  static String _cloudKey = '';
  static final Map<String, String> _revisionMap = {};
  static final Map<String, Future<void>> _saveQueues = {};

  static bool get isCloud => ServerConfigManager.instance.hasAuthToken;

  static String _sessionKey() {
    if (!isCloud) return '';
    final manager = ServerConfigManager.instance;
    final origin = manager.getOrigin();
    if (origin.isEmpty) return '';
    final token = manager.authToken;
    final prefix = token.length > 8 ? token.substring(0, 8) : token;
    final uid = manager.currentUser?.id ?? 0;
    return 'cloud:$origin:$uid:$prefix';
  }

  static void _ensureCloudSession(String key) {
    if (_cloudKey != key) {
      _cloudKey = key;
      _cloudCache = {};
      _revisionMap.clear();
    }
  }

  static void resetCache() {
    _cloudKey = '';
    _cloudCache = {};
    _revisionMap.clear();
    _saveQueues.clear();
  }

  static String _dataKey() {
    return ServerConfigManager.instance.scopedKey(_keyHistory);
  }

  static bool _isValidMid(String id) => RegExp(r'^[1-9]\d*$').hasMatch(id.trim());

  static int _parseTimeMs(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty) return DateTime.now().millisecondsSinceEpoch;
    return DateTime.tryParse(text)?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
  }

  static HistoryItem _fromCloudJson(Map<String, dynamic> json) {
    return HistoryItem(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      picture: '${json['picture'] ?? ''}',
      sourceId: '${json['sourceId'] ?? ''}',
      episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
      episode: '${json['episode'] ?? ''}',
      currentTime: (json['currentTime'] as num?)?.toDouble() ?? 0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      timeStamp: _parseTimeMs(json['updatedAt']),
      revision: '${json['revision'] ?? ''}',
      unavailable: json['unavailable'] == true,
    );
  }

  static String _trimText(String raw, int maxLen) {
    final trimmed = raw.trim();
    return trimmed.length > maxLen ? trimmed.substring(0, maxLen) : trimmed;
  }

  static double _clampSeconds(double value) {
    if (value.isNaN || value.isInfinite || value < 0) return 0;
    return value > 864000 ? 864000 : value;
  }

  static Future<HistoryItem?> find(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    if (isCloud) {
      if (!_isValidMid(cleanId)) return null;
      final key = _sessionKey();
      if (key.isEmpty) return null;
      _ensureCloudSession(key);
      if (_cloudCache.containsKey(cleanId)) {
        return _cloudCache[cleanId];
      }
      try {
        final item = await _fetchSingleCloud(cleanId, key);
        return item;
      } catch (_) {
        return null;
      }
    }
    final map = await _readMap();
    return map[cleanId];
  }

  static Future<List<HistoryItem>> list() async {
    if (isCloud) {
      final key = _sessionKey();
      if (key.isEmpty) return [];
      _ensureCloudSession(key);
      // 走分页接口（pageSize 上限 100，服务端默认历史上限 500），确保已下架/隐藏分类的记录也能返回以便用户识别和清理
      const pageSize = 100;
      const maxPages = 5;
      final items = <HistoryItem>[];
      final nextCache = <String, HistoryItem?>{};
      for (var page = 1; page <= maxPages; page++) {
        final res = await HttpClient.instance.get(
          '/account/history',
          params: {'current': '$page', 'pageSize': '$pageSize'},
        );
        if (res.code != 0 || res.data is! Map) {
          throw Exception(res.msg.isNotEmpty ? res.msg : '无法读取观看历史');
        }
        final data = res.data as Map;
        final rawList = data['list'];
        if (rawList is! List) {
          throw Exception(res.msg.isNotEmpty ? res.msg : '无法读取观看历史');
        }
        for (final raw in rawList) {
          Map<String, dynamic>? map;
          if (raw is Map<String, dynamic>) {
            map = raw;
          } else if (raw is Map) {
            map = raw.map((k, v) => MapEntry('$k', v));
          }
          if (map == null) continue;
          final item = _fromCloudJson(map);
          if (item.id.isEmpty) continue;
          items.add(item);
          if (!item.unavailable) {
            nextCache[item.id] = item;
            if (item.revision.isNotEmpty) {
              _revisionMap['$key:${item.id}'] = item.revision;
            }
          }
        }
        final total = (data['total'] as num?)?.toInt() ?? items.length;
        if (rawList.isEmpty || items.length >= total || rawList.length < pageSize) {
          break;
        }
      }
      items.sort((a, b) => b.timeStamp.compareTo(a.timeStamp));
      if (key == _sessionKey()) {
        _cloudCache = nextCache;
      }
      return items;
    }
    final map = await _readMap();
    final items = map.values.toList();
    items.sort((a, b) => b.timeStamp.compareTo(a.timeStamp));
    return items;
  }

  static Future<void> save(HistoryItem item) async {
    final cleanId = item.id.trim();
    if (cleanId.isEmpty) return;
    if (isCloud) {
      if (!_isValidMid(cleanId)) return;
      final key = _sessionKey();
      if (key.isEmpty) return;
      final queueKey = '$key:$cleanId';
      final prevTask = _saveQueues[queueKey] ?? Future<void>.value();
      final nextTask = prevTask.then((_) => _saveCloud(item, cleanId, key));
      _saveQueues[queueKey] = nextTask;
      try {
        await nextTask;
      } finally {
        if (_saveQueues[queueKey] == nextTask) {
          _saveQueues.remove(queueKey);
        }
      }
      return;
    }
    final map = await _readMap();
    map[cleanId] = item;
    final entries = map.values.toList();
    entries.sort((a, b) => b.timeStamp.compareTo(a.timeStamp));
    final trimmed = <String, HistoryItem>{};
    final limit = entries.length > _maxHistory ? _maxHistory : entries.length;
    for (var i = 0; i < limit; i++) {
      trimmed[entries[i].id] = entries[i];
    }
    await _writeMap(trimmed);
  }

  static Future<void> _saveCloud(HistoryItem item, String mid, String key) async {
    if (key != _sessionKey()) return;
    _ensureCloudSession(key);
    final revKey = '$key:$mid';
    var baseRevision = _revisionMap[revKey] ?? item.revision;
    if (baseRevision.isEmpty && !_cloudCache.containsKey(mid)) {
      try {
        final existing = await _fetchSingleCloud(mid, key);
        baseRevision = existing?.revision ?? '';
      } catch (_) {}
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      final body = {
        'sourceId': _trimText(item.sourceId, 96),
        'episodeIndex': item.episodeIndex < 0 ? 0 : (item.episodeIndex > 100000 ? 100000 : item.episodeIndex),
        'episode': _trimText(item.episode, 128),
        'currentTime': _clampSeconds(item.currentTime),
        'duration': _clampSeconds(item.duration),
        'baseRevision': baseRevision,
      };
      try {
        final res = await HttpClient.instance.put('/account/history/$mid', data: body);
        if (res.code == 0 && res.data is Map && key == _sessionKey()) {
          final data = res.data as Map;
          final nextRev = '${data['revision'] ?? ''}';
          if (nextRev.isNotEmpty) {
            _revisionMap[revKey] = nextRev;
          }
          _cloudCache[mid] = HistoryItem(
            id: mid,
            name: item.name,
            picture: item.picture,
            sourceId: item.sourceId,
            sourceName: item.sourceName,
            episodeIndex: item.episodeIndex,
            episode: item.episode,
            currentTime: _clampSeconds(item.currentTime),
            duration: _clampSeconds(item.duration),
            timeStamp: item.timeStamp,
            revision: nextRev,
          );
        }
        return;
      } catch (e) {
        if (e is HttpStatusException && e.statusCode == 409 && attempt == 0) {
          try {
            final latest = await _fetchSingleCloud(mid, key);
            baseRevision = latest?.revision ?? '';
            continue;
          } catch (_) {
            return;
          }
        }
        debugPrint('[HistoryManager] save cloud failed: $e');
        return;
      }
    }
  }

  static Future<HistoryItem?> _fetchSingleCloud(String mid, String key) async {
    final res = await HttpClient.instance.get('/account/history', params: {'mid': mid});
    if (res.code != 0 || res.data is! List) {
      return null;
    }
    HistoryItem? found;
    final list = res.data as List;
    if (list.isNotEmpty) {
      final raw = list.first;
      if (raw is Map<String, dynamic>) {
        found = _fromCloudJson(raw);
      } else if (raw is Map) {
        found = _fromCloudJson(raw.map((k, v) => MapEntry('$k', v)));
      }
    }
    if (key == _sessionKey()) {
      _cloudCache[mid] = found;
      if (found != null && found.revision.isNotEmpty) {
        _revisionMap['$key:$mid'] = found.revision;
      } else {
        _revisionMap.remove('$key:$mid');
      }
    }
    return found;
  }

  static Future<void> remove(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return;
    if (isCloud) {
      if (!_isValidMid(cleanId)) return;
      final key = _sessionKey();
      final res = await HttpClient.instance.delete('/account/history/$cleanId');
      if (res.code != 0) {
        throw Exception(res.msg.isNotEmpty ? res.msg : '删除观看历史失败');
      }
      if (key == _sessionKey()) {
        _cloudCache.remove(cleanId);
        _revisionMap.remove('$key:$cleanId');
      }
      return;
    }
    final map = await _readMap();
    map.remove(cleanId);
    await _writeMap(map);
  }

  static Future<void> clear() async {
    if (isCloud) {
      final key = _sessionKey();
      final res = await HttpClient.instance.delete('/account/history');
      if (res.code != 0) {
        throw Exception(res.msg.isNotEmpty ? res.msg : '清空观看历史失败');
      }
      if (key == _sessionKey()) {
        _cloudCache.clear();
        _revisionMap.clear();
      }
      return;
    }
    await _writeMap({});
  }

  static Future<Map<String, HistoryItem>> _readMap() async {
    final key = _dataKey();
    if (key.isEmpty) return {};
    final pref = ServerConfigManager.instance.preferences;
    if (pref == null) await ServerConfigManager.instance.init();
    try {
      final raw = ServerConfigManager.instance.preferences?.getString(key) ?? '{}';
      final Map<String, dynamic> parsed = jsonDecode(raw);
      final result = <String, HistoryItem>{};
      parsed.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          result[k] = HistoryItem.fromJson(v);
        } else if (v is Map) {
          result[k] = HistoryItem.fromJson(v.map((ik, iv) => MapEntry('$ik', iv)));
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> _writeMap(Map<String, HistoryItem> map) async {
    final key = _dataKey();
    if (key.isEmpty) return;
    final pref = ServerConfigManager.instance.preferences;
    if (pref == null) await ServerConfigManager.instance.init();
    try {
      final data = map.map((k, v) => MapEntry(k, v.toJson()));
      await ServerConfigManager.instance.preferences?.setString(key, jsonEncode(data));
    } catch (_) {}
  }
}
