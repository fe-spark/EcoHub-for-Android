import 'dart:async';
import 'package:http/http.dart' as http;
import 'm3u8_ad_filter.dart';
import 'm3u8_playlist_parser.dart';
import 'mpeg_ts_header.dart';

const int _defaultMaxProbes = 32;
const int _probeConcurrency = 8;
const double _offsetMatchToleranceSec = 1.5;
const double _timelineConservationToleranceSec = 2.5;
const double _minAdOffsetJumpSec = 3.0;

class _TimelineRun {
  final List<int> blockIndices;
  final double startTime;
  double duration;
  int segmentCount;
  final double? firstPts;
  final double? offset;
  String? codecSig;
  final bool hasUnresolved;
  bool dropped = false;

  _TimelineRun({
    required this.blockIndices,
    required this.startTime,
    required this.duration,
    required this.segmentCount,
    required this.firstPts,
    required this.offset,
    required this.codecSig,
    required this.hasUnresolved,
  });
}

List<double> _computeBlockStarts(List<MediaBlock> blocks) {
  final starts = <double>[];
  var acc = 0.0;
  for (final blk in blocks) {
    starts.add(acc);
    acc += blk.duration;
  }
  return starts;
}

bool _hasSameTimelineContinuity(
  TsSegmentSignature? sigA,
  double startA,
  TsSegmentSignature? sigB,
  double startB,
) {
  if (sigA == null || sigB == null || sigA.pts == null || sigB.pts == null) return false;
  if (sigA.codecSig != null && sigB.codecSig != null && sigA.codecSig != sigB.codecSig) return false;
  return ((sigA.pts! - startA) - (sigB.pts! - startB)).abs() <= _offsetMatchToleranceSec;
}

List<_TimelineRun> _buildTimelineRuns(
  List<MediaBlock> blocks,
  List<double> blockStarts,
  List<TsSegmentSignature?> sigs,
) {
  final runs = <_TimelineRun>[];
  for (var i = 0; i < blocks.length; i++) {
    final blk = blocks[i];
    final sig = sigs[i];
    final hasPts = sig != null && sig.pts != null;
    final offset = hasPts ? sig.pts! - blockStarts[i] : null;
    final prev = runs.isNotEmpty ? runs.last : null;

    if (prev != null &&
        !prev.hasUnresolved &&
        hasPts &&
        prev.offset != null &&
        (prev.codecSig == null || sig.codecSig == null || prev.codecSig == sig.codecSig) &&
        (prev.offset! - offset!).abs() <= _offsetMatchToleranceSec) {
      prev.blockIndices.add(i);
      prev.duration += blk.duration;
      prev.segmentCount += blk.segments.length;
      prev.codecSig ??= sig.codecSig;
    } else {
      runs.add(_TimelineRun(
        blockIndices: [i],
        startTime: blockStarts[i],
        duration: blk.duration,
        segmentCount: blk.segments.length,
        firstPts: hasPts ? sig.pts : null,
        offset: offset,
        codecSig: sig?.codecSig,
        hasUnresolved: !hasPts,
      ));
    }
  }
  return runs;
}

String? _findDominantCodec(List<_TimelineRun> runs) {
  final durByCodec = <String, double>{};
  var totalDur = 0.0;
  for (final r in runs) {
    final c = r.codecSig;
    if (c == null) continue;
    durByCodec[c] = (durByCodec[c] ?? 0) + r.duration;
    totalDur += r.duration;
  }
  if (totalDur <= 0) return null;
  for (final e in durByCodec.entries) {
    if (e.value / totalDur >= 0.65) return e.key;
  }
  return null;
}

void _markAdTimelineRuns(List<_TimelineRun> runs) {
  final dominantCodec = _findDominantCodec(runs);
  for (var r = 1; r < runs.length - 1; r++) {
    final run = runs[r];
    if (run.hasUnresolved || run.dropped) continue;
    if (run.duration > maxMidrollDuration || run.segmentCount > maxIslandSegments) continue;

    var prevIdx = r - 1;
    while (prevIdx >= 0 && runs[prevIdx].dropped) {
      prevIdx--;
    }
    var nextIdx = r + 1;
    while (nextIdx < runs.length && runs[nextIdx].dropped) {
      nextIdx++;
    }
    if (prevIdx < 0 || nextIdx >= runs.length) continue;

    final prev = runs[prevIdx];
    final next = runs[nextIdx];
    if (prev.hasUnresolved || next.hasUnresolved) continue;
    if (prev.duration <= run.duration || next.duration <= run.duration) continue;

    final sameFlankCodec = dominantCodec != null
        ? prev.codecSig == dominantCodec && next.codecSig == dominantCodec
        : (prev.codecSig == null || next.codecSig == null || prev.codecSig == next.codecSig);
    final codecMismatch = dominantCodec != null && sameFlankCodec && run.codecSig != null && run.codecSig != dominantCodec;
    final conservation = sameFlankCodec &&
        prev.offset != null &&
        next.offset != null &&
        run.offset != null &&
        (prev.offset! - run.offset!).abs() > _minAdOffsetJumpSec &&
        ((prev.offset! - next.offset!) - run.duration).abs() <= _timelineConservationToleranceSec;
    final ptsReset = sameFlankCodec &&
        run.firstPts != null &&
        run.firstPts! < 5 &&
        run.startTime > 20 &&
        prev.offset != null &&
        run.offset != null &&
        (prev.offset! - run.offset!).abs() > 5;
    if (codecMismatch || conservation || ptsReset) run.dropped = true;
  }

  if (runs.length >= 2 && !runs.first.hasUnresolved && !runs.first.dropped) {
    final first = runs.first;
    final second = runs.skip(1).where((r) => !r.dropped && !r.hasUnresolved).firstOrNull;
    if (second != null &&
        first.duration <= maxPrerollDuration &&
        first.segmentCount <= maxIslandSegments &&
        second.segmentCount >= 20) {
      final codecMismatch =
          dominantCodec != null && second.codecSig == dominantCodec && first.codecSig != null && first.codecSig != dominantCodec;
      final nextStartsAtZero = first.duration >= 3 &&
          second.firstPts != null &&
          second.firstPts! < 5 &&
          first.offset != null &&
          second.offset != null &&
          (first.offset! - second.offset!).abs() >= first.duration * 0.6;
      if (codecMismatch || nextStartsAtZero) first.dropped = true;
    }
  }

  if (runs.length >= 2) {
    final last = runs.last;
    final prev = runs.sublist(0, runs.length - 1).reversed.where((r) => !r.dropped && !r.hasUnresolved).firstOrNull;
    if (!last.hasUnresolved &&
        !last.dropped &&
        prev != null &&
        last.duration <= maxPrerollDuration &&
        last.segmentCount <= maxIslandSegments &&
        prev.segmentCount >= 20) {
      final codecMismatch =
          dominantCodec != null && prev.codecSig == dominantCodec && last.codecSig != null && last.codecSig != dominantCodec;
      final ptsResetTail = last.firstPts != null &&
          last.firstPts! < 5 &&
          last.startTime > 20 &&
          prev.offset != null &&
          last.offset != null &&
          (prev.offset! - last.offset!).abs() > 5;
      if (codecMismatch || ptsResetTail) last.dropped = true;
    }
  }
}

bool shouldProbeM3u8WithTs(String m3u8Text, String baseUrl, {bool allowNonHttpBaseForTest = false}) {
  if (m3u8Text.isEmpty || !m3u8Text.contains('#EXTM3U') || isMasterPlaylist(m3u8Text) || !isVodMediaPlaylist(m3u8Text)) {
    return false;
  }
  if (RegExp(r'#EXT-X-MAP:', caseSensitive: false).hasMatch(m3u8Text)) return false;
  if (!allowNonHttpBaseForTest && !RegExp(r'^https?://', caseSensitive: false).hasMatch(baseUrl)) return false;

  final parsed = parseVodM3u8Playlist(m3u8Text, baseUrl, absolutize: false);
  if (parsed.blocks.length < 2) return false;

  var totalSegs = 0;
  final formatCounts = <String, int>{};
  for (final blk in parsed.blocks) {
    for (final s in blk.segments) {
      if (normalizeKeyLine(s.activeKey).isNotEmpty) return false;
      totalSegs++;
      formatCounts[s.format] = (formatCounts[s.format] ?? 0) + 1;
    }
  }
  if (totalSegs < 20) return false;

  if (parsed.blocks.length == 2) {
    final b0 = parsed.blocks[0];
    final b1 = parsed.blocks[1];
    final shortPre = b0.segments.length <= maxIslandSegments && b0.duration <= maxPrerollDuration && b1.segments.length >= 20;
    final shortPost = b1.segments.length <= maxIslandSegments && b1.duration <= maxPrerollDuration && b0.segments.length >= 20;
    return shortPre || shortPost;
  }

  var dominantFormat = '';
  for (final e in formatCounts.entries) {
    if (e.value / totalSegs >= 0.8) {
      dominantFormat = e.key;
      break;
    }
  }
  return nonSeqFormats.contains(dominantFormat) || dominantFormat == 'other' || parsed.blocks.length >= 8;
}

/// 结合纯文本规则与二分 TS 头部探测清理非线性/高频 DISCONTINUITY 清单中的插播广告。
Future<StripM3u8Result> stripM3u8AdsWithTsProbe(
  String m3u8Text,
  String baseUrl, {
  bool absolutize = false,
  http.Client? client,
  Map<String, String> headers = const {},
  TsSegmentProbeFn? probeSegment,
  Duration timeout = const Duration(seconds: 5),
  int maxProbes = _defaultMaxProbes,
}) async {
  final textResult = stripM3u8Ads(m3u8Text, baseUrl, absolutize: absolutize);
  final hasCustomProbe = probeSegment != null;
  if (!shouldProbeM3u8WithTs(textResult.content, baseUrl, allowNonHttpBaseForTest: hasCustomProbe)) {
    return textResult;
  }

  final parsed = parseVodM3u8Playlist(textResult.content, baseUrl, absolutize: absolutize);
  final blocks = parsed.blocks;
  if (blocks.length < 2) return textResult;

  final ownClient = probeSegment == null && client == null;
  final httpClient = ownClient ? http.Client() : client;
  final probeFn = probeSegment ?? (Uri uri) => fetchTsSegmentSignature(httpClient!, uri, headers: headers);
  final blockStarts = _computeBlockStarts(blocks);
  final totalSegments = blocks.fold<int>(0, (acc, b) => acc + b.segments.length);
  final totalDuration = blocks.fold<double>(0, (acc, b) => acc + b.duration);

  final probed = List<bool>.filled(blocks.length, false);
  final rawProbes = List<TsSegmentSignature?>.filled(blocks.length, null);
  final deadline = DateTime.now().add(timeout);
  var probesUsed = 0;

  bool isTimedOut() => DateTime.now().isAfter(deadline);

  Future<void> probeIndices(List<int> indices) async {
    final pending = indices.where((idx) => !probed[idx]).toList();
    for (var i = 0; i < pending.length && probesUsed < maxProbes && !isTimedOut(); i += _probeConcurrency) {
      final take = (probesUsed + _probeConcurrency <= maxProbes) ? _probeConcurrency : (maxProbes - probesUsed);
      final end = (i + take <= pending.length) ? (i + take) : pending.length;
      final batch = pending.sublist(i, end);
      probesUsed += batch.length;
      await Future.wait(batch.map((idx) async {
        probed[idx] = true;
        final uri = Uri.tryParse(resolveM3u8UrlRef(baseUrl, blocks[idx].segments.first.uri));
        rawProbes[idx] = uri != null ? await probeFn(uri) : null;
      }));
    }
  }

  try {
    final anchors = <int>{0, blocks.length ~/ 4, blocks.length ~/ 2, (blocks.length * 3) ~/ 4, blocks.length - 1}.toList()..sort();
    await probeIndices(anchors);
    if (!rawProbes.any((p) => p?.pts != null) || isTimedOut()) return textResult;

    while (probesUsed < maxProbes && !isTimedOut()) {
      final valid = <int>[];
      for (var i = 0; i < rawProbes.length; i++) {
        if (rawProbes[i]?.pts != null) valid.add(i);
      }
      final next = <int>[];
      for (var i = 0; i + 1 < valid.length; i++) {
        final left = valid[i];
        final right = valid[i + 1];
        if (_hasSameTimelineContinuity(rawProbes[left], blockStarts[left], rawProbes[right], blockStarts[right])) continue;
        final cands = <int>[];
        for (var k = left + 1; k < right; k++) {
          if (!probed[k]) cands.add(k);
        }
        if (cands.isEmpty) continue;
        if (cands.length <= 3) {
          next.addAll(cands);
        } else if (cands.length >= 8 && maxProbes - probesUsed >= 8) {
          next.addAll([cands[cands.length ~/ 3], cands[(cands.length * 2) ~/ 3]]);
        } else {
          next.add(cands[cands.length ~/ 2]);
        }
      }
      if (next.isEmpty) break;
      await probeIndices(next);
    }
  } finally {
    if (ownClient) httpClient?.close();
  }

  final resolved = List<TsSegmentSignature?>.from(rawProbes);
  final finalValid = <int>[];
  for (var i = 0; i < resolved.length; i++) {
    if (resolved[i]?.pts != null) finalValid.add(i);
  }
  for (var i = 0; i + 1 < finalValid.length; i++) {
    final left = finalValid[i];
    final right = finalValid[i + 1];
    if (right > left + 1 && _hasSameTimelineContinuity(resolved[left], blockStarts[left], resolved[right], blockStarts[right])) {
      final baseOffset = resolved[left]!.pts! - blockStarts[left];
      final sharedCodec = resolved[left]!.codecSig ?? resolved[right]!.codecSig;
      for (var k = left + 1; k < right; k++) {
        resolved[k] ??= TsSegmentSignature(pts: baseOffset + blockStarts[k], codecSig: sharedCodec);
      }
    }
  }

  final runs = _buildTimelineRuns(blocks, blockStarts, resolved);
  _markAdTimelineRuns(runs);
  var tsRemovedCount = 0;
  var tsRemovedDuration = 0.0;
  for (final run in runs) {
    if (!run.dropped) continue;
    for (final idx in run.blockIndices) {
      dropWholeBlock(blocks[idx]);
      tsRemovedCount += blocks[idx].segments.length;
      tsRemovedDuration += blocks[idx].duration;
    }
  }
  if (tsRemovedCount == 0) return textResult;

  final combinedCount = textResult.removedCount + tsRemovedCount;
  final combinedDuration = textResult.removedDuration + tsRemovedDuration;
  if (!passesSafetyCheck(
    totalSegments + textResult.removedCount,
    totalDuration + textResult.removedDuration,
    combinedCount,
    combinedDuration,
  )) {
    return textResult;
  }

  return StripM3u8Result(
    content: renderFilteredPlaylist(parsed),
    removedCount: combinedCount,
    removedDuration: (combinedDuration * 1000).round() / 1000.0,
  );
}
