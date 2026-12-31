import 'package:firestore_app_control/firestore_app_control.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

class _LogRecord {
  final String message;
  final AppControlLogLevel level;
  final Object? error;

  _LogRecord({
    required this.message,
    required this.level,
    this.error,
  });
}

void main() {
  late List<_LogRecord> logs;

  setUp(() {
    logs = [];
    AppControlLogger.enableLogging = true;
    AppControlLogger.customHandler = (
      message, {
      level = AppControlLogLevel.info,
      error,
      stackTrace,
    }) {
      logs.add(_LogRecord(message: message, level: level, error: error));
    };
    AppStoreLauncher.debugLauncherOverride = null;
  });

  tearDown(() {
    AppStoreLauncher.debugLauncherOverride = null;
    AppControlLogger.enableLogging = false;
    AppControlLogger.customHandler = null;
  });

  group('AppStoreLauncher', () {
    test('returns false and logs warning for empty or whitespace URL', () async {
      var called = false;
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        called = true;
        return true;
      };

      expect(await AppStoreLauncher.open('   '), isFalse);
      expect(called, isFalse);
      expect(
        logs.any(
          (l) => l.level == AppControlLogLevel.warning && l.message.contains('empty'),
        ),
        isTrue,
      );
    });

    test('returns false and logs warning for URL without scheme', () async {
      var called = false;
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        called = true;
        return true;
      };

      expect(await AppStoreLauncher.open('play.google.com/store/apps'), isFalse);
      expect(called, isFalse);
      expect(
        logs.any(
          (l) => l.level == AppControlLogLevel.warning && l.message.contains('invalid URI'),
        ),
        isTrue,
      );
    });

    test('returns false and logs warning for http/https URL without host', () async {
      var called = false;
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        called = true;
        return true;
      };

      expect(await AppStoreLauncher.open('https://'), isFalse);
      expect(await AppStoreLauncher.open('http://'), isFalse);
      expect(called, isFalse);
      expect(
        logs.where(
          (l) => l.level == AppControlLogLevel.warning && l.message.contains('invalid URI'),
        ).length,
        equals(2),
      );
    });

    test('trims valid URLs, passes LaunchMode, and supports custom store schemes', () async {
      final launched = <(Uri, LaunchMode)>[];
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        launched.add((uri, mode));
        return true;
      };

      expect(
        await AppStoreLauncher.open('  https://play.google.com/store/apps/details?id=com.example  '),
        isTrue,
      );
      expect(
        await AppStoreLauncher.open(
          'market://details?id=com.example',
          mode: LaunchMode.platformDefault,
        ),
        isTrue,
      );
      expect(
        await FirestoreAppControl.openStore('itms-apps://apps.apple.com/app/id123456'),
        isTrue,
      );

      expect(launched.length, equals(3));
      expect(launched[0].$1.toString(), 'https://play.google.com/store/apps/details?id=com.example');
      expect(launched[0].$2, LaunchMode.externalApplication);
      expect(launched[1].$1.toString(), 'market://details?id=com.example');
      expect(launched[1].$2, LaunchMode.platformDefault);
      expect(launched[2].$1.toString(), 'itms-apps://apps.apple.com/app/id123456');
      expect(launched[2].$2, LaunchMode.externalApplication);
    });

    test('returns false and logs warning when launcher returns false', () async {
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        return false;
      };

      expect(await AppStoreLauncher.open('https://example.com'), isFalse);
      expect(
        logs.any(
          (l) =>
              l.level == AppControlLogLevel.warning &&
              l.message.contains('launchUrl returned false'),
        ),
        isTrue,
      );
    });

    test('returns false and logs error when launcher throws', () async {
      AppStoreLauncher.debugLauncherOverride = (uri, {mode = LaunchMode.externalApplication}) async {
        throw Exception('No browser installed');
      };

      expect(await AppStoreLauncher.open('https://example.com'), isFalse);
      expect(
        logs.any(
          (l) =>
              l.level == AppControlLogLevel.error &&
              l.message.contains('Exception while launching store URL'),
        ),
        isTrue,
      );
    });
  });
}
