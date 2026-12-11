import 'dart:typed_data';
import 'package:ecohub_android/services/local_hls_ad_filter.dart';
import 'package:ecohub_android/services/m3u8_ad_filter.dart';
import 'package:ecohub_android/services/mpeg_ts_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

List<String> _buildSegs(int count, int start, {int dur = 5, String prefix = 'seg'}) {
  final lines = <String>[];
  for (var i = 0; i < count; i++) {
    lines.add('#EXTINF:$dur,');
    lines.add('$prefix${(start + i).toString().padLeft(4, '0')}.ts');
  }
  return lines;
}

void main() {
  test('isVodHttpM3u8Url 与清单类型识别', () {
    expect(isVodHttpM3u8Url('https://cdn.example.com/vod/index.m3u8?k=1'), isTrue);
    expect(isVodHttpM3u8Url('https://cdn.example.com/vod/video.mp4'), isFalse);
    expect(isMasterPlaylist('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\na.m3u8'), isTrue);
    expect(isVodMediaPlaylist('#EXTM3U\n#EXTINF:5,\n01.ts\n#EXT-X-ENDLIST'), isTrue);
    expect(isVodMediaPlaylist('#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:1\n#EXTINF:5,\n01.ts'), isFalse);
    expect(isContiguousSequence('seg0009', 'seg0010'), isTrue);
    expect(isContiguousSequence('0099', '0100'), isTrue);
    expect(isContiguousSequence('0009', '0011'), isFalse);
  });

  test('客户端过滤跨目录中插广告并绝对化本地环回地址', () {
    final raw = [
      '#EXTM3U',
      '#EXT-X-TARGETDURATION:6',
      '#EXT-X-KEY:METHOD=AES-128,URI="enc.key"',
      ..._buildSegs(12, 0, prefix: 'v/'),
      '#EXT-X-DISCONTINUITY',
      '#EXTINF:6,',
      'https://ad.cdn.com/adplayer/001.ts',
      '#EXTINF:6,',
      'https://ad.cdn.com/adplayer/002.ts',
      '#EXT-X-DISCONTINUITY',
      ..._buildSegs(12, 12, prefix: 'v/'),
      '#EXT-X-ENDLIST',
    ].join('\n');

    final res = stripM3u8Ads(raw, 'https://cdn.example.com/vod/index.m3u8', absolutize: true);
    expect(res.removedCount, 2);
    expect(res.removedDuration, 12);
    expect(res.content.contains('adplayer'), isFalse);
    expect(res.content.contains('https://cdn.example.com/vod/v/0000.ts'), isTrue);
    expect(res.content.contains('URI="https://cdn.example.com/vod/enc.key"'), isTrue);
    expect(res.content.contains('#EXT-X-DISCONTINUITY'), isFalse);
  });

  test('prepareLocalFilteredHlsUrl 支持 Master 跳转与环回服务返回', () async {
    final mediaPlaylist = [
      '#EXTM3U',
      ..._buildSegs(15, 0),
      '#EXT-X-DISCONTINUITY',
      '#EXTINF:8,',
      'https://ad.cdn.com/guanggao/01.ts',
      '#EXT-X-DISCONTINUITY',
      ..._buildSegs(15, 15),
      '#EXT-X-ENDLIST',
    ].join('\n');

    final mock = MockClient((req) async {
      expect(req.headers['User-Agent'], isNotEmpty);
      if (req.url.toString() == 'https://cdn.example.com/vod/index.m3u8') {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000000\n3000k/mixed.m3u8\n',
          200,
        );
      }
      if (req.url.toString() == 'https://cdn.example.com/vod/3000k/mixed.m3u8') {
        return http.Response(mediaPlaylist, 200);
      }
      return http.Response('err', 404);
    });

    final res = await prepareLocalFilteredHlsUrl(
      'https://cdn.example.com/vod/index.m3u8',
      enabled: true,
      allowAdFilter: true,
      client: mock,
    );
    expect(res.usedLocalServer, isTrue);
    expect(res.removedCount, 1);
    expect(res.playUrl, startsWith('http://127.0.0.1:'));

    // 拉取环回服务确认内容已过滤并绝对化
    final loopbackResp = await http.get(Uri.parse(res.playUrl));
    expect(loopbackResp.statusCode, 200);
    expect(loopbackResp.body.contains('guanggao'), isFalse);
    expect(loopbackResp.body.contains('https://cdn.example.com/vod/3000k/seg0000.ts'), isTrue);
  });

  test('无广告点播流返回 checked=true，请求失败返回 fetchFailed=true', () async {
    final cleanMock = MockClient((req) async => http.Response(
          ['#EXTM3U', ..._buildSegs(5, 0), '#EXT-X-ENDLIST'].join('\n'),
          200,
        ));
    final cleanRes = await prepareLocalFilteredHlsUrl(
      'https://cdn.example.com/vod/clean.m3u8',
      enabled: true,
      allowAdFilter: true,
      client: cleanMock,
    );
    expect(cleanRes.checked, isTrue);
    expect(cleanRes.usedLocalServer, isFalse);
    expect(cleanRes.removedCount, 0);
    expect(formatAdFilterSummary(cleanRes.removedCount, cleanRes.removedDuration), '广告过滤已开启 · 跳过 0 段广告');

    final failMock = MockClient((_) async => http.Response('forbidden', 403));
    final failRes = await prepareLocalFilteredHlsUrl(
      'https://cdn.example.com/vod/blocked.m3u8',
      enabled: true,
      allowAdFilter: true,
      client: failMock,
    );
    expect(failRes.checked, isFalse);
    expect(failRes.fetchFailed, isTrue);

    // 并发 hostPlaylist 共享同一环回端口，避免重复 HttpServer.bind 泄漏
    final urls = await Future.wait([
      LocalM3u8LoopbackServer.instance.hostPlaylist('#EXTM3U\n#EXTINF:5,\na.ts\n#EXT-X-ENDLIST'),
      LocalM3u8LoopbackServer.instance.hostPlaylist('#EXTM3U\n#EXTINF:5,\nb.ts\n#EXT-X-ENDLIST'),
    ]);
    expect(urls[0], isNotNull);
    expect(urls[1], isNotNull);
    expect(Uri.parse(urls[0]!).port, Uri.parse(urls[1]!).port);
  });

  Uint8List buildSyntheticTs(double ptsSec, int streamType, List<int> spsBody) {
    Uint8List pkt(int pid, bool pusi, List<int> payload) {
      final out = Uint8List(188)..fillRange(0, 188, 0xff);
      out[0] = 0x47;
      out[1] = (pusi ? 0x40 : 0x00) | ((pid >> 8) & 0x1f);
      out[2] = pid & 0xff;
      out[3] = 0x10;
      out.setRange(4, 4 + payload.length, payload);
      return out;
    }
    final pts90k = (ptsSec * 90000).round();
    final ptsBytes = [
      0x21 | (((pts90k >> 30) & 0x07) << 1),
      (pts90k >> 22) & 0xff,
      0x01 | (((pts90k >> 15) & 0x7f) << 1),
      (pts90k >> 7) & 0xff,
      0x01 | ((pts90k & 0x7f) << 1),
    ];
    final pat = [0x00, 0x00, 0xb0, 0x0d, 0x00, 0x01, 0xc1, 0x00, 0x00, 0x00, 0x01, 0xf0, 0x00, 0, 0, 0, 0];
    final pmt = [0x00, 0x02, 0xb0, 0x12, 0x00, 0x01, 0xc1, 0x00, 0x00, 0xe1, 0x00, 0xf0, 0x00, streamType, 0xe1, 0x00, 0xf0, 0x00, 0, 0, 0, 0];
    final nal = streamType == 0x24 ? [0x42, 0x01] : [0x67];
    final pes = [0x00, 0x00, 0x01, 0xe0, 0x00, 0x00, 0x80, 0x80, 0x05, ...ptsBytes, 0, 0, 0, 1, ...nal, ...spsBody, 0, 0, 1, 0x68, 0xee];
    final all = Uint8List(188 * 3);
    all.setRange(0, 188, pkt(0x0000, true, pat));
    all.setRange(188, 376, pkt(0x1000, true, pmt));
    all.setRange(376, 564, pkt(0x0100, true, pes));
    return all;
  }

  test('parseMpegTsHeader 与同目录高频断块 TS 探测端到端生效', () async {
    final h264 = parseMpegTsHeader(buildSyntheticTs(343.726, 0x1b, [0x64, 0x00, 0x1f, 0xac, 0xd9]));
    expect(h264.pts, closeTo(343.726, 0.001));
    expect(h264.codecSig, 'h264:64001facd9');

    final specs = [(10, 'main'), (5, 'main'), (3, 'ad'), (2, 'ad'), (15, 'main'), (20, 'main'), (10, 'main'), (5, 'main')];
    final m3u8Lines = ['#EXTM3U', '#EXT-X-VERSION:3', '#EXT-X-TARGETDURATION:8'];
    final tsMap = <String, Uint8List>{};
    var mainPts = 1.6;
    var adPts = 0.5;
    var idx = 1;
    for (final s in specs) {
      m3u8Lines.add('#EXT-X-DISCONTINUITY');
      for (var i = 0; i < s.$1; i++) {
        final name = '${s.$2 == 'ad' ? 'bbbb' : 'aaaa'}${(idx++).toString().padLeft(28, '0')}.ts';
        m3u8Lines.addAll(['#EXTINF:4.000,', name]);
        if (s.$2 == 'main') {
          tsMap['https://vip.example/hls/$name'] = buildSyntheticTs(mainPts, 0x1b, [0x64, 0x00, 0x1f]);
          mainPts += 4.0;
        } else {
          tsMap['https://vip.example/hls/$name'] = buildSyntheticTs(adPts, 0x1b, [0x64, 0x00, 0x32]);
          adPts += 4.0;
        }
      }
    }
    m3u8Lines.add('#EXT-X-ENDLIST');
    final mock = MockClient.streaming((req, _) async {
      final url = req.url.toString();
      if (url == 'https://vip.example/hls/mixed.m3u8') {
        return http.StreamedResponse(Stream.value(m3u8Lines.join('\n').codeUnits), 200);
      }
      final bytes = tsMap[url];
      if (bytes != null) {
        expect(req.headers['Range'], 'bytes=0-32767');
        return http.StreamedResponse(Stream.value(bytes), 206);
      }
      return http.StreamedResponse(const Stream.empty(), 404);
    });

    final res = await prepareLocalFilteredHlsUrl(
      'https://vip.example/hls/mixed.m3u8',
      enabled: true,
      allowAdFilter: true,
      client: mock,
    );
    expect(res.usedLocalServer, isTrue);
    expect(res.removedCount, 5);
    expect(res.removedDuration, 20.0);
    final body = (await http.get(Uri.parse(res.playUrl))).body;
    expect(body.contains('bbbb'), isFalse);
    expect(body.contains('aaaa'), isTrue);
  });
}
