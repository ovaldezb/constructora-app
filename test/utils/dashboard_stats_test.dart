import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/dashboard_stats.dart';

void main() {
  test('asistencia de hoy: distintos con entrada y quiénes siguen en obra', () {
    final records = [
      {'employeeId': {'_id': 'e1'}, 'type': 'ENTRADA', 'timestamp': '2026-12-08T14:00:00.000Z'},
      {'employeeId': {'_id': 'e1'}, 'type': 'SALIDA', 'timestamp': '2026-12-08T23:00:00.000Z'},
      {'employeeId': 'e2', 'type': 'ENTRADA', 'timestamp': '2026-12-08T14:05:00.000Z'},
      // Llegan en desorden (el API ordena descendente): cuenta la última marca.
      {'employeeId': {'_id': 'e3'}, 'type': 'ENTRADA', 'timestamp': '2026-12-08T20:00:00.000Z'},
      {'employeeId': {'_id': 'e3'}, 'type': 'SALIDA', 'timestamp': '2026-12-08T19:00:00.000Z'},
      {'employeeId': null, 'type': 'ENTRADA', 'timestamp': '2026-12-08T14:00:00.000Z'},
    ];
    final r = attendanceToday(records);
    expect(r.attended, 3);
    expect(r.onSite, 2); // e2 y e3
  });

  test('indicadores de herramientas', () {
    final now = DateTime.utc(2026, 12, 8);
    final s = toolStats([
      {'estado': 'DISPONIBLE'},
      {},
      {'estado': 'PRESTADO', 'fechaDevolucionEstimada': '2026-12-01T00:00:00.000Z'},
      {'estado': 'PRESTADO'},
      {'estado': 'BAJA'},
    ], now: now);
    expect(s.available, 2);
    expect(s.lent, 2);
    expect(s.overdue, 1);
  });

  test('inicio del día local', () {
    expect(startOfDay(DateTime(2026, 12, 8, 17, 30)), DateTime(2026, 12, 8));
  });
}
