import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vendepro/core/database/app_database.dart';
import 'package:vendepro/core/providers/providers.dart';
import 'package:vendepro/core/sync/sync_service.dart';
import 'package:vendepro/core/widgets/main_scaffold.dart';
import 'package:vendepro/features/auth/login_screen.dart';

class _NoopSyncService implements SyncService {
  @override
  void startListening() {}

  @override
  void dispose() {}

  @override
  Future<bool> isOnline() async => false;

  @override
  Future<void> syncPendingChanges() async {}

  @override
  Future<void> pullFromCloud() async {}

  @override
  Future<void> enqueueChange({
    required String entity,
    required String entityId,
    required String operation,
    required Map<String, dynamic> data,
  }) async {}
}

void main() {
  Widget buildShellApp() {
    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        ShellRoute(
          builder: (context, state, child) => MainScaffold(child: child),
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (_, __) => const Center(child: Text('DashboardBody')),
            ),
            GoRoute(
              path: '/settings',
              builder: (_, __) => const Center(child: Text('SettingsBody')),
            ),
          ],
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        userRoleProvider.overrideWithValue('admin'),
        businessProvider.overrideWith(
          (ref) => Stream.value(
            BusinessesData(
              id: 'biz-1',
              name: 'Mi Negocio Laptop',
              currency: 'DOP',
              currencySymbol: 'RD\$',
              taxRate: 18.0,
              commissionRate: 5.0,
              createdAt: DateTime(2025),
              updatedAt: DateTime(2025),
            ),
          ),
        ),
        lowStockProvider.overrideWith((ref) async => <Product>[]),
        activeSessionProvider.overrideWith((ref) => Stream.value(null)),
        syncServiceProvider.overrideWithValue(_NoopSyncService()),
      ],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  testWidgets('Laptop viewport (1280x560) renders Scrollbar and scrolls to Ajustes without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 560);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildShellApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollbar), findsOneWidget);
    expect(find.text('Cerrar Sesión'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Ajustes'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ajustes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ultra-short window (1024x280) avoids RenderFlex overflow', (tester) async {
    tester.view.physicalSize = const Size(1024, 280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildShellApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollbar), findsOneWidget);
  });

  testWidgets('Small mobile viewport (360x640) renders bottom navigation without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildShellApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Ventas'), findsOneWidget);
  });

  testWidgets('LoginScreen scrolls cleanly on short landscape screen (640x360)', (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Bienvenido a VendePro'), findsOneWidget);
  });
}
