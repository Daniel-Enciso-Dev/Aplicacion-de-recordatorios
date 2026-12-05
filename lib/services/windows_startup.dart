import 'dart:io';

import 'package:flutter/foundation.dart';

import 'desktop_widget.dart';

/// Hace que la app arranque con Windows con su ventana abierta (o solo con el
/// widget de escritorio en la esquina); al cerrarla queda en la bandeja y la
/// sincronización sigue corriendo. Usa la clave Run del usuario (no pide
/// permisos de administrador).
class WindowsStartup {
  static const _key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _value = 'Recordatorios';

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static String _command({required bool widget}) =>
      '"${Platform.resolvedExecutable}"${widget ? ' ${DesktopWidget.arg}' : ''}';

  static Future<bool> isEnabled() async {
    if (!supported) return false;
    final r = await Process.run('reg', ['query', _key, '/v', _value]);
    return r.exitCode == 0 && r.stdout.toString().contains(Platform.resolvedExecutable);
  }

  static Future<void> setEnabled(bool enabled, {bool widget = false}) async {
    if (!supported) return;
    if (enabled) {
      await Process.run('reg', ['add', _key, '/v', _value, '/t', 'REG_SZ', '/d', _command(widget: widget), '/f']);
    } else {
      await Process.run('reg', ['delete', _key, '/v', _value, '/f']);
    }
  }
}
