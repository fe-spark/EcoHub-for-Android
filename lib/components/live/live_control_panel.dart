import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';
import '../../services/play_source_probe.dart';
import '../../utils/format_util.dart';
import '../../utils/server_config_manager.dart';
import 'live_epg_controller.dart';
import 'live_epg_sheet.dart';

/// 频道台标（加载失败或空地址回退为频道首字占位）
class LiveChannelLogo extends StatelessWidget {
  final String name;
  final String logoUrl;
  final double size;

  const LiveChannelLogo({
    super.key,
    required this.name,
    required this.logoUrl,
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed.characters.first.toUpperCase() : 'T';
    final radius = BorderRadius.circular(10);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.accentSoft,
        borderRadius: radius,
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.bold,
          color: AppTheme.accent,
        ),
      ),
    );
    final resolvedUrl = ServerConfigManager.instance.resolveMediaUrl(logoUrl.trim());
    if (resolvedUrl.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppTheme.bgChip,
          borderRadius: radius,
          border: Border.all(color: AppTheme.border, width: 0.5),
        ),
        child: CachedNetworkImage(
          imageUrl: resolvedUrl,
          httpHeaders: FormatUtil.imageHeaders(resolvedUrl),
          fit: BoxFit.contain,
          placeholder: (_, _) => fallback,
          errorWidget: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// 直播当前频道与线路控制面板（固定行高布局，节目单走底部抽屉，切换频道零跳动）
class LiveControlPanel extends StatelessWidget {
  final LiveChannelItem? channel;
  final LiveEpgNow? epgNow;
  final LiveEpgController? epg;
  final int streamIndex;
  final bool preferEnabled;
  final bool isProbing;
  final Set<int> probingIndexes;
  final Map<int, SourceProbeResult> probeByIndex;
  final int? bestIndex;
  final bool canPrev;
  final bool canNext;
  final bool isCasting;
  final bool compact;
  final double leftInset;
  final double bottomInset;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onReconnect;
  final VoidCallback onCast;
  final ValueChanged<int> onSelectStream;
  final ValueChanged<bool> onTogglePrefer;
  final VoidCallback onManualProbe;

  const LiveControlPanel({
    super.key,
    required this.channel,
    this.epgNow,
    this.epg,
    required this.streamIndex,
    required this.preferEnabled,
    required this.isProbing,
    required this.probingIndexes,
    required this.probeByIndex,
    required this.bestIndex,
    required this.canPrev,
    required this.canNext,
    required this.isCasting,
    this.compact = false,
    this.leftInset = 0,
    this.bottomInset = 0,
    required this.onPrev,
    required this.onNext,
    required this.onReconnect,
    required this.onCast,
    required this.onSelectStream,
    required this.onTogglePrefer,
    required this.onManualProbe,
  });

  String _probeText(int idx) {
    if (probingIndexes.contains(idx)) return '测速中';
    final res = probeByIndex[idx];
    if (res == null) return '';
    return formatProbeLabel(res);
  }

  Color _probeColor(int idx) {
    if (probingIndexes.contains(idx)) return AppTheme.textMuted;
    final res = probeByIndex[idx];
    if (res == null) return AppTheme.textMuted;
    switch (res.status) {
      case ProbeStatus.ok:
        return const Color(0xFF52C41A);
      case ProbeStatus.timeout:
        return const Color(0xFFFAAD14);
      case ProbeStatus.unreachable:
        return AppTheme.danger;
      case ProbeStatus.skipped:
        return AppTheme.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ch = channel;
    if (ch == null) return const SizedBox.shrink();
    final hasMultiStream = ch.streams.length > 1;
    final currentProg = epgNow?.current;
    final progress = (epgNow?.progress ?? 0).clamp(0.0, 1.0);

    final topPadding = compact ? 8.0 : 10.0;
    final rowGap = compact ? 7.0 : 9.0;
    final bottomPadding = bottomInset > 0 ? bottomInset : (compact ? 8.0 : 10.0);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(AppTheme.spaceLg + leftInset, topPadding, AppTheme.spaceLg, bottomPadding),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated,
        border: compact
            ? null
            : const Border(
                bottom: BorderSide(color: AppTheme.borderSolid, width: 0.6),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              LiveChannelLogo(name: ch.name, logoUrl: ch.logo, size: 38),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 21,
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppTheme.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          if (ch.groupName.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppTheme.bgChip,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                ch.groupName,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    // 固定 16px 高度副标题行：EPG 异步到达/清空不引起跳动
                    SizedBox(
                      height: 16,
                      child: currentProg != null && currentProg.title.isNotEmpty
                          ? Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    currentProg.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 44,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: progress,
                                      minHeight: 2.5,
                                      backgroundColor: AppTheme.bgChip,
                                      valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                hasMultiStream ? '线路 ${streamIndex + 1}/${ch.streams.length}' : '直播中',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _IconAction(
                icon: Icons.skip_previous_rounded,
                tooltip: '上一台',
                enabled: canPrev,
                onTap: onPrev,
              ),
              const SizedBox(width: 6),
              _IconAction(
                icon: Icons.skip_next_rounded,
                tooltip: '下一台',
                enabled: canNext,
                onTap: onNext,
              ),
              const SizedBox(width: 6),
              _IconAction(
                icon: Icons.refresh_rounded,
                tooltip: '重新加载',
                onTap: onReconnect,
              ),
            ],
          ),
          SizedBox(height: rowGap),
          Row(
            children: [
              if (epg != null) ...[
                Expanded(
                  child: _ActionBarButton(
                    icon: Icons.event_note_rounded,
                    label: '节目单',
                    height: compact ? 34 : 36,
                    onTap: () => showLiveEpgSheet(
                      context: context,
                      channel: ch,
                      epg: epg!,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: _ActionBarButton(
                  icon: Icons.cast_rounded,
                  label: isCasting ? '投屏中' : '投屏',
                  active: isCasting,
                  height: compact ? 34 : 36,
                  onTap: onCast,
                ),
              ),
            ],
          ),
          if (hasMultiStream) ...[
            SizedBox(height: rowGap),
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < ch.streams.length; i++) ...[
                            if (i > 0) const SizedBox(width: 7),
                            _buildStreamChip(i, ch.streams[i]),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTogglePrefer(!preferEnabled),
                    child: SizedBox(
                      height: 30,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            preferEnabled ? Icons.bolt_rounded : Icons.bolt_outlined,
                            size: 14,
                            color: preferEnabled ? AppTheme.accent : AppTheme.textMuted,
                          ),
                          Text(
                            '优选',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: preferEnabled ? AppTheme.accent : AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: isProbing ? null : onManualProbe,
                    child: SizedBox(
                      height: 30,
                      child: Icon(
                        Icons.speed_rounded,
                        size: 15,
                        color: isProbing ? AppTheme.textMuted : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStreamChip(int idx, LiveStreamItem stream) {
    final active = idx == streamIndex;
    final probeText = _probeText(idx);
    final probeColor = _probeColor(idx);
    final isBest = bestIndex == idx && probeByIndex[idx]?.status == ProbeStatus.ok;
    final label = '线路 ${idx + 1}';

    return GestureDetector(
      onTap: () => onSelectStream(idx),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isBest || probeText.isNotEmpty) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: probeColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? AppTheme.accent : AppTheme.textPrimary,
              ),
            ),
            if (probeText.isNotEmpty) ...[
              const SizedBox(width: 5),
              Text(probeText, style: TextStyle(fontSize: 10.5, color: probeColor)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionBarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final double height;
  final VoidCallback onTap;

  const _ActionBarButton({
    required this.icon,
    required this.label,
    this.active = false,
    this.height = 36,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            width: 0.5,
            color: active ? const Color(0x59FA8C16) : AppTheme.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: active ? AppTheme.accent : AppTheme.textPrimary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? AppTheme.accent : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _IconAction({
    required this.icon,
    required this.tooltip,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppTheme.bgChip,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(
              icon,
              size: 16,
              color: enabled ? AppTheme.textSecondary : AppTheme.textMuted.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}
