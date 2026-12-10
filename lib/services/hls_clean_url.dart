import '../utils/server_config_manager.dart';
import 'server_compat.dart';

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
