import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/attendance.dart';

import '../screens/fake_backend.dart';

const id1 = '64b7f0c2a1b2c3d4e5f60001';
const id2 = '64b7f0c2a1b2c3d4e5f60002';
const id3 = '64b7f0c2a1b2c3d4e5f60003';

void main() {
  test('solo acepta QR de empleado con id válido', () {
    expect(parseEmployeeQr('employee/$id1'), id1);
    expect(parseEmployeeQr('  employee/$id1 '), id1);
    expect(parseEmployeeQr('tool/$id1'), isNull);
    expect(parseEmployeeQr('employee/'), isNull);
    expect(parseEmployeeQr('employee/123'), isNull);
  });

  test('tipo automático según la última marca de hoy', () {
    expect(nextAttendanceType(null, AttendanceMode.auto), 'ENTRADA');
    expect(nextAttendanceType({'type': 'ENTRADA'}, AttendanceMode.auto), 'SALIDA');
    expect(nextAttendanceType({'type': 'SALIDA'}, AttendanceMode.auto), 'ENTRADA');
    expect(nextAttendanceType({'type': 'ENTRADA'}, AttendanceMode.entrada), 'ENTRADA');
    expect(nextAttendanceType(null, AttendanceMode.salida), 'SALIDA');
  });

  group('sesión de pase de lista', () {
    final employees = [
      {'_id': id1, 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true},
      {'_id': id2, 'nombre': 'Pedro', 'apellidoPaterno': 'Baja', 'isActivo': false},
    ];
    final at = DateTime.utc(2026, 12, 8, 14, 0);

    FakeBackend backend({List<dynamic> lastRecords = const []}) => FakeBackend({
          'GET /attendance': (_) => FakeBackend.json(lastRecords),
          'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
          'GET /employees/$id3': (_) => FakeBackend.json({'message': 'Employee not found'}, 404),
        });

    test('registra Entrada en UTC y luego ignora la segunda lectura inmediata', () async {
      final b = backend();
      final s = AttendanceSession(api: b.api, employees: employees);

      final r = await s.process('employee/$id1', AttendanceMode.auto, now: at);
      expect(r.status, ScanStatus.registered);
      expect(r.type, 'ENTRADA');
      final body = jsonDecode(b.calls('POST', '/attendance').single.body);
      expect(body['timestamp'], '2026-12-08T14:00:00.000Z');
      expect(body['employeeId'], id1);

      final again = await s.process('employee/$id1', AttendanceMode.auto, now: at.add(const Duration(minutes: 1)));
      expect(again.status, ScanStatus.duplicate);
      expect(b.calls('POST', '/attendance'), hasLength(1));

      // Pasado el margen, la siguiente es Salida (sin volver a consultar el API).
      final out = await s.process('employee/$id1', AttendanceMode.auto, now: at.add(const Duration(hours: 9)));
      expect(out.type, 'SALIDA');
      expect(s.registered, hasLength(2));
      expect(b.calls('GET', '/attendance'), hasLength(1));
    });

    test('si ya entró hoy (según el API) registra Salida', () async {
      final b = backend(lastRecords: [
        {'type': 'ENTRADA', 'timestamp': '2026-12-08T13:00:00.000Z'},
      ]);
      final s = AttendanceSession(api: b.api, employees: employees);
      final r = await s.process('employee/$id1', AttendanceMode.auto, now: at);
      expect(r.type, 'SALIDA');
      expect(b.calls('GET', '/attendance').single.url.queryParameters['startDate'], isNotNull);
    });

    test('rechaza QR inválido, empleado de baja y empleado inexistente', () async {
      final b = backend();
      final s = AttendanceSession(api: b.api, employees: employees);
      expect((await s.process('tool/abc', AttendanceMode.auto, now: at)).status, ScanStatus.invalidQr);
      expect((await s.process('employee/$id2', AttendanceMode.auto, now: at)).status, ScanStatus.inactiveEmployee);
      expect((await s.process('employee/$id3', AttendanceMode.auto, now: at)).status, ScanStatus.unknownEmployee);
      expect(b.calls('POST', '/attendance'), isEmpty);
    });
  });
}
