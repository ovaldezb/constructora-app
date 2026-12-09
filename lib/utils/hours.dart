// Horas trabajadas por empleado a partir de las marcas de Entrada/Salida.

import 'dashboard_stats.dart';
import 'tools.dart';

/// Horas de un empleado en un día (local).
class DayHours {
  DayHours(this.day);

  final DateTime day;
  Duration worked = Duration.zero;

  /// Marcas que no se pudieron emparejar: no suman horas.
  final List<String> issues = [];
}

class EmployeeHours {
  EmployeeHours(this.id, this.employee);

  final String id;
  final Map employee;
  final Map<DateTime, DayHours> days = {};

  String get name => personName(employee);
  String get puesto => (employee['puesto'] ?? '').toString();

  Duration get total => days.values.fold(Duration.zero, (sum, d) => sum + d.worked);

  /// Días con al menos un turno completo (Entrada y Salida).
  int get daysWorked => days.values.where((d) => d.worked > Duration.zero).length;

  int get issueCount => days.values.fold(0, (n, d) => n + d.issues.length);
}

DateTime _localDay(DateTime t) => DateTime(t.year, t.month, t.day);

/// Empareja, por empleado y día, cada ENTRADA con la siguiente SALIDA.
///
/// - Una ENTRADA seguida de otra ENTRADA, o que termina el día sin SALIDA,
///   queda como incidencia "Entrada sin salida".
/// - Una SALIDA sin ENTRADA previa ese día es incidencia "Salida sin entrada".
///
/// Resultado ordenado por nombre.
List<EmployeeHours> computeHours(List<dynamic> records) {
  final byEmployee = <String, EmployeeHours>{};
  final marks = <String, List<(DateTime, String)>>{};

  for (final r in records) {
    if (r is! Map) continue;
    final id = recordEmployeeId(r);
    final ts = DateTime.tryParse(r['timestamp'] ?? '');
    final type = r['type'];
    if (id == null || ts == null || (type != 'ENTRADA' && type != 'SALIDA')) continue;
    final emp = r['employeeId'];
    byEmployee.putIfAbsent(id, () => EmployeeHours(id, emp is Map ? emp : {'_id': id}));
    marks.putIfAbsent(id, () => []).add((ts.toLocal(), type as String));
  }

  final fmt = _hhmm;
  for (final entry in marks.entries) {
    final eh = byEmployee[entry.key]!;
    final list = entry.value..sort((a, b) => a.$1.compareTo(b.$1));
    DateTime? open;

    void closeDay() {
      if (open != null) {
        eh.days.putIfAbsent(_localDay(open!), () => DayHours(_localDay(open!))).issues
            .add('Entrada ${fmt(open!)} sin salida');
        open = null;
      }
    }

    for (final (time, type) in list) {
      if (open != null && _localDay(open!) != _localDay(time)) closeDay();
      final day = eh.days.putIfAbsent(_localDay(time), () => DayHours(_localDay(time)));
      if (type == 'ENTRADA') {
        if (open != null) day.issues.add('Entrada ${fmt(open!)} sin salida');
        open = time;
      } else if (open == null) {
        day.issues.add('Salida ${fmt(time)} sin entrada');
      } else {
        // Redondeado al minuto, igual que la web.
        day.worked += Duration(minutes: (time.difference(open!).inSeconds / 60).round());
        open = null;
      }
    }
    closeDay();
  }

  return byEmployee.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

/// "lun 08/12", sin depender de los datos de idioma de intl.
String dayLabel(DateTime d) => '${_weekdays[d.weekday - 1]} ${_two(d.day)}/${_two(d.month)}';

String _two(int n) => n.toString().padLeft(2, '0');
String _hhmm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// "8 h 30 min", "45 min", "0 h".
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0 && m == 0) return '0 h';
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// Horas en decimal con dos dígitos, para hojas de cálculo: 8.50.
String decimalHours(Duration d) => (d.inMinutes / 60).toStringAsFixed(2);

/// Días (locales) del rango, inclusive.
List<DateTime> daysInRange(DateTime start, DateTime end) {
  final days = <DateTime>[];
  for (var d = _localDay(start); !d.isAfter(_localDay(end)); d = DateTime(d.year, d.month, d.day + 1)) {
    days.add(d);
  }
  return days;
}

String _csvCell(Object? value) {
  final s = (value ?? '').toString();
  return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// CSV para la nómina: una fila por empleado, una columna de horas por día,
/// total, días trabajados e incidencias.
String hoursCsv(List<EmployeeHours> rows, List<DateTime> days) {
  final header = [
    'Empleado',
    'Puesto',
    for (final d in days) '${_two(d.day)}/${_two(d.month)}/${d.year}',
    'Total horas',
    'Días trabajados',
    'Incidencias',
  ];
  final lines = [header.map(_csvCell).join(',')];
  for (final r in rows) {
    final issues = [
      for (final d in r.days.values.toList()..sort((a, b) => a.day.compareTo(b.day)))
        for (final i in d.issues) '${_two(d.day.day)}/${_two(d.day.month)}: $i',
    ];
    lines.add([
      r.name,
      r.puesto,
      for (final d in days) decimalHours(r.days[d]?.worked ?? Duration.zero),
      decimalHours(r.total),
      r.daysWorked,
      issues.join('; '),
    ].map(_csvCell).join(','));
  }
  return '${lines.join('\r\n')}\r\n';
}
