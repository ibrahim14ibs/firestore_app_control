import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import '../controller/app_control_cubit.dart';
import '../controller/app_control_state.dart';
import '../data/firestore_config_data_source.dart';
import '../models/app_config.dart';
import '../ui/default_force_update_dialog.dart';
import '../ui/default_force_update_view.dart';
import '../ui/default_maintenance_dialog.dart';
import '../ui/default_maintenance_view.dart';
import '../ui/default_optional_update_dialog.dart';
import '../ui/default_optional_update_snackbar.dart';
import '../ui/default_optional_update_view.dart';
import '../utils/app_control_logger.dart';
import '../utils/app_store_launcher.dart';

/// Display mode for blocking application states (maintenance mode and force update).
enum AppControlDisplayMode {
  /// Displays as a full-screen blocking view replacing the application view.
  fullScreen,

  /// Displays as a non-dismissible modal dialog overlaid on top of the application view.
  dialog,
}

/// Display mode for optional updates.
enum OptionalUpdateDisplayMode {
  /// Displays as a modal dialog overlaid on top of the application view.
  dialog,

  /// Displays as a floating SnackBar banner overlaid at the bottom of the screen.
  snackBar,

  /// Displays as a full-screen view with a skip/continue action.
  fullScreen,
}

/// Reason why a back navigation attempt occurred while a control UI was active.
enum AppControlBackReason {
  /// Back navigation was attempted while maintenance mode is active.
  maintenance,

  /// Back navigation was attempted while force update is active.
  forceUpdate,

  /// Back navigation was attempted while an optional update prompt is active.
  optionalUpdate,
}

/// Callback invoked when the user attempts to navigate back while a control UI is active.
typedef AppControlBackAttemptCallback = void Function(
  BuildContext context,
  AppControlBackReason reason,
);

typedef MaintenanceWidgetBuilder = Widget Function(
  BuildContext context,
  MaintenanceConfig maintenance,
  VoidCallback onRetry,
);

typedef ForceUpdateWidgetBuilder = Widget Function(
  BuildContext context,
  PlatformConfig platformConfig,
  String currentVersion,
  bool isOffline,
  VoidCallback onRetry,
);

typedef OptionalUpdateWidgetBuilder = Widget Function(
  BuildContext context,
  PlatformConfig platformConfig,
  String currentVersion,
  VoidCallback onDismiss,
);

/// Deprecated: Use [OptionalUpdateWidgetBuilder] instead.
@Deprecated('Use OptionalUpdateWidgetBuilder instead.')
typedef OptionalUpdateDialogBuilder = OptionalUpdateWidgetBuilder;

/// Root widget for plug-and-play remote application control.
///
/// Wraps the application to provide real-time maintenance mode blocking,
/// forced updates, and root stack overlay optional update dialogs powered by
/// Firebase Firestore.
class FirestoreAppControl extends StatefulWidget {
  /// The primary application widget tree.
  ///
  /// Displayed during normal application operation and underneath the optional
  /// update overlay.
  final Widget child;

  /// The Firestore document path where configuration is stored.
  ///
  /// Defaults to `'app_config/global'`.
  final String documentPath;

  /// Custom [FirebaseFirestore] instance to use.
  ///
  /// If `null`, [FirebaseFirestore.instance] is used.
  final FirebaseFirestore? firestore;

  /// Primary theme color applied to default maintenance and update screens.
  ///
  /// If `null`, falls back to `Theme.of(context).colorScheme.primary`.
  final Color? primaryColor;

  /// Custom widget builder for maintenance mode.
  ///
  /// If provided, completely replaces the default maintenance screen.
  final MaintenanceWidgetBuilder? maintenanceBuilder;

  /// Custom widget builder for force update mode.
  ///
  /// If provided, completely replaces the default force update screen.
  final ForceUpdateWidgetBuilder? forceUpdateBuilder;

  /// Custom widget builder for optional updates.
  ///
  /// If provided, replaces the default optional update UI and is rendered
  /// according to [optionalUpdateDisplayMode].
  final OptionalUpdateWidgetBuilder? optionalUpdateBuilder;

  /// Optional pre-configured [AppControlCubit] instance.
  ///
  /// Useful for dependency injection (e.g. `get_it`) or unit testing with mocks.
  final AppControlCubit? cubit;

  /// Navigator key used to push maintenance and update UI as routes inside
  /// the application's [Navigator] instead of a parent overlay [Stack].
  ///
  /// Pass the same [GlobalKey<NavigatorState>] attached to your [MaterialApp]
  /// (or router) so control routes integrate properly with [PopScope],
  /// predictive back, and app-level dialogs shown from [onBackAttempt].
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Optional callback invoked when the user attempts to navigate back while
  /// maintenance mode, force update, or optional update UI is active.
  ///
  /// When [navigatorKey] is configured, the provided [BuildContext] belongs to
  /// the active control route inside the [Navigator], allowing you to call
  /// `showDialog(context: context, ...)` directly above the control UI.
  ///
  /// For optional updates, when [onBackAttempt] is `null`, pressing back
  /// dismisses the optional update prompt as usual.
  final AppControlBackAttemptCallback? onBackAttempt;

  /// Overrides the detected app version for testing purposes.
  ///
  /// When set, bypasses `PackageInfo.fromPlatform()`.
  final String? overrideVersion;

  /// Optional delay duration before displaying the optional update overlay.
  ///
  /// Defaults to `null` (shows immediately when detected).
  final Duration? optionalUpdateDelay;

  /// Whether to automatically display the optional update dialog when detected.
  ///
  /// Defaults to `true`. When set to `false`, call
  /// [FirestoreAppControl.showOptionalUpdateDialog] manually in your screen.
  final bool autoShowOptionalUpdate;

  /// Display mode for maintenance mode (both default and custom [maintenanceBuilder]).
  ///
  /// Defaults to [AppControlDisplayMode.fullScreen].
  final AppControlDisplayMode maintenanceDisplayMode;

  /// Display mode for force update (both default and custom [forceUpdateBuilder]).
  ///
  /// Defaults to [AppControlDisplayMode.fullScreen].
  final AppControlDisplayMode forceUpdateDisplayMode;

  /// Display mode for optional updates (both default and custom [optionalUpdateBuilder]).
  ///
  /// Defaults to [OptionalUpdateDisplayMode.dialog].
  final OptionalUpdateDisplayMode optionalUpdateDisplayMode;

  /// Whether to enable diagnostic runtime logs in the console.
  ///
  /// If `null`, falls back to [AppControlLogger.enableLogging].
  final bool? enableLogging;

  /// Optional custom log handler callback for intercepting logs (e.g. Sentry, Crashlytics).
  final AppControlLogHandler? logHandler;

  const FirestoreAppControl({
    super.key,
    required this.child,
    this.documentPath = 'app_config/global',
    this.firestore,
    this.primaryColor,
    this.maintenanceBuilder,
    this.forceUpdateBuilder,
    this.optionalUpdateBuilder,
    this.cubit,
    this.navigatorKey,
    this.onBackAttempt,
    this.overrideVersion,
    this.optionalUpdateDelay,
    this.autoShowOptionalUpdate = true,
    this.maintenanceDisplayMode = AppControlDisplayMode.fullScreen,
    this.forceUpdateDisplayMode = AppControlDisplayMode.fullScreen,
    this.optionalUpdateDisplayMode = OptionalUpdateDisplayMode.dialog,
    this.enableLogging,
    this.logHandler,
  });

  /// Manually triggers display of the optional update overlay if an update is available.
  ///
  /// Useful when [autoShowOptionalUpdate] is `false` to display the update on a
  /// specific screen (e.g. `HomePage` after splash navigation).
  static void showOptionalUpdateDialog(BuildContext context) {
    final state = context.findAncestorStateOfType<_FirestoreAppControlState>();
    if (state != null) {
      state._showOverlayManually();
    }
  }

  /// Validates and opens [storeUrl] externally using [AppStoreLauncher.open].
  ///
  /// Returns `true` if the URL was launched successfully, or `false` if it was
  /// empty, invalid, or launching failed. Useful inside custom
  /// `forceUpdateBuilder` and `optionalUpdateBuilder` widgets.
  static Future<bool> openStore(
    String storeUrl, {
    LaunchMode mode = LaunchMode.externalApplication,
  }) =>
      AppStoreLauncher.open(storeUrl, mode: mode);

  @override
  State<FirestoreAppControl> createState() => _FirestoreAppControlState();
}

enum _ActiveControlRouteKind {
  maintenanceFullScreen,
  maintenanceDialog,
  forceUpdateFullScreen,
  forceUpdateDialog,
  optionalUpdateFullScreen,
  optionalUpdateDialog,
}

class _FirestoreAppControlState extends State<FirestoreAppControl> {
  late final AppControlCubit _cubit;
  late final bool _internalCubit;
  late final AppControlLogContext _logger;
  final ValueNotifier<int> _routeRevision = ValueNotifier<int>(0);

  bool _isOverlayVisible = false;
  Timer? _delayTimer;
  Route<void>? _activeRoute;
  _ActiveControlRouteKind? _activeRouteKind;
  OverlayEntry? _snackBarOverlayEntry;
  bool _routeSyncScheduled = false;
  bool _navigatorUnavailableFallback = false;
  bool _loggedMissingNavigatorWarning = false;

  @override
  void initState() {
    super.initState();
    _logger = AppControlLogContext(
      enableLogging: widget.enableLogging,
      logHandler: widget.logHandler,
    );
    _logger.info('FirestoreAppControl initialized.');
    if (widget.cubit != null) {
      _cubit = widget.cubit!;
      _internalCubit = false;
    } else {
      final dataSource = FirestoreConfigDataSourceImpl(
        firestore: widget.firestore,
        documentPath: widget.documentPath,
        enableLogging: widget.enableLogging,
        logHandler: widget.logHandler,
      );
      _cubit = AppControlCubit(
        dataSource: dataSource,
        overrideVersion: widget.overrideVersion,
        enableLogging: widget.enableLogging,
        logHandler: widget.logHandler,
      );
      _internalCubit = true;
      _cubit.init();
    }

    _checkInitialOptionalUpdate();
    _scheduleRouteSync();
  }

  @override
  void didUpdateWidget(covariant FirestoreAppControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigatorKey != widget.navigatorKey) {
      _loggedMissingNavigatorWarning = false;
      _navigatorUnavailableFallback = false;
      _removeActiveRoute();
      _removeSnackBarOverlayEntry();
    }
    if (_activeRoute != null || _snackBarOverlayEntry != null) {
      _routeRevision.value++;
    }
    _scheduleRouteSync();
  }

  void _checkInitialOptionalUpdate() {
    final state = _cubit.state;
    if (state is AppControlOptionalUpdate && !state.dismissedInSession) {
      _scheduleOverlay(state);
    }
  }

  void _scheduleOverlay(AppControlOptionalUpdate state) {
    if (!widget.autoShowOptionalUpdate) {
      _logger.debug('autoShowOptionalUpdate is false. Optional update overlay will not be scheduled automatically.');
      return;
    }
    _delayTimer?.cancel();

    if (widget.optionalUpdateDelay != null &&
        widget.optionalUpdateDelay! > Duration.zero) {
      _logger.info('Scheduling optional update overlay to appear in ${widget.optionalUpdateDelay}.');
      _delayTimer = Timer(widget.optionalUpdateDelay!, () {
        if (mounted) {
          _logger.info('Delay timer elapsed. Displaying optional update overlay (${widget.optionalUpdateDisplayMode}).');
          setState(() => _isOverlayVisible = true);
          _scheduleRouteSync();
        }
      });
    } else {
      _logger.info('Displaying optional update overlay immediately (${widget.optionalUpdateDisplayMode}).');
      _isOverlayVisible = true;
      _scheduleRouteSync();
    }
  }

  void _dismissOverlay() {
    if (!_isOverlayVisible &&
        !_isOptionalUpdateRouteActive &&
        _snackBarOverlayEntry == null) {
      return;
    }
    _logger.info('Dismissing optional update overlay.');
    _delayTimer?.cancel();
    if (_isOptionalUpdateRouteActive) {
      _removeActiveRoute();
    }
    _removeSnackBarOverlayEntry();
    if (mounted && _isOverlayVisible) {
      setState(() => _isOverlayVisible = false);
    } else {
      _isOverlayVisible = false;
    }
    _cubit.dismissOptionalUpdateForSession();
  }

  bool get _isOptionalUpdateRouteActive =>
      _activeRoute != null &&
      (_activeRouteKind == _ActiveControlRouteKind.optionalUpdateDialog ||
          _activeRouteKind == _ActiveControlRouteKind.optionalUpdateFullScreen);

  void _showOverlayManually() {
    _logger.info('showOptionalUpdateDialog() triggered manually.');
    final state = _cubit.state;
    if (state is AppControlOptionalUpdate && !state.dismissedInSession) {
      setState(() => _isOverlayVisible = true);
      _scheduleRouteSync();
    } else {
      _logger.info('Manual optional update dialog requested, but state is not AppControlOptionalUpdate: $state');
    }
  }

  bool get _shouldUseNavigatorRoutes =>
      widget.navigatorKey != null && !_navigatorUnavailableFallback;

  _ActiveControlRouteKind? _desiredRouteKindForState(AppControlState state) {
    if (widget.navigatorKey == null) {
      return null;
    }
    return switch (state) {
      AppControlMaintenance() =>
        widget.maintenanceDisplayMode == AppControlDisplayMode.dialog
            ? _ActiveControlRouteKind.maintenanceDialog
            : _ActiveControlRouteKind.maintenanceFullScreen,
      AppControlForceUpdate() =>
        widget.forceUpdateDisplayMode == AppControlDisplayMode.dialog
            ? _ActiveControlRouteKind.forceUpdateDialog
            : _ActiveControlRouteKind.forceUpdateFullScreen,
      AppControlOptionalUpdate(:final dismissedInSession)
          when _isOverlayVisible && !dismissedInSession =>
        switch (widget.optionalUpdateDisplayMode) {
          OptionalUpdateDisplayMode.dialog =>
            _ActiveControlRouteKind.optionalUpdateDialog,
          OptionalUpdateDisplayMode.fullScreen =>
            _ActiveControlRouteKind.optionalUpdateFullScreen,
          OptionalUpdateDisplayMode.snackBar => null,
        },
      _ => null,
    };
  }

  void _scheduleRouteSync() {
    if (_routeSyncScheduled) {
      return;
    }
    _routeSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeSyncScheduled = false;
      if (!mounted) {
        return;
      }
      _syncNavigatorRoute();
    });
  }

  bool _shouldShowNavigatorSnackBar(AppControlState state) {
    return widget.navigatorKey != null &&
        state is AppControlOptionalUpdate &&
        _isOverlayVisible &&
        !state.dismissedInSession &&
        widget.optionalUpdateDisplayMode == OptionalUpdateDisplayMode.snackBar;
  }

  void _syncNavigatorRoute() {
    final currentState = _cubit.state;
    final desiredKind = _desiredRouteKindForState(currentState);
    final desiredSnackBar = _shouldShowNavigatorSnackBar(currentState);

    if (desiredKind == null) {
      _removeActiveRoute();
    }
    if (!desiredSnackBar) {
      _removeSnackBarOverlayEntry();
    }
    if (desiredKind == null && !desiredSnackBar) {
      return;
    }

    final navigator = widget.navigatorKey?.currentState;
    if (navigator == null || !navigator.mounted) {
      if (!_loggedMissingNavigatorWarning) {
        _loggedMissingNavigatorWarning = true;
        _logger.warning(
          'navigatorKey was provided to FirestoreAppControl, but navigatorKey.currentState is null. '
          'Ensure the same GlobalKey<NavigatorState> is passed to MaterialApp/Router. '
          'Falling back to inline overlay rendering.',
        );
      }
      if (!_navigatorUnavailableFallback && mounted) {
        setState(() => _navigatorUnavailableFallback = true);
      }
      return;
    }

    _loggedMissingNavigatorWarning = false;
    if (_navigatorUnavailableFallback && mounted) {
      setState(() => _navigatorUnavailableFallback = false);
    }

    if (desiredSnackBar) {
      final overlay = navigator.overlay;
      if (overlay != null && overlay.mounted && _snackBarOverlayEntry == null) {
        final entry = OverlayEntry(
          builder: (_) => BlocProvider.value(
            value: _cubit,
            child: ValueListenableBuilder<int>(
              valueListenable: _routeRevision,
              builder: (context, _, _) {
                return BlocBuilder<AppControlCubit, AppControlState>(
                  bloc: _cubit,
                  builder: (context, state) {
                    if (state is AppControlOptionalUpdate &&
                        _isOverlayVisible &&
                        !state.dismissedInSession) {
                      return Stack(
                        children: [
                          _buildOptionalUpdateSnackBarOverlay(context, state),
                        ],
                      );
                    }
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
        );
        _snackBarOverlayEntry = entry;
        overlay.insert(entry);
      }
    }

    if (desiredKind == null) {
      return;
    }

    if (_activeRoute != null &&
        _activeRoute!.isActive &&
        _activeRouteKind == desiredKind) {
      return;
    }

    _removeActiveRoute();

    final route = _createRouteForKind(desiredKind);
    _activeRoute = route;
    _activeRouteKind = desiredKind;
    _logger.debug('Pushing Navigator route for $desiredKind.');
    navigator.push(route);

    route.popped.then((_) {
      if (!mounted || !identical(_activeRoute, route)) {
        return;
      }
      final poppedKind = _activeRouteKind;
      _activeRoute = null;
      _activeRouteKind = null;
      if (poppedKind == _ActiveControlRouteKind.optionalUpdateDialog ||
          poppedKind == _ActiveControlRouteKind.optionalUpdateFullScreen) {
        _dismissOverlay();
      }
    });
  }

  void _disposeOverlayEntry(OverlayEntry entry) {
    entry.remove();
    entry.dispose();
  }

  void _removeSnackBarOverlayEntry() {
    final entry = _snackBarOverlayEntry;
    if (entry == null) {
      return;
    }
    _snackBarOverlayEntry = null;
    _disposeOverlayEntry(entry);
  }

  void _removeActiveRoute() {
    final route = _activeRoute;
    if (route == null) {
      return;
    }
    _activeRoute = null;
    _activeRouteKind = null;
    final navigator = route.navigator;
    if (route.isActive && navigator != null && navigator.mounted) {
      _logger.debug('Removing active control route (${route.settings.name}).');
      navigator.removeRoute(route);
    }
  }

  String _routeNameForKind(_ActiveControlRouteKind kind) {
    return switch (kind) {
      _ActiveControlRouteKind.maintenanceFullScreen ||
      _ActiveControlRouteKind.maintenanceDialog =>
        '/firestore_app_control/maintenance',
      _ActiveControlRouteKind.forceUpdateFullScreen ||
      _ActiveControlRouteKind.forceUpdateDialog =>
        '/firestore_app_control/force_update',
      _ActiveControlRouteKind.optionalUpdateFullScreen ||
      _ActiveControlRouteKind.optionalUpdateDialog =>
        '/firestore_app_control/optional_update',
    };
  }

  Route<void> _createRouteForKind(_ActiveControlRouteKind kind) {
    final settings = RouteSettings(name: _routeNameForKind(kind));
    final isDialog = switch (kind) {
      _ActiveControlRouteKind.maintenanceDialog ||
      _ActiveControlRouteKind.forceUpdateDialog ||
      _ActiveControlRouteKind.optionalUpdateDialog =>
        true,
      _ActiveControlRouteKind.maintenanceFullScreen ||
      _ActiveControlRouteKind.forceUpdateFullScreen ||
      _ActiveControlRouteKind.optionalUpdateFullScreen =>
        false,
    };

    if (isDialog) {
      return RawDialogRoute<void>(
        settings: settings,
        barrierColor: Colors.black54,
        barrierDismissible:
            kind == _ActiveControlRouteKind.optionalUpdateDialog &&
                widget.onBackAttempt == null,
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => _buildManagedRouteRoot(kind),
      );
    }

    return PageRouteBuilder<void>(
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => _buildManagedRouteRoot(kind),
    );
  }

  Widget _buildManagedRouteRoot(_ActiveControlRouteKind kind) {
    return BlocProvider.value(
      value: _cubit,
      child: ValueListenableBuilder<int>(
        valueListenable: _routeRevision,
        builder: (context, _, _) {
          return BlocBuilder<AppControlCubit, AppControlState>(
            bloc: _cubit,
            builder: (context, state) {
              return switch (kind) {
                _ActiveControlRouteKind.maintenanceFullScreen =>
                  state is AppControlMaintenance
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.maintenance,
                          canPop: false,
                          builder: (routeContext) => _buildMaintenanceBody(
                            routeContext,
                            state.maintenance,
                          ),
                        )
                      : const SizedBox.shrink(),
                _ActiveControlRouteKind.maintenanceDialog =>
                  state is AppControlMaintenance
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.maintenance,
                          canPop: false,
                          builder: (routeContext) => _buildDialogContainer(
                            _buildMaintenanceDialogBody(
                              routeContext,
                              state.maintenance,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                _ActiveControlRouteKind.forceUpdateFullScreen =>
                  state is AppControlForceUpdate
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.forceUpdate,
                          canPop: false,
                          builder: (routeContext) => _buildForceUpdateBody(
                            routeContext,
                            state.platformConfig,
                            state.currentVersion,
                            state.isOffline,
                          ),
                        )
                      : const SizedBox.shrink(),
                _ActiveControlRouteKind.forceUpdateDialog =>
                  state is AppControlForceUpdate
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.forceUpdate,
                          canPop: false,
                          builder: (routeContext) => _buildDialogContainer(
                            _buildForceUpdateDialogBody(
                              routeContext,
                              state.platformConfig,
                              state.currentVersion,
                              state.isOffline,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                _ActiveControlRouteKind.optionalUpdateFullScreen =>
                  state is AppControlOptionalUpdate
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.optionalUpdate,
                          canPop: widget.onBackAttempt == null,
                          builder: (routeContext) => _buildOptionalUpdateView(
                            routeContext,
                            state.platformConfig,
                            state.currentVersion,
                          ),
                        )
                      : const SizedBox.shrink(),
                _ActiveControlRouteKind.optionalUpdateDialog =>
                  state is AppControlOptionalUpdate
                      ? _wrapRouteBackScope(
                          reason: AppControlBackReason.optionalUpdate,
                          canPop: widget.onBackAttempt == null,
                          builder: (routeContext) {
                            final dialog = _buildDialogContainer(
                              _buildOptionalUpdateDialogBody(
                                routeContext,
                                state.platformConfig,
                                state.currentVersion,
                              ),
                            );
                            if (widget.onBackAttempt == null) {
                              return dialog;
                            }
                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    onTap: _dismissOverlay,
                                  ),
                                ),
                                dialog,
                              ],
                            );
                          },
                        )
                      : const SizedBox.shrink(),
              };
            },
          );
        },
      ),
    );
  }

  Widget _wrapRouteBackScope({
    required AppControlBackReason reason,
    required bool canPop,
    required WidgetBuilder builder,
    VoidCallback? fallbackDismissOnBack,
  }) {
    return Builder(
      builder: (scopedContext) {
        return PopScope<dynamic>(
          canPop: canPop,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) {
              return;
            }
            if (widget.onBackAttempt != null) {
              _logger.debug('Back navigation attempt intercepted ($reason).');
              widget.onBackAttempt!.call(scopedContext, reason);
            } else {
              fallbackDismissOnBack?.call();
            }
          },
          child: builder(scopedContext),
        );
      },
    );
  }

  Widget _buildDialogContainer(Widget dialogChild) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: dialogChild,
      ),
    );
  }

  Widget _buildInlineDialogOverlay({
    required Widget baseChild,
    required Widget dialogChild,
    VoidCallback? onBarrierTap,
  }) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        baseChild,
        Positioned.fill(
          child: Material(
            color: Colors.black54,
            type: MaterialType.canvas,
            child: Stack(
              children: [
                if (onBarrierTap != null)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onBarrierTap,
                    ),
                  ),
                _buildDialogContainer(dialogChild),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMaintenanceBody(
    BuildContext context,
    MaintenanceConfig maintenance,
  ) {
    return widget.maintenanceBuilder != null
        ? widget.maintenanceBuilder!(
            context,
            maintenance,
            () => _cubit.checkConfig(),
          )
        : DefaultMaintenanceView(
            maintenance: maintenance,
            onRetry: () => _cubit.checkConfig(),
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildMaintenanceDialogBody(
    BuildContext context,
    MaintenanceConfig maintenance,
  ) {
    return widget.maintenanceBuilder != null
        ? widget.maintenanceBuilder!(
            context,
            maintenance,
            () => _cubit.checkConfig(),
          )
        : DefaultMaintenanceDialog(
            maintenance: maintenance,
            onRetry: () => _cubit.checkConfig(),
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildForceUpdateBody(
    BuildContext context,
    PlatformConfig platformConfig,
    String currentVersion,
    bool isOffline,
  ) {
    return widget.forceUpdateBuilder != null
        ? widget.forceUpdateBuilder!(
            context,
            platformConfig,
            currentVersion,
            isOffline,
            () => _cubit.checkConfig(),
          )
        : DefaultForceUpdateView(
            platformConfig: platformConfig,
            currentVersion: currentVersion,
            isOffline: isOffline,
            onRetry: () => _cubit.checkConfig(),
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildForceUpdateDialogBody(
    BuildContext context,
    PlatformConfig platformConfig,
    String currentVersion,
    bool isOffline,
  ) {
    return widget.forceUpdateBuilder != null
        ? widget.forceUpdateBuilder!(
            context,
            platformConfig,
            currentVersion,
            isOffline,
            () => _cubit.checkConfig(),
          )
        : DefaultForceUpdateDialog(
            platformConfig: platformConfig,
            currentVersion: currentVersion,
            isOffline: isOffline,
            onRetry: () => _cubit.checkConfig(),
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildOptionalUpdateDialogBody(
    BuildContext context,
    PlatformConfig platformConfig,
    String currentVersion,
  ) {
    return widget.optionalUpdateBuilder != null
        ? widget.optionalUpdateBuilder!(
            context,
            platformConfig,
            currentVersion,
            _dismissOverlay,
          )
        : DefaultOptionalUpdateDialog(
            platformConfig: platformConfig,
            currentVersion: currentVersion,
            onDismiss: _dismissOverlay,
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildOptionalUpdateView(
    BuildContext context,
    PlatformConfig platformConfig,
    String currentVersion,
  ) {
    return widget.optionalUpdateBuilder != null
        ? widget.optionalUpdateBuilder!(
            context,
            platformConfig,
            currentVersion,
            _dismissOverlay,
          )
        : DefaultOptionalUpdateView(
            platformConfig: platformConfig,
            currentVersion: currentVersion,
            onDismiss: _dismissOverlay,
            primaryColor: widget.primaryColor,
          );
  }

  Widget _buildOptionalUpdateSnackBarOverlay(
    BuildContext context,
    AppControlOptionalUpdate state,
  ) {
    final customWidget = widget.optionalUpdateBuilder != null
        ? widget.optionalUpdateBuilder!(
            context,
            state.platformConfig,
            state.currentVersion,
            _dismissOverlay,
          )
        : null;

    return Positioned(
      left: 16,
      right: 16,
      bottom: 24,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: customWidget ??
                DefaultOptionalUpdateSnackBar(
                  platformConfig: state.platformConfig,
                  currentVersion: state.currentVersion,
                  onDismiss: _dismissOverlay,
                  primaryColor: widget.primaryColor,
                ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _logger.info('Disposing FirestoreAppControl widget.');
    _delayTimer?.cancel();
    _routeRevision.dispose();
    final orphanRoute = _activeRoute;
    _activeRoute = null;
    _activeRouteKind = null;
    final orphanSnackBarEntry = _snackBarOverlayEntry;
    _snackBarOverlayEntry = null;
    if (orphanRoute != null || orphanSnackBarEntry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (orphanSnackBarEntry != null) {
          _disposeOverlayEntry(orphanSnackBarEntry);
        }
        final navigator = orphanRoute?.navigator;
        if (orphanRoute != null &&
            orphanRoute.isActive &&
            navigator != null &&
            navigator.mounted) {
          navigator.removeRoute(orphanRoute);
        }
      });
    }
    if (_internalCubit) {
      _cubit.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content = BlocProvider.value(
      value: _cubit,
      child: BlocConsumer<AppControlCubit, AppControlState>(
        listener: (context, state) {
          if (state is AppControlOptionalUpdate && !state.dismissedInSession) {
            _scheduleOverlay(state);
          }
          _scheduleRouteSync();
        },
        builder: (context, state) {
          final showOverlay = _isOverlayVisible &&
              state is AppControlOptionalUpdate &&
              !state.dismissedInSession;

          if (_shouldUseNavigatorRoutes) {
            return widget.child;
          }

          Widget? overlayWidget;
          if (showOverlay) {
            final optionalState = state;
            switch (widget.optionalUpdateDisplayMode) {
              case OptionalUpdateDisplayMode.dialog:
                overlayWidget = Positioned.fill(
                  child: _wrapRouteBackScope(
                    reason: AppControlBackReason.optionalUpdate,
                    canPop: false,
                    fallbackDismissOnBack: _dismissOverlay,
                    builder: (scopedContext) => Material(
                      color: Colors.black54,
                      type: MaterialType.canvas,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _dismissOverlay,
                            ),
                          ),
                          _buildDialogContainer(
                            _buildOptionalUpdateDialogBody(
                              scopedContext,
                              optionalState.platformConfig,
                              optionalState.currentVersion,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              case OptionalUpdateDisplayMode.snackBar:
                overlayWidget =
                    _buildOptionalUpdateSnackBarOverlay(context, optionalState);
              case OptionalUpdateDisplayMode.fullScreen:
                overlayWidget = Positioned.fill(
                  child: _wrapRouteBackScope(
                    reason: AppControlBackReason.optionalUpdate,
                    canPop: false,
                    fallbackDismissOnBack: _dismissOverlay,
                    builder: (scopedContext) => _buildOptionalUpdateView(
                      scopedContext,
                      optionalState.platformConfig,
                      optionalState.currentVersion,
                    ),
                  ),
                );
            }
          }

          final effectiveChild = Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              if (overlayWidget != null) overlayWidget,
            ],
          );

          return switch (state) {
            AppControlMaintenance(:final maintenance) => _wrapRouteBackScope(
                reason: AppControlBackReason.maintenance,
                canPop: false,
                builder: (scopedContext) =>
                    widget.maintenanceDisplayMode ==
                            AppControlDisplayMode.dialog
                        ? _buildInlineDialogOverlay(
                            baseChild: widget.child,
                            dialogChild: _buildMaintenanceDialogBody(
                              scopedContext,
                              maintenance,
                            ),
                          )
                        : _buildMaintenanceBody(scopedContext, maintenance),
              ),
            AppControlForceUpdate(
              :final platformConfig,
              :final currentVersion,
              :final isOffline,
            ) =>
              _wrapRouteBackScope(
                reason: AppControlBackReason.forceUpdate,
                canPop: false,
                builder: (scopedContext) =>
                    widget.forceUpdateDisplayMode ==
                            AppControlDisplayMode.dialog
                        ? _buildInlineDialogOverlay(
                            baseChild: widget.child,
                            dialogChild: _buildForceUpdateDialogBody(
                              scopedContext,
                              platformConfig,
                              currentVersion,
                              isOffline,
                            ),
                          )
                        : _buildForceUpdateBody(
                            scopedContext,
                            platformConfig,
                            currentVersion,
                            isOffline,
                          ),
              ),
            _ => effectiveChild,
          };
        },
      ),
    );

    if (Directionality.maybeOf(context) == null) {
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: content,
      );
    }

    return content;
  }
}
