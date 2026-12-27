import 'package:ecohub_android/models/live_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveChannelsPage parses groups, channels, tvgName and filters empty stream urls', () {
    final page = LiveChannelsPage.fromJson({
      'groups': [
        {'name': '央视', 'count': 2},
        {'name': '', 'count': 1},
      ],
      'channels': [
        {
          'key': 'cctv1',
          'groupName': '央视',
          'name': 'CCTV1',
          'logo': '/api/live/logo/abc123',
          'tvgId': 'CCTV1',
          'tvgName': 'CCTV-1 综合',
          'streams': [
            {'url': 'http://plain.test/live.m3u8', 'isM3u8': true},
            {'url': '   '},
            {'url': 'https://tls.test/live.flv', 'isM3u8': false},
          ],
        },
      ],
      'total': 1,
      'totalChannels': 10,
      'page': 1,
      'pageSize': 2000,
      'hasMore': false,
    });

    expect(page.groups.length, 1);
    expect(page.groups.first.name, '央视');
    expect(page.groups.first.count, 2);
    expect(page.channels.length, 1);
    expect(page.channels.first.tvgName, 'CCTV-1 综合');
    expect(page.channels.first.logo, '/api/live/logo/abc123');
    expect(page.channels.first.streams.length, 2);
    expect(page.channels.first.streams.first.url, 'http://plain.test/live.m3u8');
    expect(page.channels.first.streams.last.isM3u8, isFalse);
    expect(page.totalChannels, 10);
    expect(page.pageSize, 2000);
    expect(page.hasMore, isFalse);
  });

  test('LiveChannelsPage handles invalid payload safely', () {
    final page = LiveChannelsPage.fromJson(null);
    expect(page.groups, isEmpty);
    expect(page.channels, isEmpty);
    expect(page.total, 0);
    expect(page.hasMore, isFalse);
  });
}
