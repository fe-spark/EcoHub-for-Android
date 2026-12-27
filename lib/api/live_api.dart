import '../models/live_models.dart';
import '../services/server_compat.dart';
import 'http_client.dart';

/// 电视直播接口封装
class LiveApi {
  // 对齐服务端 maxLivePageSize=2000，常规规模单次拉全并在本地筛选
  static const int defaultPageSize = 2000;

  /// 获取聚合直播频道列表；服务端保留 HTTP 与 HTTPS 全部线路
  static Future<LiveChannelsPage> getChannels({
    String group = '',
    String keyword = '',
    int page = 1,
    int pageSize = defaultPageSize,
    int timeoutMs = 15000,
  }) async {
    final params = <String, dynamic>{
      if (group.trim().isNotEmpty) 'group': group.trim(),
      if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
      'page': page < 1 ? 1 : page,
      'pageSize': pageSize.clamp(1, defaultPageSize),
    };
    final res = await HttpClient.instance.get(
      ServerCompat.instance.endpoint(ApiEndpoint.liveChannels),
      params: params,
      timeoutMs: timeoutMs,
    );
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '直播频道获取失败');
    }
    return LiveChannelsPage.fromJson(res.data);
  }

  /// 批量获取频道当前节目与进度
  static Future<Map<String, LiveEpgNow>> getEpgNow(
    List<String> keys, {
    int timeoutMs = 10000,
  }) async {
    final clean = keys.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (clean.isEmpty) return const {};
    final res = await HttpClient.instance.get(
      ServerCompat.instance.endpoint(ApiEndpoint.liveEpgNow),
      params: {'keys': clean.join(',')},
      timeoutMs: timeoutMs,
    );
    if (res.code != 0 || res.data is! Map) {
      return const {};
    }
    final out = <String, LiveEpgNow>{};
    final map = res.data as Map;
    map.forEach((key, value) {
      if (value is Map) {
        out['$key'] = LiveEpgNow.fromJson(Map<String, dynamic>.from(value));
      }
    });
    return out;
  }

  /// 获取单频道当日节目单
  static Future<List<LiveEpgProgram>> getChannelEpg(
    String key, {
    int timeoutMs = 10000,
  }) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return const [];
    final res = await HttpClient.instance.get(
      ServerCompat.instance.endpoint(ApiEndpoint.liveEpg),
      params: {'key': trimmed},
      timeoutMs: timeoutMs,
    );
    if (res.code != 0 || res.data is! Map) {
      return const [];
    }
    final raw = (res.data as Map)['programs'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => LiveEpgProgram.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.title.isNotEmpty)
        .toList();
  }
}
