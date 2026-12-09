// Pase de lista por QR: decide Entrada/Salida y evita registros duplicados.

import '../services/api_service.dart';
import 'dashboard_stats.dart';

/// Cómo se elige el tipo de registro al escanear.
enum AttendanceMode { auto, entrada, salida }

/// Una segunda lectura del mismo empleado dentro de este lapso se ignora:
/// evita que un QR leído dos veces registre Entrada y en seguida Salida.
const attendanceMinGap = Duration(minutes: 5);

/// Id del empleado de un QR `employee/<id>`; null si el QR no es de empleado.
String? parseEmployeeQr(String raw) {
  final value = raw.trim();
  if (!value.startsWith('employee/')) return null;
  final id = value.substring('employee/'.length).trim();
  // Id de MongoDB: 24 hexadecimales. Otro valor haría fallar al API con 500.
  return RegExp(r'^[a-fA-F0-9]{24}$').hasMatch(id) ? id : null;
}

/// Tipo a registrar según la última marca de hoy y el modo elegido.
/// En automático: si la última de hoy fue ENTRADA, toca SALIDA; si no, ENTRADA.
String nextAttendanceType(Map? lastToday, AttendanceMode mode) {
  switch (mode) {
    case AttendanceMode.entrada:
      return 'ENTRADA';
    case AttendanceMode.salida:
      return 'SALIDA';
    case AttendanceMode.auto:
      return lastToday?['type'] == 'ENTRADA' ? 'SALIDA' : 'ENTRADA';
  }
}

enum ScanStatus { registered, duplicate, invalidQr, unknownEmployee, inactiveEmployee, error }

class ScanResult {
  const ScanResult(this.status, {this.employee, this.type, this.time, this.message});

  final ScanStatus status;
  final Map? employee;

  /// ENTRADA/SALIDA registrada, o la del registro reciente si es duplicado.
  final String? type;
  final DateTime? time;
  final String? message;

  bool get ok => status == ScanStatus.registered;
}

/// Sesión de pase de lista: procesa cada QR leído contra el API.
class AttendanceSession {
  AttendanceSession({
    required this.api,
    required List<dynamic> employees,
    this.supervisorId = 'SUPERVISOR_DEV_USER',
  }) : _employees = {
          for (final e in employees)
            if (e is Map && e['_id'] is String) e['_id'] as String: e,
        };

  final ApiService api;
  final String supervisorId;
  final Map<String, Map> _employees;

  /// Última marca registrada en esta sesión, por empleado.
  final Map<String, Map> _lastBySession = {};

  /// Registros hechos en esta sesión, el más reciente primero.
  final List<ScanResult> registered = [];

  Future<ScanResult> process(String raw, AttendanceMode mode, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    final id = parseEmployeeQr(raw);
    if (id == null) {
      return const ScanResult(ScanStatus.invalidQr, message: 'El código no es de un empleado.');
    }

    try {
      final employee = await _employee(id);
      if (employee == null) {
        return const ScanResult(ScanStatus.unknownEmployee, message: 'Empleado no encontrado.');
      }
      if (employee['isActivo'] == false) {
        return ScanResult(ScanStatus.inactiveEmployee,
            employee: employee, message: 'El empleado está dado de baja.');
      }

      final last = await _lastToday(id, at);
      final lastTime = DateTime.tryParse(last?['timestamp'] ?? '');
      if (lastTime != null && at.difference(lastTime).abs() < attendanceMinGap) {
        return ScanResult(ScanStatus.duplicate,
            employee: employee, type: last!['type'], time: lastTime.toLocal());
      }

      final type = nextAttendanceType(last, mode);
      final record = {
        'employeeId': id,
        'type': type,
        'supervisorId': supervisorId,
        // En UTC: sin zona, el backend la interpreta como UTC y queda corrida.
        'timestamp': at.toUtc().toIso8601String(),
      };
      await api.post('/attendance', record);
      _lastBySession[id] = record;
      final result = ScanResult(ScanStatus.registered, employee: employee, type: type, time: at);
      registered.insert(0, result);
      return result;
    } catch (e) {
      return ScanResult(ScanStatus.error, message: apiErrorMessage(e));
    }
  }

  Future<Map?> _employee(String id) async {
    final known = _employees[id];
    if (known != null) return known;
    try {
      // Dado de alta después de abrir la pantalla.
      final fetched = await api.get('/employees/$id');
      if (fetched is Map) {
        _employees[id] = fetched;
        return fetched;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 400) return null;
      rethrow;
    }
    return null;
  }

  /// Última marca de hoy: la de esta sesión si la hay; si no, la del API.
  Future<Map?> _lastToday(String id, DateTime now) async {
    final local = _lastBySession[id];
    if (local != null) return local;
    final from = Uri.encodeQueryComponent(startOfDay(now).toUtc().toIso8601String());
    final data = await api.get('/attendance?employeeId=$id&startDate=$from&limit=1');
    if (data is List && data.isNotEmpty && data.first is Map) return data.first as Map;
    return null;
  }
}
