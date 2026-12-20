import 'dart:async';
import 'package:flutter/material.dart';
import '../common/app_theme.dart';
import '../services/route_observer.dart';
import 'server_config_manager.dart';

/// 软件源断连拦截与重连广播，对齐 OHOS `SourceGuard`
class SourceGuard {
  static bool _intercepting = false;
  static int _skipCount = 0;
  static Timer? _reconnectSkipTimer;
  static final List<VoidCallback> _listeners = [];
  static VoidCallback? onContinueDefault;
  static GlobalKey<NavigatorState>? navigatorKey;

  static void markReconnectedCooldown([Duration duration = const Duration(seconds: 4)]) {
    _intercepting = false;
    if (_reconnectSkipTimer != null) {
      _reconnectSkipTimer!.cancel();
      _reconnectSkipTimer = null;
      endSkip();
    }
    beginSkip();
    _reconnectSkipTimer = Timer(duration, () {
      endSkip();
      _reconnectSkipTimer = null;
    });
  }

  @visibleForTesting
  static int get skipCount => _skipCount;

  static bool get isSkipping => _skipCount > 0;

  static void beginSkip() {
    _skipCount++;
  }

  static void endSkip() {
    if (_skipCount > 0) {
      _skipCount--;
    }
  }

  static void onReconnect(VoidCallback listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  static void offReconnect(VoidCallback listener) {
    _listeners.remove(listener);
  }

  static bool intercept({VoidCallback? onContinue, String mode = 'reconnect'}) {
    if (_skipCount > 0 || _intercepting) {
      return false;
    }
    if (ServerConfigManager.instance.getCachedServerUrl().isEmpty) {
      return false;
    }
    final name = EcoHubRouteObserver.currentName;
    if (name == EcoHubRouteObserver.serverConfig || name == EcoHubRouteObserver.login) {
      return false;
    }
    if (name == EcoHubRouteObserver.play) {
      _showPlayConfirm(onContinue, mode: mode);
      return true;
    }
    _doNavigate(mode: mode);
    return true;
  }

  static void _showPlayConfirm(VoidCallback? onContinue, {String mode = 'reconnect'}) {
    final ctx = navigatorKey?.currentContext;
    if (ctx == null) {
      _doNavigate(mode: mode);
      return;
    }
    final isLogin = mode == 'login';
    _intercepting = true;
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: AppTheme.bgElevated,
            title: Text(
              isLogin ? '登录已失效' : '软件源失联',
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 16),
            ),
            content: Text(
              isLogin
                  ? '当前账号登录状态已失效，是否前往重新登录？'
                  : '检测到当前软件源连接异常，是否前往重新配置？',
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  _intercepting = false;
                  if (onContinue != null) {
                    onContinue();
                  } else {
                    onContinueDefault?.call();
                  }
                },
                child: const Text('继续观看', style: TextStyle(color: AppTheme.textMuted)),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  _doNavigate(mode: mode);
                },
                child: Text(
                  isLogin ? '重新登录' : '更换软件源',
                  style: const TextStyle(color: AppTheme.accent, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static void _doNavigate({String mode = 'reconnect'}) {
    final nav = navigatorKey?.currentState;
    if (nav == null) {
      _intercepting = false;
      return;
    }
    _intercepting = true;
    final route = mode == 'login' ? '/login' : '/server_config';
    final args = mode == 'login'
        ? {'required': true, 'hint': '登录状态已失效，请重新登录'}
        : {'mode': mode};
    nav.pushNamed(route, arguments: args).then((_) {
      // 配源页/登录页 dispose 会 markClosed；若被意外 pop 也要放开锁
    }).catchError((_) {
      _intercepting = false;
    });
  }

  static void markClosed() {
    _intercepting = false;
  }

  static void notifyReconnected() {
    _intercepting = false;
    final copy = List<VoidCallback>.from(_listeners);
    for (final l in copy) {
      l();
    }
  }
}
