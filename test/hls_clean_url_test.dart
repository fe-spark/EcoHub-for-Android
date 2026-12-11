import 'package:ecohub_android/services/hls_clean_url.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('buildHlsCleanUrl only rewrites http m3u8 and keeps the provide key', () {
    expect(isHttpM3u8Url('https://cdn.example.com/vod/index.m3u8?k=1'), isTrue);
    expect(isHttpM3u8Url('https://cdn.example.com/vod/video.mp4'), isFalse);
    expect(
      buildHlsCleanUrl(
        'https://cdn.example.com/vod/a.m3u8?x=1',
        apiBase: 'https://eco.example.com/api',
        provideKey: 'a+b',
      ),
      'https://eco.example.com/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fvod%2Fa.m3u8%3Fx%3D1&key=a%2Bb',
    );
    expect(buildHlsCleanUrl('https://cdn.example.com/a.mp4', apiBase: 'https://eco.example.com/api'), isNull);
    expect(buildHlsCleanUrl('https://cdn.example.com/a.m3u8', apiBase: ''), isNull);
  });

  test('readCleanPlaylistInfo ignores master playlists', () {
    const media = '#EXTM3U\n#EXTINF:5,\n0001.ts\n#EXT-X-ENDLIST';
    const master = '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n3000k/index.m3u8';
    expect(readCleanPlaylistInfo(null, master), isNull);
    final zero = readCleanPlaylistInfo(null, media);
    expect(zero?.removedCount, 0);
    expect(formatAdFilterSummary(0, 0), '广告过滤已开启 · 跳过 0 段广告');
    final hit = readCleanPlaylistInfo('2,9.6', media);
    expect(hit?.removedCount, 2);
    expect(formatAdFilterSummary(hit!.removedCount, hit.removedDuration), '已跳过 2 段插播广告 · 约 10 秒');
  });

  test('readCloudAdFilterSummary follows rewritten master playlist sub-url', () async {
    final requested = <String>[];
    final mockClient = MockClient((req) async {
      requested.add(req.url.toString());
      if (req.url.queryParameters['u']?.endsWith('master.m3u8') ?? false) {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000\n/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fsub%2Findex.m3u8&key=sec',
          200,
        );
      }
      return http.Response(
        '#EXTM3U\n#EXTINF:5,\nhttps://cdn.example.com/sub/0001.ts\n#EXT-X-ENDLIST',
        200,
        headers: {'x-adfilter-removed': '3,14.8'},
      );
    });

    final summary = await readCloudAdFilterSummary(
      'https://eco.example.com/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fmaster.m3u8&key=sec',
      client: mockClient,
    );
    expect(summary, '已跳过 3 段插播广告 · 约 15 秒');
    expect(requested, [
      'https://eco.example.com/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fmaster.m3u8&key=sec',
      'https://eco.example.com/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fsub%2Findex.m3u8&key=sec',
    ]);
  });
}