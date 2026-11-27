import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:googleapis_auth/auth_io.dart' as gauth;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'google_config.dart';

/// Inicio de sesión con Google. Cada plataforma tiene su forma:
/// Android usa la ventana de cuentas del sistema; Windows abre el navegador.
abstract class GoogleAuth {
  /// Correo de la cuenta conectada, o null si no hay sesión.
  String? get email;

  /// True si la app se compiló con los identificadores de Google.
  bool get configured;

  /// Recupera la sesión guardada sin mostrar nada al usuario.
  Future<void> restore();

  /// Pide al usuario que inicie sesión y dé permiso a la carpeta de la app en Drive.
  Future<void> signIn();

  Future<void> signOut();

  /// True si la cuenta dio permiso para el calendario "Recordatorios".
  bool get hasCalendar;

  /// Pide el permiso de Google Calendar a una cuenta que ya inició sesión.
  Future<void> connectCalendar();

  /// Cliente HTTP que agrega el token de acceso a cada petición: para Drive,
  /// o para Calendar si [calendar] es true.
  Future<http.Client> authorizedClient({bool calendar = false});

  /// Mensaje cuando Google ya no acepta la sesión guardada.
  static const signInAgainMessage =
      'Google cerró tu sesión. Entra a Ajustes y vuelve a iniciar sesión. '
      'Mientras la app esté "en prueba" en Google, esto puede pasar cada 7 días.';

  static const calendarPermissionMessage = 'Falta el permiso de Google Calendar. Entra a Ajustes > Conectar Calendar.';

  static GoogleAuth forPlatform() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) return DesktopGoogleAuth();
    return AndroidGoogleAuth();
  }
}

/// Error con un mensaje para mostrar al usuario.
class SignInFailure implements Exception {
  const SignInFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

const _scopes = [GoogleConfig.driveAppDataScope];
const _calendarScopes = [GoogleConfig.calendarScope];

// ---------------------------------------------------------------- Android

class AndroidGoogleAuth implements GoogleAuth {
  AndroidGoogleAuth({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final _signIn = GoogleSignIn.instance;
  GoogleSignInAccount? _account;

  /// Cuenta recordada. Permite pedir permisos sin mostrar nada, incluso desde
  /// la sincronización en segundo plano, donde no hay ventana.
  ({String id, String email})? _saved;
  bool _initialized = false;

  static const _idKey = 'google_account_id';
  static const _emailKey = 'google_email';
  static const _calendarKey = 'google_calendar';
  bool _calendar = false;

  @override
  bool get hasCalendar => email != null && _calendar;

  @override
  String? get email => _account?.email ?? _saved?.email;

  @override
  bool get configured => GoogleConfig.webClientId.isNotEmpty;

  Future<void> _init() async {
    if (_initialized) return;
    await _signIn.initialize(serverClientId: GoogleConfig.webClientId);
    _initialized = true;
  }

  Future<void> _loadSaved() async {
    final id = await _storage.read(key: _idKey);
    final mail = await _storage.read(key: _emailKey);
    _saved = id == null || mail == null ? null : (id: id, email: mail);
    _calendar = await _storage.read(key: _calendarKey) == '1';
  }

  Future<void> _remember(GoogleSignInAccount account) async {
    _saved = (id: account.id, email: account.email);
    await _storage.write(key: _idKey, value: account.id);
    await _storage.write(key: _emailKey, value: account.email);
  }

  @override
  Future<void> restore() async {
    if (!configured) return;
    await _init();
    await _loadSaved();
    try {
      final future = _signIn.attemptLightweightAuthentication();
      _account = future == null ? null : await future;
    } catch (_) {
      _account = null; // Sin ventana (segundo plano) o sin red: se usa la cuenta recordada.
    }
    if (_account != null) await _remember(_account!);
  }

  /// Versión para segundo plano: solo lee la cuenta recordada, sin ventanas.
  Future<void> restoreInBackground() async {
    if (!configured) return;
    await _init();
    await _loadSaved();
  }

  @override
  Future<void> signIn() async {
    if (!configured) throw const SignInFailure('Esta versión de la app no tiene configurado Google.');
    await _init();
    try {
      _account = await _signIn.authenticate();
      await _account!.authorizationClient.authorizeScopes([..._scopes, ..._calendarScopes]);
      await _remember(_account!);
      await _setCalendar(true);
    } on GoogleSignInException catch (e) {
      _account = null;
      throw SignInFailure(switch (e.code) {
        GoogleSignInExceptionCode.canceled => 'Se canceló el inicio de sesión. Si elegiste una cuenta y aun así sale esto, revisa la huella SHA-1 en Google Cloud.',
        GoogleSignInExceptionCode.clientConfigurationError || GoogleSignInExceptionCode.providerConfigurationError =>
          'Google rechazó la configuración de la app (${e.description ?? e.code.name}).',
        _ => 'No se pudo iniciar sesión: ${e.description ?? e.code.name}',
      });
    }
  }

  Future<void> _setCalendar(bool on) async {
    _calendar = on;
    await _storage.write(key: _calendarKey, value: on ? '1' : '0');
  }

  @override
  Future<void> connectCalendar() async {
    final account = _account;
    if (account == null) {
      await signIn(); // Sin la ventana de cuentas a mano: se entra de nuevo con todos los permisos.
      return;
    }
    try {
      await account.authorizationClient.authorizeScopes(_calendarScopes);
      await _setCalendar(true);
    } on GoogleSignInException catch (e) {
      throw SignInFailure('No se dio permiso para Calendar (${e.description ?? e.code.name}).');
    }
  }

  @override
  Future<void> signOut() async {
    await _init();
    await _setCalendar(false);
    await _signIn.disconnect();
    _account = null;
    _saved = null;
    await _storage.delete(key: _idKey);
    await _storage.delete(key: _emailKey);
  }

  @override
  Future<http.Client> authorizedClient({bool calendar = false}) async {
    final account = _account;
    final saved = _saved;
    final scopes = calendar ? _calendarScopes : _scopes;
    if (account == null && saved == null) throw const SignInFailure('No hay sesión de Google.');
    return _HeaderClient(() async {
      Map<String, String>? headers;
      if (account != null) {
        headers = await account.authorizationClient.authorizationHeaders(scopes);
      } else {
        final tokens = await GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(
          ClientAuthorizationTokensForScopesParameters(
            request: AuthorizationRequestDetails(
              scopes: scopes,
              userId: saved!.id,
              email: saved.email,
              promptIfUnauthorized: false,
            ),
          ),
        );
        if (tokens != null) headers = {'Authorization': 'Bearer ${tokens.accessToken}'};
      }
      if (headers == null && calendar) {
        await _setCalendar(false);
        throw const SignInFailure(GoogleAuth.calendarPermissionMessage);
      }
      if (headers == null) throw const SignInFailure(GoogleAuth.signInAgainMessage);
      return headers;
    });
  }
}

class _HeaderClient extends http.BaseClient {
  _HeaderClient(this._headers);
  final Future<Map<String, String>> Function() _headers;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers.addAll(await _headers());
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

// ---------------------------------------------------------------- Windows

/// OAuth para apps de escritorio: abre el navegador, Google responde a un
/// servidor temporal en localhost, y el token de renovación se guarda en el
/// Administrador de credenciales de Windows.
class DesktopGoogleAuth implements GoogleAuth {
  DesktopGoogleAuth({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  gauth.AutoRefreshingAuthClient? _client;
  String? _email;

  static const _credentialsKey = 'google_credentials';
  static const _emailKey = 'google_email';

  gauth.ClientId get _clientId => gauth.ClientId(GoogleConfig.desktopClientId, GoogleConfig.desktopClientSecret);

  @override
  String? get email => _client == null ? null : _email;

  @override
  bool get configured => GoogleConfig.desktopClientId.isNotEmpty && GoogleConfig.desktopClientSecret.isNotEmpty;

  @override
  Future<void> restore() async {
    if (!configured) return;
    final raw = await _storage.read(key: _credentialsKey);
    if (raw == null) return;
    try {
      final creds = gauth.AccessCredentials.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      _attach(gauth.autoRefreshingClient(_clientId, creds, http.Client()));
      _email = await _storage.read(key: _emailKey);
    } catch (_) {
      await _storage.delete(key: _credentialsKey);
    }
  }

  @override
  Future<void> signIn() async {
    if (!configured) throw const SignInFailure('Esta versión de la app no tiene configurado Google.');
    final client = await gauth
        .clientViaUserConsent(_clientId, [
          ..._scopes,
          ..._calendarScopes,
          'openid',
          'email',
        ], (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication))
        .timeout(
          const Duration(minutes: 5),
          onTimeout: () => throw const SignInFailure(
            'No llegó la respuesta de Google. Si el navegador mostró un error, revisa la configuración y vuelve a intentarlo.',
          ),
        );
    _attach(client);
    await _save(client.credentials);
    try {
      final res = await client.get(Uri.parse('https://openidconnect.googleapis.com/v1/userinfo'));
      _email = (jsonDecode(res.body) as Map)['email'] as String?;
      if (_email != null) await _storage.write(key: _emailKey, value: _email);
    } catch (_) {
      // El correo solo se usa para mostrarlo.
    }
  }

  void _attach(gauth.AutoRefreshingAuthClient client) {
    _client?.close();
    _client = client;
    client.credentialUpdates.listen(_save);
  }

  Future<void> _save(gauth.AccessCredentials creds) =>
      _storage.write(key: _credentialsKey, value: jsonEncode(creds.toJson()));

  @override
  Future<void> signOut() async {
    _client?.close();
    _client = null;
    _email = null;
    await _storage.delete(key: _credentialsKey);
    await _storage.delete(key: _emailKey);
  }

  @override
  bool get hasCalendar => _client?.credentials.scopes.contains(GoogleConfig.calendarScope) ?? false;

  /// En Windows se vuelve a pasar por el navegador pidiendo todos los permisos.
  @override
  Future<void> connectCalendar() => signIn();

  @override
  Future<http.Client> authorizedClient({bool calendar = false}) async {
    final client = _client;
    if (client == null) throw const SignInFailure('No hay sesión de Google.');
    if (calendar && !hasCalendar) throw const SignInFailure(GoogleAuth.calendarPermissionMessage);
    return client;
  }
}
