import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class TsSegmentSignature {
  final double? pts;
  final String? codecSig;

  const TsSegmentSignature({this.pts, this.codecSig});
}

typedef TsSegmentProbeFn = Future<TsSegmentSignature?> Function(Uri uri);

const int tsPacketSize = 188;
const int tsSyncByte = 0x47;
const int streamTypeH264 = 0x1b;
const int streamTypeH265 = 0x24;
const int streamTypeMpeg2 = 0x02;
const int probeRangeBytes = 32 * 1024;
const int maxVideoEsBytes = 24 * 1024;

String _toHex(Uint8List bytes, int start, int len) {
  final end = math.min(bytes.length, start + len);
  final sb = StringBuffer();
  for (var i = start; i < end; i++) {
    sb.write(bytes[i].toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

int _findTsSyncOffset(Uint8List bytes) {
  final limit = math.min(bytes.length, tsPacketSize * 2);
  for (var i = 0; i < limit; i++) {
    if (bytes[i] != tsSyncByte) continue;
    final nextOk = i + tsPacketSize >= bytes.length || bytes[i + tsPacketSize] == tsSyncByte;
    final thirdOk = i + tsPacketSize * 2 >= bytes.length || bytes[i + tsPacketSize * 2] == tsSyncByte;
    if (nextOk && thirdOk) return i;
  }
  return -1;
}

int? _parsePatForPmtPid(Uint8List payload) {
  if (payload.length < 13) return null;
  final secStart = 1 + payload[0];
  if (secStart + 12 > payload.length || payload[secStart] != 0x00) return null;
  final secLen = ((payload[secStart + 1] & 0x0f) << 8) | payload[secStart + 2];
  final loopStart = secStart + 8;
  final loopEnd = math.min(payload.length, secStart + 3 + secLen - 4);
  for (var i = loopStart; i + 4 <= loopEnd; i += 4) {
    final programNum = (payload[i] << 8) | payload[i + 1];
    final pid = ((payload[i + 2] & 0x1f) << 8) | payload[i + 3];
    if (programNum != 0) return pid;
  }
  return null;
}

({int videoPid, int streamType})? _parsePmtForVideoPid(Uint8List payload) {
  if (payload.length < 17) return null;
  final secStart = 1 + payload[0];
  if (secStart + 12 > payload.length || payload[secStart] != 0x02) return null;
  final secLen = ((payload[secStart + 1] & 0x0f) << 8) | payload[secStart + 2];
  final progInfoLen = ((payload[secStart + 10] & 0x0f) << 8) | payload[secStart + 11];
  var pos = secStart + 12 + progInfoLen;
  final loopEnd = math.min(payload.length, secStart + 3 + secLen - 4);
  while (pos + 5 <= loopEnd) {
    final streamType = payload[pos];
    final elemPid = ((payload[pos + 1] & 0x1f) << 8) | payload[pos + 2];
    final esInfoLen = ((payload[pos + 3] & 0x0f) << 8) | payload[pos + 4];
    if (streamType == streamTypeH264 || streamType == streamTypeH265 || streamType == streamTypeMpeg2) {
      return (videoPid: elemPid, streamType: streamType);
    }
    pos += 5 + esInfoLen;
  }
  return null;
}

({double? pts, int esOffset})? _parsePesHeader(Uint8List payload) {
  if (payload.length < 9 || payload[0] != 0x00 || payload[1] != 0x00 || payload[2] != 0x01) {
    return null;
  }
  final streamId = payload[3];
  if (streamId < 0xe0 || streamId > 0xef) return null;
  final ptsDtsFlags = (payload[7] >> 6) & 0x03;
  final headerDataLen = payload[8];
  final esOffset = 9 + headerDataLen;
  if (esOffset > payload.length) return null;

  double? pts;
  if ((ptsDtsFlags == 2 || ptsDtsFlags == 3) && payload.length >= 14) {
    final pts90k =
        ((payload[9] & 0x0e) << 29) |
        (payload[10] << 22) |
        ((payload[11] & 0xfe) << 14) |
        (payload[12] << 7) |
        (payload[13] >> 1);
    pts = pts90k / 90000.0;
  }
  return (pts: pts, esOffset: esOffset);
}

String? _extractSpsFromVideoEs(Uint8List es, int? streamType) {
  for (var i = 0; i + 4 < es.length; i++) {
    if (es[i] != 0x00 || es[i + 1] != 0x00) continue;
    var nalOffset = -1;
    if (es[i + 2] == 0x01) {
      nalOffset = i + 3;
    } else if (i + 4 < es.length && es[i + 2] == 0x00 && es[i + 3] == 0x01) {
      nalOffset = i + 4;
    }
    if (nalOffset < 0 || nalOffset + 2 >= es.length) continue;

    final nalHeader = es[nalOffset];
    final isH265 = streamType == streamTypeH265;
    final isSps = isH265 ? ((nalHeader >> 1) & 0x3f) == 33 : (nalHeader & 0x1f) == 7;
    if (!isSps) continue;

    final bodyStart = isH265 ? nalOffset + 2 : nalOffset + 1;
    var bodyEnd = math.min(es.length, bodyStart + 12);
    for (var k = bodyStart; k + 2 < bodyEnd; k++) {
      if (es[k] == 0x00 &&
          es[k + 1] == 0x00 &&
          (es[k + 2] == 0x01 || (k + 3 < es.length && es[k + 2] == 0x00 && es[k + 3] == 0x01))) {
        bodyEnd = k;
        break;
      }
    }
    if (bodyEnd <= bodyStart) continue;
    return '${isH265 ? 'h265:' : 'h264:'}${_toHex(es, bodyStart, bodyEnd - bodyStart)}';
  }
  return null;
}

/// 从 MPEG-TS 头部字节解析首个视频帧 PTS 与 H.264/H.265 SPS 编码指纹。
TsSegmentSignature parseMpegTsHeader(Uint8List bytes) {
  final syncOffset = _findTsSyncOffset(bytes);
  if (syncOffset < 0) return const TsSegmentSignature();

  int? pmtPid;
  int? videoPid;
  int? videoStreamType;
  double? firstPts;
  final esChunks = <Uint8List>[];
  var esTotalLen = 0;

  for (var i = syncOffset; i + tsPacketSize <= bytes.length; i += tsPacketSize) {
    if (bytes[i] != tsSyncByte) continue;
    final pusi = (bytes[i + 1] & 0x40) != 0;
    final pid = ((bytes[i + 1] & 0x1f) << 8) | bytes[i + 2];
    final afc = (bytes[i + 3] >> 4) & 0x03;
    if (afc == 0 || afc == 2) continue;

    var payloadOffset = i + 4;
    if (afc == 3) payloadOffset += 1 + bytes[i + 4];
    final packetEnd = i + tsPacketSize;
    if (payloadOffset >= packetEnd) continue;
    final payload = Uint8List.sublistView(bytes, payloadOffset, packetEnd);

    if (pid == 0x0000 && pusi && pmtPid == null) {
      pmtPid = _parsePatForPmtPid(payload);
      continue;
    }
    if (pmtPid != null && pid == pmtPid && pusi && videoPid == null) {
      final info = _parsePmtForVideoPid(payload);
      if (info != null) {
        videoPid = info.videoPid;
        videoStreamType = info.streamType;
      }
      continue;
    }

    final isKnownVideoPid = videoPid != null && pid == videoPid;
    Uint8List? sliceToAppend;
    if (pusi) {
      final pes = _parsePesHeader(payload);
      if (pes != null && (isKnownVideoPid || videoPid == null)) {
        videoPid ??= pid;
        if (firstPts == null && pes.pts != null) firstPts = pes.pts;
        if (pes.esOffset < payload.length) {
          sliceToAppend = Uint8List.sublistView(payload, pes.esOffset);
        }
      }
    } else if (isKnownVideoPid) {
      sliceToAppend = payload;
    }

    if (sliceToAppend != null && esTotalLen < maxVideoEsBytes) {
      final take = math.min(sliceToAppend.length, maxVideoEsBytes - esTotalLen);
      esChunks.add(Uint8List.sublistView(sliceToAppend, 0, take));
      esTotalLen += take;
    }
  }

  String? codecSig;
  if (esTotalLen > 0) {
    final merged = Uint8List(esTotalLen);
    var cursor = 0;
    for (final chunk in esChunks) {
      merged.setRange(cursor, cursor + chunk.length, chunk);
      cursor += chunk.length;
    }
    codecSig = _extractSpsFromVideoEs(merged, videoStreamType);
  }
  return TsSegmentSignature(pts: firstPts, codecSig: codecSig);
}

/// 通过 HTTP Range 仅读取分片前 32KB 并提取 TS 头部签名（使用流式读取避免整片下载）。
Future<TsSegmentSignature?> fetchTsSegmentSignature(
  http.Client client,
  Uri uri, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final req = http.Request('GET', uri);
    req.headers.addAll(headers);
    req.headers['Range'] = 'bytes=0-${probeRangeBytes - 1}';
    final streamed = await client.send(req).timeout(timeout);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      await streamed.stream.drain<void>().catchError((_) {});
      return null;
    }
    final builder = BytesBuilder(copy: false);
    final subCompleter = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    sub = streamed.stream.listen(
      (chunk) {
        final remain = probeRangeBytes - builder.length;
        if (remain > 0) {
          builder.add(chunk.length > remain ? chunk.sublist(0, remain) : chunk);
        }
        if (builder.length >= probeRangeBytes && !subCompleter.isCompleted) {
          sub.cancel();
          subCompleter.complete();
        }
      },
      onDone: () {
        if (!subCompleter.isCompleted) subCompleter.complete();
      },
      onError: (_) {
        if (!subCompleter.isCompleted) subCompleter.complete();
      },
      cancelOnError: true,
    );
    await subCompleter.future.timeout(timeout, onTimeout: () {
      sub.cancel();
    });
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) return null;
    return parseMpegTsHeader(bytes);
  } catch (_) {
    return null;
  }
}
