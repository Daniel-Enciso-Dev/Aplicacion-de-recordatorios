import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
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

  /// Cliente HTTP que agrega el token de acceso a cada petición.
  Future<http.Client> authorizedClient();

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

// ---------------------------------------------------------------- Android

class AndroidGoogleAuth implements GoogleAuth {
  final _signIn = GoogleSignIn.instance;
  GoogleSignInAccount? _account;
  bool _initialized = false;

  @override
  String? get email => _account?.email;

  @override
  bool get configured => GoogleConfig.webClientId.isNotEmpty;

  Future<void> _init() async {
    if (_initialized) return;
    await _signIn.initialize(serverClientId: GoogleConfig.webClientId);
    _initialized = true;
  }

  @override
  Future<void> restore() async {
    if (!configured) return;
    await _init();
    final future = _signIn.attemptLightweightAuthentication();
    _account = future == null ? null : await future;
  }

  @override
  Future<void> signIn() async {
    if (!configured) throw const SignInFailure('Esta versión de la app no tiene configurado Google.');
    await _init();
    try {
      _account = await _signIn.authenticate();
      await _account!.authorizationClient.authorizeScopes(_scopes);
    } on GoogleSignInException catch (e) {
      _account = null;
      throw SignInFailure(switch (e.code) {
        GoogleSignInExceptionCode.canceled =>
          'Se canceló el inicio de sesión. Si elegiste una cuenta y aun así sale esto, revisa la huella SHA-1 en Google Cloud.',
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          'Google rechazó la configuración de la app (${e.description ?? e.code.name}).',
        _ => 'No se pudo iniciar sesión: ${e.description ?? e.code.name}',
      });
    }
  }

  @override
  Future<void> signOut() async {
    await _init();
    await _signIn.disconnect();
    _account = null;
  }

  @override
  Future<http.Client> authorizedClient() async {
    final account = _account;
    if (account == null) throw const SignInFailure('No hay sesión de Google.');
    return _HeaderClient(() async {
      final headers = await account.authorizationClient.authorizationHeaders(_scopes);
      if (headers == null) throw const SignInFailure('Google pide volver a dar permiso. Entra a Ajustes > Cuenta.');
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
    final client = await gauth.clientViaUserConsent(
      _clientId,
      [..._scopes, 'openid', 'email'],
      (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
    ).timeout(
      const Duration(minutes: 5),
      onTimeout: () => throw const SignInFailure(
          'No llegó la respuesta de Google. Si el navegador mostró un error, revisa la configuración y vuelve a intentarlo.'),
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
  Future<http.Client> authorizedClient() async {
    final client = _client;
    if (client == null) throw const SignInFailure('No hay sesión de Google.');
    return client;
  }
}
