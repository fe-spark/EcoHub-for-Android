import 'dart:async';
import 'http_client.dart';
import '../models/film_models.dart';
import '../models/api_parser.dart';
import '../services/server_compat.dart';

typedef ConfigListener = void Function(BasicConfig config);

/// 影视业务 API
class FilmApi {
  static BasicConfig? _siteConfig;
  static Future<BasicConfig>? _configFuture;
  static final List<ConfigListener> _configListeners = [];

  static void onConfigChange(ConfigListener listener) {
    if (!_configListeners.contains(listener)) {
      _configListeners.add(listener);
    }
  }

  static void offConfigChange(ConfigListener listener) {
    _configListeners.remove(listener);
  }

  static Future<HomeData> getHome() async {
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.home));
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '首页数据获取失败');
    }
    return ApiParser.parseHome(res.data);
  }

  static Future<List<CategoryItem>> getNavCategory() async {
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.categories));
    if (res.code != 0 || res.data is! List) return [];
    return ApiParser.parseCategories(res.data);
  }

  static Future<DailyUpdateResult> getDailyUpdates(
    int pid,
    int current, {
    int pageSize = 21,
  }) async {
    final params = {
      'pid': pid,
      'current': current,
      'pageSize': pageSize,
    };
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.dailyUpdates), params: params);
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '每日更新获取失败');
    }
    return ApiParser.parseDailyUpdate(res.data);
  }

  static BasicConfig notifyMaintenance([String hint = '']) {
    final prev = _siteConfig;
    _siteConfig = null;
    final trimmed = hint.trim();
    final resolvedHint = (trimmed.isNotEmpty && trimmed != 'HTTP 503')
        ? trimmed
        : (prev?.hint.isNotEmpty == true ? prev!.hint : '系统维护中，请稍后再试');
    final config = BasicConfig(
      siteName: prev?.siteName.isNotEmpty == true ? prev!.siteName : 'EcoHub',
      siteUrl: prev?.siteUrl ?? '',
      logo: prev?.logo ?? '',
      keyword: prev?.keyword ?? '',
      describe: prev?.describe ?? '',
      state: false,
      hint: resolvedHint,
      privateAccess: prev?.privateAccess ?? false,
    );
    for (final l in List<ConfigListener>.from(_configListeners)) {
      l(config);
    }
    return config;
  }

  static Future<BasicConfig> getSiteConfig({
    bool force = false,
    int timeoutMs = 15000,
  }) async {
    if (!force && _siteConfig != null) {
      return _siteConfig!;
    }
    if (_configFuture != null) {
      return _configFuture!;
    }
    _configFuture = () async {
      try {
        final res = await HttpClient.instance.get('/config/basic', timeoutMs: timeoutMs);
        if (res.code != 0 || res.data == null) {
          throw Exception(res.msg.isNotEmpty ? res.msg : '站点配置获取失败');
        }
        final config = ApiParser.parseBasicConfig(res.data);
        _siteConfig = config;
        for (final l in List<ConfigListener>.from(_configListeners)) {
          l(config);
        }
        return config;
      } catch (e) {
        if (HttpClient.isServiceMaintenanceError(e)) {
          return notifyMaintenance(e.toString());
        }
        rethrow;
      } finally {
        _configFuture = null;
      }
    }();
    return _configFuture!;
  }

  static void clearSiteConfig() {
    _siteConfig = null;
    _configFuture = null;
  }

  static Future<List<String>> getHotKeywords({int limit = 8}) async {
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.hotKeywords), params: {'limit': limit});
    return ApiParser.parseStringList(res.data);
  }

  static Future<SearchResult> searchFilm(String keyword, {int current = 1, String source = ''}) async {
    final params = {
      'keyword': keyword,
      'current': current,
      if (source.isNotEmpty) 'source': source,
    };
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.search), params: params);
    if (res.code != 0 || res.data == null) {
      return SearchResult(
        list: [],
        page: PageInfo(pageSize: 10, current: current, pageCount: 0, total: 0),
        error: '搜索失败',
      );
    }
    return ApiParser.parseSearch(res.data);
  }

  static Future<FilterResult> getFilter(Map<String, dynamic> query) async {
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.filter), params: query);
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '筛选数据获取失败');
    }
    return ApiParser.parseFilter(res.data);
  }

  static Future<PlayInfo> getPlayInfo(
    String id, {
    String playFrom = '',
    int episode = 0,
    String sid = '',
  }) async {
    // TODO(清理v2兼容): v2 旧版现场直连详情转发，停止支持 v2.x 后移除
    if ((id.isEmpty || id == '0') && sid.isNotEmpty) {
      return getLivePlayInfo(playFrom, sid, episode: episode);
    }
    final params = {
      'id': id,
      'playFrom': playFrom,
      'episode': episode,
      if (sid.isNotEmpty) 'sid': sid,
    };
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.playInfo), params: params, timeoutMs: 20000);
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '播放数据获取失败');
    }
    return ApiParser.parsePlay(res.data);
  }

  /// TODO(清理v2兼容): v2.x 旧版直播/现场详情与相关推荐接口，停止支持 v2.x 后连同 LivePlayPage 一并移除
  static Future<PlayInfo> getLivePlayInfo(
    String source,
    String sid, {
    int episode = 0,
  }) async {
    final params = {
      'source': source,
      'sid': sid,
      'episode': episode,
    };
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.livePlayInfo), params: params, timeoutMs: 20000);
    if (res.code != 0 || res.data == null) {
      throw Exception(res.msg.isNotEmpty ? res.msg : '现场播放数据获取失败');
    }
    return ApiParser.parsePlay(res.data);
  }

  static Future<List<MovieBasicInfo>> getRelate(String id) async {
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.related), params: {'id': id});
    if (res.code != 0 || res.data == null) return [];
    if (res.data is List) {
      return ApiParser.parseMovies(res.data);
    }
    return [];
  }

  static Future<List<MovieBasicInfo>> getLiveRelate(
    String source, {
    dynamic cid = 0,
    dynamic sid = 0,
  }) async {
    final params = {
      'source': source,
      'cid': cid ?? 0,
      'sid': sid ?? 0,
    };
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.liveRelate), params: params);
    if (res.data is List) {
      return ApiParser.parseMovies(res.data);
    }
    return [];
  }
  /// 获取指定影片分集弹幕列表及响应顶层的 meta，对齐 OHOS / Web 端。
  /// 支持传入手动指定的 animeId / animeTitle；接口返回失败码时抛出异常。
  static Future<({List<DanmakuComment> list, DanmakuMeta? meta})> getDanmaku(
    String mid,
    int episode,
    String title, {
    int animeId = 0,
    String animeTitle = '',
  }) async {
    if (!ServerCompat.instance.canDanmaku || mid.trim().isEmpty) return (list: <DanmakuComment>[], meta: null);
    final params = <String, dynamic>{
      'mid': mid,
      'episode': episode,
      'title': title,
    };
    if (animeId > 0) params['animeId'] = animeId;
    if (animeTitle.trim().isNotEmpty) params['animeTitle'] = animeTitle.trim();
    final res = await HttpClient.instance.get(ServerCompat.instance.endpoint(ApiEndpoint.danmaku), params: params, timeoutMs: 10000);
    if (res.code != 0 && res.code != 1) throw Exception(res.msg);
    final list = <DanmakuComment>[];
    if (res.data is List) {
      for (final item in res.data as List) {
        if (item is Map) {
          // 单条脏数据（字段类型不符）只跳过该条，不能让整批弹幕解析失败
          final c = DanmakuComment.tryParse(item);
          if (c != null) list.add(c);
        }
      }
    }
    return (list: list, meta: DanmakuMeta.fromJson(res.meta));
  }

  /// 发送弹幕入库，对齐 OHOS / Web 端
  static Future<bool> postDanmaku({
    required dynamic mid,
    required int episode,
    required double time,
    required String text,
    String color = '#FFFFFF',
    int mode = 0,
  }) async {
    if (!ServerCompat.instance.canDanmaku || '$mid'.trim().isEmpty) return false;
    final body = {
      'mid': mid,
      'episode': episode,
      'time': time,
      'text': text,
      'color': color,
      'mode': mode,
    };
    final res = await HttpClient.instance.post(ServerCompat.instance.endpoint(ApiEndpoint.danmaku), data: body);
    return res.code == 0;
  }
}
