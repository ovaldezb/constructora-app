import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/services/api_service.dart';
import 'package:luvirex/utils/attendance_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/fake_backend.dart';

Map<String, dynamic> record(String id, String type, String ts) =>
    {'employeeId': id, 'type': type, 'timestamp': ts, 'clientId': '$id-$type'};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('clientId: 32 hexadecimales y distinto cada vez', () {
    expect(newClientId(), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(newClientId(Random(1)), isNot(newClientId(Random(2))));
  });

  test('qué errores se reintentan', () {
    expect(isRetryable(const ApiException('Error de red')), isTrue);
    expect(isRetryable(const ApiException('x', statusCode: 401)), isTrue);
    expect(isRetryable(const ApiException('x', statusCode: 503)), isTrue);
    expect(isRetryable(const ApiException('x', statusCode: 409)), isFalse);
    expect(isRetryable(const ApiException('x', statusCode: 400)), isFalse);
  });

  test('la cola sobrevive a cerrar la app (se guarda en el teléfono)', () async {
    await AttendanceQueue().add(record('a', 'ENTRADA', '2026-12-08T14:00:00.000Z'), nombre: 'Juan');
    final otra = AttendanceQueue(prefs: await SharedPreferences.getInstance());
    expect(await otra.count(), 1);
    expect((await otra.items()).single['nombre'], 'Juan');
  });

  test('envía en orden, saca los rechazados y se detiene si sigue sin señal', () async {
    var posts = 0;
    final b = FakeBackend({
      'POST /attendance': (req) {
        posts++;
        final body = jsonDecode(req.body);
        if (body['employeeId'] == 'baja') return FakeBackend.json({'error': 'El empleado está dado de baja'}, 409);
        if (posts == 3) throw Exception('se cayó la señal');
        return FakeBackend.json(body, 201);
      },
    });
    final q = AttendanceQueue();
    await q.add(record('a', 'ENTRADA', '2026-12-08T14:00:00.000Z'), nombre: 'Ana');
    await q.add(record('baja', 'ENTRADA', '2026-12-08T14:01:00.000Z'), nombre: 'Beto');
    await q.add(record('c', 'ENTRADA', '2026-12-08T14:02:00.000Z'), nombre: 'Caro');
    await q.add(record('d', 'ENTRADA', '2026-12-08T14:03:00.000Z'), nombre: 'Dani');

    final first = await q.flush(b.api);
    expect(first.sent, 1);
    expect(first.rejected, ['Beto: El empleado está dado de baja']);
    expect(first.remaining, 2);
    expect((await q.items()).map((i) => i['nombre']), ['Caro', 'Dani']);

    final second = await q.flush(b.api);
    expect(second.sent, 2);
    expect(second.remaining, 0);
  });

  test('última marca en cola de un empleado desde una hora dada', () async {
    final q = AttendanceQueue();
    await q.add(record('a', 'ENTRADA', '2026-12-07T14:00:00.000Z'));
    await q.add(record('b', 'ENTRADA', '2026-12-08T14:00:00.000Z'));
    await q.add(record('a', 'SALIDA', '2026-12-07T23:00:00.000Z'));
    expect((await q.lastFor('a', DateTime.utc(2026, 12, 7)))?['type'], 'SALIDA');
    expect(await q.lastFor('a', DateTime.utc(2026, 12, 8)), isNull);
  });

  test('guarda una versión ligera de la lista de empleados', () async {
    final q = AttendanceQueue();
    await q.cacheEmployees([
      {'_id': 'e1', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true, 'qrUrl': 'https://…', 'idLocacion': {'_id': 'l1', 'nombre': 'Obra'}},
    ]);
    expect(await q.cachedEmployees(), [
      {'_id': 'e1', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true, 'idLocacion': 'l1'},
    ]);
  });
}
