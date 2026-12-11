import 'package:flutter_test/flutter_test.dart';
import 'package:ecohub_android/models/film_models.dart';
import 'package:ecohub_android/utils/telemetry_reporter.dart';

void main() {
  test('parseSentryDsn parses valid and prefixed DSNs', () {
    final std = TelemetryReporter.parseSentryDsn('https://abc123@o456.ingest.sentry.io/789');
    expect(std, isNotNull);
    expect(std!.storeUrl, 'https://o456.ingest.sentry.io/api/789/store/');
    expect(std.publicKey, 'abc123');

    final prefixed = TelemetryReporter.parseSentryDsn('https://key@sentry.example.com/sub/42/');
    expect(prefixed, isNotNull);
    expect(prefixed!.storeUrl, 'https://sentry.example.com/sub/api/42/store/');

    expect(TelemetryReporter.parseSentryDsn('invalid'), isNull);
    expect(TelemetryReporter.parseSentryDsn('https://sentry.example.com/42'), isNull);
  });

  test('TelemetryConfig parses server payload with defaults', () {
    final cfg = TelemetryConfig.fromJson({
      'analyticsEnabled': false,
      'sentry': {
        'enabled': true,
        'dsn': 'https://k@host/1',
        'environment': 'staging',
        'tracesSampleRate': 0.5,
      },
    });
    expect(cfg.analyticsEnabled, isFalse);
    expect(cfg.sentryEnabled, isTrue);
    expect(cfg.sentryDsn, 'https://k@host/1');
    expect(cfg.sentryEnvironment, 'staging');
    expect(cfg.sentryTracesSampleRate, 0.5);
  });
}
