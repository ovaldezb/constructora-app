import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/utils/hours.dart';

Map<String, dynamic> mark(String emp, String type, DateTime localTime, {String nombre = 'Juan'}) => {
      'employeeId': {'_id': emp, 'nombre': nombre, 'apellidoPaterno': 'Pérez', 'puesto': 'Cabo'},
      'type': type,
      'timestamp': localTime.toUtc().toIso8601String(),
    };

void main() {
  final lun = DateTime(2026, 12, 7);
  DateTime at(DateTime day, int h, [int m = 0]) => DateTime(day.year, day.month, day.day, h, m);
  final mar = DateTime(2026, 12, 8);

  test('suma turnos completos por día, aunque lleguen en desorden', () {
    final rows = computeHours([
      mark('e1', 'SALIDA', at(lun, 17, 30)),
      mark('e1', 'ENTRADA', at(lun, 8)),
      mark('e1', 'ENTRADA', at(mar, 8)),
      mark('e1', 'SALIDA', at(mar, 13)),
      // Regresa de comer: segundo turno el mismo día.
      mark('e1', 'ENTRADA', at(mar, 14)),
      mark('e1', 'SALIDA', at(mar, 17)),
    ]);
    expect(rows, hasLength(1));
    final r = rows.single;
    expect(r.days[lun]!.worked, const Duration(hours: 9, minutes: 30));
    expect(r.days[mar]!.worked, const Duration(hours: 8));
    expect(r.total, const Duration(hours: 17, minutes: 30));
    expect(r.daysWorked, 2);
    expect(r.issueCount, 0);
  });

  test('marcas sin pareja son incidencias y no suman', () {
    final r = computeHours([
      mark('e1', 'ENTRADA', at(lun, 8)), // olvidó checar salida
      mark('e1', 'SALIDA', at(mar, 17)), // olvidó checar entrada
      mark('e1', 'ENTRADA', at(mar, 18)),
      mark('e1', 'ENTRADA', at(mar, 18, 5)), // doble entrada
      mark('e1', 'SALIDA', at(mar, 20, 5)),
    ]).single;
    expect(r.days[lun]!.worked, Duration.zero);
    expect(r.days[lun]!.issues, ['Entrada 08:00 sin salida']);
    expect(r.days[mar]!.issues, ['Salida 17:00 sin entrada', 'Entrada 18:00 sin salida']);
    expect(r.days[mar]!.worked, const Duration(hours: 2));
    expect(r.daysWorked, 1);
    expect(r.issueCount, 3);
  });

  test('ordena por nombre e ignora registros sin empleado', () {
    final rows = computeHours([
      mark('e2', 'ENTRADA', at(lun, 8), nombre: 'Zoila'),
      mark('e1', 'ENTRADA', at(lun, 8), nombre: 'Ana'),
      {'employeeId': null, 'type': 'ENTRADA', 'timestamp': at(lun, 8).toUtc().toIso8601String()},
    ]);
    expect(rows.map((r) => r.name), ['Ana Pérez', 'Zoila Pérez']);
  });

  test('formatos de duración y días del rango', () {
    expect(formatDuration(const Duration(hours: 8, minutes: 30)), '8 h 30 min');
    expect(formatDuration(const Duration(minutes: 45)), '45 min');
    expect(formatDuration(Duration.zero), '0 h');
    expect(decimalHours(const Duration(hours: 8, minutes: 30)), '8.50');
    expect(daysInRange(DateTime(2026, 11, 30), DateTime(2026, 12, 2)),
        [DateTime(2026, 11, 30), DateTime(2026, 12, 1), DateTime(2026, 12, 2)]);
    expect(dayLabel(DateTime(2026, 12, 8)), 'mar 08/12');
  });

  test('CSV: una columna por día, total e incidencias', () {
    final rows = computeHours([
      mark('e1', 'ENTRADA', at(lun, 8)),
      mark('e1', 'SALIDA', at(lun, 16, 30)),
      mark('e1', 'ENTRADA', at(mar, 8)),
    ]);
    final csv = hoursCsv(rows, daysInRange(lun, mar));
    final lines = csv.trim().split('\r\n');
    expect(lines[0], 'Empleado,Puesto,07/12/2026,08/12/2026,Total horas,Días trabajados,Incidencias');
    expect(lines[1], 'Juan Pérez,Cabo,8.50,0.00,8.50,1,08/12: Entrada 08:00 sin salida');
  });

  test('cada turno se redondea al minuto (igual que la web)', () {
    final r = computeHours([
      {'employeeId': {'_id': 'e1'}, 'type': 'ENTRADA', 'timestamp': '2026-12-07T14:00:00.000Z'},
      {'employeeId': {'_id': 'e1'}, 'type': 'SALIDA', 'timestamp': '2026-12-07T14:00:40.000Z'},
    ]).single;
    expect(r.total, const Duration(minutes: 1));
    expect(formatDuration(r.total), '1 min');
  });
}
