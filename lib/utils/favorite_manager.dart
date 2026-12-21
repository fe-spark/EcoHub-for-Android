import 'package:flutter/foundation.dart';
import '../api/http_client.dart';
import '../models/film_models.dart';
import 'server_config_manager.dart';

const int _cloudPageSize = 100;
const int _maxCloudPages = 3;

/// 收藏管理器：已登录时走服务端账号接口，未登录时保持空状态（对齐 Web 端）
class FavoriteManager {
  static final List<VoidCallback> _listeners = [];
  static Map<String, FavoriteItem>? _cachedMap;
  static String _cachedKey = '';
  static Future<Map<String, FavoriteItem>>? _inflight;
  static String _inflightKey = '';
  static final ValueNotifier<int> favoriteVersion = ValueNotifier<int>(0);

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

  static bool _isValidMid(String id) => RegExp(r'^[1-9]\d*$').hasMatch(id.trim());

  static int _parseTimeMs(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty) return DateTime.now().millisecondsSinceEpoch;
    final parsed = DateTime.tryParse(text);
    return parsed?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
  }

  static FavoriteItem _fromCloudJson(Map<String, dynamic> json) {
    return FavoriteItem(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      picture: '${json['picture'] ?? ''}',
      createdAt: _parseTimeMs(json['createdAt']),
      unavailable: json['unavailable'] == true,
    );
  }

  static void onFavoriteChange(VoidCallback cb) {
    if (!_listeners.contains(cb)) {
      _listeners.add(cb);
    }
  }

  static void offFavoriteChange(VoidCallback cb) {
    _listeners.remove(cb);
  }

  static void resetCache() {
    _cachedMap = null;
    _cachedKey = '';
    _inflight = null;
    _inflightKey = '';
    _notify();
  }

  static void _notify() {
    favoriteVersion.value++;
    for (final cb in List<VoidCallback>.from(_listeners)) {
      try {
        cb();
      } catch (_) {}
    }
  }

  static bool isFavoriteSync(String id) {
    if (id.isEmpty || !isCloud) return false;
    final map = _cachedMap;
    if (map != null && _cachedKey == _sessionKey()) {
      return map.containsKey(id);
    }
    return false;
  }

  static Future<void> preload() async {
    final key = _sessionKey();
    if (key.isEmpty) {
      if (_cachedMap != null || _cachedKey.isNotEmpty) {
        _cachedMap = null;
        _cachedKey = '';
        _notify();
      }
      return;
    }
    try {
      await _readMap();
      _notify();
    } catch (_) {}
  }

  static Future<bool> isFavorite(String id) async {
    if (id.isEmpty || !isCloud) return false;
    final key = _sessionKey();
    if (_cachedMap != null && _cachedKey == key) {
      return _cachedMap!.containsKey(id);
    }
    if (!_isValidMid(id)) return false;
    try {
      final res = await HttpClient.instance.get(
        '/account/favorites',
        params: {'statusOnly': '1', 'mid': id},
      );
      if (res.code == 0 && res.data is Map) {
        return (res.data as Map)['saved'] == true;
      }
    } catch (_) {}
    return false;
  }

  static Future<FavoriteItem?> find(String id) async {
    if (id.isEmpty || !isCloud) return null;
    final map = await _readMap();
    return map[id];
  }

  static Future<List<FavoriteItem>> list({bool force = false}) async {
    if (!isCloud) return [];
    final map = await _readMap(force: force);
    final items = map.values.toList();
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  static Future<bool> toggle(FavoriteItem item) async {
    final exists = await isFavorite(item.id);
    if (exists) {
      await remove(item.id);
      return false;
    }
    await save(item);
    return true;
  }

  static Future<void> save(FavoriteItem item) async {
    if (!isCloud) throw StateError('请先登录');
    final id = item.id.trim();
    if (!_isValidMid(id)) throw StateError('影片编号无效');
    final key = _sessionKey();
    final res = await HttpClient.instance.put('/account/favorites/$id');
    if (res.code != 0) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '收藏失败');
    }
    if (key == _sessionKey()) {
      final next = Map<String, FavoriteItem>.from(_cachedMap ?? {});
      next[id] = item;
      _cachedMap = next;
      _cachedKey = key;
      _notify();
    }
  }

  static Future<void> remove(String id) async {
    if (!isCloud) throw StateError('请先登录');
    final cleanId = id.trim();
    if (!_isValidMid(cleanId)) return;
    final key = _sessionKey();
    final res = await HttpClient.instance.delete('/account/favorites/$cleanId');
    if (res.code != 0) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '取消收藏失败');
    }
    if (key == _sessionKey() && _cachedMap != null && _cachedKey == key) {
      final next = Map<String, FavoriteItem>.from(_cachedMap!);
      next.remove(cleanId);
      _cachedMap = next;
      _notify();
    }
  }

  static Future<void> clear() async {
    if (!isCloud) throw StateError('请先登录');
    final key = _sessionKey();
    final res = await HttpClient.instance.post(
      '/account/favorites/remove',
      data: {'ids': <String>[], 'all': true},
    );
    if (res.code != 0) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '清空收藏失败');
    }
    if (key == _sessionKey()) {
      _cachedMap = {};
      _cachedKey = key;
      _notify();
    }
  }

  static Future<Map<String, FavoriteItem>> _readMap({bool force = false}) async {
    final key = _sessionKey();
    if (key.isEmpty) {
      _cachedMap = null;
      _cachedKey = '';
      return {};
    }
    if (!force && _cachedMap != null && _cachedKey == key) {
      return _cachedMap!;
    }
    if (!force && _inflight != null && _inflightKey == key) {
      return _inflight!;
    }
    final future = _fetchAllCloud(key);
    _inflight = future;
    _inflightKey = key;
    try {
      return await future;
    } finally {
      if (_inflight == future) {
        _inflight = null;
        _inflightKey = '';
      }
    }
  }

  static Future<Map<String, FavoriteItem>> _fetchAllCloud(String key) async {
    final result = <String, FavoriteItem>{};
    var total = 0;
    for (var page = 1; page <= _maxCloudPages; page++) {
      final res = await HttpClient.instance.get(
        '/account/favorites',
        params: {'current': page, 'pageSize': _cloudPageSize},
      );
      if (res.code != 0 || res.data is! Map) {
        throw Exception(res.msg.isNotEmpty ? res.msg : '无法读取收藏');
      }
      final data = res.data as Map;
      total = (data['total'] as num?)?.toInt() ?? 0;
      final list = data['list'];
      if (list is! List || list.isEmpty) break;
      for (final raw in list) {
        if (raw is Map<String, dynamic>) {
          final item = _fromCloudJson(raw);
          if (item.id.isNotEmpty) result[item.id] = item;
        } else if (raw is Map) {
          final item = _fromCloudJson(raw.map((k, v) => MapEntry('$k', v)));
          if (item.id.isNotEmpty) result[item.id] = item;
        }
      }
      if (list.length < _cloudPageSize || result.length >= total) break;
    }
    if (key == _sessionKey()) {
      _cachedMap = result;
      _cachedKey = key;
    }
    return result;
  }
}
