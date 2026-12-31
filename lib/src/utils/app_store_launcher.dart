import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_control_logger.dart';

/// Signature for launching a store [Uri] with a given [LaunchMode].
typedef StoreUrlLauncher = Future<bool> Function(Uri uri, {LaunchMode mode});

/// Utility for validating and launching app store URLs externally.
///
/// Can be called directly from custom update builders or via
/// `FirestoreAppControl.openStore`.
class AppStoreLauncher {
  const AppStoreLauncher._();

  /// Optional override used by unit tests to intercept URL launches.
  @visibleForTesting
  static StoreUrlLauncher? debugLauncherOverride;

  /// Trims, validates, and launches [storeUrl] using [mode].
  ///
  /// Returns `true` when the store URL was handed off to the platform
  /// successfully, or `false` if the URL is empty, invalid, or launching fails.
  /// Failure details are logged via [AppControlLogger].
  static Future<bool> open(
    String storeUrl, {
    LaunchMode mode = LaunchMode.externalApplication,
  }) async {
    final rawUrl = storeUrl.trim();
    if (rawUrl.isEmpty) {
      AppControlLogger.warning('Cannot open store: storeUrl is empty.');
      return false;
    }

    final uri = Uri.tryParse(rawUrl);
    final isMissingHttpHost =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isEmpty;
    if (uri == null || !uri.hasScheme || isMissingHttpHost) {
      AppControlLogger.warning('Cannot open store: invalid URI "$rawUrl".');
      return false;
    }

    AppControlLogger.info('Launching store URL: "$rawUrl"...');
    try {
      final launcher = debugLauncherOverride;
      final launched = launcher != null
          ? await launcher(uri, mode: mode)
          : await launchUrl(uri, mode: mode);
      if (launched) {
        AppControlLogger.info('Successfully launched store URL: "$rawUrl".');
        return true;
      }
      AppControlLogger.warning(
        'launchUrl returned false for store URL: "$rawUrl".',
      );
      return false;
    } catch (e, stackTrace) {
      AppControlLogger.error(
        'Exception while launching store URL "$rawUrl": $e',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }
}
