import 'dart:convert';

import 'package:luvirex/services/api_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Backend falso: responde según "MÉTODO /ruta" y guarda las peticiones.
class FakeBackend {
  FakeBackend(this.routes);

  final Map<String, http.Response Function(http.Request)> routes;
  final List<http.Request> requests = [];

  /// Simula que no hay señal: toda petición falla como error de red.
  bool offline = false;

  late final ApiService api = ApiService(
    baseUrl: 'https://api.test',
    client: MockClient((req) async {
      requests.add(req);
      if (offline) throw http.ClientException('Sin conexión');
      final key = '${req.method} ${req.url.path}${req.url.hasQuery ? '?${req.url.query}' : ''}';
      final handler = routes[key] ?? routes['${req.method} ${req.url.path}'];
      if (handler == null) return http.Response('{"error":"sin ruta $key"}', 404);
      return handler(req);
    }),
  );

  List<http.Request> calls(String method, String path) =>
      requests.where((r) => r.method == method && r.url.path == path).toList();

  static http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
}
