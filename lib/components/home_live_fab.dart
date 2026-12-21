import 'dart:ui';
import 'package:flutter/material.dart';
import '../common/app_theme.dart';

/// 首页「推荐」右下角悬浮直播胶囊按钮（暗色磨砂玻璃 + Live 图标与呼吸红点）
class HomeLiveFab extends StatefulWidget {
  final VoidCallback onTap;

  const HomeLiveFab({super.key, required this.onTap});

  @override
  State<HomeLiveFab> createState() => _HomeLiveFabState();
}

class _HomeLiveFabState extends State<HomeLiveFab> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x80000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x2EFA8C16),
            blurRadius: 14,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(20),
              splashColor: AppTheme.accentSoft,
              highlightColor: const Color(0x14FFFFFF),
              child: Container(
                height: 40,
                padding: const EdgeInsets.only(left: 7, right: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xE026211B), Color(0xCC14161F)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppTheme.accent.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 左侧 Live 图标 + 右上角呼吸红点
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.accentSoft,
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.42),
                              width: 0.6,
                            ),
                          ),
                          child: const Icon(
                            Icons.live_tv_rounded,
                            size: 14,
                            color: AppTheme.accent,
                          ),
                        ),
                        Positioned(
                          right: -1,
                          top: -1,
                          child: AnimatedBuilder(
                            animation: _pulse,
                            builder: (_, _) {
                              final dotScale = 0.88 + 0.2 * _pulse.value;
                              return Transform.scale(
                                scale: dotScale,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppTheme.danger,
                                    border: Border.all(color: const Color(0xFF1E1A18), width: 1.2),
                                    boxShadow: const [
                                      BoxShadow(color: Color(0x99FF4D4F), blurRadius: 5),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'LIVE',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                        letterSpacing: 0.8,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
