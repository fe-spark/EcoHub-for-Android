import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'm3u8_ad_filter.dart';
import 'm3u8_ts_probe.dart';

class LocalHlsFilterResult {
  final String playUrl;
  final bool usedLocalServer;
  final bool checked;
  final bool fetchFailed;
  final int removedCount;
  final double removedDuration;

  const LocalHlsFilterResult({
    required this.playUrl,
    this.usedLocalServer = false,
    this.checked = false,
    this.fetchFailed = false,
    this.removedCount = 0,
    this.removedDuration = 0,
  });
}

const _requestHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
  'Accept': '*/*',
};

/// 进程内轻量环回 M3U8 服务，供 ExoPlayer 读取客户端去广后的绝对地址清单。
class LocalM3u8LoopbackServer {
  LocalM3u8LoopbackServer._();
  static final LocalM3u8LoopbackServer instance = LocalM3u8LoopbackServer._();

  Future<HttpServer>? _serverFuture;
  int _seq = 0;
  final Map<String, String> _playlists = {};

  Future<HttpServer> _ensureServer() {
    return _serverFuture ??= HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((server) {
      server.listen((HttpRequest req) {
        final id = req.uri.queryParameters['id'] ?? '';
        final body = _playlists[id];
        if (body == null) {
          req.response.statusCode = HttpStatus.notFound;
          req.response.close();
          return;
        }
        req.response.headers.contentType = ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
        req.response.write(body);
        req.response.close();
      });
      return server;
    }).catchError((Object err) {
      _serverFuture = null;
      throw err;
    });
  }

  Future<String?> hostPlaylist(String content) async {
    try {
      final server = await _ensureServer();
      if (_playlists.length >= 16) {
        _playlists.remove(_playlists.keys.first);
      }
      final id = '${++_seq}';
      _playlists[id] = content;
      return 'http://127.0.0.1:${server.port}/clean.m3u8?id=$id';
    } catch (_) {
      return null;
    }
  }
}

String? extractBestVariantUrl(String masterText, String baseUrl) {
  final lines = masterText.replaceAll('\r\n', '\n').split('\n');
  var bestBw = -1;
  String? bestUri;
  var pendingBw = -1;
  final bwPattern = RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false);

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXT-X-STREAM-INF:')) {
      final m = bwPattern.firstMatch(line);
      pendingBw = m != null ? (int.tryParse(m.group(1) ?? '') ?? 0) : 0;
      continue;
    }
    if (line.startsWith('#')) continue;
    final resolved = resolveM3u8UrlRef(baseUrl, line);
    if (bestUri == null || pendingBw > bestBw) {
      bestBw = pendingBw;
      bestUri = resolved;
    }
    pendingBw = -1;
  }
  return bestUri;
}

/// 客户端自行拉取并过滤点播 M3U8 清单；无广告、非点播、或异常时回退原流 URL。
Future<LocalHlsFilterResult> prepareLocalFilteredHlsUrl(
  String rawUrl, {
  required bool enabled,
  required bool allowAdFilter,
  http.Client? client,
  LocalM3u8LoopbackServer? server,
  Duration timeout = const Duration(seconds: 4),
}) async {
  final url = rawUrl.trim();
  if (!enabled || !allowAdFilter || !isVodHttpM3u8Url(url)) {
    return LocalHlsFilterResult(playUrl: url);
  }
  final ownClient = client == null;
  final httpClient = client ?? http.Client();
  try {
    var curUrl = url;
    var text = '';
    for (var hop = 0; hop < 2; hop++) {
      final uri = Uri.tryParse(curUrl);
      if (uri == null) return LocalHlsFilterResult(playUrl: url);
      final resp = await httpClient.get(uri, headers: _requestHeaders).timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return LocalHlsFilterResult(playUrl: url, fetchFailed: true);
      }
      text = resp.body;
      curUrl = resp.request?.url.toString() ?? curUrl;
      if (!isMasterPlaylist(text)) break;
      final next = extractBestVariantUrl(text, curUrl);
      if (next == null || next == curUrl) break;
      curUrl = next;
    }
    if (!isVodMediaPlaylist(text)) {
      return LocalHlsFilterResult(playUrl: curUrl);
    }
    final cleaned = await stripM3u8AdsWithTsProbe(
      text,
      curUrl,
      absolutize: true,
      client: httpClient,
      headers: _requestHeaders,
    );
    if (cleaned.removedCount <= 0) {
      return LocalHlsFilterResult(playUrl: curUrl, checked: true);
    }
    final localUrl = await (server ?? LocalM3u8LoopbackServer.instance).hostPlaylist(cleaned.content);
    if (localUrl == null) {
      return LocalHlsFilterResult(playUrl: curUrl, checked: true);
    }
    return LocalHlsFilterResult(
      playUrl: localUrl,
      usedLocalServer: true,
      checked: true,
      removedCount: cleaned.removedCount,
      removedDuration: cleaned.removedDuration,
    );
  } catch (_) {
    return LocalHlsFilterResult(playUrl: url, fetchFailed: true);
  } finally {
    if (ownClient) httpClient.close();
  }
}
