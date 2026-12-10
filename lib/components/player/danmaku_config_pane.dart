import 'package:flutter/material.dart';
import '../../common/app_theme.dart';
import '../../utils/app_settings_manager.dart';

class _ModeOption {
  final String label;
  final int mode;
  const _ModeOption(this.label, this.mode);
}

class _AreaOption {
  final String label;
  final double ratio;
  const _AreaOption(this.label, this.ratio);
}

class _SpeedOption {
  final String label;
  final double sec;
  const _SpeedOption(this.label, this.sec);
}

const List<_ModeOption> _modeOptions = [
  _ModeOption('滚动', 0),
  _ModeOption('顶部', 1),
  _ModeOption('底部', 2),
];

const List<_AreaOption> _areaOptions = [
  _AreaOption('1/4', 0.25),
  _AreaOption('半屏', 0.55),
  _AreaOption('3/4', 0.75),
  _AreaOption('满屏', 0.95),
];

const List<_SpeedOption> _speedOptions = [
  _SpeedOption('极慢', 10.0),
  _SpeedOption('较慢', 8.5),
  _SpeedOption('适中', 7.0),
  _SpeedOption('较快', 5.5),
  _SpeedOption('极快', 4.0),
];

/// 弹幕显示配置面板（弹幕类型、显示区域、滚动速度、不透明度、弹幕字号）
class DanmakuConfigPane extends StatelessWidget {
  final double bottomInset;

  const DanmakuConfigPane({super.key, this.bottomInset = 16});

  bool _isNear(double a, double b) => (a - b).abs() < 0.05;

  Widget _chip({
    required String label,
    required bool active,
    required VoidCallback onTap,
    double fontSize = 12.5,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: Container(
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? AppTheme.accent : AppTheme.bgCard,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(
              width: 0.5,
              color: active ? AppTheme.accent : AppTheme.border,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              color: active ? Colors.white : AppTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _spacedChips(List<Widget> chips, double gap) {
    final out = <Widget>[];
    for (var i = 0; i < chips.length; i++) {
      if (i > 0) out.add(SizedBox(width: gap));
      out.add(chips[i]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final mgr = AppSettingsManager.instance;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, bottomInset + 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('弹幕类型', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
              const Spacer(),
              GestureDetector(
                onTap: () => mgr.resetDanmakuConfig(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text('恢复默认', style: TextStyle(fontSize: 12, color: AppTheme.accent)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: mgr.danmakuModesNotifier,
            builder: (_, mask, _) => Row(
              children: _spacedChips(
                _modeOptions.map((opt) {
                  final bit = 1 << opt.mode;
                  final active = (mask & bit) != 0;
                  return _chip(
                    label: opt.label,
                    active: active,
                    onTap: () => mgr.setDanmakuModes(active ? (mask & ~bit) : (mask | bit)),
                  );
                }).toList(),
                8,
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text('显示区域', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          ValueListenableBuilder<double>(
            valueListenable: mgr.danmakuAreaNotifier,
            builder: (_, area, _) => Row(
              children: _spacedChips(
                _areaOptions.map((opt) {
                  return _chip(
                    label: opt.label,
                    active: _isNear(area, opt.ratio),
                    onTap: () => mgr.setDanmakuArea(opt.ratio),
                  );
                }).toList(),
                8,
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text('滚动速度', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          ValueListenableBuilder<double>(
            valueListenable: mgr.danmakuSpeedNotifier,
            builder: (_, speed, _) => Row(
              children: _spacedChips(
                _speedOptions.map((opt) {
                  return _chip(
                    label: opt.label,
                    active: _isNear(speed, opt.sec),
                    fontSize: 12,
                    onTap: () => mgr.setDanmakuSpeed(opt.sec),
                  );
                }).toList(),
                6,
              ),
            ),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<double>(
            valueListenable: mgr.danmakuOpacityNotifier,
            builder: (_, opacity, _) {
              final pct = (opacity * 100).round().clamp(20, 100);
              return Row(
                children: [
                  const SizedBox(
                    width: 56,
                    child: Text('不透明度', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                  ),
                  Expanded(
                    child: Slider(
                      value: pct.toDouble(),
                      min: 20,
                      max: 100,
                      divisions: 16,
                      activeColor: AppTheme.accent,
                      inactiveColor: Colors.white24,
                      thumbColor: Colors.white,
                      onChanged: (v) => mgr.setDanmakuOpacity(v / 100.0),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '$pct%',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
                    ),
                  ),
                ],
              );
            },
          ),
          ValueListenableBuilder<double>(
            valueListenable: mgr.danmakuFontSizeNotifier,
            builder: (_, fontSize, _) {
              final fs = fontSize.clamp(11.0, 20.0).round();
              return Row(
                children: [
                  const SizedBox(
                    width: 56,
                    child: Text('弹幕字号', style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                  ),
                  Expanded(
                    child: Slider(
                      value: fs.toDouble(),
                      min: 11,
                      max: 20,
                      divisions: 9,
                      activeColor: AppTheme.accent,
                      inactiveColor: Colors.white24,
                      thumbColor: Colors.white,
                      onChanged: (v) => mgr.setDanmakuFontSize(v),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '$fs',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.textPrimary),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
