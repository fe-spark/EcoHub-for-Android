import 'package:ecohub_android/services/hls_clean_url.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('仅在 v3 + 开启 + 点播 + HTTP M3U8 时包装清洗接口', () {
    const raw = 'https://cdn.example.com/vod/index.m3u8?token=abc';

    expect(
      resolveHlsCleanUrl(
        raw,
        enabled: true,
        allowAdFilter: true,
        apiBaseOverride: 'https://eco.example.com/api',
        provideKeyOverride: 'k123',
        isV3Override: true,
      ),
      'https://eco.example.com/api/hls/clean?u=https%3A%2F%2Fcdn.example.com%2Fvod%2Findex.m3u8%3Ftoken%3Dabc&key=k123',
    );

    // 关闭、直播禁用、非 v3、非 m3u8 均原样返回
    expect(
      resolveHlsCleanUrl(raw, enabled: false, allowAdFilter: true, apiBaseOverride: 'https://eco.example.com/api', isV3Override: true),
      raw,
    );
    expect(
      resolveHlsCleanUrl(raw, enabled: true, allowAdFilter: false, apiBaseOverride: 'https://eco.example.com/api', isV3Override: true),
      raw,
    );
    expect(
      resolveHlsCleanUrl(raw, enabled: true, allowAdFilter: true, apiBaseOverride: 'https://eco.example.com/api', isV3Override: false),
      raw,
    );
    expect(
      resolveHlsCleanUrl('https://cdn.example.com/vod/movie.mp4', enabled: true, allowAdFilter: true, apiBaseOverride: 'https://eco.example.com/api', isV3Override: true),
      'https://cdn.example.com/vod/movie.mp4',
    );
  });

  test('parseAdFilterRemovedHeader 与 formatAdFilterSummaryText 正确解析过滤统计', () {
    expect(parseAdFilterRemovedHeader(null), isNull);
    expect(parseAdFilterRemovedHeader('0,0'), isNull);
    final info = parseAdFilterRemovedHeader('3, 14.6');
    expect(info, isNotNull);
    expect(info!.removedCount, 3);
    expect(info.removedDuration, closeTo(14.6, 0.01));
    expect(formatAdFilterSummaryText(info), '已跳过 3 段插播广告 · 约 15 秒');
  });

  test('fetchAdFilterSummary 支持直接媒体清单与 Master->Media 两跳提取响应头', () async {
    final mock = MockClient((req) async {
      if (req.url.toString() == 'https://eco.example.com/api/hls/clean?u=master') {
        return http.Response(
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000000\n/api/hls/clean?u=media\n',
          200,
        );
      }
      if (req.url.toString() == 'https://eco.example.com/api/hls/clean?u=media') {
        return http.Response(
          '#EXTM3U\n#EXTINF:5,\nseg.ts\n#EXT-X-ENDLIST\n',
          200,
          headers: {'x-adfilter-removed': '2,10.2'},
        );
      }
      return http.Response('err', 502);
    });

    final fromMedia = await fetchAdFilterSummary(
      'https://eco.example.com/api/hls/clean?u=media',
      client: mock,
    );
    expect(fromMedia?.removedCount, 2);

    final fromMaster = await fetchAdFilterSummary(
      'https://eco.example.com/api/hls/clean?u=master',
      client: mock,
    );
    expect(fromMaster?.removedCount, 2);
    expect(formatAdFilterSummaryText(fromMaster!), '已跳过 2 段插播广告 · 约 10 秒');

    final failed = await fetchAdFilterSummary(
      'https://eco.example.com/api/hls/clean?u=fail',
      client: mock,
    );
    expect(failed, isNull);
  });
}
