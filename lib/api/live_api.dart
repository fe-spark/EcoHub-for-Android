import '../models/live_models.dart';
import '../services/server_compat.dart';
import 'http_client.dart';

/// 电视直播接口封装
class LiveApi {
  static const int defaultPageSize = 200;

  /// 获取聚合直播频道列表；服务端基于原生客户端 UA 自动保留 HTTP 与 HTTPS 全部线路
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
}
