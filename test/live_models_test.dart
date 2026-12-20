import 'package:ecohub_android/models/live_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('LiveChannelsPage parses groups, channels and filters empty stream urls', () {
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
          'logo': 'https://example.test/cctv1.png',
          'tvgId': 'CCTV1',
          'streams': [
            {'sourceId': 1, 'sourceName': '主线', 'url': 'http://plain.test/live.m3u8', 'isM3u8': true},
            {'sourceId': 2, 'sourceName': '空地址', 'url': '   '},
            {'sourceId': 3, 'sourceName': '备线', 'url': 'https://tls.test/live.flv', 'isM3u8': false},
          ],
        },
      ],
      'total': 1,
      'totalChannels': 10,
      'page': 1,
      'pageSize': 200,
      'hasMore': false,
    });

    expect(page.groups.length, 1);
    expect(page.groups.first.name, '央视');
    expect(page.groups.first.count, 2);
    expect(page.channels.length, 1);
    expect(page.channels.first.streams.length, 2);
    expect(page.channels.first.streams.first.url, 'http://plain.test/live.m3u8');
    expect(page.channels.first.streams.last.isM3u8, isFalse);
    expect(page.totalChannels, 10);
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
