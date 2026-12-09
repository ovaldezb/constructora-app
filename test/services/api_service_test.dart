import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/services/api_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<http.Request> requests;

  ApiService apiReturning(http.Response Function(http.Request) handler) {
    requests = [];
    return ApiService(
      baseUrl: 'https://api.test/dev',
      client: MockClient((req) async {
        requests.add(req);
        return handler(req);
      }),
    );
  }

  group('getBytes (descarga de Excel)', () {
    test('pide el binario con el Accept de Excel para que API Gateway no regrese base64', () async {
      final zip = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]);
      final api = apiReturning((_) => http.Response.bytes(zip, 200));

      final bytes = await api.getBytes('/attendance/report?startDate=2026-12-01&endDate=2026-12-07',
          accept: ApiService.xlsxMimeType);

      expect(bytes, zip);
      expect(requests.single.url.toString(),
          'https://api.test/dev/attendance/report?startDate=2026-12-01&endDate=2026-12-07');
      expect(requests.single.headers['Accept'], ApiService.xlsxMimeType);
    });

    test('un error del servidor se reporta y no se guarda como archivo', () async {
      final api = apiReturning((_) => http.Response('{"error":"startDate and endDate are required"}', 400));
      expect(
        api.getBytes('/attendance/report', accept: ApiService.xlsxMimeType),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'startDate and endDate are required')),
      );
    });
  });

  group('errores', () {
    test('usa el mensaje del backend (p. ej. locación duplicada)', () async {
      final api = apiReturning(
          (_) => http.Response(jsonEncode({'error': 'Ya existe una locación activa llamada "Obra Centro".'}), 409));

      await expectLater(
        api.post('/locations', {'nombre': 'Obra Centro', 'ubicacion': 'x'}),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.toString(), 'toString', 'Ya existe una locación activa llamada "Obra Centro".')),
      );
    });

    test('401 pide volver a iniciar sesión', () async {
      final api = apiReturning((_) => http.Response('{"message":"Unauthorized"}', 401));
      expect(api.get('/tools'),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('inicie sesión'))));
    });

    test('sin cuerpo JSON muestra el código', () async {
      final api = apiReturning((_) => http.Response('Internal', 502));
      expect(api.get('/tools'), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Error 502')));
    });

    test('fallas de red se reportan como ApiException', () async {
      final api = ApiService(
          baseUrl: 'https://api.test', client: MockClient((_) async => throw http.ClientException('offline')));
      expect(api.get('/tools'),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', startsWith('Error de red'))));
    });

    test('apiErrorMessage quita el prefijo "Exception: "', () {
      expect(apiErrorMessage(Exception('algo falló')), 'algo falló');
      expect(apiErrorMessage(const ApiException('mensaje')), 'mensaje');
    });
  });

  test('JSON: manda el body y decodifica la respuesta', () async {
    final api = apiReturning((req) => http.Response(jsonEncode({'deleted': true}), 200));

    final res = await api.delete('/locations/abc');
    await api.put('/locations/abc', {'isActivo': true});

    expect(res, {'deleted': true});
    expect(requests.first.method, 'DELETE');
    expect(requests.last.method, 'PUT');
    expect(jsonDecode(requests.last.body), {'isActivo': true});
    expect(requests.last.headers['Content-Type'], startsWith('application/json'));
  });
}
