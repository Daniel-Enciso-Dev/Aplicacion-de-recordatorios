import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app_controller.dart';
import 'data/database.dart';
import 'data/repository.dart';
import 'services/desktop_widget.dart';
import 'services/notification_service.dart';
import 'sync/google_auth.dart';
import 'sync/sync_service.dart';
import 'ui/desktop_widget_screen.dart';
import 'ui/home_shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  final repo = Repository(AppDatabase());
  final notifications = NotificationService(repo);
  final sync = SyncService(repo, GoogleAuth.forPlatform(), timeZone: () => notifications.timeZone);
  final controller = AppController(
    repo,
    notifications,
    sync,
    widgetMode: DesktopWidget.supported && args.contains(DesktopWidget.arg),
  );
  await controller.start();
  runApp(RecordatoriosApp(controller: controller));
}

class RecordatoriosApp extends StatelessWidget {
  const RecordatoriosApp({super.key, required this.controller});

  final AppController controller;

  static const _seed = Color(0xFF1E88E5);

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: controller,
      child: Consumer<AppController>(
        builder: (context, app, _) => MaterialApp(
          title: 'Recordatorios',
          debugShowCheckedModeBanner: false,
          navigatorKey: app.navigatorKey,
          themeMode: app.themeMode,
          theme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.light),
          darkTheme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.dark),
          locale: const Locale('es'),
          supportedLocales: const [Locale('es'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: app.widgetMode ? const DesktopWidgetScreen() : const HomeShell(),
        ),
      ),
    );
  }
}
