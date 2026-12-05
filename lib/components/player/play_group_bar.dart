import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';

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

/// 紧凑单行横向播放源切换条（去除独立大标题行，节省首屏高度）
class PlaySourceStrip extends StatelessWidget {
  static const double stripHeight = 34.0;

  final List<PlaySource> sources;
  final String viewingSourceId;
  final ValueChanged<String>? onViewSource;
  final ScrollController? scroller;
  final double rightInset;
  final Map<String, GlobalKey>? sourceKeys;
  final EdgeInsetsGeometry? padding;

  const PlaySourceStrip({
    super.key,
    required this.sources,
    required this.viewingSourceId,
    this.onViewSource,
    this.scroller,
    this.rightInset = 0,
    this.sourceKeys,
    this.padding,
  });

  Widget _buildSourceChip(PlaySource source) {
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
          color: active ? AppTheme.accent : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: active ? null : Border.all(width: 0.5, color: AppTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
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
              const SizedBox(width: 3),
              Transform.translate(
                offset: const Offset(0, -3),
                child: Text(
                  '${source.linkList.length}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    color: active ? const Color(0xD9FFFFFF) : AppTheme.textMuted,
                  ),
                ),
              ),
            ],
          ],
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
      height: stripHeight,
      child: SingleChildScrollView(
        controller: scroller,
        scrollDirection: Axis.horizontal,
        padding: padding ?? EdgeInsets.only(left: 12, right: 16 + rightInset),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < sources.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _buildSourceChip(sources[i]),
            ],
          ],
        ),
      ),
    );
  }
}
