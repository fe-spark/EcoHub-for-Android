import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';
import '../../services/play_source_probe.dart';

/// 频道台标（加载失败或空地址回退为频道首字占位）
class LiveChannelLogo extends StatelessWidget {
  final String name;
  final String logoUrl;
  final double size;

  const LiveChannelLogo({
    super.key,
    required this.name,
    required this.logoUrl,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed.characters.first.toUpperCase() : 'T';
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.accentSoft,
        borderRadius: BorderRadius.circular(8),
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
    if (logoUrl.trim().isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFF1F2230),
        padding: const EdgeInsets.all(2),
        child: CachedNetworkImage(
          imageUrl: logoUrl,
          fit: BoxFit.contain,
          placeholder: (_, _) => fallback,
          errorWidget: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// 直播当前频道与多线路控制面板
class LiveControlPanel extends StatelessWidget {
  final LiveChannelItem? channel;
  final int streamIndex;
  final bool preferEnabled;
  final bool isProbing;
  final Set<int> probingIndexes;
  final Map<int, SourceProbeResult> probeByIndex;
  final int? bestIndex;
  final bool canPrev;
  final bool canNext;
  final bool isCasting;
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
    required this.streamIndex,
    required this.preferEnabled,
    required this.isProbing,
    required this.probingIndexes,
    required this.probeByIndex,
    required this.bestIndex,
    required this.canPrev,
    required this.canNext,
    required this.isCasting,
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(AppTheme.spaceLg, 10, AppTheme.spaceLg, 10),
      decoration: const BoxDecoration(
        color: AppTheme.bgElevated,
        border: Border(
          bottom: BorderSide(color: AppTheme.borderSolid, width: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              LiveChannelLogo(name: ch.name, logoUrl: ch.logo, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ch.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${ch.groupName.isNotEmpty ? ch.groupName : '直播'} · 线路 ${streamIndex + 1}/${ch.streams.isEmpty ? 1 : ch.streams.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              _IconAction(
                icon: Icons.skip_previous_rounded,
                tooltip: '上一台',
                enabled: canPrev,
                onTap: onPrev,
              ),
              _IconAction(
                icon: Icons.skip_next_rounded,
                tooltip: '下一台',
                enabled: canNext,
                onTap: onNext,
              ),
              _IconAction(
                icon: Icons.refresh_rounded,
                tooltip: '重连',
                onTap: onReconnect,
              ),
              _IconAction(
                icon: Icons.cast_rounded,
                tooltip: '投屏',
                active: isCasting,
                onTap: onCast,
              ),
            ],
          ),
          if (ch.streams.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Text(
                  '线路切换',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTogglePrefer(!preferEnabled),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        preferEnabled ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                        size: 15,
                        color: preferEnabled ? AppTheme.accent : AppTheme.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '自动优选',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: preferEnabled ? AppTheme.accent : AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: isProbing ? null : onManualProbe,
                  child: Text(
                    isProbing ? '测速中...' : '重新测速',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isProbing ? AppTheme.textMuted : AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 30,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < ch.streams.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _buildStreamChip(i, ch.streams[i]),
                    ],
                  ],
                ),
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
    final isBest = bestIndex == idx && probeByIndex[idx]?.status == ProbeStatus.ok;
    final label = stream.sourceName.isNotEmpty ? '线路 ${idx + 1} · ${stream.sourceName}' : '线路 ${idx + 1}';

    return GestureDetector(
      onTap: () => onSelectStream(idx),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppTheme.accentSoft : AppTheme.bgCard,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          border: Border.all(
            color: active ? AppTheme.accent : (isBest ? const Color(0x6652C41A) : AppTheme.border),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? AppTheme.accent : AppTheme.textPrimary,
              ),
            ),
            if (probeText.isNotEmpty) ...[
              const SizedBox(width: 5),
              Text(
                probeText,
                style: TextStyle(
                  fontSize: 10.5,
                  color: _probeColor(idx),
                ),
              ),
            ],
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
  final bool active;
  final VoidCallback onTap;

  const _IconAction({
    required this.icon,
    required this.tooltip,
    this.enabled = true,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? AppTheme.textMuted.withValues(alpha: 0.35)
        : (active ? AppTheme.accent : AppTheme.textSecondary);
    return IconButton(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 20, color: color),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      visualDensity: VisualDensity.compact,
    );
  }
}
