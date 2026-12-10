import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../models/film_models.dart';
import '../../utils/danmaku_selection_manager.dart';
import 'danmaku_config_pane.dart';
import 'danmaku_status.dart';

/// 半屏弹幕管理与选片抽屉（开关控制、加载状态详情、失败重试与候选作品切换）
class DanmakuCandidateSheet extends StatefulWidget {
  final String filmId;
  final int episode;
  final ValueNotifier<DanmakuLoadState> stateListenable;
  final ValueNotifier<bool> enabledListenable;
  final VoidCallback onToggleEnabled;
  final VoidCallback onReload;
  final bool isSplit;

  const DanmakuCandidateSheet({
    super.key,
    required this.filmId,
    required this.episode,
    required this.stateListenable,
    required this.enabledListenable,
    required this.onToggleEnabled,
    required this.onReload,
    this.isSplit = false,
  });

  static Future<void> show(
    BuildContext context, {
    required String filmId,
    required int episode,
    required ValueNotifier<DanmakuLoadState> stateListenable,
    required ValueNotifier<bool> enabledListenable,
    required VoidCallback onToggleEnabled,
    required VoidCallback onReload,
    bool isSplit = false,
  }) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final useWide = isSplit || (size.width > size.height && size.height > 0);
    final playerBottom = media.viewPadding.top + size.width * 9 / 16;
    final maxH = size.height * 0.72;
    final minH = math.min(280.0, maxH);
    final sheetHeight = useWide
        ? size.height * 0.85
        : (size.height - playerBottom).clamp(minH, maxH);

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black45,
      builder: (_) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: useWide ? 540.0 : double.infinity,
              maxHeight: sheetHeight,
            ),
            child: SizedBox(
              height: sheetHeight,
              width: double.infinity,
              child: DanmakuCandidateSheet(
                filmId: filmId,
                episode: episode,
                stateListenable: stateListenable,
                enabledListenable: enabledListenable,
                onToggleEnabled: onToggleEnabled,
                onReload: onReload,
                isSplit: isSplit,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  State<DanmakuCandidateSheet> createState() => _DanmakuCandidateSheetState();
}

class _DanmakuCandidateSheetState extends State<DanmakuCandidateSheet> {
  bool _submitting = false;
  int _activeTab = 0; // 0: 全网选片, 1: 显示设置

  Future<void> _selectCandidate(DanmakuCandidate item) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await DanmakuSelectionManager.instance.save(
        widget.filmId,
        animeId: item.animeId,
        animeTitle: item.animeTitle,
      );
      if (mounted) widget.onReload();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _resetAuto() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await DanmakuSelectionManager.instance.clear(widget.filmId);
      if (mounted) widget.onReload();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return ValueListenableBuilder<DanmakuLoadState>(
      valueListenable: widget.stateListenable,
      builder: (context, loadState, _) {
        final meta = loadState.meta;
        final status = loadState.status;
        final loading = loadState.loading || _submitting;
        final candidates = meta?.candidates ?? const <DanmakuCandidate>[];
        final isError = meta?.networkStatus == 'error' || status?.tone == DanmakuStatusTone.error;
        final unmatchedHint = (meta != null && meta.networkStatus != 'ok' && meta.networkReason.isNotEmpty)
            ? DanmakuStatus.compactReason(meta.networkReason)
            : '';
        final hasAttemptedCandidate = meta != null &&
            meta.networkStatus != 'ok' &&
            candidates.any((c) => c.matchesAnime(animeId: meta.matchedAnimeId, animeTitle: meta.matchedAnime));

        return Container(
          decoration: const BoxDecoration(
            color: AppTheme.bgElevated,
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: Column(
            children: [
              // 1. 顶部标题栏
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '弹幕设置与选片',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                      ),
                    ),
                    if (loadState.hasManualSelection) ...[
                      const SizedBox(width: 4),
                      TextButton.icon(
                        onPressed: loading ? null : _resetAuto,
                        icon: const Icon(Icons.refresh_rounded, size: 14),
                        label: const Text('自动匹配', style: TextStyle(fontSize: 12)),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      visualDensity: VisualDensity.compact,
                      tooltip: '关闭',
                    ),
                  ],
                ),
              ),

              // 2. 弹幕开关与加载状态汇总卡片
              ValueListenableBuilder<bool>(
                valueListenable: widget.enabledListenable,
                builder: (context, enabled, _) {
                  final statusTitle = status?.title.isNotEmpty == true
                      ? status!.title
                      : (enabled ? '等待加载弹幕' : '弹幕已关闭');
                  return Container(
                    margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.bgCard,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(width: 0.5, color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        if (status != null && status.tone != DanmakuStatusTone.none) ...[
                          DanmakuStatusDot(tone: status.tone),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                enabled ? '弹幕已开启' : '弹幕已关闭',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                statusTitle,
                                style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: enabled,
                          activeTrackColor: AppTheme.accent,
                          onChanged: (_) => widget.onToggleEnabled(),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // 3. 异常或未匹配原因提示栏
              if (unmatchedHint.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isError ? const Color(0x22FF4D4F) : const Color(0x22FAAD14),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      width: 0.5,
                      color: isError ? const Color(0x55FF4D4F) : const Color(0x55FAAD14),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          unmatchedHint,
                          style: TextStyle(
                            fontSize: 12,
                            color: isError ? const Color(0xFFFF7875) : const Color(0xFFFFC53D),
                          ),
                        ),
                      ),
                      if (isError && (candidates.isEmpty || !hasAttemptedCandidate))
                        TextButton(
                          onPressed: loading ? null : widget.onReload,
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.accent,
                            minimumSize: const Size(0, 28),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(loading ? '重试中…' : '重试', style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ),

              // 4. Tab 切换：全网选片 / 显示设置
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Row(
                  children: [
                    for (var idx = 0; idx < 2; idx++) ...[
                      if (idx > 0) const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _activeTab = idx),
                          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                          child: Container(
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _activeTab == idx ? AppTheme.accent : AppTheme.bgCard,
                              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                              border: Border.all(
                                width: 0.5,
                                color: _activeTab == idx ? AppTheme.accent : AppTheme.border,
                              ),
                            ),
                            child: Text(
                              idx == 0 ? '全网选片' : '显示设置',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _activeTab == idx ? FontWeight.bold : FontWeight.w500,
                                color: _activeTab == idx ? Colors.white : AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const Divider(color: AppTheme.borderSolid, height: 1),

              // 5. Tab 内容区
              Expanded(
                child: _activeTab == 1
                    ? DanmakuConfigPane(bottomInset: bottomInset)
                    : candidates.isEmpty
                    ? LayoutBuilder(
                        builder: (context, constraints) => SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: constraints.maxHeight),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      loading
                                          ? '正在加载弹幕…'
                                          : (isError ? '弹幕加载失败，暂无候选作品' : '暂无候选作品'),
                                      style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      onPressed: loading ? null : widget.onReload,
                                      icon: loading
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accent),
                                            )
                                          : const Icon(Icons.refresh_rounded, size: 15),
                                      label: Text(loading ? '加载中…' : (isError ? '重试' : '重新加载')),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.textPrimary,
                                        side: const BorderSide(color: AppTheme.border),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(14, 10, 14, math.max(16.0, bottomInset + 8.0)),
                        itemCount: candidates.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = candidates[idx];
                          final matched = meta != null &&
                              item.matchesAnime(
                                animeId: meta.matchedAnimeId,
                                animeTitle: meta.matchedAnime,
                              );
                          final target = loadState.loadingTarget;
                          final itemLoading = loading &&
                              target != null &&
                              item.matchesAnime(
                                animeId: target.animeId,
                                animeTitle: target.animeTitle,
                              );
                          final active = !loading && meta?.networkStatus == 'ok' && matched;
                          final attempted = !loading && meta?.networkStatus != 'ok' && matched;
                          final epText = item.episodeTitle.isNotEmpty ? item.episodeTitle : '第${widget.episode}集';

                          return InkWell(
                            onTap: loading ? null : () => _selectCandidate(item),
                            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: active ? AppTheme.accentSoft : AppTheme.bgCard,
                                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                                border: Border.all(
                                  width: active ? 1.2 : 0.5,
                                  color: active ? AppTheme.accent : AppTheme.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.animeTitle,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: active ? FontWeight.bold : FontWeight.w500,
                                            color: AppTheme.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${item.episodeCount} 集 · $epText',
                                          style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (itemLoading)
                                    const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accent),
                                    )
                                  else if (active)
                                    const Icon(Icons.check_rounded, size: 18, color: AppTheme.accent)
                                  else if (attempted)
                                    const Icon(Icons.refresh_rounded, size: 16, color: AppTheme.textMuted),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
