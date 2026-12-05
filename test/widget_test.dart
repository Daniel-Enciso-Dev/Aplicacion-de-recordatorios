import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:recordatorios/app_controller.dart';
import 'package:recordatorios/main.dart';
import 'package:recordatorios/sync/sync_service.dart';

import 'helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Future<(AppController, Future<void> Function())> startApp(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    bool widgetMode = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    final db = memoryDb();
    final repo = repoAt(db, DateTime(2026, 11, 21, 12));
    final controller = AppController(
      repo,
      FakeNotificationService(repo),
      SyncService(repo, FakeAuth()),
      widgetMode: widgetMode,
    );
    await tester.runAsync(controller.start);
    await tester.pumpWidget(RecordatoriosApp(controller: controller));
    await tester.pumpAndSettle();
    Future<void> stop() async {
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      await tester.runAsync(db.close);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }

    return (controller, stop);
  }

  testWidgets('crear un recordatorio desde "Nuevo" y verlo en Hoy', (tester) async {
    final (_, stop) = await startApp(tester);
    expect(find.text('Nada pendiente para hoy ni mañana'), findsOneWidget);

    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Título'), 'Comprar leche');
    await tester.tap(find.text('Guardar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(find.text('Comprar leche'), findsOneWidget);
    expect(find.text('Hoy (1)'), findsOneWidget);
    expect(find.text('Hoy, 13:00'), findsOneWidget);
    await stop();
  });

  testWidgets('sin título no se guarda', (tester) async {
    final (_, stop) = await startApp(tester);
    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(find.text('Escribe un título.'), findsOneWidget);
    await stop();
  });

  testWidgets('en pantalla ancha usa barra lateral y listas lado a lado', (tester) async {
    final (_, stop) = await startApp(tester, size: const Size(1200, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
    await tester.tap(find.text('Listas').first);
    await tester.pumpAndSettle();
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Mostrar completados'), findsOneWidget);
    await stop();
  });

  testWidgets('widget de escritorio: muestra los pendientes y abre la app completa', (tester) async {
    final (app, stop) = await startApp(tester, size: const Size(360, 520), widgetMode: true);
    expect(find.text('Nada pendiente para hoy ni mañana'), findsOneWidget);
    expect(find.text('Nuevo'), findsNothing);
    expect(find.byTooltip('Mostrar siempre encima'), findsOneWidget);

    await tester.runAsync(() => app.repo.createReminder(title: 'Pagar luz', dueAt: DateTime(2026, 11, 21, 18)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Pagar luz'), findsOneWidget);

    await tester.tap(find.byTooltip('Abrir la app'));
    await tester.pumpAndSettle();
    expect(app.widgetMode, isFalse);
    expect(find.text('Nuevo'), findsOneWidget);
    await stop();
  });
}
