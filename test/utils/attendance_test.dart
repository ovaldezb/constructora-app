import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/utils/attendance.dart';
import 'package:luvirex/utils/attendance_queue.dart';
import 'package:luvirex/utils/location.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/fake_backend.dart';

const id1 = '64b7f0c2a1b2c3d4e5f60001';
const id2 = '64b7f0c2a1b2c3d4e5f60002';
const id3 = '64b7f0c2a1b2c3d4e5f60003';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  group('sin señal y GPS', () {
    final employees = [
      {'_id': id1, 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true},
    ];
    final at = DateTime.utc(2026, 12, 8, 14, 0);

    test('manda clientId y GPS; avisa si quedó fuera de la obra', () async {
      final b = FakeBackend({
        'GET /attendance': (_) => FakeBackend.json([]),
        'POST /attendance': (req) => FakeBackend.json(
            {...jsonDecode(req.body) as Map<String, dynamic>, 'fueraDeObra': true, 'distanciaMetros': 452.4}, 201),
      });
      final s = AttendanceSession(
        api: b.api,
        employees: employees,
        locate: () async => const GpsFix(19.43, -99.13, precision: 8),
      );
      final r = await s.process('employee/$id1', AttendanceMode.auto, now: at);
      expect(r.status, ScanStatus.registered);
      expect(r.outsideSite, isTrue);
      expect(r.distance, 452);
      final body = jsonDecode(b.calls('POST', '/attendance').single.body);
      expect(body['clientId'], matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(body['gps'], {'lat': 19.43, 'lng': -99.13, 'precision': 8});
      // El usuario lo pone el backend desde el token: sin sesión no se inventa uno.
      expect(body.containsKey('supervisorId'), isFalse);
    });

    test('si el GPS no responde, registra sin ubicación', () async {
      final b = FakeBackend({
        'GET /attendance': (_) => FakeBackend.json([]),
        'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
      });
      final s = AttendanceSession(api: b.api, employees: employees, locate: () async => null);
      expect((await s.process('employee/$id1', AttendanceMode.auto, now: at)).status, ScanStatus.registered);
      expect(jsonDecode(b.calls('POST', '/attendance').single.body).containsKey('gps'), isFalse);
    });

    test('si el GPS tarda más de 3 s no frena el registro', () {
      fakeAsync((async) {
        final b = FakeBackend({
          'GET /attendance': (_) => FakeBackend.json([]),
          'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
        });
        final s = AttendanceSession(
          api: b.api,
          employees: employees,
          locate: () => Future.delayed(const Duration(seconds: 30), () => const GpsFix(1, 1)),
        );
        ScanResult? r;
        s.process('employee/$id1', AttendanceMode.auto, now: at).then((v) => r = v);
        async.elapse(const Duration(seconds: 4));
        expect(r?.status, ScanStatus.registered);
        expect(jsonDecode(b.calls('POST', '/attendance').single.body).containsKey('gps'), isFalse);
        async.elapse(const Duration(seconds: 30));
      });
    });

    test('sin señal guarda en la cola, decide Entrada/Salida con ella y luego la envía', () async {
      final b = FakeBackend({
        'GET /attendance': (_) => FakeBackend.json([]),
        'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
      })
        ..offline = true;
      final queue = AttendanceQueue();
      final s = AttendanceSession(api: b.api, employees: employees, queue: queue);

      final entrada = await s.process('employee/$id1', AttendanceMode.auto, now: at);
      expect(entrada.status, ScanStatus.queued);
      expect(entrada.ok, isTrue);
      expect(entrada.type, 'ENTRADA');
      expect(await queue.count(), 1);

      // Otra sesión (se cerró la pantalla), todavía sin señal: la cola dice que ya entró.
      final s2 = AttendanceSession(api: b.api, employees: employees, queue: queue);
      final salida = await s2.process('employee/$id1', AttendanceMode.auto, now: at.add(const Duration(hours: 9)));
      expect(salida.status, ScanStatus.queued);
      expect(salida.type, 'SALIDA');

      b.offline = false;
      final before = b.requests.length;
      final result = await queue.flush(b.api);
      expect(result.sent, 2);
      expect(result.remaining, 0);
      final sent = b.requests.skip(before).map((r) => jsonDecode(r.body)).toList();
      expect(sent.map((r) => r['type']).toList(), ['ENTRADA', 'SALIDA']);
      expect(sent.map((r) => r['timestamp']).toList(), ['2026-12-08T14:00:00.000Z', '2026-12-08T23:00:00.000Z']);
      // Cada uno conserva su clientId (el backend no duplica si ya había llegado).
      expect(sent[0]['clientId'], isNot(sent[1]['clientId']));
    });

    test('sin señal y empleado fuera de la lista: se guarda y el servidor lo valida al enviarlo', () async {
      final b = FakeBackend({})..offline = true;
      final s = AttendanceSession(api: b.api, employees: const []);
      final r = await s.process('employee/$id3', AttendanceMode.entrada, now: at);
      expect(r.status, ScanStatus.queued);
    });

    test('un rechazo del servidor (4xx) no se guarda en la cola', () async {
      final b = FakeBackend({
        'GET /attendance': (_) => FakeBackend.json([]),
        'POST /attendance': (_) => FakeBackend.json({'error': 'El empleado está dado de baja'}, 409),
      });
      final queue = AttendanceQueue();
      final s = AttendanceSession(api: b.api, employees: employees, queue: queue);
      final r = await s.process('employee/$id1', AttendanceMode.auto, now: at);
      expect(r.status, ScanStatus.error);
      expect(r.message, 'El empleado está dado de baja');
      expect(await queue.count(), 0);
    });
  });
}
