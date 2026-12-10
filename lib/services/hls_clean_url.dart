import 'dart:math' as math;
import 'package:http/http.dart' as http;
import '../utils/server_config_manager.dart';
import 'server_compat.dart';

class AdFilterRemovedInfo {
  final int removedCount;
  final double removedDuration;

  const AdFilterRemovedInfo({
    required this.removedCount,
    required this.removedDuration,
  });
}

AdFilterRemovedInfo? parseAdFilterRemovedHeader(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parts = raw.trim().split(',');
  final count = int.tryParse(parts[0].trim()) ?? 0;
  final duration = parts.length > 1 ? (double.tryParse(parts[1].trim()) ?? 0.0) : 0.0;
  if (count <= 0) return null;
  return AdFilterRemovedInfo(
    removedCount: count,
    removedDuration: duration.isFinite && duration > 0 ? duration : 0.0,
  );
}

String formatAdFilterSummaryText(AdFilterRemovedInfo info) {
  final sec = math.max(1, info.removedDuration.round());
  return '已跳过 ${info.removedCount} 段插播广告 · 约 $sec 秒';
}

String? extractChildCleanUrlFromMaster(String masterContent, String masterCleanUrl) {
  if (!masterContent.contains('#EXT-X-STREAM-INF')) return null;
  final baseUri = Uri.tryParse(masterCleanUrl);
  if (baseUri == null) return null;
  for (final rawLine in masterContent.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (!line.contains('/hls/clean')) continue;
    return baseUri.resolve(line).toString();
  }
  return null;
}

/// 读取 `/api/hls/clean` 响应头中的去广统计（若命中 Master 清单则继续跟进 1 跳子清单，复用服务端缓存）。
Future<AdFilterRemovedInfo?> fetchAdFilterSummary(
  String cleanUrl, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    var currentUrl = cleanUrl;
    for (var hop = 0; hop < 2; hop++) {
      final uri = Uri.tryParse(currentUrl);
      if (uri == null) return null;
      final resp = await httpClient.get(uri).timeout(timeout);
      if (resp.statusCode != 200) return null;
      final info = parseAdFilterRemovedHeader(resp.headers['x-adfilter-removed']);
      if (info != null) return info;
      final child = extractChildCleanUrlFromMaster(resp.body, currentUrl);
      if (child == null || child == currentUrl) return null;
      currentUrl = child;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    if (ownClient) {
      httpClient.close();
    }
  }
}

/// 若开启广告过滤且当前源为 HLS 点播地址，将其包装为服务端统一清洗接口 URL；不满足条件时原样返回。
String resolveHlsCleanUrl(
  String rawUrl, {
  required bool enabled,
  required bool allowAdFilter,
  String? apiBaseOverride,
  String? provideKeyOverride,
  bool? isV3Override,
}) {
  final url = rawUrl.trim();
  if (!enabled || !allowAdFilter || url.isEmpty) return url;
  if (!(isV3Override ?? ServerCompat.instance.isV3)) return url;

  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return url;
  if (!uri.path.toLowerCase().contains('.m3u8')) return url;
  if (uri.path.toLowerCase().endsWith('/hls/clean')) return url;

  final apiBase = (apiBaseOverride ?? ServerConfigManager.instance.getApiBase()).trim();
  if (apiBase.isEmpty) return url;

  final provideKey = (provideKeyOverride ?? ServerConfigManager.instance.provideKey).trim();
  final query = StringBuffer('u=${Uri.encodeQueryComponent(url)}');
  if (provideKey.isNotEmpty) {
    query.write('&key=${Uri.encodeQueryComponent(provideKey)}');
  }
  return '$apiBase/hls/clean?$query';
}
