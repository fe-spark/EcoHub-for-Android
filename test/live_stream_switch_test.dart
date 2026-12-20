import 'package:ecohub_android/components/live/live_stream_switch.dart';
import 'package:ecohub_android/services/play_source_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pickNextFallbackStreamIndex prefers healthy bestIndex', () {
    final next = pickNextFallbackStreamIndex(
      streamCount: 3,
      currentIndex: 0,
      bestIndex: 2,
      probeByIndex: {
        2: const SourceProbeResult(sourceId: '2', status: ProbeStatus.ok, score: 100),
      },
      failedIndexes: {0},
    );
    expect(next, 2);
  });

  test('pickNextFallbackStreamIndex skips failed and unreachable streams', () {
    final next = pickNextFallbackStreamIndex(
      streamCount: 4,
      currentIndex: 0,
      bestIndex: 1,
      probeByIndex: {
        1: const SourceProbeResult(sourceId: '1', status: ProbeStatus.timeout),
        2: const SourceProbeResult(sourceId: '2', status: ProbeStatus.unreachable),
        3: const SourceProbeResult(sourceId: '3', status: ProbeStatus.ok, score: 20),
      },
      failedIndexes: {0},
    );
    expect(next, 3);
  });

  test('pickNextFallbackStreamIndex returns null when all streams failed', () {
    final next = pickNextFallbackStreamIndex(
      streamCount: 2,
      currentIndex: 0,
      bestIndex: null,
      probeByIndex: const {},
      failedIndexes: {0, 1},
    );
    expect(next, isNull);
  });

  test('filterLiveListLocally filters by group and keyword case-insensitively', () {
    final items = [
      (group: '央视', name: 'CCTV-1 综合'),
      (group: '卫视', name: '湖南卫视'),
      (group: '央视', name: 'CCTV-5 体育'),
    ];
    final byGroup = filterLiveListLocally(
      items,
      groupFilter: '央视',
      allGroupKey: '__all__',
      keywordFilter: 'cctv-5',
      groupOf: (e) => e.group,
      nameOf: (e) => e.name,
    );
    expect(byGroup.length, 1);
    expect(byGroup.first.name, 'CCTV-5 体育');
  });
}
