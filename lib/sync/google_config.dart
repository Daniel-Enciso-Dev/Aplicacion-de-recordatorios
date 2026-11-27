/// Identificadores OAuth de Google. Se pasan al compilar con --dart-define
/// (en GitHub Actions salen de los secretos del repositorio), así no quedan
/// escritos en el código.
class GoogleConfig {
  /// Cliente "Aplicación web": Android lo usa como serverClientId.
  static const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Cliente "App de escritorio" para Windows.
  static const desktopClientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');

  /// En apps de escritorio Google no lo trata como secreto real, pero se pide igual.
  static const desktopClientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

  /// Carpeta oculta de la app en Drive.
  static const driveAppDataScope = 'https://www.googleapis.com/auth/drive.appdata';

  /// Solo los calendarios que crea la app (no ve el resto de tu Calendar).
  static const calendarScope = 'https://www.googleapis.com/auth/calendar.app.created';
}
