import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'danmaku_status.dart';
import '../../common/app_theme.dart';
import '../../utils/format_util.dart';

/// 播放器返回按钮，对齐 OHOS `PlayerBackBtn`
class PlayerBackBtn extends StatelessWidget {
  final VoidCallback? onTap;
  final double iconSize;
  final double boxSize;

  const PlayerBackBtn({
    super.key,
    this.onTap,
    this.iconSize = 18,
    this.boxSize = 36,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: boxSize,
        height: boxSize,
        alignment: Alignment.center,
        child: Icon(
          Icons.arrow_back_ios_new_rounded,
          size: iconSize,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// 播放器顶部控制栏（全屏模式），对齐 OHOS `PlayerSkin.topBar`
class PlayerTopBar extends StatelessWidget {
  final bool isFull;
  final bool isLive;
  final bool showHud;
  final String errorText;
  final String title;
  final double topInset;
  final double leftInset;
  final double rightInset;
  final bool hasPrev;
  final bool hasNext;
  final String castDeviceName;
  final VoidCallback onBack;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onPip;

  const PlayerTopBar({
    super.key,
    required this.isFull,
    this.isLive = false,
    required this.showHud,
    required this.errorText,
    required this.title,
    this.topInset = 0,
    this.leftInset = 0,
    this.rightInset = 0,
    this.hasPrev = false,
    this.hasNext = false,
    this.castDeviceName = '',
    required this.onBack,
    this.onPrev,
    this.onNext,
    this.onPip,
  });


  @override
  Widget build(BuildContext context) {
    if (!isFull || (!showHud && errorText.isEmpty)) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: math.max(8.0, topInset + 4.0),
        left: math.max(8.0, leftInset + 4.0),
        right: math.max(8.0, rightInset + 4.0),
        bottom: 8,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xAD000000), Color(0x57000000), Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          PlayerBackBtn(onTap: onBack),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (hasPrev || hasNext) ...[
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: hasPrev ? Colors.white : Colors.white38,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Icons.skip_previous_rounded, size: 16),
              label: Text(isLive ? '上一台' : '上集', style: const TextStyle(fontSize: 13)),
              onPressed: hasPrev ? onPrev : null,
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: hasNext ? Colors.white : Colors.white38,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Icons.skip_next_rounded, size: 16),
              label: Text(isLive ? '下一台' : '下集', style: const TextStyle(fontSize: 13)),
              onPressed: hasNext ? onNext : null,
            ),
          ],
          if (onPip != null && castDeviceName.isEmpty && errorText.isEmpty)
            IconButton(
              icon: const Icon(Icons.picture_in_picture_alt_rounded, color: Colors.white, size: 20),
              tooltip: '画中画',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              onPressed: onPip,
            ),
        ],
      ),
    );
  }
}

/// 播放器底部控制栏，对齐 OHOS `PlayerSkin.bottomBar`
class PlayerBottomBar extends StatefulWidget {
  final bool isReady;
  final bool isOpening;
  final bool showHud;
  final String errorText;
  final bool cinemaHud;
  final bool isFull;
  final bool isLive;
  final bool isPlaying;
  final bool muted;
  final Duration currentPosition;
  final Duration totalDuration;
  final double currentSpeed;
  final String scaleLabel;
  final double leftInset;
  final double rightInset;
  final double bottomInset;
  final bool hasNext;
  final VoidCallback? onNext;
  final bool canDanmaku;
  final bool danmakuEnabled;

  /// 弹幕加载状态：宽控制条在中间显示文字和状态点
  final DanmakuStatus? danmakuStatus;
  final VoidCallback? onDanmakuTap;
  final String castDeviceName;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleFull;
  final VoidCallback onToggleMute;
  final VoidCallback onSpeed;
  final VoidCallback? onReconnect;
  final ValueChanged<Duration>? onSeekStart;
  final ValueChanged<Duration>? onSeekProgress;
  final ValueChanged<Duration>? onSeekEnd;
  final ValueChanged<Duration> onSeekTo;

  const PlayerBottomBar({
    super.key,
    required this.isReady,
    required this.isOpening,
    required this.showHud,
    required this.errorText,
    required this.cinemaHud,
    required this.isFull,
    this.isLive = false,
    required this.isPlaying,
    required this.muted,
    required this.currentPosition,
    required this.totalDuration,
    required this.currentSpeed,
    required this.scaleLabel,
    this.leftInset = 0,
    this.rightInset = 0,
    this.bottomInset = 0,
    this.hasNext = false,
    this.onNext,
    this.canDanmaku = false,
    this.danmakuEnabled = true,
    this.danmakuStatus,
    this.onDanmakuTap,
    this.castDeviceName = '',
    required this.onTogglePlay,
    required this.onToggleFull,
    required this.onToggleMute,
    required this.onSpeed,
    this.onReconnect,
    this.onSeekStart,
    this.onSeekProgress,
    this.onSeekEnd,
    required this.onSeekTo,
  });

  @override
  State<PlayerBottomBar> createState() => _PlayerBottomBarState();
}

class _PlayerBottomBarState extends State<PlayerBottomBar> {
  bool _isDragging = false;
  double _dragMs = 0;


  Widget _buildSlider(BuildContext context) {
    final maxMs = widget.totalDuration.inMilliseconds > 0 ? widget.totalDuration.inMilliseconds.toDouble() : 1.0;
    final curMs = _isDragging
        ? _dragMs.clamp(0.0, maxMs)
        : widget.currentPosition.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        activeTrackColor: AppTheme.accent,
        inactiveTrackColor: Colors.white24,
        thumbColor: Colors.white,
      ),
      child: Slider(
        value: curMs,
        min: 0.0,
        max: maxMs,
        onChangeStart: (val) {
          setState(() {
            _isDragging = true;
            _dragMs = val;
          });
          widget.onSeekStart?.call(Duration(milliseconds: val.toInt()));
        },
        onChanged: (val) {
          setState(() {
            _dragMs = val;
          });
          widget.onSeekProgress?.call(Duration(milliseconds: val.toInt()));
        },
        onChangeEnd: (val) {
          setState(() {
            _isDragging = false;
          });
          final target = Duration(milliseconds: val.toInt());
          widget.onSeekEnd?.call(target);
          widget.onSeekTo(target);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isReady || widget.isOpening || !widget.showHud || widget.errorText.isNotEmpty || widget.castDeviceName.isNotEmpty) {
      return const SizedBox.shrink();
    }

    final displaySec = _isDragging ? (_dragMs / 1000.0) : widget.currentPosition.inSeconds.toDouble();
    final timeStr =
        '${FormatUtil.duration(displaySec)} / ${FormatUtil.duration(widget.totalDuration.inSeconds.toDouble())}';
    final isPortrait = !widget.isFull && !widget.cinemaHud;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        left: widget.isFull
            ? math.max(14.0, widget.leftInset + 10.0)
            : math.max(12.0, widget.leftInset + 6.0),
        right: widget.isFull
            ? math.max(14.0, widget.rightInset + 10.0)
            : 12.0,
        bottom: widget.isFull
            ? math.max(12.0, widget.bottomInset)
            : (widget.cinemaHud ? math.max(20.0, widget.bottomInset + 4.0) : math.max(8.0, widget.bottomInset)),
        top: isPortrait ? 2.0 : 8.0,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x5C000000), Color(0xC7000000)],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final status = !widget.canDanmaku
              ? null
              : (widget.danmakuEnabled
                  ? widget.danmakuStatus
                  : const DanmakuStatus(
                      placeholder: '弹幕已关闭',
                      title: '弹幕已关闭',
                      shortLabel: '已关闭',
                      tone: DanmakuStatusTone.none,
                    ));
          final showStatusText = status != null && constraints.maxWidth >= 560;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.isLive) ...[
                _buildSlider(context),
                const SizedBox(height: 2),
              ],
              Row(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onTogglePlay,
                      ),
                      if (widget.isLive) ...[
                        if (widget.onReconnect != null)
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 19),
                            tooltip: '刷新直播流',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onReconnect,
                          ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xCCFF4D4F),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 5,
                                height: 5,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'LIVE',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        const SizedBox(width: 4),
                        Text(
                          timeStr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (showStatusText)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onDanmakuTap,
                          child: Row(
                            key: const ValueKey('danmaku-status'),
                            children: [
                              DanmakuStatusDot(tone: status.tone),
                              if (status.tone != DanmakuStatusTone.none) const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  status.placeholder,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 12),
                                ),
                              ),
                              if (widget.onDanmakuTap != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 14,
                                  color: Colors.white.withValues(alpha: 0.55),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.settings_rounded,
                          color: (widget.currentSpeed != 1.0 || widget.scaleLabel != '适应' || widget.muted)
                              ? AppTheme.accent
                              : Colors.white,
                          size: 20,
                        ),
                        tooltip: '播放设置',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.isReady ? widget.onSpeed : null,
                      ),
                      if (widget.castDeviceName.isEmpty)
                        IconButton(
                          icon: Icon(
                            widget.isFull ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onToggleFull,
                        ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
