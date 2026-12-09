import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../config.dart';
import 'auth_service.dart';

/// Error del API con un mensaje listo para mostrarse al usuario.
class ApiException implements Exception {
  final int? statusCode;
  final String message;

  const ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Mensaje legible de cualquier error lanzado al llamar al API.
String apiErrorMessage(Object error) {
  if (error is ApiException) return error.message;
  return error.toString().replaceFirst('Exception: ', '');
}

class ApiService {
  /// [client] y [baseUrl] solo se sustituyen en pruebas.
  ApiService({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? AppConfig.apiUrl;

  final http.Client _client;
  final String _baseUrl;

  static const xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  Uri _uri(String endpoint) => Uri.parse('$_baseUrl$endpoint');

  Future<Map<String, String>> _getHeaders({String accept = 'application/json'}) async {
    final token = await AuthService.instance?.getValidToken();

    final headers = {
      'Content-Type': 'application/json',
      'Accept': accept,
    };

    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }

    return headers;
  }

  /// Ejecuta la petición y traduce errores HTTP y de red a [ApiException].
  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request();
    } catch (e) {
      throw ApiException('Error de red: $e');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    if (response.statusCode == 401) {
      throw ApiException('No autorizado. Por favor inicie sesión nuevamente.',
          statusCode: response.statusCode);
    }
    throw ApiException(_errorText(response), statusCode: response.statusCode);
  }

  /// Toma `error` o `message` del JSON de error del backend.
  static String _errorText(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map) {
        final msg = body['error'] ?? body['message'];
        if (msg is String && msg.isNotEmpty) return msg;
      }
    } catch (_) {}
    if (response.statusCode == 403) return 'No tienes permiso para esta acción.';
    return 'Error ${response.statusCode}';
  }

  static dynamic _json(http.Response response) =>
      response.body.isEmpty ? null : jsonDecode(response.body);

  Future<dynamic> post(String endpoint, Map<String, dynamic> data) async {
    final headers = await _getHeaders();
    final response = await _send(
        () => _client.post(_uri(endpoint), headers: headers, body: jsonEncode(data)));
    return _json(response);
  }

  Future<dynamic> get(String endpoint) async {
    final headers = await _getHeaders();
    final response = await _send(() => _client.get(_uri(endpoint), headers: headers));
    return _json(response);
  }

  /// Descarga un archivo binario.
  ///
  /// API Gateway solo convierte a binario la respuesta de la Lambda cuando el
  /// `Accept` de la petición coincide con un `binaryMediaTypes`; sin él entrega
  /// el base64 como texto y el archivo se abre "dañado".
  Future<Uint8List> getBytes(String endpoint, {required String accept}) async {
    final headers = await _getHeaders(accept: accept);
    final response = await _send(() => _client.get(_uri(endpoint), headers: headers));
    return response.bodyBytes;
  }

  Future<dynamic> put(String endpoint, Map<String, dynamic> data) async {
    final headers = await _getHeaders();
    final response = await _send(
        () => _client.put(_uri(endpoint), headers: headers, body: jsonEncode(data)));
    return _json(response);
  }

  Future<dynamic> delete(String endpoint) async {
    final headers = await _getHeaders();
    final response = await _send(() => _client.delete(_uri(endpoint), headers: headers));
    return _json(response);
  }

  Future<dynamic> patch(String endpoint, Map<String, dynamic> data) async {
    final headers = await _getHeaders();
    final response = await _send(
        () => _client.patch(_uri(endpoint), headers: headers, body: jsonEncode(data)));
    return _json(response);
  }

  Future<dynamic> createUser(Map<String, dynamic> data) async {
    return await post('/users', data);
  }

  Future<List<dynamic>> getUsers() async {
    return await get('/users');
  }

  Future<dynamic> toggleUserStatus(String username, bool enabled) async {
    return await patch('/users/$username/status', {'enabled': enabled});
  }
}
