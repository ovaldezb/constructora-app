import 'dart:convert';

import 'package:amazon_cognito_identity_dart_2/cognito.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

/// Almacena los tokens de Cognito (id, access y refresh) en SharedPreferences
/// para que la sesión sobreviva al cerrar la app. Sin esto el SDK los guarda
/// solo en memoria y el usuario tenía que volver a iniciar sesión cada vez.
class SharedPrefsCognitoStorage extends CognitoStorage {
  SharedPrefsCognitoStorage(this._prefs);

  final SharedPreferences _prefs;
  static const _prefix = 'cognito:';

  @override
  Future getItem(String key) async {
    final raw = _prefs.getString('$_prefix$key');
    if (raw == null) return null;
    try {
      return json.decode(raw);
    } catch (_) {
      return raw;
    }
  }

  @override
  Future setItem(String key, value) async {
    await _prefs.setString('$_prefix$key', json.encode(value));
    return getItem(key);
  }

  @override
  Future removeItem(String key) async {
    final item = await getItem(key);
    await _prefs.remove('$_prefix$key');
    return item;
  }

  @override
  Future<void> clear() async {
    for (final key in _prefs.getKeys().where((k) => k.startsWith(_prefix))) {
      await _prefs.remove(key);
    }
  }
}

/// Resultado de un intento de login.
enum LoginResult { success, newPasswordRequired, failure }

class AuthService with ChangeNotifier {
  static const _kRememberedEmail = 'rememberedEmail';
  static const _kRememberMe = 'rememberMe';

  late final SharedPreferences _prefs;
  late final CognitoUserPool _userPool;

  CognitoUser? _currentUser;
  CognitoUserSession? _session;
  String _userProfile = ''; // 'ADMIN' o 'SUPERVISOR'

  /// Solo es true mientras se restaura la sesión al abrir la app.
  /// (Antes también se ponía en true durante el login, lo que destruía la
  /// pantalla de login y ocultaba el mensaje de error: el usuario "regresaba
  /// a la pantalla de inicio" sin saber por qué.)
  bool _isInitializing = true;
  bool _isNewPasswordRequired = false;
  String? _lastError;
  String? _recoveryUsername;
  String _rememberedEmail = '';
  bool _rememberMe = true;

  bool get isLoading => _isInitializing;
  bool get isNewPasswordRequired => _isNewPasswordRequired;
  String? get lastError => _lastError;
  String? get token => _session?.getIdToken().getJwtToken();

  /// `sub` de Cognito del usuario con sesión (quién registra la asistencia).
  String get userSub => (_session?.getIdToken().payload['sub'] ?? '').toString();
  String get userProfile => _userProfile;
  String get rememberedEmail => _rememberedEmail;
  bool get rememberMe => _rememberMe;
  bool get isAuthenticated => _session?.isValid() ?? false;

  /// Instancia global para que ApiService pueda pedir un token vigente.
  static AuthService? instance;

  AuthService() {
    instance = this;
    _init();
  }

  static String normalizeEmail(String email) => email.trim().toLowerCase();

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    _userPool = CognitoUserPool(
      AppConfig.userPoolId,
      AppConfig.clientId,
      storage: SharedPrefsCognitoStorage(_prefs),
    );
    _rememberMe = _prefs.getBool(_kRememberMe) ?? true;
    _rememberedEmail = _prefs.getString(_kRememberedEmail) ?? '';

    try {
      _currentUser = await _userPool.getCurrentUser();
      if (_currentUser != null) {
        // getSession() usa el refresh token si el id token ya expiró.
        _session = await _currentUser!.getSession();
        if (_session?.isValid() ?? false) _applySession();
      }
    } catch (e) {
      debugPrint('No se pudo restaurar la sesión: $e');
      _session = null;
    }

    _isInitializing = false;
    notifyListeners();
  }

  void _applySession() {
    _userProfile =
        (_session!.getIdToken().payload['custom:PROFILE'] ?? '').toString();
  }

  /// Devuelve un id token vigente, refrescándolo si hace falta.
  /// Lo usa ApiService en cada petición para no mandar tokens vencidos
  /// (antes se leía un token fijo de SharedPreferences que expiraba a la hora).
  Future<String?> getValidToken() async {
    if (_currentUser == null) return null;
    try {
      if (_session == null || !_session!.isValid()) {
        _session = await _currentUser!.getSession();
        if (_session?.isValid() ?? false) _applySession();
      }
      return _session?.getIdToken().getJwtToken();
    } catch (e) {
      debugPrint('No se pudo refrescar el token: $e');
      await logout();
      return null;
    }
  }

  Future<void> setRememberMe(bool value) async {
    _rememberMe = value;
    await _prefs.setBool(_kRememberMe, value);
    if (!value) {
      _rememberedEmail = '';
      await _prefs.remove(_kRememberedEmail);
    }
    notifyListeners();
  }

  Future<LoginResult> login(String email, String password) async {
    _lastError = null;
    final username = normalizeEmail(email);
    if (username.isEmpty || password.isEmpty) {
      _lastError = 'Ingresa tu email y contraseña.';
      notifyListeners();
      return LoginResult.failure;
    }

    try {
      try {
        _session = await _authenticate(username, password);
      } on CognitoClientException catch (e) {
        // Usuarios creados con mayúsculas en el email (p. ej. "Juan@...") en un
        // pool que distingue mayúsculas: reintenta con el email tal cual.
        final typed = email.trim();
        final retry = typed != username &&
            (e.code == 'UserNotFoundException' ||
                e.code == 'NotAuthorizedException');
        if (!retry) rethrow;
        _session = await _authenticate(typed, password);
      }
      if (_rememberMe) {
        _rememberedEmail = email.trim();
        await _prefs.setString(_kRememberedEmail, _rememberedEmail);
      }
      if (_session?.isValid() ?? false) {
        _applySession();
        notifyListeners();
        return LoginResult.success;
      }
      _lastError = 'No se pudo iniciar sesión. Intenta de nuevo.';
      notifyListeners();
      return LoginResult.failure;
    } on CognitoUserNewPasswordRequiredException {
      _isNewPasswordRequired = true;
      notifyListeners();
      return LoginResult.newPasswordRequired;
    } on CognitoClientException catch (e) {
      debugPrint('Login error: ${e.code} ${e.message}');
      _lastError = _messageFor(e);
      notifyListeners();
      return LoginResult.failure;
    } catch (e) {
      debugPrint('Login error: $e');
      _lastError =
          'No se pudo conectar. Revisa tu conexión a internet e intenta de nuevo.';
      notifyListeners();
      return LoginResult.failure;
    }
  }

  Future<CognitoUserSession?> _authenticate(String username, String password) {
    _currentUser = CognitoUser(username, _userPool, storage: _userPool.storage);
    return _currentUser!.authenticateUser(
      AuthenticationDetails(username: username, password: password),
    );
  }

  /// Traduce los errores de Cognito a mensajes que el usuario entienda.
  static String _messageFor(CognitoClientException e) {
    switch (e.code) {
      case 'NotAuthorizedException':
        if ((e.message ?? '').contains('disabled')) {
          return 'Tu usuario está deshabilitado. Contacta al administrador.';
        }
        if ((e.message ?? '').contains('expired')) {
          return 'Tu contraseña temporal expiró. Pide al administrador que te reenvíe el acceso.';
        }
        return 'Email o contraseña incorrectos.';
      case 'UserNotFoundException':
        return 'Email o contraseña incorrectos.';
      case 'PasswordResetRequiredException':
        return 'Debes restablecer tu contraseña. Usa "¿Olvidaste tu contraseña?".';
      case 'UserNotConfirmedException':
        return 'Tu cuenta aún no está confirmada. Contacta al administrador.';
      case 'TooManyRequestsException':
      case 'LimitExceededException':
        return 'Demasiados intentos. Espera unos minutos e intenta de nuevo.';
      case 'InvalidPasswordException':
        return 'La contraseña no cumple los requisitos de seguridad.';
      case 'CodeMismatchException':
        return 'El código es incorrecto.';
      case 'ExpiredCodeException':
        return 'El código expiró. Solicita uno nuevo.';
      case 'InvalidParameterException':
        return e.message ?? 'Datos inválidos.';
      default:
        return e.message ?? 'Ocurrió un error. Intenta de nuevo.';
    }
  }

  Future<String?> confirmNewPassword(String newPassword) async {
    try {
      _session =
          await _currentUser!.sendNewPasswordRequiredAnswer(newPassword);
      if (_rememberMe && _currentUser?.username != null) {
        _rememberedEmail = _currentUser!.username!;
        await _prefs.setString(_kRememberedEmail, _rememberedEmail);
      }
      if (_session?.isValid() ?? false) _applySession();
      _isNewPasswordRequired = false;
      notifyListeners();
      return null;
    } on CognitoClientException catch (e) {
      debugPrint('Error setting new password: ${e.code} ${e.message}');
      return _messageFor(e);
    } catch (e) {
      debugPrint('Error setting new password: $e');
      return 'Ocurrió un problema al guardar la contraseña.';
    }
  }

  void cancelNewPassword() {
    _isNewPasswordRequired = false;
    _currentUser = null;
    notifyListeners();
  }

  /// Envía un código de recuperación al email. Devuelve null si todo bien.
  Future<String?> forgotPassword(String email) async {
    final username = normalizeEmail(email);
    if (username.isEmpty) return 'Ingresa tu email.';
    try {
      try {
        await CognitoUser(username, _userPool, storage: _userPool.storage)
            .forgotPassword();
      } on CognitoClientException catch (e) {
        final typed = email.trim();
        if (typed == username || e.code != 'UserNotFoundException') rethrow;
        await CognitoUser(typed, _userPool, storage: _userPool.storage)
            .forgotPassword();
        _recoveryUsername = typed;
        return null;
      }
      _recoveryUsername = username;
      return null;
    } on CognitoClientException catch (e) {
      debugPrint('forgotPassword: ${e.code} ${e.message}');
      if (e.code == 'NotAuthorizedException') {
        return 'Tu usuario aún tiene contraseña temporal: inicia sesión con ella o pide al administrador que te reenvíe el acceso.';
      }
      return _messageFor(e);
    } catch (e) {
      return 'No se pudo conectar. Revisa tu conexión a internet.';
    }
  }

  /// Confirma el código recibido por email y fija la nueva contraseña.
  Future<String?> confirmForgotPassword(
      String email, String code, String newPassword) async {
    try {
      final user = CognitoUser(
        _recoveryUsername ?? normalizeEmail(email),
        _userPool,
        storage: _userPool.storage,
      );
      await user.confirmPassword(code.trim(), newPassword);
      return null;
    } on CognitoClientException catch (e) {
      debugPrint('confirmPassword: ${e.code} ${e.message}');
      return _messageFor(e);
    } catch (e) {
      return 'No se pudo conectar. Revisa tu conexión a internet.';
    }
  }

  Future<void> logout() async {
    try {
      await _currentUser?.signOut();
    } catch (_) {}
    _currentUser = null;
    _session = null;
    _userProfile = '';
    _isNewPasswordRequired = false;
    // Limpieza de llaves viejas (versiones anteriores guardaban el token aquí).
    await _prefs.remove('email');
    await _prefs.remove('userProfile');
    await _prefs.remove('token');
    notifyListeners();
  }
}
