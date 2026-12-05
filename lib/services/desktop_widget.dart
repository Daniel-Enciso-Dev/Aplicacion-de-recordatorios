import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Widget de escritorio en Windows: la misma ventana de la app se vuelve una
/// ventanita sin marco en la esquina superior derecha, fuera de la barra de
/// tareas, con los pendientes de hoy. El código nativo está en
/// windows/runner/flutter_window.cpp (canal "recordatorios/ventana").
class DesktopWidget {
  static const _channel = MethodChannel('recordatorios/ventana');

  /// Argumento con el que Windows abre la app directo en modo widget.
  static const arg = '--widget';

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// El código nativo avisa cuando cambia de modo (por ejemplo desde el
  /// menú del ícono de la bandeja).
  static void onModeChanged(void Function(bool widget) listener) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'modo') listener(call.arguments == 'widget');
    });
  }

  static Future<void> show() => _call('widget');

  static Future<void> openApp() => _call('normal');

  /// Esconde el widget; la app sigue en la bandeja.
  static Future<void> hide() => _call('ocultar');

  static Future<void> setAlwaysOnTop(bool value) => _call('encima', value);

  /// Empieza a mover la ventana con el mouse (no tiene barra de título).
  static Future<void> startDragging() => _call('arrastrar');

  static Future<void> _call(String method, [Object? args]) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Pruebas o una compilación sin el runner nuevo: no hay nada que mover.
    }
  }
}
