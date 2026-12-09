// Cálculos de los indicadores del panel a partir de las respuestas del API.

import 'tools.dart';

/// Id del empleado de un registro, venga poblado o como id.
String? recordEmployeeId(dynamic record) {
  final emp = record is Map ? record['employeeId'] : null;
  if (emp is Map) return emp['_id'] as String?;
  if (emp is String && emp.isNotEmpty) return emp;
  return null;
}

/// Inicio del día local de [now], para pedir la asistencia "de hoy".
DateTime startOfDay(DateTime now) => DateTime(now.year, now.month, now.day);

class AttendanceToday {
  const AttendanceToday({required this.attended, required this.onSite});

  /// Empleados distintos con al menos una ENTRADA hoy.
  final int attended;

  /// Empleados cuya última marca de hoy es ENTRADA (siguen en la obra).
  final int onSite;
}

AttendanceToday attendanceToday(List<dynamic> records) {
  final attended = <String>{};
  final last = <String, Map>{};
  for (final r in records) {
    if (r is! Map) continue;
    final id = recordEmployeeId(r);
    final ts = DateTime.tryParse(r['timestamp'] ?? '');
    if (id == null || ts == null) continue;
    if (r['type'] == 'ENTRADA') attended.add(id);
    final prev = last[id];
    if (prev == null || DateTime.parse(prev['timestamp']).isBefore(ts)) last[id] = r;
  }
  final onSite = last.values.where((r) => r['type'] == 'ENTRADA').length;
  return AttendanceToday(attended: attended.length, onSite: onSite);
}

class ToolStats {
  const ToolStats({required this.available, required this.lent, required this.overdue});
  final int available;
  final int lent;
  final int overdue;
}

ToolStats toolStats(List<dynamic> tools, {DateTime? now}) {
  final maps = tools.whereType<Map>().map((t) => Map<String, dynamic>.from(t)).toList();
  return ToolStats(
    available: maps.where((t) => (t['estado'] ?? 'DISPONIBLE') == 'DISPONIBLE').length,
    lent: maps.where((t) => t['estado'] == 'PRESTADO').length,
    overdue: maps.where((t) => isOverdueTool(t, now: now)).length,
  );
}
