import 'dart:async';

import 'package:ecohub_android/components/live/live_feed_controller.dart';
import 'package:ecohub_android/components/live/live_probe_controller.dart';
import 'package:ecohub_android/models/live_models.dart';
import 'package:ecohub_android/services/play_source_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const streams = [
    LiveStreamItem(sourceId: 1, sourceName: '主线', url: 'https://a.test/1.m3u8', isM3u8: true),
    LiveStreamItem(sourceId: 2, sourceName: '备线', url: 'https://b.test/2.m3u8', isM3u8: true),
  ];

  test('LiveProbeController skips auto-select after manualLock', () async {
    final controller = LiveProbeController(
      runner: (targets, {required timeoutMs, required concurrency, cancelToken, onStart, onResult}) async {
        return const [
          SourceProbeResult(sourceId: '0', status: ProbeStatus.ok, score: 10),
          SourceProbeResult(sourceId: '1', status: ProbeStatus.ok, score: 90),
        ];
      },
    );

    int? selected;
    controller.markManualLock();
    await controller.runProbe(
      streams: streams,
      getCurrentIndex: () => 0,
      forceAutoSelect: false,
      onSelectBest: (idx, _) => selected = idx,
    );

    expect(controller.bestIndex, 1);
    expect(selected, isNull);
    controller.dispose();
  });

  test('LiveProbeController ignores stale results after resetForChannel', () async {
    final completer = Completer<List<SourceProbeResult>>();
    final controller = LiveProbeController(
      runner: (targets, {required timeoutMs, required concurrency, cancelToken, onStart, onResult}) {
        return completer.future;
      },
    );

    int? selected;
    final future = controller.runProbe(
      streams: streams,
      getCurrentIndex: () => 0,
      onSelectBest: (idx, _) => selected = idx,
    );

    controller.resetForChannel();
    completer.complete(const [
      SourceProbeResult(sourceId: '0', status: ProbeStatus.timeout, score: 0),
      SourceProbeResult(sourceId: '1', status: ProbeStatus.ok, score: 100),
    ]);
    await future;

    expect(controller.bestIndex, isNull);
    expect(selected, isNull);
    expect(controller.isProbing, isFalse);
    controller.dispose();
  });

  test('LiveFeedController stops ensureChannelLoaded immediately when a page fails', () async {
    var calls = 0;
    final feed = LiveFeedController(
      fetcher: ({required group, required keyword, required page, required pageSize}) async {
        calls++;
        if (page == 1) {
          return const LiveChannelsPage(
            channels: [LiveChannelItem(key: 'ch1', groupName: '央视', name: 'CCTV1')],
            total: 10,
            totalChannels: 10,
            page: 1,
            pageSize: 200,
            hasMore: true,
          );
        }
        throw Exception('network down');
      },
    );

    final ok1 = await feed.loadPage(1, append: false, group: '央视', keyword: '');
    expect(ok1, isTrue);

    feed.setActiveGroup('央视');
    await feed.ensureChannelLoaded(targetKey: 'missing', group: '央视', keyword: '');
    expect(calls, 2);
    feed.dispose();
  });
}
