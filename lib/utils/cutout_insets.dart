import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 横屏挖孔/灵动岛安全区解析器
///
/// iOS 灵动岛/刘海机型横屏时会强制返回左右对称的 `viewPadding`，
/// 通过原生 `interfaceOrientation` 判断实际遮挡侧，释放无遮挡一侧的多余留白。
class CutoutInsets extends ChangeNotifier with WidgetsBindingObserver {
  CutoutInsets._() {
    if (Platform.isIOS) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  static final CutoutInsets instance = CutoutInsets._();
  static const MethodChannel _channel = MethodChannel('com.ecohub.ecohub/display');

  String _side = 'none';
  bool _querying = false;
  bool _pendingRefresh = false;
  int _lastOrientationKey = 0;

  @override
  void didChangeMetrics() {
    if (Platform.isIOS) {
      refresh();
    }
  }

  /// 触发原生方向查询（仅 iOS 有效，状态变化时通知监听者重建；飞行期间的旋转请求排队补查）
  Future<void> refresh() async {
    if (!Platform.isIOS) return;
    if (_querying) {
      _pendingRefresh = true;
      return;
    }
    _querying = true;
    try {
      final side = await _channel.invokeMethod<String>('getCutoutSide') ?? 'none';
      if (side != _side) {
        _side = side;
        notifyListeners();
      }
    } catch (_) {
      // 忽略异常，保留系统默认对称安全区
    } finally {
      _querying = false;
      if (_pendingRefresh) {
        _pendingRefresh = false;
        Future.microtask(refresh);
      }
    }
  }

  /// 根据当前方向解析实际需要的水平安全区（非 iOS 或非对称值直接原样返回）
  EdgeInsets resolve(EdgeInsets viewPadding, Size size) {
    final isLandscape = size.width > size.height && size.height > 0;
    if (!Platform.isIOS || !isLandscape) {
      _lastOrientationKey = 0;
      return viewPadding;
    }

    final symmetric = viewPadding.left > 0 &&
        viewPadding.right > 0 &&
        (viewPadding.left - viewPadding.right).abs() < 1.0;
    if (!symmetric) {
      _lastOrientationKey = 0;
      return viewPadding;
    }

    final orientationKey = size.width.round() * 10000 + size.height.round();
    if (_lastOrientationKey != orientationKey) {
      _lastOrientationKey = orientationKey;
      Future.microtask(refresh);
    }

    switch (_side) {
      case 'left':
        return viewPadding.copyWith(right: 0.0);
      case 'right':
        return viewPadding.copyWith(left: 0.0);
      default:
        return viewPadding;
    }
  }
}
