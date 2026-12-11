class ParsedSegment {
  final String uri;
  final String dirPrefix;
  final String stem;
  final String format;
  final double duration;
  final String activeKey;
  final String activeMap;
  final bool inCueOut;
  final List<String> preTags;
  final String matchPath;
  bool dropped = false;

  ParsedSegment({
    required this.uri,
    required this.dirPrefix,
    required this.stem,
    required this.format,
    required this.duration,
    required this.activeKey,
    required this.activeMap,
    required this.inCueOut,
    required this.preTags,
    required this.matchPath,
  });
}

class MediaBlock {
  bool hasLeadingDiscontinuity;
  final List<ParsedSegment> segments = [];
  double duration = 0;
  String singleDir = '';
  bool hasSingleDir = false;

  MediaBlock({this.hasLeadingDiscontinuity = false});
}

class ParsedVodPlaylist {
  final String eol;
  final bool hasTrailingNewline;
  final List<String> headerLines;
  final List<MediaBlock> blocks;
  final bool hasEndList;

  ParsedVodPlaylist({
    required this.eol,
    required this.hasTrailingNewline,
    required this.headerLines,
    required this.blocks,
    required this.hasEndList,
  });
}

const keyNoneSentinel = '__NONE__';
const _fallbackBaseUrl = 'https://m3u8.local/_base_/index.m3u8';

final _reStreamInf = RegExp(r'#EXT-X-STREAM-INF\b', caseSensitive: false);
final _reVodType = RegExp(r'#EXT-X-PLAYLIST-TYPE\s*:\s*VOD\b', caseSensitive: false);
final _reEndlist = RegExp(r'#EXT-X-ENDLIST\b', caseSensitive: false);
final _reCueOut = RegExp(r'^#EXT-X-CUE-OUT(?::|-CONT\b|$)', caseSensitive: false);
final _reCueIn = RegExp(r'^#EXT-X-CUE-IN(?::|$)', caseSensitive: false);
final _reExtInfDur = RegExp(r'^#EXTINF:([\d.]+)');
final _reUriAttr = RegExp(r'(URI=")([^"]*)(")', caseSensitive: false);
final _reKeyMethodNone = RegExp(r'METHOD\s*=\s*NONE\b', caseSensitive: false);
final _reTrailDigits = RegExp(r'^(.*?)(\d+)$');
final _reAllDigits = RegExp(r'^\d+$');
final _reHex32 = RegExp(r'^[0-9a-f]{32}$', caseSensitive: false);
final _reHex16Plus = RegExp(r'^[0-9a-f]{16,}$', caseSensitive: false);
final _reSepPrefix = RegExp(r'^([a-zA-Z][a-zA-Z0-9_-]*?[_-])(\d+)$');
final _reWordPrefix = RegExp(r'^([a-z]{2,12}|[A-Z]{2,12})(\d+)$');
final _reRandomAlnum = RegExp(r'^[a-zA-Z0-9]{6,14}$');
final _reAllNines = RegExp(r'^9+$');

bool isMasterPlaylist(String text) => _reStreamInf.hasMatch(text);

bool isVodMediaPlaylist(String text) =>
    !isMasterPlaylist(text) && (_reEndlist.hasMatch(text) || _reVodType.hasMatch(text));

bool isVodHttpM3u8Url(String rawUrl) {
  final trimmed = rawUrl.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
  return uri.path.toLowerCase().contains('.m3u8');
}

String resolveM3u8UrlRef(String baseUrl, String rawRef) {
  final trimmed = rawRef.trim();
  if (trimmed.isEmpty || baseUrl.isEmpty) return trimmed;
  final base = Uri.tryParse(baseUrl);
  final ref = Uri.tryParse(trimmed);
  if (base == null || ref == null) return trimmed;
  return base.resolveUri(ref).toString();
}

String _absolutizeUriAttr(String tagLine, String baseUrl) {
  if (baseUrl.isEmpty) return tagLine;
  return tagLine.replaceAllMapped(_reUriAttr, (m) {
    return '${m.group(1)}${resolveM3u8UrlRef(baseUrl, m.group(2) ?? '')}${m.group(3)}';
  });
}

String _incrementDecimal(String digits) {
  final chars = digits.codeUnits.toList();
  var carry = 1;
  for (var i = chars.length - 1; i >= 0; i--) {
    final sum = (chars[i] - 48) + carry;
    if (sum >= 10) {
      chars[i] = 48 + (sum - 10);
      carry = 1;
    } else {
      chars[i] = 48 + sum;
      carry = 0;
    }
  }
  final out = String.fromCharCodes(chars);
  return carry > 0 ? '1$out' : out;
}

bool isContiguousSequence(String stemA, String stemB) {
  final mA = _reTrailDigits.firstMatch(stemA);
  final mB = _reTrailDigits.firstMatch(stemB);
  if (mA == null || mB == null || mA.group(1) != mB.group(1)) return false;
  final dA = mA.group(2)!;
  final dB = mB.group(2)!;
  var normA = dA.replaceFirst(RegExp(r'^0+'), '');
  if (normA.isEmpty) normA = '0';
  var normB = dB.replaceFirst(RegExp(r'^0+'), '');
  if (normB.isEmpty) normB = '0';
  if (_incrementDecimal(normA) != normB) return false;
  if (dA.length == dB.length) return true;
  return dB.length == dA.length + 1 && _reAllNines.hasMatch(normA);
}

bool hasStrongDigitLengthJump(String stemA, String stemB) {
  final mA = _reTrailDigits.firstMatch(stemA);
  final mB = _reTrailDigits.firstMatch(stemB);
  if (mA == null || mB == null) return false;
  return (mA.group(2)!.length - mB.group(2)!.length).abs() >= 3 && !isContiguousSequence(stemA, stemB);
}

String _classifyStemFormat(String stem) {
  if (_reAllDigits.hasMatch(stem)) return 'digits';
  if (_reHex32.hasMatch(stem)) return 'hex32';
  if (_reHex16Plus.hasMatch(stem)) return 'hex16_plus';
  final sep = _reSepPrefix.firstMatch(stem);
  if (sep != null) return 'prefix_digits:${sep.group(1)}';
  final word = _reWordPrefix.firstMatch(stem);
  if (word != null) return 'prefix_digits:${word.group(1)}';
  if (_reRandomAlnum.hasMatch(stem)) return 'random_alnum';
  return 'other';
}

String normalizeKeyLine(String keyLine) =>
    (keyLine.isEmpty || _reKeyMethodNone.hasMatch(keyLine)) ? '' : keyLine;

String normalizedKeyTag(ParsedSegment seg) {
  final k = normalizeKeyLine(seg.activeKey);
  return k.isEmpty ? keyNoneSentinel : k;
}

({String dirPrefix, String stem, String matchPath}) _parseLocation(String rawUri, String baseUrl) {
  final effectiveBase = baseUrl.isEmpty ? _fallbackBaseUrl : baseUrl;
  final baseParsed = Uri.tryParse(effectiveBase);
  final refParsed = Uri.tryParse(rawUri);
  if (baseParsed != null && refParsed != null) {
    final resolved = baseParsed.resolveUri(refParsed);
    final pathname = resolved.path.isEmpty ? '/' : resolved.path;
    final lastSlash = pathname.lastIndexOf('/');
    final dirPath = lastSlash >= 0 ? pathname.substring(0, lastSlash + 1) : '/';
    final filename = lastSlash >= 0 ? pathname.substring(lastSlash + 1) : pathname;
    final dotIdx = filename.lastIndexOf('.');
    final stem = dotIdx > 0 ? filename.substring(0, dotIdx) : filename;
    final isSynth = resolved.host.toLowerCase() == 'm3u8.local';
    final cleanedPath = isSynth ? pathname.replaceFirst(RegExp(r'^/_base_'), '') : pathname;
    final hostPart = isSynth ? '' : resolved.host;
    final query = resolved.hasQuery ? '?${resolved.query}' : '';
    final origin = '${resolved.scheme}://${resolved.authority}';
    return (dirPrefix: '$origin$dirPath', stem: stem, matchPath: '$hostPart$cleanedPath$query');
  }
  final clean = rawUri.split('#').first.split('?').first;
  final lastSlash = clean.lastIndexOf('/');
  final dirPrefix = lastSlash >= 0 ? clean.substring(0, lastSlash + 1) : '';
  final filename = lastSlash >= 0 ? clean.substring(lastSlash + 1) : clean;
  final dotIdx = filename.lastIndexOf('.');
  return (dirPrefix: dirPrefix, stem: dotIdx > 0 ? filename.substring(0, dotIdx) : filename, matchPath: rawUri);
}

void _computeBlockStats(MediaBlock blk) {
  var dur = 0.0;
  var single = '';
  var mixed = false;
  for (var i = 0; i < blk.segments.length; i++) {
    final s = blk.segments[i];
    dur += s.duration;
    if (i == 0) {
      single = s.dirPrefix;
    } else if (s.dirPrefix != single) {
      mixed = true;
    }
  }
  blk.duration = dur;
  blk.hasSingleDir = !mixed && blk.segments.isNotEmpty;
  blk.singleDir = blk.hasSingleDir ? single : '';
}

bool isBlockFullyDropped(MediaBlock blk) => blk.segments.every((s) => s.dropped);

void dropWholeBlock(MediaBlock blk) {
  for (final s in blk.segments) {
    s.dropped = true;
  }
}

String? getRemainingDir(MediaBlock blk) {
  String? dir;
  for (final s in blk.segments) {
    if (s.dropped) continue;
    if (dir == null) {
      dir = s.dirPrefix;
    } else if (s.dirPrefix != dir) {
      return null;
    }
  }
  return dir;
}

/// 解析点播 M3U8 清单为包含块结构与上下文标签的中间表示。
ParsedVodPlaylist parseVodM3u8Playlist(String m3u8Text, String baseUrl, {required bool absolutize}) {
  final eol = m3u8Text.contains('\r\n') ? '\r\n' : '\n';
  final hasTrailingNewline = RegExp(r'\r?\n$').hasMatch(m3u8Text);
  final rawLines = m3u8Text.replaceAll('\r\n', '\n').split('\n');
  final headerLines = <String>[];
  final blocks = <MediaBlock>[];
  var currentBlock = MediaBlock();

  var inBody = false;
  var currentKey = '';
  var currentMap = '';
  var inCueOut = false;
  var pendingDuration = 0.0;
  var pendingSegTags = <String>[];
  var hasEndList = false;

  for (final rawLine in rawLines) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) continue;
    if (trimmed == '#EXT-X-ENDLIST') {
      hasEndList = true;
      break;
    }
    if (trimmed.startsWith('#EXT-X-KEY:')) {
      currentKey = absolutize ? _absolutizeUriAttr(trimmed, baseUrl) : trimmed;
      continue;
    }
    if (trimmed.startsWith('#EXT-X-MAP:')) {
      currentMap = absolutize ? _absolutizeUriAttr(trimmed, baseUrl) : trimmed;
      continue;
    }
    if (_reCueOut.hasMatch(trimmed)) {
      inBody = true;
      inCueOut = true;
      continue;
    }
    if (_reCueIn.hasMatch(trimmed)) {
      inBody = true;
      inCueOut = false;
      continue;
    }
    if (trimmed == '#EXT-X-DISCONTINUITY') {
      inBody = true;
      if (currentBlock.segments.isNotEmpty) {
        _computeBlockStats(currentBlock);
        blocks.add(currentBlock);
        currentBlock = MediaBlock(hasLeadingDiscontinuity: true);
      } else {
        currentBlock.hasLeadingDiscontinuity = true;
      }
      pendingSegTags = [];
      pendingDuration = 0;
      continue;
    }
    if (trimmed.startsWith('#')) {
      if (trimmed.startsWith('#EXTINF:')) {
        inBody = true;
        final m = _reExtInfDur.firstMatch(trimmed);
        if (m != null) pendingDuration = double.tryParse(m.group(1) ?? '') ?? 0;
        pendingSegTags.add(trimmed);
      } else if (!inBody) {
        headerLines.add(trimmed);
      } else {
        pendingSegTags.add(trimmed);
      }
      continue;
    }

    inBody = true;
    final loc = _parseLocation(trimmed, baseUrl);
    currentBlock.segments.add(ParsedSegment(
      uri: absolutize ? resolveM3u8UrlRef(baseUrl, trimmed) : trimmed,
      dirPrefix: loc.dirPrefix,
      stem: loc.stem,
      format: _classifyStemFormat(loc.stem),
      duration: pendingDuration,
      activeKey: currentKey,
      activeMap: currentMap,
      inCueOut: inCueOut,
      preTags: pendingSegTags,
      matchPath: loc.matchPath,
    ));
    pendingSegTags = [];
    pendingDuration = 0;
  }

  if (currentBlock.segments.isNotEmpty) {
    _computeBlockStats(currentBlock);
    blocks.add(currentBlock);
  }
  return ParsedVodPlaylist(
    eol: eol,
    hasTrailingNewline: hasTrailingNewline,
    headerLines: headerLines,
    blocks: blocks,
    hasEndList: hasEndList,
  );
}
