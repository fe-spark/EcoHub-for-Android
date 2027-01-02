import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/services/play_source_probe.dart';
import 'package:ecohub_android/utils/play_source_prefer_controller.dart';

void main() {
  late HttpServer server;
  late String baseUrl;
  final List<String> requestedPaths = [];

  setUp(() async {
    HttpOverrides.global = null;
    requestedPaths.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.host}:${server.port}';
    server.listen((HttpRequest req) async {
      final path = req.uri.path;
      requestedPaths.add(path);
      if (path == '/fast/master.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write(
          '#EXTM3U\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=800000\n'
          'low.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=4000000\n'
          'high.m3u8\n',
        );
      } else if (path == '/fast/high.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write(
          '#EXTM3U\n'
          '#EXTINF:4,\n'
          'seg1.ts\n'
          '#EXTINF:4,\n'
          'seg2.ts\n',
        );
      } else if (path == '/fast/low.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write('#EXTM3U\n#EXTINF:4,\nlow.ts\n');
      } else if (path == '/fast/seg1.ts' || path == '/fast/seg2.ts' || path == '/direct/video.mp4') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
        req.response.add(Uint8List(64 * 1024));
      } else if (path == '/slow/media.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write('#EXTM3U\n#EXTINF:4,\nseg1.ts\n');
      } else if (path == '/slow/seg1.ts') {
        await Future.delayed(const Duration(milliseconds: 120));
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
        req.response.add(Uint8List(32 * 1024));
      } else if (path == '/hang/stream.m3u8') {
        await Future.delayed(const Duration(seconds: 4));
        req.response.write('#EXTM3U\n');
      } else if (path == '/partial/media.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write('#EXTM3U\n#EXTINF:4,\nseg1.ts\n#EXTINF:4,\nseg2.ts\n');
      } else if (path == '/partial/seg1.ts') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
        req.response.add(Uint8List(32 * 1024));
      } else if (path == '/partial/seg2.ts') {
        await Future.delayed(const Duration(seconds: 3));
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
        req.response.add(Uint8List(32 * 1024));
      } else if (path == '/redir/entry.m3u8') {
        // 模拟 CDN 302 重定向中间跳返回 text/html
        req.response.statusCode = 302;
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'text/html');
        req.response.headers.set(HttpHeaders.locationHeader, '/cdn/hls/real.m3u8');
      } else if (path == '/cdn/hls/real.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        req.response.write('#EXTM3U\n#EXTINF:4,\nseg1.ts\n');
      } else if (path == '/cdn/hls/seg1.ts') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
        req.response.add(Uint8List(32 * 1024));
      } else if (path == '/bad/not_m3u8.m3u8') {
        req.response.headers.set(HttpHeaders.contentTypeHeader, 'text/plain');
        req.response.write('hello world');
      } else {
        req.response.statusCode = 404;
      }
      try {
        await req.response.close();
      } catch (_) {}
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('probePlaySources samples highest bandwidth variant and picks fastest source', () async {
    final results = await probePlaySources(
      [
        ProbeTarget(sourceId: 'slow', url: '$baseUrl/slow/media.m3u8'),
        ProbeTarget(sourceId: 'fast', url: '$baseUrl/fast/master.m3u8'),
        ProbeTarget(sourceId: 'bad', url: '$baseUrl/bad/not_m3u8.m3u8'),
      ],
      timeoutMs: 3000,
      handshakeTimeoutMs: 1500,
    );

    expect(requestedPaths, contains('/fast/high.m3u8'));
    expect(requestedPaths, isNot(contains('/fast/low.m3u8')));
    final best = pickBestProbeResult(results);
    expect(best, isNotNull);
    expect(best!.sourceId, 'fast');
    expect(results.firstWhere((r) => r.sourceId == 'bad').status, ProbeStatus.unreachable);
    expect(formatProbeLabel(best), isNotEmpty);
  });

  test('probePlaySources supports progressive direct stream url', () async {
    final results = await probePlaySources([
      ProbeTarget(sourceId: 'mp4', url: '$baseUrl/direct/video.mp4'),
    ]);
    expect(results.single.status, ProbeStatus.ok);
    expect(results.single.speedKBps, greaterThan(0));
  });

  test('probePlaySources aborts handshake timeout before total timeout', () async {
    final sw = Stopwatch()..start();
    final results = await probePlaySources(
      [ProbeTarget(sourceId: 'hang', url: '$baseUrl/hang/stream.m3u8')],
      timeoutMs: 4000,
      handshakeTimeoutMs: 300,
    );
    sw.stop();
    expect(results.single.status, ProbeStatus.timeout);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  test('probePlaySources keeps first segment sample when second segment times out', () async {
    final results = await probePlaySources(
      [ProbeTarget(sourceId: 'partial', url: '$baseUrl/partial/media.m3u8')],
      timeoutMs: 400,
      handshakeTimeoutMs: 300,
      sampleBytes: 128 * 1024,
    );
    expect(results.single.status, ProbeStatus.ok);
    expect(results.single.speedKBps, greaterThan(0));
  });

  test('probePlaySources follows 302 html redirect and resolves relative segments', () async {
    final results = await probePlaySources([
      ProbeTarget(sourceId: 'redir', url: '$baseUrl/redir/entry.m3u8'),
    ]);
    expect(results.single.status, ProbeStatus.ok);
    expect(requestedPaths, contains('/cdn/hls/seg1.ts'));
  });

  test('PlaySourcePreferController.probeSingle updates only selected source', () async {
    final controller = PlaySourcePreferController();
    final sources = [
      PlaySource(
        id: 'fast',
        sourceId: 'fast',
        name: '快线',
        linkList: [MovieUrlInfo(episode: '第1集', link: '$baseUrl/fast/master.m3u8')],
      ),
      PlaySource(
        id: 'redir',
        sourceId: 'redir',
        name: '跳转线',
        linkList: [MovieUrlInfo(episode: '第1集', link: '$baseUrl/redir/entry.m3u8')],
      ),
    ];

    await controller.probeSingle(sources: sources, sourceId: 'redir', episodeIndex: 0);
    expect(controller.probeBySourceId['redir']?.status, ProbeStatus.ok);
    expect(controller.probeBySourceId.containsKey('fast'), isFalse);
    expect(controller.preferredSourceId, 'redir');
    controller.dispose();
  });

  test('PlaySourcePreferController.collectTargets skips sources missing requested episode', () {
    final sources = [
      PlaySource(
        id: 's1',
        sourceId: 's1',
        name: '线路一',
        linkList: [
          MovieUrlInfo(episode: '第1集', link: 'http://a/1.m3u8'),
          MovieUrlInfo(episode: '第2集', link: 'http://a/2.m3u8'),
        ],
      ),
      PlaySource(
        id: 's2',
        sourceId: 's2',
        name: '线路二',
        linkList: [
          MovieUrlInfo(episode: '第1集', link: 'http://b/1.m3u8'),
        ],
      ),
      PlaySource(
        id: 's3',
        sourceId: 's3',
        name: '线路三',
        linkList: [
          MovieUrlInfo(episode: '第1集', link: 'http://c/1.m3u8'),
          MovieUrlInfo(episode: '第2集', link: '   '),
        ],
      ),
    ];

    expect(PlaySourcePreferController.collectTargets(sources, 0).map((t) => t.sourceId), ['s1', 's2', 's3']);
    expect(
      PlaySourcePreferController.collectTargets(sources, 0, prioritySourceId: 's3').map((t) => t.sourceId),
      ['s3', 's1', 's2'],
    );
    expect(
      PlaySourcePreferController.collectTargets(sources, 0, prioritySourceId: ' s2 ').map((t) => t.sourceId),
      ['s2', 's1', 's3'],
    );
    expect(
      PlaySourcePreferController.collectTargets(sources, 0, prioritySourceId: 'missing').map((t) => t.sourceId),
      ['s1', 's2', 's3'],
    );
    expect(PlaySourcePreferController.collectTargets(sources, 1).map((t) => t.sourceId), ['s1']);
  });

  test('PlaySourcePreferController.startProbe tests priority source first', () async {
    final controller = PlaySourcePreferController();
    final startedOrder = <String>[];
    controller.addListener(() {
      for (final id in controller.probingSourceIds) {
        if (!startedOrder.contains(id)) {
          startedOrder.add(id);
        }
      }
    });

    final sources = [
      PlaySource(
        id: 'slow',
        sourceId: 'slow',
        name: '慢线',
        linkList: [MovieUrlInfo(episode: '第1集', link: '$baseUrl/slow/media.m3u8')],
      ),
      PlaySource(
        id: 'fast',
        sourceId: 'fast',
        name: '快线',
        linkList: [MovieUrlInfo(episode: '第1集', link: '$baseUrl/fast/master.m3u8')],
      ),
      PlaySource(
        id: 'redir',
        sourceId: 'redir',
        name: '跳转线',
        linkList: [MovieUrlInfo(episode: '第1集', link: '$baseUrl/redir/entry.m3u8')],
      ),
    ];

    await controller.startProbe(
      sources: sources,
      episodeIndex: 0,
      prioritySourceId: 'redir',
    );

    expect(startedOrder, ['redir', 'slow', 'fast']);
    expect(controller.probeBySourceId['redir']?.status, ProbeStatus.ok);
    controller.dispose();
  });
}
