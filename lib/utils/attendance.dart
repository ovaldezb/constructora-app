// Pase de lista por QR: decide Entrada/Salida y evita registros duplicados.

import '../services/api_service.dart';
import 'attendance_queue.dart';
import 'dashboard_stats.dart';
import 'location.dart';
import 'tools.dart' show personName;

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

enum ScanStatus {
  registered,

  /// Sin señal: quedó guardado en el teléfono y se enviará después.
  queued,
  duplicate,
  invalidQr,
  unknownEmployee,
  inactiveEmployee,
  error,
}

class ScanResult {
  const ScanResult(this.status,
      {this.employee, this.type, this.time, this.message, this.outsideSite = false, this.distance});

  final ScanStatus status;
  final Map? employee;

  /// ENTRADA/SALIDA registrada, o la del registro reciente si es duplicado.
  final String? type;
  final DateTime? time;
  final String? message;

  /// El servidor comparó el GPS con la obra y quedó fuera del radio.
  final bool outsideSite;

  /// Metros a la obra, si se pudo calcular.
  final int? distance;

  bool get ok => status == ScanStatus.registered || status == ScanStatus.queued;
}

/// Sesión de pase de lista: procesa cada QR leído contra el API.
class AttendanceSession {
  AttendanceSession({
    required this.api,
    required List<dynamic> employees,
    this.supervisorId = '',
    AttendanceQueue? queue,
    this.locate,
  })  : queue = queue ?? AttendanceQueue(),
        _employees = {
          for (final e in employees)
            if (e is Map && e['_id'] is String) e['_id'] as String: e,
        };

  final ApiService api;

  /// Solo lo usa un backend sin authorizer: el real toma al usuario del token.
  final String supervisorId;

  /// Asistencias que no se pudieron enviar.
  final AttendanceQueue queue;

  /// Ubicación del teléfono (opcional).
  final Locator? locate;
  final Map<String, Map> _employees;

  /// Agrega empleados conocidos (p. ej. la lista guardada si se abrió sin señal).
  void addKnownEmployees(List<dynamic> employees) {
    for (final e in employees) {
      if (e is Map && e['_id'] is String) _employees.putIfAbsent(e['_id'] as String, () => e);
    }
  }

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
      final gps = await _gps();
      final record = <String, dynamic>{
        'employeeId': id,
        'type': type,
        if (supervisorId.isNotEmpty) 'supervisorId': supervisorId,
        // En UTC: sin zona, el backend la interpreta como UTC y queda corrida.
        'timestamp': at.toUtc().toIso8601String(),
        // Si se reintenta (cola sin señal) el backend no lo duplica.
        'clientId': newClientId(),
        if (gps != null) 'gps': gps.toJson(),
      };

      ScanResult result;
      try {
        final saved = await api.post('/attendance', record);
        final distance = saved is Map && saved['distanciaMetros'] is num ? (saved['distanciaMetros'] as num).round() : null;
        result = ScanResult(ScanStatus.registered,
            employee: employee,
            type: type,
            time: at,
            outsideSite: saved is Map && saved['fueraDeObra'] == true,
            distance: distance);
      } catch (e) {
        if (!isRetryable(e)) rethrow;
        await queue.add(record, nombre: personName(employee));
        result = ScanResult(ScanStatus.queued, employee: employee, type: type, time: at);
      }
      _lastBySession[id] = record;
      registered.insert(0, result);
      return result;
    } catch (e) {
      return ScanResult(ScanStatus.error, message: apiErrorMessage(e));
    }
  }

  Future<GpsFix?> _gps() async {
    final l = locate;
    if (l == null) return null;
    try {
      // No frena la ráfaga: si el GPS tarda, este registro va sin ubicación y el
      // siguiente ya usa la lectura que quedó en caché.
      return await l().timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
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
      // Sin señal y no está en la lista guardada: se registra igual y el
      // servidor lo valida al enviarlo.
      if (isRetryable(e)) return {'_id': id, 'nombre': 'Empleado', 'apellidoPaterno': '…${id.substring(18)}'};
      rethrow;
    }
    return null;
  }

  /// Última marca de hoy: la de esta sesión si la hay; si no, la del API.
  Future<Map?> _lastToday(String id, DateTime now) async {
    final local = _lastBySession[id];
    if (local != null) return local;
    final since = startOfDay(now);
    final from = Uri.encodeQueryComponent(since.toUtc().toIso8601String());
    final pending = await queue.lastFor(id, since);
    try {
      final data = await api.get('/attendance?employeeId=$id&startDate=$from&limit=1');
      final server = data is List && data.isNotEmpty && data.first is Map ? data.first as Map : null;
      // Lo de la cola es más reciente que lo del servidor (aún no llega).
      return pending ?? server;
    } catch (e) {
      if (!isRetryable(e)) rethrow;
      return pending;
    }
  }
}
