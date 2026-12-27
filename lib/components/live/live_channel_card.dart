import 'package:flutter/material.dart';

import '../../common/app_theme.dart';
import '../../models/live_models.dart';
import 'live_control_panel.dart';

/// 单个无硬边框直播频道卡片（含当前节目与细进度条）
class LiveChannelCard extends StatelessWidget {
  final LiveChannelItem channel;
  final bool active;
  final LiveEpgNow? epg;
  final VoidCallback onTap;

  const LiveChannelCard({
    super.key,
    required this.channel,
    required this.active,
    this.epg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final currentTitle = epg?.current?.title ?? '';
    final multiLine = channel.streams.length > 1;
    final radius = BorderRadius.circular(10);

    return Material(
      color: active ? AppTheme.accentSoft : AppTheme.bgCard,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: radius,
          child: Row(
            children: [
              Container(
                width: 3,
                height: double.infinity,
                color: active ? AppTheme.accent : Colors.transparent,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 10, 0),
                  child: Row(
                    children: [
                      LiveChannelLogo(name: channel.name, logoUrl: channel.logo, size: 36),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              channel.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active ? AppTheme.accent : AppTheme.textPrimary,
                              ),
                            ),
                            if (currentTitle.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                currentTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(1.5),
                                child: LinearProgressIndicator(
                                  value: (epg?.progress ?? 0).clamp(0.0, 1.0),
                                  minHeight: 2,
                                  backgroundColor: AppTheme.bgChip,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    active
                                        ? AppTheme.accent
                                        : AppTheme.textSecondary.withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                            ] else if (multiLine) ...[
                              const SizedBox(height: 2),
                              Text(
                                '${channel.streams.length} 线路',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.equalizer_rounded, size: 16, color: AppTheme.accent),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
