# Changelog

All notable changes to this project will be documented in this file.
This project adheres to [Semantic Versioning](https://semver.org/).

## 1.4.0

### Added
- **Reusable Store Launcher (`AppStoreLauncher` & `FirestoreAppControl.openStore`)**:
  - Added and exported `AppStoreLauncher.open(storeUrl, {mode = LaunchMode.externalApplication})` and the convenience wrapper `FirestoreAppControl.openStore(...)` for use inside custom update builders.
  - Validates trimmed URLs for non-empty content, a valid scheme (allowing `https://`, `market://`, `itms-apps://`, etc.), and a non-empty host for `http`/`https` URLs.
  - Logs launch outcomes via `AppControlLogger` and returns `Future<bool>` without imposing UI/SnackBar handling on callers.
  - Added `AppStoreLauncher.debugLauncherOverride` (`@visibleForTesting`) and unit tests in `test/app_store_launcher_test.dart`.

### Changed
- Refactored all 5 default update UI components (`DefaultForceUpdateDialog`, `DefaultForceUpdateView`, `DefaultOptionalUpdateDialog`, `DefaultOptionalUpdateSnackBar`, `DefaultOptionalUpdateView`) to reuse `AppStoreLauncher.open(...)`, removing duplicated store-launch logic.

## 1.3.0

### Changed
- **SDK & Environment**:
  - Raised minimum Dart SDK constraint from `^3.10.4` to `^3.13.7` (tested with Flutter `3.47.9` / Dart `3.13.7`).
  - Added `.fvmrc` pinning Flutter `3.47.9` and added `.fvm/` to `.gitignore`.
- **Dependencies**:
  - Widened `cloud_firestore` constraint from `">=5.0.0 <7.0.0"` to `">=5.0.0 <8.0.0"` (resolved to `7.3.0`, transitive `firebase_core 5.3.0`).
  - Widened `equatable` constraint from `">=2.0.0 <3.0.0"` to `">=2.0.0 <4.0.0"` (resolved to `3.0.0`).
  - Upgraded `flutter_bloc` (`9.1.2`), `url_launcher` (`6.3.3`), `bloc_test` (`10.0.1`), and transitive dependencies.
- **Example App (`example/`)**:
  - Raised Dart SDK constraint to `^3.13.7` and widened `firebase_core` to `">=3.0.0 <6.0.0"` and `cloud_firestore` to `">=5.0.0 <8.0.0"`.
  - Updated `example/analysis_options.yaml` exclusions, Android `gradle.properties` migrator flags, and regenerated desktop plugin registrants.

### Documentation
- Added a Requirements section to `README.md` noting Dart `^3.13.7`, Flutter `>=3.24.0`, and `cloud_firestore 7.x` native requirements.
- Fixed the `example/` link in `README.md` to use a relative path instead of a local file URI.

## 1.2.0

### Added
- **Navigator Route Integration (`navigatorKey`)**:
  - When `navigatorKey` is provided and attached to `MaterialApp` / `Router`, maintenance, force update, and optional update (`dialog` / `fullScreen`) interfaces are now pushed as actual routes (`PageRouteBuilder` / `RawDialogRoute`) inside the application's `Navigator` instead of a parent overlay `Stack`.
  - Allows app-level dialogs (such as an exit confirmation dialog) to render above active maintenance or force update UI.
  - `OptionalUpdateDisplayMode.snackBar` is inserted into `navigatorKey.currentState?.overlay` via `OverlayEntry` so it remains non-blocking while retaining full `Overlay` / `Tooltip` support.
  - Automatically removes active control routes when the Firestore state transitions back to normal or changes display mode, and falls back safely to inline overlay rendering when `navigatorKey` is omitted or unattached.
- **Back Navigation Interception (`onBackAttempt`)**:
  - Added `AppControlBackReason` enum (`maintenance`, `forceUpdate`, `optionalUpdate`) and `AppControlBackAttemptCallback` typedef.
  - Added optional `onBackAttempt` callback to `FirestoreAppControl`, invoked from route-scoped `PopScope` widgets when the user attempts to navigate back while a control UI is active.
  - Preserved default dismiss-on-back behavior for optional updates when `onBackAttempt` is `null`.

### Fixed
- Fixed `DefaultOptionalUpdateDialog` dismissal to pop from its owning `Navigator` (`Navigator.of(context).pop()`) instead of forcing `rootNavigator: true`.
- Fixed `DefaultOptionalUpdateSnackBar` close button `tooltip` throwing `No Overlay widget found` when rendered above `Navigator` inside `MaterialApp.builder` without `navigatorKey`.

## 1.1.1

### Added
- **Diagnostic Runtime Logging (`AppControlLogger`)**:
  - Added structured diagnostic console logging for Firestore document fetch/snapshots, version evaluation, state transitions, and store launch events.
  - Added `enableLogging` and `logHandler` parameters to `FirestoreAppControl`, `AppControlCubit`, and `FirestoreConfigDataSourceImpl`.
  - Added `AppControlLogger.enableLogging` global switch and `AppControlLogger.customHandler` for custom sinks (e.g., Sentry, Firebase Crashlytics).
  - Added typed log levels (`AppControlLogLevel.debug`, `info`, `warning`, `error`).
- **Enhanced Builder Display Modes**:
  - `forceUpdateBuilder` and `maintenanceBuilder` now respect `AppControlDisplayMode.dialog` (rendering inside the modal dialog overlay while keeping the host application mounted in the background).
  - `optionalUpdateBuilder` now uses `OptionalUpdateWidgetBuilder = Widget Function(...)`, enabling custom widgets to render directly in the in-stack overlay while supporting all `OptionalUpdateDisplayMode` styles (`dialog`, `snackBar`, `fullScreen`) and `optionalUpdateDelay`.
- **Directionality Resilience**:
  - Added automatic fallback `Directionality` handling in `FirestoreAppControl` so the widget tree never throws `No Directionality widget found` when wrapped outside `MaterialApp`.
- **Comprehensive Interactive Showcase (`example/`)**:
  - Added full interactive example connected to Firebase via FlutterFire CLI with live Firestore presets pusher, app version simulator, display mode switcher, custom builder toggles, and live diagnostics log console.

## 1.1.0

### Added
- **Display Modes (`AppControlDisplayMode`)**:
  - Added support for switching between full-screen view (`AppControlDisplayMode.fullScreen`) and non-dismissible modal dialog (`AppControlDisplayMode.dialog`) for maintenance and force update modes.
- **Optional Update Modes (`OptionalUpdateDisplayMode`)**:
  - Added support for displaying optional updates as a modal dialog (`OptionalUpdateDisplayMode.dialog`), floating bottom snackbar (`OptionalUpdateDisplayMode.snackBar`), or full-screen view (`OptionalUpdateDisplayMode.fullScreen`).
- **Security & Pop Protection (`PopScope`)**:
  - Enforced `PopScope(canPop: false)` across all blocking modes (maintenance and force update, both full-screen, dialog, and custom builder variants) to prevent back navigation and exit gestures on Android and iOS.
- **New UI Components**:
  - `DefaultMaintenanceDialog`: Non-dismissible dialog for maintenance mode.
  - `DefaultForceUpdateDialog`: Non-dismissible dialog with store launch and version badges for force updates.
  - `DefaultOptionalUpdateSnackBar`: In-stack floating Material 3 banner/snackbar for non-intrusive update prompts.
  - `DefaultOptionalUpdateView`: Full-screen optional update view with a continue/skip option.

## 1.0.0

### Added
- Initial release.
- Real-time application control via Firebase Firestore (`Maintenance Mode`, `Force Update`, `Optional Update`).
- Offline cache resilience and fallback defaults.
- Root stack overlay optional update dialog.
- Bilingual (Arabic/English) support with automatic RTL/LTR detection.
