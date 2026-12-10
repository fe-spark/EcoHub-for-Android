import 'package:ecohub_android/services/hls_clean_url.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
