import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../utils/server_config_manager.dart';

class CloudHlsPlay {
  final String playUrl;
  final bool viaCloud;

  const CloudHlsPlay({required this.playUrl, this.viaCloud = false});
}

class AdFilterRemovedInfo {
  final int removedCount;
  final double removedDuration;

  const AdFilterRemovedInfo({required this.removedCount, required this.removedDuration});
}

final _masterPlaylist = RegExp(r'#EXT-X-STREAM-INF', caseSensitive: false);

bool isHttpM3u8Url(String rawUrl) {
  final trimmed = rawUrl.trim().toLowerCase();
  if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) return false;
  final path = trimmed.split('?').first.split('#').first;
  return path.contains('.m3u8');
}

/// 把点播地址换成 {apiBase}/hls/clean。私有化站点把订阅密钥放进 query，播放器后续子清单才能带上。
String? buildHlsCleanUrl(String rawUrl, {required String apiBase, String provideKey = ''}) {
  final target = rawUrl.trim();
  final base = apiBase.trim();
  if (base.isEmpty || !isHttpM3u8Url(target)) return null;
  final root = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final params = <String, String>{'u': target};
  if (provideKey.isNotEmpty) params['key'] = provideKey;
  return Uri.parse('$root/hls/clean').replace(queryParameters: params).toString();
}

/// 主清单没有分片统计，返回 null。媒体清单没有响应头时按 0 段提示。
AdFilterRemovedInfo? readCleanPlaylistInfo(String? header, String body) {
  if (!body.contains('#EXTM3U') || _masterPlaylist.hasMatch(body)) return null;
  if (header == null || header.isEmpty) {
    return const AdFilterRemovedInfo(removedCount: 0, removedDuration: 0);
  }
  final parts = header.split(',');
  final removedCount = int.tryParse(parts.first.trim()) ?? -1;
  final removedDuration = parts.length > 1 ? (double.tryParse(parts[1].trim()) ?? 0) : 0.0;
  if (removedCount < 0) {
    return const AdFilterRemovedInfo(removedCount: 0, removedDuration: 0);
  }
  return AdFilterRemovedInfo(removedCount: removedCount, removedDuration: removedDuration);
}

String formatAdFilterSummary(int removedCount, double removedDuration) {
  if (removedCount <= 0) return '广告过滤已开启 · 跳过 0 段广告';
  final sec = math.max(1, removedDuration.round());
  return '已跳过 $removedCount 段插播广告 · 约 $sec 秒';
}

CloudHlsPlay planCloudHlsPlay(
  String rawUrl, {
  required bool enabled,
  required bool allowAdFilter,
}) {
  final url = rawUrl.trim();
  if (!enabled || !allowAdFilter) return CloudHlsPlay(playUrl: url);
  final manager = ServerConfigManager.instance;
  final clean = buildHlsCleanUrl(url, apiBase: manager.getApiBase(), provideKey: manager.provideKey);
  if (clean == null) return CloudHlsPlay(playUrl: url);
  return CloudHlsPlay(playUrl: clean, viaCloud: true);
}

/// 从主清单提取首条子清单绝对地址；非主清单或无子链时返回 null。
String? extractMasterVariantUrl(String body, String baseUrl) {
  if (!body.contains('#EXTM3U') || !_masterPlaylist.hasMatch(body)) return null;
  var expectUri = false;
  for (final raw in body.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (_masterPlaylist.hasMatch(line)) expectUri = true;
      continue;
    }
    if (expectUri) {
      return Uri.parse(baseUrl).resolve(line).toString();
    }
  }
  return null;
}

/// 与播放器并行请求同一清洗地址，只为读取 X-AdFilter-Removed。遇到主清单时继续跟进子清单。
Future<String?> readCloudAdFilterSummary(String cleanUrl, {http.Client? client}) async {
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    var currentUrl = cleanUrl;
    for (var hop = 0; hop < 3; hop++) {
      final resp = await httpClient.get(Uri.parse(currentUrl), headers: const {
        'Accept': '*/*',
        'User-Agent': 'EcoHub-App',
      }).timeout(const Duration(seconds: 20));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final info = readCleanPlaylistInfo(resp.headers['x-adfilter-removed'], resp.body);
      if (info != null) {
        return formatAdFilterSummary(info.removedCount, info.removedDuration);
      }
      final nextUrl = extractMasterVariantUrl(resp.body, currentUrl);
      if (nextUrl == null || nextUrl == currentUrl) return null;
      currentUrl = nextUrl;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    if (ownClient) httpClient.close();
  }
}
