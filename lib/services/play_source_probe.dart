import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import 'play_source_probe_utils.dart';

export 'play_source_probe_utils.dart'
    show
        ProbeCancelToken,
        ProbeStatus,
        ProbeTarget,
        SourceProbeResult,
        defaultHandshakeTimeoutMs,
        defaultMaxDownloadMs,
        defaultMaxSampleSegments,
        defaultProbeConcurrency,
        defaultProbeTimeoutMs,
        defaultProbeUserAgent,
        defaultSampleBytes,
        extractFirstProbeUrl,
        formatProbeLabel,
        formatSpeedLabel,
        pickBestProbeResult;

class _ProbeException implements Exception {
  final String type; // 'timeout' | 'unreachable' | 'aborted'
  final String message;

  const _ProbeException(this.type, this.message);

  @override
  String toString() => 'ProbeException($type): $message';
}

class _StreamSample {
  final int bytes;
  final double ttfbMs;
  final double downloadMs;
  final double totalMs;

  const _StreamSample({
    required this.bytes,
    required this.ttfbMs,
    required this.downloadMs,
    required this.totalMs,
  });
}

class _PlaylistResult {
  final String text;
  final String finalUrl;
  final double ttfbMs;

  const _PlaylistResult({
    required this.text,
    required this.finalUrl,
    required this.ttfbMs,
  });
}

Future<HttpClientResponse> _openGet(
  HttpClient client,
  String url,
  LinkedProbeDeadline deadline,
) async {
  if (deadline.isOuterCancelled) throw const _ProbeException('aborted', 'aborted');
  if (deadline.isTimedOut) throw const _ProbeException('timeout', 'probe timeout');

  final uri = Uri.tryParse(url);
  if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
    throw const _ProbeException('unreachable', 'invalid url');
  }

  HttpClientRequest? req;
  void onAbort() {
    try {
      req?.abort();
    } catch (_) {}
  }

  deadline.inner.addListener(onAbort);
  try {
    req = await client.getUrl(uri);
    req.followRedirects = true;
    req.maxRedirects = 5;
    req.headers.set(HttpHeaders.userAgentHeader, defaultProbeUserAgent);
    req.headers.set(HttpHeaders.acceptHeader, '*/*');
    return await req.close();
  } catch (e) {
    if (deadline.isOuterCancelled) throw const _ProbeException('aborted', 'aborted');
    if (deadline.isTimedOut) throw const _ProbeException('timeout', 'probe timeout');
    throw _ProbeException('unreachable', '$e');
  } finally {
    deadline.inner.removeListener(onAbort);
  }
}

Future<_StreamSample> _consumeStreamBody(
  HttpClientResponse response,
  int maxBytes,
  Stopwatch watch,
  double headersAtMs,
  LinkedProbeDeadline deadline,
) async {
  var bytes = 0;
  var firstChunkAtMs = -1.0;
  var lastChunkAtMs = -1.0;
  StreamSubscription<List<int>>? sub;
  final completer = Completer<void>();

  void onAbort() {
    sub?.cancel();
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  deadline.inner.addListener(onAbort);
  try {
    sub = response.listen(
      (chunk) {
        final nowMs = watch.elapsedMicroseconds / 1000.0;
        if (firstChunkAtMs < 0) firstChunkAtMs = nowMs;
        lastChunkAtMs = nowMs;
        bytes += chunk.length;
        // 达到采样字节上限，或已采样足够时长且已有数据，即结束采样避免慢线拖延
        final elapsedSampleMs = nowMs - firstChunkAtMs;
        if ((bytes >= maxBytes || (elapsedSampleMs >= defaultMaxDownloadMs && bytes > 0)) &&
            !completer.isCompleted) {
          sub?.cancel();
          completer.complete();
        }
      },
      onError: (Object err) {
        // 已读取到部分媒体字节且触发总超时时，保留实测采样
        if (!completer.isCompleted) {
          if (deadline.isTimedOut && bytes > 0) {
            completer.complete();
          } else {
            completer.completeError(err);
          }
        }
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete();
        }
      },
      cancelOnError: true,
    );
    await completer.future;
  } catch (e) {
    if (deadline.isOuterCancelled) throw const _ProbeException('aborted', 'aborted');
    if (deadline.isTimedOut && bytes > 0) {
      // 保留部分采样结果
    } else if (deadline.isTimedOut) {
      throw const _ProbeException('timeout', 'probe timeout');
    } else {
      throw _ProbeException('unreachable', '$e');
    }
  } finally {
    deadline.inner.removeListener(onAbort);
    await sub?.cancel();
  }

  if (deadline.isOuterCancelled) throw const _ProbeException('aborted', 'aborted');
  if (bytes <= 0) {
    if (deadline.isTimedOut) throw const _ProbeException('timeout', 'probe timeout');
    throw const _ProbeException('unreachable', 'empty media stream');
  }

  final endMs = lastChunkAtMs > 0 ? lastChunkAtMs : (watch.elapsedMicroseconds / 1000.0);
  // 首包前耗时计入 TTFB，下载速率使用首包到末包窗口，减小 TCP 握手与缓冲抖动误差
  final effectiveStartMs = headersAtMs;
  return _StreamSample(
    bytes: math.min(bytes, maxBytes),
    ttfbMs: math.max(1.0, headersAtMs),
    downloadMs: math.max(0.0, endMs - effectiveStartMs),
    totalMs: math.max(0.0, endMs),
  );
}

Future<String> _readResponseText(HttpClientResponse response, LinkedProbeDeadline deadline) async {
  const maxTextBytes = 1024 * 1024;
  final chunks = <int>[];
  StreamSubscription<List<int>>? sub;
  final completer = Completer<String>();

  void onAbort() {
    sub?.cancel();
    if (!completer.isCompleted) {
      completer.completeError(
        deadline.isOuterCancelled
            ? const _ProbeException('aborted', 'aborted')
            : const _ProbeException('timeout', 'probe timeout'),
      );
    }
  }

  deadline.inner.addListener(onAbort);
  try {
    sub = response.listen(
      (chunk) {
        final remain = maxTextBytes - chunks.length;
        if (remain > 0) {
          chunks.addAll(chunk.length > remain ? chunk.sublist(0, remain) : chunk);
        }
        if (chunks.length >= maxTextBytes && !completer.isCompleted) {
          sub?.cancel();
          completer.complete(utf8.decode(chunks, allowMalformed: true));
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) completer.completeError(err);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(utf8.decode(chunks, allowMalformed: true));
        }
      },
      cancelOnError: true,
    );
    return await completer.future;
  } finally {
    deadline.inner.removeListener(onAbort);
    await sub?.cancel();
  }
}

Future<_PlaylistResult> _fetchPlaylistText(
  HttpClient client,
  String url,
  LinkedProbeDeadline deadline,
) async {
  final watch = Stopwatch()..start();
  final resp = await _openGet(client, url, deadline);
  final ttfbMs = math.max(1.0, watch.elapsedMicroseconds / 1000.0);
  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    throw _ProbeException('unreachable', 'http ${resp.statusCode}');
  }
  deadline.clearHandshake();
  final text = await _readResponseText(resp, deadline);
  if (!text.contains('#EXTM3U')) {
    throw const _ProbeException('unreachable', 'invalid m3u8 playlist');
  }
  final finalUrl = resp.redirects.isNotEmpty ? resp.redirects.last.location.toString() : url;
  return _PlaylistResult(text: text, finalUrl: finalUrl, ttfbMs: ttfbMs);
}

Future<_StreamSample> _readStreamSample(
  HttpClient client,
  String url,
  int maxBytes,
  LinkedProbeDeadline deadline,
) async {
  final watch = Stopwatch()..start();
  final resp = await _openGet(client, url, deadline);
  final headersAtMs = watch.elapsedMicroseconds / 1000.0;
  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    throw _ProbeException('unreachable', 'http ${resp.statusCode}');
  }
  deadline.clearHandshake();
  return _consumeStreamBody(resp, maxBytes, watch, headersAtMs, deadline);
}

SourceProbeResult _buildOkResult(String sourceId, int bytes, double downloadMs, double totalMs, double pingMs) {
  final speedKBps = bytes / 1024.0 / (math.max(downloadMs, 15.0) / 1000.0);
  final score = bytes / 1024.0 / (math.max(totalMs, 15.0) / 1000.0);
  return SourceProbeResult(
    sourceId: sourceId,
    status: ProbeStatus.ok,
    pingMs: pingMs.round(),
    speedKBps: speedKBps,
    score: score,
  );
}

String _resolveRedirectChain(String startUrl, List<RedirectInfo> redirects) {
  var current = Uri.tryParse(startUrl);
  for (final r in redirects) {
    current = current != null ? current.resolveUri(r.location) : r.location;
  }
  return current?.toString() ?? startUrl;
}

Future<SourceProbeResult> _probeOneUrl(
  HttpClient client,
  String sourceId,
  String rawUrl, {
  required int timeoutMs,
  required int handshakeTimeoutMs,
  required int sampleBytes,
  required int maxSampleSegments,
  ProbeCancelToken? cancelToken,
}) async {
  final url = extractFirstProbeUrl(rawUrl);
  final deadline = LinkedProbeDeadline(
    timeoutMs: timeoutMs,
    handshakeMs: handshakeTimeoutMs,
    outer: cancelToken,
  );
  final totalWatch = Stopwatch()..start();
  try {
    if (isProgressiveProbeUrl(url)) {
      final sample = await _readStreamSample(client, url, sampleBytes, deadline);
      return _buildOkResult(sourceId, sample.bytes, sample.downloadMs, sample.totalMs, sample.ttfbMs);
    }

    final initWatch = Stopwatch()..start();
    final initResp = await _openGet(client, url, deadline);
    final initHeadersMs = initWatch.elapsedMicroseconds / 1000.0;
    if (initResp.statusCode < 200 || initResp.statusCode >= 300) {
      throw _ProbeException('unreachable', 'http ${initResp.statusCode}');
    }
    deadline.clearHandshake();

    final contentType = initResp.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    if (isBinaryStreamContentType(contentType)) {
      final sample = await _consumeStreamBody(initResp, sampleBytes, initWatch, initHeadersMs, deadline);
      return _buildOkResult(sourceId, sample.bytes, sample.downloadMs, sample.totalMs, sample.ttfbMs);
    }

    final firstText = await _readResponseText(initResp, deadline);
    if (!firstText.contains('#EXTM3U')) {
      debugPrint('[PlaySourceProbe] $sourceId invalid_m3u8 finalUrl=$url');
      throw const _ProbeException('unreachable', 'invalid m3u8 playlist');
    }
    final firstFinalUrl = initResp.redirects.isNotEmpty
        ? _resolveRedirectChain(url, initResp.redirects)
        : url;
    final firstPlaylist = _PlaylistResult(
      text: firstText,
      finalUrl: firstFinalUrl,
      ttfbMs: math.max(1.0, initHeadersMs),
    );
    final variantUrl = parseMasterPlaylistUrl(firstPlaylist.text, firstPlaylist.finalUrl);
    final mediaPlaylist = variantUrl != null
        ? await _fetchPlaylistText(client, variantUrl, deadline)
        : firstPlaylist;

    final segments = parseSegmentUrls(mediaPlaylist.text, mediaPlaylist.finalUrl, maxSampleSegments);
    if (segments.isEmpty) {
      throw const _ProbeException('unreachable', 'no media segments');
    }

    var totalBytes = 0;
    var totalDownloadMs = 0.0;
    var firstSegTtfb = 0.0;
    for (final segUrl in segments) {
      if (totalBytes >= sampleBytes || totalDownloadMs >= defaultMaxDownloadMs || deadline.isTimedOut || deadline.isOuterCancelled) {
        break;
      }
      try {
        final sample = await _readStreamSample(client, segUrl, sampleBytes - totalBytes, deadline);
        if (firstSegTtfb == 0) firstSegTtfb = sample.ttfbMs;
        totalBytes += sample.bytes;
        totalDownloadMs += sample.downloadMs;
      } catch (_) {
        if (deadline.isOuterCancelled) rethrow;
        // 首片已拿到实测数据时，后续分片总超时不再丢弃前序结果
        if (deadline.isTimedOut && totalBytes > 0) break;
        rethrow;
      }
    }

    if (deadline.isOuterCancelled) throw const _ProbeException('aborted', 'aborted');
    if (totalBytes <= 0) {
      throw _ProbeException(deadline.isTimedOut ? 'timeout' : 'unreachable', 'no sample bytes');
    }

    final totalElapsedMs = math.max(totalWatch.elapsedMicroseconds / 1000.0, 15.0);
    return _buildOkResult(sourceId, totalBytes, totalDownloadMs, totalElapsedMs, firstSegTtfb > 0 ? firstSegTtfb : mediaPlaylist.ttfbMs);
  } on _ProbeException catch (e) {
    if (e.type == 'aborted' || deadline.isOuterCancelled) {
      throw const _ProbeException('aborted', 'aborted');
    }
    return SourceProbeResult(
      sourceId: sourceId,
      status: (e.type == 'timeout' || deadline.isTimedOut) ? ProbeStatus.timeout : ProbeStatus.unreachable,
    );
  } catch (_) {
    if (deadline.isOuterCancelled) {
      throw const _ProbeException('aborted', 'aborted');
    }
    return SourceProbeResult(
      sourceId: sourceId,
      status: deadline.isTimedOut ? ProbeStatus.timeout : ProbeStatus.unreachable,
    );
  } finally {
    deadline.dispose();
  }
}

/// 并发测速多条播放源，实时回调单条开始与完成结果
Future<List<SourceProbeResult>> probePlaySources(
  List<ProbeTarget> targets, {
  int timeoutMs = defaultProbeTimeoutMs,
  int handshakeTimeoutMs = defaultHandshakeTimeoutMs,
  int sampleBytes = defaultSampleBytes,
  int maxSampleSegments = defaultMaxSampleSegments,
  int concurrency = defaultProbeConcurrency,
  ProbeCancelToken? cancelToken,
  void Function(String sourceId)? onStart,
  void Function(SourceProbeResult result)? onResult,
}) async {
  if (targets.isEmpty) return const [];
  final results = List<SourceProbeResult?>.filled(targets.length, null);
  final client = HttpClient()..connectionTimeout = Duration(milliseconds: handshakeTimeoutMs);
  var cursor = 0;

  void onAbort() {
    client.close(force: true);
  }

  cancelToken?.addListener(onAbort);

  Future<void> worker() async {
    while (!(cancelToken?.isCancelled ?? false)) {
      final index = cursor++;
      if (index >= targets.length) return;
      final target = targets[index];
      final url = target.url.trim();
      if (url.isEmpty) {
        final skipped = SourceProbeResult(sourceId: target.sourceId, status: ProbeStatus.skipped);
        results[index] = skipped;
        onResult?.call(skipped);
        continue;
      }
      onStart?.call(target.sourceId);
      final res = await _probeOneUrl(
        client,
        target.sourceId,
        url,
        timeoutMs: timeoutMs,
        handshakeTimeoutMs: handshakeTimeoutMs,
        sampleBytes: sampleBytes,
        maxSampleSegments: maxSampleSegments,
        cancelToken: cancelToken,
      );
      results[index] = res;
      if (!(cancelToken?.isCancelled ?? false)) {
        onResult?.call(res);
      }
    }
  }

  try {
    final workerCount = math.min(math.max(1, concurrency), targets.length);
    await Future.wait(List.generate(workerCount, (_) => worker()));
  } on _ProbeException {
    // 被取消时直接结束
  } finally {
    cancelToken?.removeListener(onAbort);
    client.close(force: true);
  }

  return results
      .asMap()
      .entries
      .map((e) => e.value ?? SourceProbeResult(sourceId: targets[e.key].sourceId, status: ProbeStatus.skipped))
      .toList();
}
