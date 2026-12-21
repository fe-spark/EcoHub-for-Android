import '../../services/play_source_probe.dart';

/// 在当前线路播放失败后选择下一个未失败的可用线路；无可用线路时返回 null
int? pickNextFallbackStreamIndex({
  required int streamCount,
  required int currentIndex,
  required int? bestIndex,
  required Map<int, SourceProbeResult> probeByIndex,
  required Set<int> failedIndexes,
}) {
  if (streamCount <= 1) return null;

  if (bestIndex != null &&
      bestIndex != currentIndex &&
      !failedIndexes.contains(bestIndex) &&
      bestIndex >= 0 &&
      bestIndex < streamCount) {
    final bestResult = probeByIndex[bestIndex];
    if (bestResult?.status == ProbeStatus.ok) {
      return bestIndex;
    }
  }

  for (var offset = 1; offset < streamCount; offset++) {
    final idx = (currentIndex + offset) % streamCount;
    if (failedIndexes.contains(idx)) continue;
    final probe = probeByIndex[idx];
    if (probe != null &&
        (probe.status == ProbeStatus.timeout || probe.status == ProbeStatus.unreachable)) {
      continue;
    }
    return idx;
  }

  return null;
}

/// 按分组与关键词在本地过滤全量频道快照
List<T> filterLiveListLocally<T>(
  List<T> items, {
  required String groupFilter,
  required String allGroupKey,
  required String keywordFilter,
  required String Function(T item) groupOf,
  required String Function(T item) nameOf,
}) {
  final grp = groupFilter == allGroupKey ? '' : groupFilter.trim();
  final kw = keywordFilter.trim().toLowerCase();
  if (grp.isEmpty && kw.isEmpty) return items;
  return items.where((item) {
    final g = groupOf(item);
    if (grp.isNotEmpty && g != grp) return false;
    if (kw.isNotEmpty &&
        !nameOf(item).toLowerCase().contains(kw) &&
        !g.toLowerCase().contains(kw)) {
      return false;
    }
    return true;
  }).toList();
}
