/// 单个直播流线路
class LiveStreamItem {
  final int sourceId;
  final String sourceName;
  final String url;
  final bool isM3u8;

  const LiveStreamItem({
    this.sourceId = 0,
    this.sourceName = '',
    required this.url,
    this.isM3u8 = false,
  });

  factory LiveStreamItem.fromJson(Map<String, dynamic> json) {
    final rawUrl = '${json['url'] ?? ''}'.trim();
    final isM3u8Raw = json['isM3u8'];
    final isM3u8 = isM3u8Raw is bool
        ? isM3u8Raw
        : rawUrl.toLowerCase().contains('.m3u8');
    return LiveStreamItem(
      sourceId: int.tryParse('${json['sourceId'] ?? 0}') ?? 0,
      sourceName: '${json['sourceName'] ?? ''}'.trim(),
      url: rawUrl,
      isM3u8: isM3u8,
    );
  }
}

/// 聚合后的单个直播频道
class LiveChannelItem {
  final String key;
  final String groupName;
  final String name;
  final String logo;
  final String tvgId;
  final List<LiveStreamItem> streams;

  const LiveChannelItem({
    required this.key,
    required this.groupName,
    required this.name,
    this.logo = '',
    this.tvgId = '',
    this.streams = const [],
  });

  factory LiveChannelItem.fromJson(Map<String, dynamic> json) {
    final rawStreams = json['streams'];
    final streams = <LiveStreamItem>[];
    if (rawStreams is List) {
      for (final item in rawStreams) {
        if (item is Map) {
          final st = LiveStreamItem.fromJson(Map<String, dynamic>.from(item));
          if (st.url.isNotEmpty) {
            streams.add(st);
          }
        }
      }
    }
    return LiveChannelItem(
      key: '${json['key'] ?? ''}'.trim(),
      groupName: '${json['groupName'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      logo: '${json['logo'] ?? ''}'.trim(),
      tvgId: '${json['tvgId'] ?? ''}'.trim(),
      streams: streams,
    );
  }
}

/// 直播频道分组统计
class LiveGroupItem {
  final String name;
  final int count;

  const LiveGroupItem({
    required this.name,
    this.count = 0,
  });

  factory LiveGroupItem.fromJson(Map<String, dynamic> json) {
    return LiveGroupItem(
      name: '${json['name'] ?? ''}'.trim(),
      count: int.tryParse('${json['count'] ?? 0}') ?? 0,
    );
  }
}

/// 分页后的直播频道响应
class LiveChannelsPage {
  final List<LiveGroupItem> groups;
  final List<LiveChannelItem> channels;
  final int total;
  final int totalChannels;
  final int page;
  final int pageSize;
  final bool hasMore;

  const LiveChannelsPage({
    this.groups = const [],
    this.channels = const [],
    this.total = 0,
    this.totalChannels = 0,
    this.page = 1,
    this.pageSize = 200,
    this.hasMore = false,
  });

  factory LiveChannelsPage.fromJson(dynamic data) {
    if (data is! Map) {
      return const LiveChannelsPage();
    }
    final map = Map<String, dynamic>.from(data);
    final groups = <LiveGroupItem>[];
    if (map['groups'] is List) {
      for (final g in map['groups'] as List) {
        if (g is Map) {
          final item = LiveGroupItem.fromJson(Map<String, dynamic>.from(g));
          if (item.name.isNotEmpty) groups.add(item);
        }
      }
    }
    final channels = <LiveChannelItem>[];
    if (map['channels'] is List) {
      for (final ch in map['channels'] as List) {
        if (ch is Map) {
          final item = LiveChannelItem.fromJson(Map<String, dynamic>.from(ch));
          if (item.key.isNotEmpty || item.name.isNotEmpty) {
            channels.add(item);
          }
        }
      }
    }
    final totalChannelsRaw = map['totalChannels'];
    final totalRaw = map['total'];
    return LiveChannelsPage(
      groups: groups,
      channels: channels,
      total: totalRaw is num ? totalRaw.toInt() : channels.length,
      totalChannels: totalChannelsRaw is num ? totalChannelsRaw.toInt() : channels.length,
      page: int.tryParse('${map['page'] ?? 1}') ?? 1,
      pageSize: int.tryParse('${map['pageSize'] ?? 200}') ?? 200,
      hasMore: map['hasMore'] == true,
    );
  }
}

/// 单个 EPG 节目项
class LiveEpgProgram {
  final int start;
  final int end;
  final String title;
  final String desc;

  const LiveEpgProgram({
    this.start = 0,
    this.end = 0,
    this.title = '',
    this.desc = '',
  });

  factory LiveEpgProgram.fromJson(Map<String, dynamic> json) {
    return LiveEpgProgram(
      start: int.tryParse('${json['start'] ?? 0}') ?? 0,
      end: int.tryParse('${json['end'] ?? 0}') ?? 0,
      title: '${json['title'] ?? ''}'.trim(),
      desc: '${json['desc'] ?? ''}'.trim(),
    );
  }
}

/// 频道当前及下一档 EPG 节目
class LiveEpgNow {
  final LiveEpgProgram? current;
  final LiveEpgProgram? next;
  final double progress;

  const LiveEpgNow({
    this.current,
    this.next,
    this.progress = 0,
  });

  factory LiveEpgNow.fromJson(Map<String, dynamic> json) {
    final rawCurrent = json['current'];
    final rawNext = json['next'];
    final rawProgress = json['progress'];
    final prog = rawProgress is num ? rawProgress.toDouble() : double.tryParse('$rawProgress') ?? 0.0;
    return LiveEpgNow(
      current: rawCurrent is Map ? LiveEpgProgram.fromJson(Map<String, dynamic>.from(rawCurrent)) : null,
      next: rawNext is Map ? LiveEpgProgram.fromJson(Map<String, dynamic>.from(rawNext)) : null,
      progress: prog.clamp(0.0, 1.0),
    );
  }
}

/// 格式化 Unix 秒时间戳为 HH:mm
String formatEpgTime(int epochSec) {
  if (epochSec <= 0) return '--:--';
  final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000).toLocal();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}
