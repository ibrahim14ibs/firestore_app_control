import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firestore_app_control/firestore_app_control.dart';

class FakeConfigDataSource implements FirestoreConfigDataSource {
  final StreamController<AppConfig> _controller = StreamController<AppConfig>.broadcast();
  AppConfig current = AppConfig.fromMap(null);

  void emit(AppConfig config) {
    current = config;
    _controller.add(config);
  }

  void emitError(Object error) {
    _controller.addError(error);
  }

  @override
  Stream<AppConfig> watchConfig() => _controller.stream;

  @override
  Future<AppConfig> fetchConfig() async => current;

  void dispose() => _controller.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeConfigDataSource fakeDataSource;

  setUp(() {
    fakeDataSource = FakeConfigDataSource();
  });

  tearDown(() {
    fakeDataSource.dispose();
  });

  AppConfig makeConfig({
    bool maintenance = false,
    String minVersion = '1.0.0',
    String latestVersion = '1.0.0',
  }) {
    return AppConfig(
      maintenance: MaintenanceConfig(
        enabled: maintenance,
        titleAr: 'صيانة تجريبية',
        titleEn: 'Test Maintenance',
        messageAr: 'رسالة',
        messageEn: 'Message',
      ),
      android: PlatformConfig(
        minimumVersion: minVersion,
        latestVersion: latestVersion,
        storeUrl: 'https://android.store',
      ),
      ios: PlatformConfig(
        minimumVersion: minVersion,
        latestVersion: latestVersion,
        storeUrl: 'https://ios.store',
      ),
    );
  }

  group('FirestoreAppControl Package Tests', () {
    test('AppVersion parses and compares semantic versions correctly', () {
      expect(AppVersion.parse('1.10.0') > AppVersion.parse('1.9.0'), isTrue);
      expect(AppVersion.parse('2.0.0') > AppVersion.parse('1.9.9'), isTrue);
      expect(AppVersion.parse('1.0.0') == AppVersion.parse('1.0.0'), isTrue);
      expect(AppVersion.parse('1.2') == AppVersion.parse('1.2.0'), isTrue);
      expect(AppVersion.parse('1.0.0-beta') < AppVersion.parse('1.0.0'), isTrue);
    });

    test('AppControlCubit switches between states in realtime', () async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.5.0',
        overrideIsAndroid: true,
        overrideIsIOS: false,
      );

      final states = <AppControlState>[];
      cubit.stream.listen(states.add);

      await cubit.init();

      // Normal state
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '1.5.0'));
      await pumpEventQueue();
      expect(states.last, isA<AppControlNormal>());

      // Maintenance state
      fakeDataSource.emit(makeConfig(maintenance: true));
      await pumpEventQueue();
      expect(states.last, isA<AppControlMaintenance>());

      // Force Update state
      fakeDataSource.emit(makeConfig(minVersion: '2.0.0'));
      await pumpEventQueue();
      expect(states.last, isA<AppControlForceUpdate>());

      // Optional Update state
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await pumpEventQueue();
      expect(states.last, isA<AppControlOptionalUpdate>());

      // Session dismissal
      cubit.dismissOptionalUpdateForSession();
      await pumpEventQueue();
      expect(states.last, isA<AppControlNormal>());

      await cubit.close();
    });

    testWidgets('FirestoreAppControl widget displays custom maintenance view when active',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            maintenanceBuilder: (context, m, onRetry) =>
                const Scaffold(body: Center(child: Text('Custom Maintenance Active'))),
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      // Start with normal
      fakeDataSource.emit(makeConfig(maintenance: false));
      await tester.pumpAndSettle();
      expect(find.text('Normal App Body'), findsOneWidget);

      // Trigger maintenance
      fakeDataSource.emit(makeConfig(maintenance: true));
      await tester.pumpAndSettle();
      expect(find.text('Custom Maintenance Active'), findsOneWidget);
      expect(find.text('Normal App Body'), findsNothing);

      await cubit.close();
    });

    testWidgets('FirestoreAppControl shows optional update dialog when home is used',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      // Trigger Optional Update
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.text('New Version Available'), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets('FirestoreAppControl shows optional update dialog when used in MaterialApp.builder',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();

      // Trigger Optional Update
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.text('New Version Available'), findsOneWidget);

      await cubit.close();
    });

    testWidgets(
        'Optional update overlay survives pushReplacement from SplashPage without disappearing',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      late BuildContext splashContext;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            child: child!,
          ),
          home: Builder(
            builder: (ctx) {
              splashContext = ctx;
              return const Scaffold(body: Center(child: Text('Splash Screen Logo')));
            },
          ),
        ),
      );

      await cubit.init();

      // Trigger Optional Update while on Splash
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      // Assert dialog appeared over Splash
      expect(find.text('New Version Available'), findsOneWidget);
      expect(find.text('Splash Screen Logo'), findsOneWidget);

      // Now Splash completes and calls pushReplacement to Main Navigation Page!
      Navigator.of(splashContext).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Center(child: Text('Main Navigation Page'))),
        ),
      );
      await tester.pumpAndSettle();

      // THE CRITICAL TEST:
      // Dialog MUST STILL BE VISIBLE! It did NOT disappear!
      expect(find.text('New Version Available'), findsOneWidget);
      expect(find.text('Main Navigation Page'), findsOneWidget);
      expect(find.text('Splash Screen Logo'), findsNothing);

      // Dismiss dialog
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      // Dialog is gone, Main Navigation Page remains!
      expect(find.text('New Version Available'), findsNothing);
      expect(find.text('Main Navigation Page'), findsOneWidget);

      await cubit.close();
    });

    testWidgets('Maintenance mode renders as dialog and prevents popping when configured',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            maintenanceDisplayMode: AppControlDisplayMode.dialog,
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(maintenance: true));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultMaintenanceDialog), findsOneWidget);
      // App body is still mounted behind the barrier
      expect(find.text('Normal App Body'), findsOneWidget);

      // Verify PopScope has canPop: false
      final popScopeFinder = find.descendant(
        of: find.byType(FirestoreAppControl),
        matching: find.byType(PopScope),
      );
      expect(popScopeFinder, findsWidgets);
      final popScope = tester.widget<PopScope>(popScopeFinder.first);
      expect(popScope.canPop, isFalse);

      await cubit.close();
    });

    testWidgets('Force update mode renders as dialog and prevents popping when configured',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            forceUpdateDisplayMode: AppControlDisplayMode.dialog,
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(minVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultForceUpdateDialog), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      // Verify PopScope has canPop: false
      final popScopeFinder = find.descendant(
        of: find.byType(FirestoreAppControl),
        matching: find.byType(PopScope),
      );
      expect(popScopeFinder, findsWidgets);
      final popScope = tester.widget<PopScope>(popScopeFinder.first);
      expect(popScope.canPop, isFalse);

      await cubit.close();
    });

    testWidgets('Optional update renders as floating SnackBar when configured and can be dismissed',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            optionalUpdateDisplayMode: OptionalUpdateDisplayMode.snackBar,
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateSnackBar), findsOneWidget);
      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      // Dismiss via close button
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateSnackBar), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets('Optional update renders as full-screen view when configured',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            optionalUpdateDisplayMode: OptionalUpdateDisplayMode.fullScreen,
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateView), findsOneWidget);

      // Dismiss via Later button
      await tester.tap(find.text('Later, Continue to App'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateView), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets('forceUpdateBuilder renders inside dialog overlay when forceUpdateDisplayMode is dialog',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            forceUpdateDisplayMode: AppControlDisplayMode.dialog,
            forceUpdateBuilder: (context, config, version, isOffline, onRetry) =>
                const Card(child: Text('Custom Force Update Dialog Body')),
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(minVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.text('Custom Force Update Dialog Body'), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      // Verify PopScope has canPop: false
      final popScopeFinder = find.descendant(
        of: find.byType(FirestoreAppControl),
        matching: find.byType(PopScope),
      );
      expect(popScopeFinder, findsWidgets);
      final popScope = tester.widget<PopScope>(popScopeFinder.first);
      expect(popScope.canPop, isFalse);

      await cubit.close();
    });

    testWidgets('maintenanceBuilder renders inside dialog overlay when maintenanceDisplayMode is dialog',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            maintenanceDisplayMode: AppControlDisplayMode.dialog,
            maintenanceBuilder: (context, maintenance, onRetry) =>
                const Card(child: Text('Custom Maintenance Dialog Body')),
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(maintenance: true));
      await tester.pumpAndSettle();

      expect(find.text('Custom Maintenance Dialog Body'), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets('optionalUpdateBuilder renders custom widget in overlay and dismisses properly',
        (tester) async {
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FirestoreAppControl(
            cubit: cubit,
            optionalUpdateDisplayMode: OptionalUpdateDisplayMode.dialog,
            optionalUpdateBuilder: (context, config, version, onDismiss) => Container(
              padding: const EdgeInsets.all(16),
              color: Colors.white,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Custom Optional Update UI'),
                  ElevatedButton(
                    onPressed: onDismiss,
                    child: const Text('Dismiss Custom Update'),
                  ),
                ],
              ),
            ),
            child: const Scaffold(body: Center(child: Text('Normal App Body'))),
          ),
        ),
      );

      await cubit.init();

      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.text('Custom Optional Update UI'), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);

      // Dismiss custom dialog
      await tester.tap(find.text('Dismiss Custom Update'));
      await tester.pumpAndSettle();

      expect(find.text('Custom Optional Update UI'), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets(
        'Maintenance route via navigatorKey intercepts back press and layers exit dialog above it',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );
      final backReasons = <AppControlBackReason>[];

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: navigatorKey,
            onBackAttempt: (routeContext, reason) {
              backReasons.add(reason);
              showDialog<void>(
                context: routeContext,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Exit App?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Stay'),
                    ),
                  ],
                ),
              );
            },
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(maintenance: true));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultMaintenanceView), findsOneWidget);
      expect(find.text('Normal App Body'), findsNothing);

      // Simulate Android back button press.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(backReasons, [AppControlBackReason.maintenance]);
      expect(find.text('Exit App?'), findsOneWidget);

      // Exit dialog must be interactive above maintenance screen.
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();

      expect(find.text('Exit App?'), findsNothing);
      expect(find.byType(DefaultMaintenanceView), findsOneWidget);

      // Turning off maintenance removes the control route cleanly.
      fakeDataSource.emit(makeConfig(maintenance: false));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultMaintenanceView), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);

      await cubit.close();
    });

    testWidgets(
        'Force update dialog route via navigatorKey intercepts back press and shows exit dialog above it',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );
      final backReasons = <AppControlBackReason>[];

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: navigatorKey,
            forceUpdateDisplayMode: AppControlDisplayMode.dialog,
            onBackAttempt: (routeContext, reason) {
              backReasons.add(reason);
              showDialog<void>(
                context: routeContext,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Confirm Exit'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              );
            },
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(minVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultForceUpdateDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(backReasons, [AppControlBackReason.forceUpdate]);
      expect(find.text('Confirm Exit'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm Exit'), findsNothing);
      expect(find.byType(DefaultForceUpdateDialog), findsOneWidget);

      await cubit.close();
    });

    testWidgets(
        'Optional update route via navigatorKey dismisses on back press when onBackAttempt is null',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: navigatorKey,
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateDialog), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);
      expect(cubit.state, isA<AppControlNormal>());

      await cubit.close();
    });

    testWidgets(
        'Optional update route via navigatorKey invokes onBackAttempt when callback is provided',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );
      final backReasons = <AppControlBackReason>[];

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: navigatorKey,
            optionalUpdateDisplayMode: OptionalUpdateDisplayMode.fullScreen,
            onBackAttempt: (routeContext, reason) {
              backReasons.add(reason);
              showDialog<void>(
                context: routeContext,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Skip Update?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('Keep Viewing'),
                    ),
                  ],
                ),
              );
            },
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateView), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(backReasons, [AppControlBackReason.optionalUpdate]);
      expect(find.text('Skip Update?'), findsOneWidget);

      await tester.tap(find.text('Keep Viewing'));
      await tester.pumpAndSettle();
      expect(find.byType(DefaultOptionalUpdateView), findsOneWidget);

      // Explicit dismiss still works without triggering onBackAttempt again.
      await tester.tap(find.text('Later, Continue to App'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateView), findsNothing);
      expect(find.text('Normal App Body'), findsOneWidget);
      expect(backReasons.length, 1);

      await cubit.close();
    });

    testWidgets(
        'Optional update SnackBar stays non-blocking even when navigatorKey is provided',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );
      final backReasons = <AppControlBackReason>[];

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: navigatorKey,
            optionalUpdateDisplayMode: OptionalUpdateDisplayMode.snackBar,
            onBackAttempt: (_, reason) => backReasons.add(reason),
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(minVersion: '1.0.0', latestVersion: '2.0.0'));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultOptionalUpdateSnackBar), findsOneWidget);
      expect(find.text('Normal App Body'), findsOneWidget);
      expect(backReasons, isEmpty);

      await cubit.close();
    });

    testWidgets(
        'Falls back to inline overlay if navigatorKey is not attached to MaterialApp',
        (tester) async {
      final unattachedKey = GlobalKey<NavigatorState>();
      final cubit = AppControlCubit(
        dataSource: fakeDataSource,
        overrideVersion: '1.0.0',
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => FirestoreAppControl(
            cubit: cubit,
            navigatorKey: unattachedKey,
            child: child!,
          ),
          home: const Scaffold(body: Center(child: Text('Normal App Body'))),
        ),
      );

      await cubit.init();
      fakeDataSource.emit(makeConfig(maintenance: true));
      await tester.pumpAndSettle();

      expect(find.byType(DefaultMaintenanceView), findsOneWidget);
      expect(find.text('Normal App Body'), findsNothing);

      await cubit.close();
    });
  });
}
