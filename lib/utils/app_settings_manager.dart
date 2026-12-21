import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 应用全局设置管理器，对齐 OHOS `AppSettingsManager.ets`
class AppSettingsManager {
  static const String keyAutoPlayNext = 'setting_auto_play_next';
  static const String keyPipAutoStart = 'setting_pip_auto_start';
  static const String keyDanmakuEnabled = 'setting_danmaku_enabled';
  static const String keyAdFilterEnabled = 'setting_ad_filter_enabled';
  static const String keyShowHomeLiveFab = 'setting_show_home_live_fab';
  static const String keyDanmakuOpacity = 'setting_danmaku_opacity';
  static const String keyDanmakuFontSize = 'setting_danmaku_font_size';
  static const String keyDanmakuSpeed = 'setting_danmaku_speed';
  static const String keyDanmakuArea = 'setting_danmaku_area';
  static const String keyDanmakuModes = 'setting_danmaku_modes';

  static const double defaultDanmakuOpacity = 0.85;
  static const double defaultDanmakuFontSize = 14.0;
  static const double defaultDanmakuSpeed = 7.0;
  static const double defaultDanmakuArea = 0.55;
  static const int defaultDanmakuModes = 7;
  static const MethodChannel _settingsChannel = MethodChannel('com.ecohub.ecohub/settings');

  static final AppSettingsManager instance = AppSettingsManager._();
  AppSettingsManager._();

  final ValueNotifier<bool> autoPlayNextNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> pipAutoStartNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> danmakuEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> adFilterEnabledNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> showHomeLiveFabNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<double> danmakuOpacityNotifier = ValueNotifier<double>(defaultDanmakuOpacity);
  final ValueNotifier<double> danmakuFontSizeNotifier = ValueNotifier<double>(defaultDanmakuFontSize);
  final ValueNotifier<double> danmakuSpeedNotifier = ValueNotifier<double>(defaultDanmakuSpeed);
  final ValueNotifier<double> danmakuAreaNotifier = ValueNotifier<double>(defaultDanmakuArea);
  final ValueNotifier<int> danmakuModesNotifier = ValueNotifier<int>(defaultDanmakuModes);

  bool get autoPlayNext => autoPlayNextNotifier.value;
  bool get pipAutoStart => pipAutoStartNotifier.value;
  bool get danmakuEnabled => danmakuEnabledNotifier.value;
  bool get adFilterEnabled => adFilterEnabledNotifier.value;
  bool get showHomeLiveFab => showHomeLiveFabNotifier.value;
  double get danmakuOpacity => danmakuOpacityNotifier.value;
  double get danmakuFontSize => danmakuFontSizeNotifier.value;
  double get danmakuSpeed => danmakuSpeedNotifier.value;
  double get danmakuArea => danmakuAreaNotifier.value;
  int get danmakuModes => danmakuModesNotifier.value;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    autoPlayNextNotifier.value = prefs.getBool(keyAutoPlayNext) ?? true;
    pipAutoStartNotifier.value = prefs.getBool(keyPipAutoStart) ?? true;
    danmakuEnabledNotifier.value = prefs.getBool(keyDanmakuEnabled) ?? true;
    adFilterEnabledNotifier.value = prefs.getBool(keyAdFilterEnabled) ?? false;
    showHomeLiveFabNotifier.value = prefs.getBool(keyShowHomeLiveFab) ?? true;
    danmakuOpacityNotifier.value = (prefs.getDouble(keyDanmakuOpacity) ?? defaultDanmakuOpacity).clamp(0.2, 1.0);
    danmakuFontSizeNotifier.value = (prefs.getDouble(keyDanmakuFontSize) ?? defaultDanmakuFontSize).clamp(11.0, 20.0);
    final sp = prefs.getDouble(keyDanmakuSpeed) ?? defaultDanmakuSpeed;
    danmakuSpeedNotifier.value = sp > 0 ? sp : defaultDanmakuSpeed;
    final area = prefs.getDouble(keyDanmakuArea) ?? defaultDanmakuArea;
    danmakuAreaNotifier.value = area > 0 ? area : defaultDanmakuArea;
    danmakuModesNotifier.value = prefs.getInt(keyDanmakuModes) ?? defaultDanmakuModes;
  }

  Future<void> setAutoPlayNext(bool value) async {
    autoPlayNextNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyAutoPlayNext, value);
  }

  Future<void> setPipAutoStart(bool value) async {
    pipAutoStartNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyPipAutoStart, value);
  }
  Future<void> setDanmakuEnabled(bool value) async {
    danmakuEnabledNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyDanmakuEnabled, value);
  }

  Future<void> setAdFilterEnabled(bool value) async {
    adFilterEnabledNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyAdFilterEnabled, value);
  }

  Future<void> setShowHomeLiveFab(bool value) async {
    showHomeLiveFabNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyShowHomeLiveFab, value);
  }

  Future<void> setDanmakuOpacity(double value) async {
    final v = ((value.clamp(0.2, 1.0)) * 100).round() / 100.0;
    danmakuOpacityNotifier.value = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(keyDanmakuOpacity, v);
  }

  Future<void> setDanmakuFontSize(double value) async {
    final v = value.clamp(11.0, 20.0).roundToDouble();
    danmakuFontSizeNotifier.value = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(keyDanmakuFontSize, v);
  }

  Future<void> setDanmakuSpeed(double value) async {
    danmakuSpeedNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(keyDanmakuSpeed, value);
  }

  Future<void> setDanmakuArea(double value) async {
    danmakuAreaNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(keyDanmakuArea, value);
  }

  Future<void> setDanmakuModes(int value) async {
    danmakuModesNotifier.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(keyDanmakuModes, value);
  }

  Future<void> resetDanmakuConfig() async {
    await setDanmakuOpacity(defaultDanmakuOpacity);
    await setDanmakuFontSize(defaultDanmakuFontSize);
    await setDanmakuSpeed(defaultDanmakuSpeed);
    await setDanmakuArea(defaultDanmakuArea);
    await setDanmakuModes(defaultDanmakuModes);
  }

  Future<String> getCacheSize() async {
    try {
      final size = await _settingsChannel.invokeMethod<String>('getCacheSize');
      return size ?? '0.0 MB';
    } catch (_) {
      return '0.0 MB';
    }
  }

  Future<void> clearCache() async {
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await _settingsChannel.invokeMethod('clearCache');
    } catch (_) {}
  }
}
