import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../services/play_source_probe.dart';

/// 选集计算与通用交互辅助工具（主面板与半屏抽屉复用）
class PlayEpisodeHelper {
  static const int groupSize = 100;
  static const int wideLenThreshold = 6;

  /// 查找指定播放源，找不到时回退到首个可用源
  static PlaySource? findSource(List<PlaySource> sources, String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return sources.isNotEmpty ? sources.first : null;
  }

  /// 获取当前查看源的选集列表
  static List<MovieUrlInfo> episodeListOf(List<PlaySource> sources, String sourceId) {
    return findSource(sources, sourceId)?.linkList ?? const [];
  }

  /// 将原始集数索引映射为当前正/逆序下的展示位置
  static int displayPositionOf(int origIndex, int total, bool isReversed) {
    if (total <= 0) return 0;
    final safe = origIndex.clamp(0, total - 1);
    return isReversed ? (total - 1 - safe) : safe;
  }

  /// 生成分组标签（支持正序与逆序）
  static String groupLabelOf(int index, int total, bool isReversed) {
    if (isReversed) {
      final start = total - index * groupSize;
      final end = max(1, total - (index + 1) * groupSize + 1);
      return '$start-$end';
    }
    final start = index * groupSize + 1;
    final end = ((index + 1) * groupSize).clamp(0, total);
    return '$start-$end';
  }

  /// 判断当前分片是否需要宽列展示（超长剧名占比达到 30% 才降级宽列）
  static bool usesWideTiles(List<MovieUrlInfo> list) {
    if (list.isEmpty) return false;
    int wideCount = 0;
    for (final ep in list) {
      if (ep.episode.length > wideLenThreshold) {
        wideCount++;
      }
    }
    return wideCount * 10 >= list.length * 3;
  }

  /// 计算状态提示文本（优先显示备注，否则显示总集数）
  static String statusLabel(String remarks, int episodeCount) {
    final clean = remarks.trim();
    if (clean.isNotEmpty) return clean;
    return episodeCount > 0 ? '共$episodeCount集' : '';
  }

  /// 弹出完整剧集名称对话框
  static void showEpisodeTitle(BuildContext context, String name) {
    final text = name.trim();
    if (text.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.bgElevated,
        title: const Text('剧集名称', style: TextStyle(fontSize: 16, color: AppTheme.textPrimary)),
        content: Text(text, style: const TextStyle(fontSize: 14, color: AppTheme.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了', style: TextStyle(color: AppTheme.accent)),
          ),
        ],
      ),
    );
  }

  /// 将横向列表中指定 key 的节点居中滚动到可视区域
  static void syncHorizontalFocus({
    required ScrollController controller,
    required GlobalKey? targetKey,
    required double Function() fallbackOffset,
    required bool smooth,
    VoidCallback? retry,
    bool allowRetry = true,
  }) {
    if (!controller.hasClients) return;
    final itemCtx = targetKey?.currentContext;
    if (itemCtx != null) {
      final renderObject = itemCtx.findRenderObject();
      final scrollable = Scrollable.maybeOf(itemCtx);
      if (scrollable != null && renderObject != null) {
        scrollable.position.ensureVisible(
          renderObject,
          alignment: 0.5,
          duration: smooth ? const Duration(milliseconds: 250) : Duration.zero,
          curve: Curves.easeOutCubic,
        );
        return;
      }
    }

    final targetOffset = fallbackOffset();
    final maxExtent = controller.position.maxScrollExtent;
    if (targetOffset > 0 && maxExtent <= 0) {
      if (allowRetry && retry != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => retry());
      }
      return;
    }

    final clamped = targetOffset.clamp(0.0, maxExtent);
    if ((controller.offset - clamped).abs() < 1.0) return;

    try {
      if (smooth) {
        controller.animateTo(
          clamped,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        );
      } else {
        controller.jumpTo(clamped);
      }
    } catch (_) {}
  }
}

/// 横向播放源切换条：多线路时展示固定高度双行卡片（避免测速回填造成宽度跳动），单线路保持紧凑胶囊
class PlaySourceStrip extends StatelessWidget {
  static const double stripHeight = 34.0;
  static const double cardHeight = 56.0;
  static const double cardMinWidth = 108.0;

  final List<PlaySource> sources;
  final String viewingSourceId;
  final ValueChanged<String>? onViewSource;
  final ScrollController? scroller;
  final double rightInset;
  final Map<String, GlobalKey>? sourceKeys;
  final EdgeInsetsGeometry? padding;
  final Map<String, SourceProbeResult>? probeBySourceId;
  final Set<String>? probingSourceIds;
  final String preferredSourceId;
  final bool isProbing;

  const PlaySourceStrip({
    super.key,
    required this.sources,
    required this.viewingSourceId,
    this.onViewSource,
    this.scroller,
    this.rightInset = 0,
    this.sourceKeys,
    this.padding,
    this.probeBySourceId,
    this.probingSourceIds,
    this.preferredSourceId = '',
    this.isProbing = false,
  });

  bool get _useCards => sources.length > 1 && probeBySourceId != null;

  Color _probeColor(SourceProbeResult? res, bool testing, bool preferred) {
    if (testing) return AppTheme.accent;
    if (res == null) return AppTheme.textMuted;
    switch (res.status) {
      case ProbeStatus.ok:
        return preferred ? const Color(0xFF4ADE80) : const Color(0xFF34D399);
      case ProbeStatus.timeout:
        return const Color(0xFFFBBF24);
      case ProbeStatus.unreachable:
        return AppTheme.danger;
      case ProbeStatus.skipped:
        return AppTheme.textMuted;
    }
  }

  Widget _buildSingleChip(PlaySource source) {
    final active = viewingSourceId == source.id;
    return InkWell(
      key: sourceKeys?[source.id],
      onTap: () => onViewSource?.call(source.id),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: stripHeight,
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            width: active ? 1.2 : 0.5,
            color: active ? AppTheme.accent : AppTheme.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                source.name,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.bold : FontWeight.w500,
                  color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (source.linkList.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                '${source.linkList.length}',
                style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSourceCard(PlaySource source) {
    final active = viewingSourceId == source.id;
    final testing = probingSourceIds?.contains(source.id) ?? false;
    final probe = probeBySourceId?[source.id];
    final probeLabel = formatProbeLabel(probe, testing: testing, pending: isProbing);
    final isPreferred = preferredSourceId.isNotEmpty && preferredSourceId == source.id && probe?.status == ProbeStatus.ok;
    final metricColor = _probeColor(probe, testing, isPreferred);

    return InkWell(
      key: sourceKeys?[source.id],
      onTap: () => onViewSource?.call(source.id),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: cardHeight,
        constraints: const BoxConstraints(minWidth: cardMinWidth),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            width: active ? 1.2 : 0.5,
            color: active ? AppTheme.accent : AppTheme.border,
          ),
        ),
        child: IntrinsicWidth(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                source.name,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.bold : FontWeight.w500,
                  color: active ? AppTheme.textPrimary : AppTheme.textSecondary,
                  height: 1.15,
                ),
                maxLines: 1,
                softWrap: false,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (source.linkList.isNotEmpty) ...[
                    Text(
                      '${source.linkList.length}集',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: active ? const Color(0xCCFFFFFF) : AppTheme.textMuted,
                        height: 1.1,
                      ),
                      maxLines: 1,
                      softWrap: false,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (probeLabel.isNotEmpty) ...[
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: metricColor.withValues(alpha: probe == null && !testing ? 0.45 : 1),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        probeLabel.isNotEmpty ? probeLabel : '—',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isPreferred ? FontWeight.w600 : FontWeight.normal,
                          color: probeLabel.isNotEmpty ? metricColor : AppTheme.textMuted,
                          height: 1.1,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: double.infinity,
      height: _useCards ? cardHeight : stripHeight,
      child: SingleChildScrollView(
        controller: scroller,
        scrollDirection: Axis.horizontal,
        padding: padding ?? EdgeInsets.only(left: 12, right: 16 + rightInset),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < sources.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _useCards ? _buildSourceCard(sources[i]) : _buildSingleChip(sources[i]),
            ],
          ],
        ),
      ),
    );
  }
}
