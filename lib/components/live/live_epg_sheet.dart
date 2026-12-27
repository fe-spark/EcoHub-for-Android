import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';

import 'live_epg_controller.dart';

/// 直播频道当日节目单底部弹层（避免内嵌在控制栏导致切换频道跳动）
Future<void> showLiveEpgSheet({
  required BuildContext context,
  required LiveChannelItem channel,
  required LiveEpgController epg,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppTheme.bgElevated,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => ListenableBuilder(
      listenable: epg,
      builder: (_, _) => _LiveEpgSheetBody(
        channel: channel,
        programs: epg.programs,
        loading: epg.programsLoading,
      ),
    ),
  );
}

class _LiveEpgSheetBody extends StatefulWidget {
  final LiveChannelItem channel;
  final List<LiveEpgProgram> programs;
  final bool loading;

  const _LiveEpgSheetBody({
    required this.channel,
    required this.programs,
    required this.loading,
  });

  @override
  State<_LiveEpgSheetBody> createState() => _LiveEpgSheetBodyState();
}

class _LiveEpgSheetBodyState extends State<_LiveEpgSheetBody> {
  final ScrollController _scroller = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNow());
  }

  @override
  void didUpdateWidget(_LiveEpgSheetBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.programs.isEmpty && widget.programs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNow());
    }
  }

  @override
  void dispose() {
    _scroller.dispose();
    super.dispose();
  }

  void _scrollToNow() {
    if (!mounted || !_scroller.hasClients || widget.programs.isEmpty) return;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final idx = widget.programs.indexWhere((p) => p.start <= nowSec && nowSec < p.end);
    if (idx <= 0) return;
    final target = ((idx - 1) * 52.0).clamp(0.0, _scroller.position.maxScrollExtent);
    _scroller.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.62;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppTheme.spaceLg, 0, AppTheme.spaceLg, bottomInset + 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.channel.name} · 节目单',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${widget.programs.length} 档',
                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (widget.loading && widget.programs.isEmpty)
              const SizedBox(
                height: 140,
                child: Center(
                  child: CircularProgressIndicator(color: AppTheme.accent, strokeWidth: 2.2),
                ),
              )
            else if (widget.programs.isEmpty)
              const SizedBox(
                height: 140,
                child: Center(
                  child: Text(
                    '暂无节目单',
                    style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  controller: _scroller,
                  shrinkWrap: true,
                  itemCount: widget.programs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final p = widget.programs[idx];
                    final isNow = p.start <= nowSec && nowSec < p.end;
                    final isPast = p.end <= nowSec;
                    final progress = isNow && p.end > p.start
                        ? ((nowSec - p.start) / (p.end - p.start)).clamp(0.0, 1.0)
                        : 0.0;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isNow ? AppTheme.accentSoft : AppTheme.bgCard,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                formatEpgTime(p.start),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  fontWeight: isNow ? FontWeight.w700 : FontWeight.w500,
                                  color: isNow
                                      ? AppTheme.accent
                                      : (isPast ? AppTheme.textMuted : AppTheme.textSecondary),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  p.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: isNow ? FontWeight.w600 : FontWeight.w400,
                                    color: isNow
                                        ? AppTheme.textPrimary
                                        : (isPast ? AppTheme.textMuted : AppTheme.textSecondary),
                                  ),
                                ),
                              ),
                              if (isNow) ...[
                                const SizedBox(width: 8),
                                const Text(
                                  '直播中',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.accent,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (isNow) ...[
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 2.5,
                                backgroundColor: AppTheme.bgChip,
                                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
