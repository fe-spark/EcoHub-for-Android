import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/film_models.dart';
import 'app_version_util.dart';

class ParsedSentryDsn {
  final String storeUrl;
  final String publicKey;
  final String host;

  const ParsedSentryDsn({
    required this.storeUrl,
    required this.publicKey,
    required this.host,
  });
}

/// 客户端轻量化 Sentry 上报与分析开关同步器（零原生依赖）
class TelemetryReporter {
  static final TelemetryReporter instance = TelemetryReporter._();
  TelemetryReporter._();

  static const String _cacheKey = 'telemetry_config_cache_v1';
  static const String _sdkName = 'ecohub.flutter.telemetry';
  static const String _sdkVersion = '1.0.0';
  static const int _maxEventsPerSession = 20;
  static const int _dedupWindowMs = 3000;

  TelemetryConfig _config = const TelemetryConfig();
  ParsedSentryDsn? _parsedDsn;
  bool _hooksInstalled = false;
  int _sentCount = 0;
  final Map<String, int> _recentFingerprints = {};

  bool get isAnalyticsEnabled => _config.analyticsEnabled;

  static ParsedSentryDsn? parseSentryDsn(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final uri = Uri.parse(trimmed);
      if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
        return null;
      }
      final userParts = uri.userInfo.split(':');
      final key = userParts.first.trim();
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (key.isEmpty || segments.isEmpty) return null;
      final projectId = segments.last;
      final prefix = segments.length > 1
          ? '/${segments.sublist(0, segments.length - 1).join('/')}'
          : '';
      final portPart = uri.hasPort ? ':${uri.port}' : '';
      return ParsedSentryDsn(
        storeUrl: '${uri.scheme}://${uri.host}$portPart$prefix/api/$projectId/store/',
        publicKey: key,
        host: uri.host,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _applyConfig(TelemetryConfig.fromJson(decoded));
        }
      }
    } catch (_) {}
  }

  void syncConfig(TelemetryConfig cfg) {
    _applyConfig(cfg);
    SharedPreferences.getInstance().then((prefs) {
      return prefs.setString(_cacheKey, jsonEncode(cfg.toJson()));
    }).catchError((_) => false);
  }

  void _applyConfig(TelemetryConfig cfg) {
    _config = cfg;
    _parsedDsn = cfg.sentryEnabled ? parseSentryDsn(cfg.sentryDsn) : null;
  }

  void installGlobalHooks() {
    if (_hooksInstalled) return;
    _hooksInstalled = true;

    final prevFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      captureError(
        details.exception,
        details.stack,
        'flutter.error',
      );
      if (prevFlutterError != null) {
        prevFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final prevPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      captureError(error, stack, 'dart.uncaught');
      if (prevPlatformError != null) {
        return prevPlatformError(error, stack);
      }
      return false;
    };
  }

  void captureError(
    Object error, [
    StackTrace? stackTrace,
    String category = 'flutter.error',
    Map<String, String>? extraTags,
  ]) {
    final dsn = _parsedDsn;
    if (!_config.sentryEnabled || dsn == null) return;
    if (_sentCount >= _maxEventsPerSession) return;

    final message = error.toString().trim();
    if (message.isEmpty) return;

    final targetUrl = extraTags?['url'] ?? '';
    if (targetUrl.isNotEmpty && targetUrl.contains(dsn.host)) return;

    final fp = '$category:$message:${extraTags?['http.status'] ?? ''}';
    final now = DateTime.now().millisecondsSinceEpoch;
    final prev = _recentFingerprints[fp];
    if (prev != null && now - prev < _dedupWindowMs) return;
    _recentFingerprints[fp] = now;
    if (_recentFingerprints.length > 64) {
      _recentFingerprints.clear();
    }

    _sentCount++;
    _dispatch(dsn, message, stackTrace?.toString() ?? '', category, extraTags);
  }

  Future<void> _dispatch(
    ParsedSentryDsn dsn,
    String message,
    String stack,
    String category,
    Map<String, String>? extraTags,
  ) async {
    String version = '';
    try {
      version = await AppVersionUtil.getVersionName();
    } catch (_) {}

    final platformTag = Platform.isAndroid
        ? 'android'
        : (Platform.isIOS ? 'ios' : 'flutter');

    final tags = <String, String>{
      'platform': platformTag,
      'category': category,
      if (version.isNotEmpty) 'app.version': version,
      ...?extraTags,
    };

    final payload = <String, dynamic>{
      'event_id': _hexEventId(),
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'platform': 'other',
      'level': 'error',
      'environment': _config.sentryEnvironment,
      'message': message,
      'tags': tags,
      'extra': <String, dynamic>{
        if (stack.isNotEmpty) 'stack': stack,
      },
      'sdk': const <String, String>{
        'name': _sdkName,
        'version': _sdkVersion,
      },
    };

    try {
      await http
          .post(
            Uri.parse(dsn.storeUrl),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'X-Sentry-Auth':
                  'Sentry sentry_version=7, sentry_client=$_sdkName/$_sdkVersion, sentry_key=${dsn.publicKey}',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  static String _hexEventId() {
    final rng = Random();
    final buf = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buf.write(rng.nextInt(16).toRadixString(16));
    }
    return buf.toString();
  }
}
