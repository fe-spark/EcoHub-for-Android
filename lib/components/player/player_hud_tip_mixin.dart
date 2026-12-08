import 'package:flutter/foundation.dart';
import 'player_gesture_handler.dart';
import 'player_stall_watcher.dart';

/// 播放器 HUD 显示、拖拽预览与手势提示状态 Mixin
mixin PlayerHudTipMixin on ChangeNotifier {
  final PlayerStallWatcher watcher = PlayerStallWatcher();

  bool _showHud = true;
  bool get showHud => _showHud;

  PlayerPanState _panState = const PlayerPanState();
  PlayerPanState get panState => _panState;

  Duration? _dragPreviewPosition;
  Duration? get dragPreviewPosition => _dragPreviewPosition;

  bool _isDragging = false;
  bool get isDragging => _isDragging;

  /// 子类提供当前是否允许自动隐藏 HUD
  bool get canAutoHideHud;

  /// 子类提供是否处于正在播放且未完成状态
  bool get isPlayingAndActive;

  void setShowHudInternal(bool visible) {
    _showHud = visible;
  }

  void clearDragPreviewInternal() {
    _dragPreviewPosition = null;
    _isDragging = false;
  }

  void armHideHud() {
    watcher.armHide(() {
      if (isPlayingAndActive && _panState.kind == PlayerTipKind.none && !_isDragging) {
        _showHud = false;
        notifyListeners();
      }
    }, canHide: canAutoHideHud);
  }

  void toggleHud() {
    if (_panState.kind != PlayerTipKind.none) return;
    _showHud = !_showHud;
    _showHud ? armHideHud() : watcher.clearHide();
    notifyListeners();
  }

  void setDragPreview(Duration? preview) {
    _dragPreviewPosition = preview;
    _isDragging = preview != null;
    _showHud = true;
    watcher.clearHide();
    notifyListeners();
  }

  void setPanState(PlayerPanState state) {
    _panState = state;
    state.kind != PlayerTipKind.none ? watcher.clearHide() : armHideHud();
    notifyListeners();
  }

  void showTransient(PlayerPanState state) {
    _panState = state;
    watcher.clearHide();
    watcher.showTip(() {
      if (_panState.kind == state.kind) {
        _panState = const PlayerPanState(kind: PlayerTipKind.none);
        armHideHud();
        notifyListeners();
      }
    });
    notifyListeners();
  }
}
