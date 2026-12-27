enum ApiEndpoint {
  home,
  dailyUpdates,
  categories,
  categoryOverview,
  playInfo,
  related,
  search,
  filter,
  hotKeywords,
  statsView,
  danmaku,
  liveChannels,
  liveEpgNow,
  liveEpg,
}

/// 服务端接口路径映射
class ServerCompat {
  static final ServerCompat instance = ServerCompat._();
  ServerCompat._();

  String endpoint(ApiEndpoint ep) {
    switch (ep) {
      case ApiEndpoint.home:
        return '/home';
      case ApiEndpoint.dailyUpdates:
        return '/daily-updates';
      case ApiEndpoint.categories:
        return '/categories';
      case ApiEndpoint.categoryOverview:
        return '/categories/overview';
      case ApiEndpoint.playInfo:
        return '/films/play-info';
      case ApiEndpoint.related:
        return '/films/related';
      case ApiEndpoint.search:
        return '/films/search';
      case ApiEndpoint.filter:
        return '/films/filter';
      case ApiEndpoint.hotKeywords:
        return '/search/hot-keywords';
      case ApiEndpoint.statsView:
        return '/stats/view';
      case ApiEndpoint.danmaku:
        return '/film/danmaku';
      case ApiEndpoint.liveChannels:
        return '/live/channels';
      case ApiEndpoint.liveEpgNow:
        return '/live/epg/now';
      case ApiEndpoint.liveEpg:
        return '/live/epg';
    }
  }
}
