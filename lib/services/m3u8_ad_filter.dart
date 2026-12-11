import 'dart:math' as math;

import 'm3u8_playlist_parser.dart';

export 'm3u8_playlist_parser.dart'
    show isContiguousSequence, isMasterPlaylist, isVodHttpM3u8Url, isVodMediaPlaylist, resolveM3u8UrlRef;

class StripM3u8Result {
  final String content;
  final int removedCount;
  final double removedDuration;

  const StripM3u8Result({
    required this.content,
    this.removedCount = 0,
    this.removedDuration = 0,
  });
}

const _maxRemovalRatio = 0.20;
const _minDominantSegments = 20;
const _minDominantDirRatio = 0.65;
const maxMidrollDuration = 45.0;
const maxPrerollDuration = 45.0;
const maxIslandSegments = 25;
const _softMaxRemovedSeconds = 180.0;
const _softMaxRemovedDurRatio = 0.05;
const _hardMaxRemovedSeconds = 360.0;
const nonSeqFormats = {'hex32', 'hex16_plus', 'random_alnum'};
final _adPathPatterns = [
  RegExp(r'adjump', caseSensitive: false),
  RegExp(r'guanggao', caseSensitive: false),
  RegExp(r'adplayer', caseSensitive: false),
  RegExp(r'/cms/ad/', caseSensitive: false),
  RegExp(r'redtraffic', caseSensitive: false),
];

String formatAdFilterSummary(int removedCount, double removedDuration) {
  if (removedCount <= 0) return '广告过滤已开启 · 跳过 0 段广告';
  final sec = math.max(1, removedDuration.round());
  return '已跳过 $removedCount 段插播广告 · 约 $sec 秒';
}

bool passesSafetyCheck(int totalSegs, double totalDur, int removedCount, double removedDur) {
  if (removedCount <= 0 || totalSegs <= 0 || totalSegs - removedCount == 0) return false;
  final durRatio = totalDur > 0 ? removedDur / totalDur : 1.0;
  return !(removedCount / totalSegs > _maxRemovalRatio ||
      removedDur > _hardMaxRemovedSeconds ||
      (removedDur > _softMaxRemovedSeconds && durRatio > _softMaxRemovedDurRatio));
}

void _applyDiscontinuityRules(
  List<MediaBlock> blocks,
  String dominantDir,
  String dominantFormat,
  String dominantKey,
) {
  final midRollAdDirs = <String>{};
  bool domBefore(int idx) => blocks.sublist(0, idx).any((b) => !isBlockFullyDropped(b) && getRemainingDir(b) == dominantDir);
  bool domAfter(int idx) => blocks.sublist(idx + 1).any((b) => !isBlockFullyDropped(b) && getRemainingDir(b) == dominantDir);

  for (var b = 0; b < blocks.length; b++) {
    final blk = blocks[b];
    if (blk.hasSingleDir &&
        blk.singleDir != dominantDir &&
        blk.hasLeadingDiscontinuity &&
        isBlockFullyDropped(blk) &&
        blk.duration <= maxMidrollDuration &&
        blk.segments.length <= maxIslandSegments &&
        domBefore(b) &&
        domAfter(b)) {
      midRollAdDirs.add(blk.singleDir);
    }
  }

  for (var b = 0; b < blocks.length; b++) {
    final blk = blocks[b];
    if (isBlockFullyDropped(blk) || !blk.hasSingleDir || blk.singleDir == dominantDir) continue;
    if (blk.segments.length > maxIslandSegments) continue;
    final nextBlk = b + 1 < blocks.length ? blocks[b + 1] : null;
    final before = domBefore(b);
    final after = domAfter(b);
    if (blk.hasLeadingDiscontinuity &&
        before &&
        after &&
        blk.duration <= maxMidrollDuration &&
        nextBlk != null &&
        nextBlk.hasLeadingDiscontinuity) {
      dropWholeBlock(blk);
      midRollAdDirs.add(blk.singleDir);
    } else if (!before &&
        after &&
        blk.duration <= maxPrerollDuration &&
        nextBlk != null &&
        nextBlk.hasLeadingDiscontinuity &&
        getRemainingDir(nextBlk) == dominantDir) {
      dropWholeBlock(blk);
      midRollAdDirs.add(blk.singleDir);
    }
  }

  for (var b = 1; b < blocks.length; b++) {
    final blk = blocks[b];
    if (isBlockFullyDropped(blk) || !blk.hasLeadingDiscontinuity) continue;
    if (!blk.hasSingleDir || blk.singleDir == dominantDir || !midRollAdDirs.contains(blk.singleDir)) continue;
    if (blk.duration > maxPrerollDuration || blk.segments.length > maxIslandSegments) continue;
    if (!domBefore(b) || domAfter(b)) continue;
    dropWholeBlock(blk);
  }

  if (blocks.length >= 2) {
    final first = blocks[0];
    final second = blocks[1];
    if (!isBlockFullyDropped(first) &&
        first.hasSingleDir &&
        first.singleDir == dominantDir &&
        first.duration <= maxPrerollDuration &&
        first.segments.length <= maxIslandSegments &&
        second.hasLeadingDiscontinuity &&
        !isBlockFullyDropped(second) &&
        getRemainingDir(second) == dominantDir) {
      final nextSeg = second.segments.where((s) => !s.dropped).firstOrNull;
      final lastPre = first.segments.isNotEmpty ? first.segments.last : null;
      if (nextSeg != null && lastPre != null) {
        final keyMismatch = dominantKey.isNotEmpty &&
            normalizedKeyTag(nextSeg) == dominantKey &&
            first.segments.every((s) => normalizedKeyTag(s) != dominantKey);
        final fmtMismatch = dominantFormat.isNotEmpty &&
            dominantFormat != 'other' &&
            nextSeg.format == dominantFormat &&
            (dominantFormat != 'random_alnum' || first.segments.length >= 2) &&
            first.segments.every((s) => s.format != dominantFormat);
        final digitJump = dominantFormat == 'digits' &&
            nextSeg.format == 'digits' &&
            hasStrongDigitLengthJump(lastPre.stem, nextSeg.stem);
        if (keyMismatch || fmtMismatch || digitJump) dropWholeBlock(first);
      }
    }
  }

  final shortBlocks = blocks.where((b) => b.segments.length <= 8 || b.duration <= maxMidrollDuration).length;
  final isFragmented = blocks.length >= 10 && shortBlocks / blocks.length > 0.45;
  for (var b = 1; b < blocks.length - 1; b++) {
    final blk = blocks[b];
    final prev = blocks[b - 1];
    final next = blocks[b + 1];
    if (isBlockFullyDropped(blk) || !blk.hasLeadingDiscontinuity || !next.hasLeadingDiscontinuity) continue;
    if (!blk.hasSingleDir || blk.singleDir != dominantDir) continue;
    if (blk.duration > maxMidrollDuration || blk.segments.length > maxIslandSegments) continue;
    if (isBlockFullyDropped(prev) || isBlockFullyDropped(next)) continue;
    if (getRemainingDir(prev) != dominantDir || getRemainingDir(next) != dominantDir) continue;

    final prevSeg = prev.segments.reversed.where((s) => !s.dropped).firstOrNull;
    final nextSeg = next.segments.where((s) => !s.dropped).firstOrNull;
    if (prevSeg == null || nextSeg == null || blk.segments.isEmpty) continue;

    final contiguousAround =
        isContiguousSequence(prevSeg.stem, nextSeg.stem) && !isContiguousSequence(prevSeg.stem, blk.segments.first.stem);
    final fmtMismatch = !contiguousAround &&
        dominantFormat.isNotEmpty &&
        dominantFormat != 'other' &&
        prevSeg.format == dominantFormat &&
        nextSeg.format == dominantFormat &&
        (dominantFormat != 'random_alnum' || blk.segments.length >= 2) &&
        blk.segments.every((s) => s.format != dominantFormat);
    final keyMismatch = dominantKey.isNotEmpty &&
        normalizedKeyTag(prevSeg) == dominantKey &&
        normalizedKeyTag(nextSeg) == dominantKey &&
        blk.segments.every((s) => normalizedKeyTag(s) != dominantKey);
    final nonSeqIsland = !isFragmented &&
        nonSeqFormats.contains(dominantFormat) &&
        prev.segments.length >= 10 &&
        next.segments.length >= 10 &&
        prev.duration >= blk.duration * 2 &&
        next.duration >= blk.duration * 2;
    if (contiguousAround || fmtMismatch || keyMismatch || nonSeqIsland) dropWholeBlock(blk);
  }
}

String renderFilteredPlaylist(ParsedVodPlaylist parsed) {
  final outLines = <String>[...parsed.headerLines];
  var lastEmittedKey = '';
  var lastEmittedMap = '';
  ParsedSegment? lastKept;
  var hadDropSinceLastKept = false;

  for (final blk in parsed.blocks) {
    var firstInBlock = true;
    for (final seg in blk.segments) {
      if (seg.dropped) {
        hadDropSinceLastKept = true;
        continue;
      }
      if (lastKept == null || !hadDropSinceLastKept) {
        if (firstInBlock && blk.hasLeadingDiscontinuity && !hadDropSinceLastKept) {
          outLines.add('#EXT-X-DISCONTINUITY');
        }
      } else {
        final contiguous = lastKept.dirPrefix == seg.dirPrefix && isContiguousSequence(lastKept.stem, seg.stem);
        if (!contiguous) outLines.add('#EXT-X-DISCONTINUITY');
      }

      final normK = normalizeKeyLine(seg.activeKey);
      if (normK != lastEmittedKey) {
        outLines.add(normK.isNotEmpty ? normK : '#EXT-X-KEY:METHOD=NONE');
        lastEmittedKey = normK;
      }
      if (seg.activeMap.isNotEmpty && seg.activeMap != lastEmittedMap) {
        outLines.add(seg.activeMap);
        lastEmittedMap = seg.activeMap;
      }
      outLines.addAll(seg.preTags);
      outLines.add(seg.uri);
      lastKept = seg;
      hadDropSinceLastKept = false;
      firstInBlock = false;
    }
  }
  if (parsed.hasEndList) outLines.add('#EXT-X-ENDLIST');
  return outLines.join(parsed.eol) + (parsed.hasTrailingNewline ? parsed.eol : '');
}

/// 客户端纯文本规则过滤点播 M3U8 清单中的广告切片，可选绝对化切片与密钥地址。
StripM3u8Result stripM3u8Ads(String m3u8Text, String baseUrl, {bool absolutize = false}) {
  final noop = StripM3u8Result(content: m3u8Text);
  if (m3u8Text.isEmpty || !m3u8Text.contains('#EXTM3U') || !isVodMediaPlaylist(m3u8Text)) return noop;

  final parsed = parseVodM3u8Playlist(m3u8Text, baseUrl, absolutize: absolutize);
  var totalSegments = 0;
  var totalDuration = 0.0;
  final dirDur = <String, double>{};
  const ratioThreshold = 0.8;
  final fmtCount = <String, int>{};
  final keyDur = <String, double>{};

  for (final blk in parsed.blocks) {
    for (final s in blk.segments) {
      totalSegments++;
      totalDuration += s.duration;
      dirDur[s.dirPrefix] = (dirDur[s.dirPrefix] ?? 0) + s.duration;
      fmtCount[s.format] = (fmtCount[s.format] ?? 0) + 1;
      final kt = normalizedKeyTag(s);
      keyDur[kt] = (keyDur[kt] ?? 0) + s.duration;
    }
  }
  if (totalSegments == 0) return noop;

  var dominantDir = '';
  var dominantDirDur = -1.0;
  dirDur.forEach((dir, dur) {
    if (dur > dominantDirDur) {
      dominantDirDur = dur;
      dominantDir = dir;
    }
  });
  final dominantDirRatio = totalDuration > 0 ? dominantDirDur / totalDuration : 0.0;

  var dominantFormat = '';
  for (final e in fmtCount.entries) {
    if (e.value / totalSegments >= ratioThreshold) {
      dominantFormat = e.key;
      break;
    }
  }
  var dominantKey = '';
  if (totalDuration > 0) {
    for (final e in keyDur.entries) {
      if (e.value / totalDuration >= ratioThreshold) {
        dominantKey = e.key;
        break;
      }
    }
  }

  for (final blk in parsed.blocks) {
    for (final s in blk.segments) {
      if (s.inCueOut || _adPathPatterns.any((re) => re.hasMatch(s.matchPath))) s.dropped = true;
    }
  }

  if (totalSegments >= _minDominantSegments && dominantDirRatio >= _minDominantDirRatio) {
    _applyDiscontinuityRules(parsed.blocks, dominantDir, dominantFormat, dominantKey);
  }

  var removedCount = 0;
  var removedDuration = 0.0;
  for (final blk in parsed.blocks) {
    for (final s in blk.segments) {
      if (s.dropped) {
        removedCount++;
        removedDuration += s.duration;
      }
    }
  }
  if (!passesSafetyCheck(totalSegments, totalDuration, removedCount, removedDuration)) return noop;

  return StripM3u8Result(
    content: renderFilteredPlaylist(parsed),
    removedCount: removedCount,
    removedDuration: (removedDuration * 1000).round() / 1000.0,
  );
}
