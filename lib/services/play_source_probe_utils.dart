import 'dart:async';
import 'dart:math' as math;

/// 单条播放源测速状态（对齐 Web 端 `playSourceProbe.ts`）
enum ProbeStatus { ok, timeout, unreachable, skipped }

/// 单条播放源测速结果
class SourceProbeResult {
  final String sourceId;
  final ProbeStatus status;
  final int pingMs;
  final double speedKBps;
  final double score;

  const SourceProbeResult({
    required this.sourceId,
    required this.status,
    this.pingMs = 0,
    this.speedKBps = 0,
    this.score = -1,
  });
}

/// 待测速线路目标
class ProbeTarget {
  final String sourceId;
  final String url;

  const ProbeTarget({required this.sourceId, required this.url});
}

/// 可取消令牌：支持中止正在进行中的全部 HTTP 探测请求
class ProbeCancelToken {
  bool _cancelled = false;
  final Set<void Function()> _listeners = {};

  bool get isCancelled => _cancelled;

  void addListener(void Function() cb) {
    if (_cancelled) {
      cb();
      return;
    }
    _listeners.add(cb);
  }

  void removeListener(void Function() cb) {
    _listeners.remove(cb);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final cb in copy) {
      try {
        cb();
      } catch (_) {}
    }
  }
}

class LinkedProbeDeadline {
  final ProbeCancelToken inner = ProbeCancelToken();
  final ProbeCancelToken? outer;
  Timer? _totalTimer;
  Timer? _handshakeTimer;
  bool _timedOut = false;

  LinkedProbeDeadline({required int timeoutMs, required int handshakeMs, this.outer}) {
    outer?.addListener(_onOuterCancel);
    _totalTimer = Timer(Duration(milliseconds: timeoutMs), () {
      _timedOut = true;
      inner.cancel();
    });
    if (handshakeMs > 0 && handshakeMs < timeoutMs) {
      _handshakeTimer = Timer(Duration(milliseconds: handshakeMs), () {
        _timedOut = true;
        inner.cancel();
      });
    }
  }

  void _onOuterCancel() {
    inner.cancel();
  }

  bool get isTimedOut => _timedOut && !(outer?.isCancelled ?? false);

  bool get isOuterCancelled => outer?.isCancelled ?? false;

  void clearHandshake() {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
  }

  void dispose() {
    _totalTimer?.cancel();
    _handshakeTimer?.cancel();
    outer?.removeListener(_onOuterCancel);
  }
}

const int defaultProbeTimeoutMs = 5000;
const int defaultHandshakeTimeoutMs = 2500;
const int defaultSampleBytes = 512 * 1024;
const int defaultMaxDownloadMs = 1800;
const int defaultMaxSampleSegments = 2;
const int defaultProbeConcurrency = 1;
const String defaultProbeUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

/// 提取字符串中首个有效 http(s) 地址（兼容采集站带 $$$ / # 拼接的格式）
String extractFirstProbeUrl(String raw) {
  final text = raw.trim();
  final httpAt = text.indexOf('http://');
  final httpsAt = text.indexOf('https://');
  int start = -1;
  if (httpAt >= 0 && httpsAt >= 0) {
    start = httpAt < httpsAt ? httpAt : httpsAt;
  } else if (httpAt >= 0) {
    start = httpAt;
  } else if (httpsAt >= 0) {
    start = httpsAt;
  }
  if (start < 0) return text;
  var end = text.length;
  for (final stop in ['\$\$\$', '#', ' ', '\n', '\r', '"', "'"]) {
    final at = text.indexOf(stop, start);
    if (at >= 0 && at < end) end = at;
  }
  return text.substring(start, end).trim();
}

final RegExp _progressiveExtReg = RegExp(r'\.(mp4|webm|mkv|mov|flv|avi|ts)$', caseSensitive: false);
final RegExp _bandwidthReg = RegExp(r'(?:^|[,:\s])BANDWIDTH=(\d+)', caseSensitive: false);

/// 格式化下载速度文本
String formatSpeedLabel(double speedKBps) {
  if (speedKBps >= 1024) {
    return '${(speedKBps / 1024).toStringAsFixed(1)} MB/s';
  }
  if (speedKBps > 0) {
    return '${math.max(1, speedKBps.round())} KB/s';
  }
  return '';
}

/// 格式化线路测速文本（供双行卡片左下角简洁展示）
String formatProbeLabel(SourceProbeResult? result, {bool testing = false, bool pending = false}) {
  if (testing) return '测速中...';
  if (result == null) return pending ? '待测速' : '';
  switch (result.status) {
    case ProbeStatus.timeout:
      return '连接超时';
    case ProbeStatus.unreachable:
      return '不可用';
    case ProbeStatus.skipped:
      return '无此集';
    case ProbeStatus.ok:
      final speed = formatSpeedLabel(result.speedKBps);
      if (speed.isNotEmpty) return speed;
      if (result.pingMs > 0) return '${result.pingMs}ms';
      return '可用';
  }
}

/// 从测速结果中选出综合吞吐最高的一条线路
SourceProbeResult? pickBestProbeResult(List<SourceProbeResult> results) {
  final ranked = results.where((r) => r.status == ProbeStatus.ok).toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  return ranked.isNotEmpty ? ranked.first : null;
}

bool isProgressiveProbeUrl(String url) {
  final uri = Uri.tryParse(url);
  final path = uri?.path ?? url.split(RegExp(r'[?#]')).first;
  return _progressiveExtReg.hasMatch(path);
}

bool isBinaryStreamContentType(String contentType) {
  final lower = contentType.toLowerCase();
  if (lower.isEmpty || lower.contains('mpegurl') || lower.contains('text/')) {
    return false;
  }
  return lower.startsWith('video/') || lower.startsWith('audio/') || lower.contains('octet-stream');
}

String _resolveUrl(String baseUrl, String relative) {
  final base = Uri.tryParse(baseUrl);
  if (base == null) return relative;
  try {
    final resolved = base.resolve(relative);
    // 透传主列表上的鉴权 query 参数（如 token/expire），不覆盖子路径已有同名参数
    if (base.hasQuery && resolved.queryParameters.isEmpty) {
      return resolved.replace(query: base.query).toString();
    }
    return resolved.toString();
  } catch (_) {
    return relative;
  }
}

String? parseMasterPlaylistUrl(String text, String baseUrl) {
  final lines = text.split(RegExp(r'\r?\n'));
  String bestUrl = '';
  int bestBandwidth = -1;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
    final match = _bandwidthReg.firstMatch(line);
    final bandwidth = match != null ? (int.tryParse(match.group(1) ?? '') ?? 0) : 0;
    for (var j = i + 1; j < lines.length; j++) {
      final next = lines[j].trim();
      if (next.isEmpty || next.startsWith('#')) continue;
      if (bandwidth > bestBandwidth) {
        bestBandwidth = bandwidth;
        bestUrl = _resolveUrl(baseUrl, next);
      }
      break;
    }
  }
  return bestUrl.isNotEmpty ? bestUrl : null;
}

List<String> parseSegmentUrls(String text, String baseUrl, int limit) {
  final urls = <String>[];
  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    urls.add(_resolveUrl(baseUrl, line));
    if (urls.length >= limit) break;
  }
  return urls;
}
