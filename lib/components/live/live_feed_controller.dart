import 'package:flutter/foundation.dart';

import '../../api/live_api.dart';
import '../../models/live_models.dart';
import 'live_channel_panel.dart';
import 'live_stream_switch.dart';

typedef LiveChannelsFetcher = Future<LiveChannelsPage> Function({
  required String group,
  required String keyword,
  required int page,
  required int pageSize,
});

/// 直播频道列表、分组筛选与分页缓存控制器
class LiveFeedController extends ChangeNotifier {
  static const String allGroupKey = LiveChannelPanel.allGroupKey;
  static const int maxQueryCacheEntries = 20;

  final LiveChannelsFetcher _fetcher;
  final Map<String, LiveChannelsPage> _queryCache = {};

  List<LiveGroupItem> _groups = [];
  List<LiveChannelItem> _channels = [];
  List<LiveChannelItem>? _allChannelsCache;

  String _activeGroup = allGroupKey;
  String _debouncedKeyword = '';
  int _page = 1;
  int _totalChannels = 0;
  int _filteredTotal = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _errorText = '';
  int _requestSeq = 0;
  bool _disposed = false;

  LiveFeedController({LiveChannelsFetcher? fetcher})
      : _fetcher = fetcher ?? _defaultFetcher;

  static Future<LiveChannelsPage> _defaultFetcher({
    required String group,
    required String keyword,
    required int page,
    required int pageSize,
  }) {
    return LiveApi.getChannels(
      group: group,
      keyword: keyword,
      page: page,
      pageSize: pageSize,
    );
  }

  List<LiveGroupItem> get groups => _groups;
  List<LiveChannelItem> get channels => _channels;
  String get activeGroup => _activeGroup;
  String get debouncedKeyword => _debouncedKeyword;
  int get page => _page;
  int get totalChannels => _totalChannels;
  int get filteredTotal => _filteredTotal;
  bool get hasMore => _hasMore;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  String get errorText => _errorText;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearCache() {
    _allChannelsCache = null;
    _queryCache.clear();
  }

  /// 用一级列表已有快照初始化，避免二级播放页重复请求首屏
  void seedSnapshot({
    required List<LiveGroupItem> groups,
    required List<LiveChannelItem> channels,
    required String activeGroup,
    required String keyword,
    required int totalChannels,
    required int filteredTotal,
    required int page,
    required bool hasMore,
  }) {
    _groups = groups;
    _channels = channels;
    _activeGroup = activeGroup;
    _debouncedKeyword = keyword;
    _totalChannels = totalChannels;
    _filteredTotal = filteredTotal;
    _page = page;
    _hasMore = hasMore;
    _loading = false;
    _loadingMore = false;
    _errorText = '';
  }

  void setActiveGroup(String group) {
    _activeGroup = group;
    _notify();
  }

  void setDebouncedKeyword(String keyword) {
    _debouncedKeyword = keyword;
  }

  void _saveQueryCache(String key, LiveChannelsPage payload) {
    if (!_queryCache.containsKey(key) && _queryCache.length >= maxQueryCacheEntries) {
      _queryCache.remove(_queryCache.keys.first);
    }
    _queryCache[key] = payload;
  }

  /// 加载指定分页；仅在成功且未被新请求覆盖时返回 true
  Future<bool> loadPage(
    int targetPage, {
    required bool append,
    required String group,
    required String keyword,
    bool force = false,
    void Function(LiveChannelsPage data, bool append)? onApplied,
  }) async {
    final normalizedGroup = group == allGroupKey ? '' : group.trim();
    final normalizedKeyword = keyword.trim();
    final cacheKey = '$normalizedGroup::$normalizedKeyword';

    if (!append && !force) {
      if (_allChannelsCache != null) {
        final matched = filterLiveListLocally<LiveChannelItem>(
          _allChannelsCache!,
          groupFilter: group,
          allGroupKey: allGroupKey,
          keywordFilter: normalizedKeyword,
          groupOf: (c) => c.groupName,
          nameOf: (c) => c.name,
        );
        _channels = matched;
        _filteredTotal = matched.length;
        _page = 1;
        _hasMore = false;
        _loading = false;
        _loadingMore = false;
        _errorText = '';
        _notify();
        return true;
      }
      final cached = _queryCache[cacheKey];
      if (cached != null) {
        _applyPayload(cached, 1, append: false, onApplied: onApplied);
        return true;
      }
    }

    final seq = ++_requestSeq;
    if (append) {
      _loadingMore = true;
    } else {
      _loading = true;
      _errorText = '';
    }
    _notify();

    try {
      final payload = await _fetcher(
        group: normalizedGroup,
        keyword: normalizedKeyword,
        page: targetPage,
        pageSize: LiveApi.defaultPageSize,
      );
      if (_disposed || seq != _requestSeq) return false;
      if (!append) {
        if (normalizedGroup.isEmpty && normalizedKeyword.isEmpty && !payload.hasMore) {
          _allChannelsCache = payload.channels;
        } else {
          _saveQueryCache(cacheKey, payload);
        }
      }
      _applyPayload(payload, targetPage, append: append, onApplied: onApplied);
      return true;
    } catch (e) {
      if (_disposed || seq != _requestSeq) return false;
      _loading = false;
      _loadingMore = false;
      _errorText = '$e';
      _notify();
      return false;
    }
  }

  void _applyPayload(
    LiveChannelsPage data,
    int targetPage, {
    required bool append,
    void Function(LiveChannelsPage data, bool append)? onApplied,
  }) {
    _groups = data.groups;
    _totalChannels = data.totalChannels;
    _filteredTotal = data.total;
    _page = data.page > 0 ? data.page : targetPage;
    _hasMore = data.hasMore;
    _loading = false;
    _loadingMore = false;
    _errorText = '';

    if (append) {
      final seen = _channels.map((e) => e.key).toSet();
      _channels = [..._channels, ...data.channels.where((e) => !seen.contains(e.key))];
    } else {
      _channels = data.channels;
    }
    onApplied?.call(data, append);
    _notify();
  }

  /// 连续补拉分页直到目标频道出现在列表中；任一页失败或筛选条件变更即终止
  Future<void> ensureChannelLoaded({
    required String targetKey,
    required String group,
    required String keyword,
  }) async {
    var guard = 0;
    while (!_disposed &&
        _hasMore &&
        _activeGroup == group &&
        _debouncedKeyword == keyword &&
        !_channels.any((e) => e.key == targetKey) &&
        guard < 40) {
      guard++;
      final ok = await loadPage(
        _page + 1,
        append: true,
        group: group,
        keyword: keyword,
      );
      if (!ok) break;
    }
  }

  Future<void> refresh({
    void Function(LiveChannelsPage data, bool append)? onApplied,
  }) async {
    clearCache();
    await loadPage(
      1,
      append: false,
      group: _activeGroup,
      keyword: _debouncedKeyword,
      force: true,
      onApplied: onApplied,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _requestSeq++;
    super.dispose();
  }
}
