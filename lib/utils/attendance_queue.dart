// Cola local de asistencias que no se pudieron enviar (sin señal en la obra).
// Se guarda en el teléfono y se reintenta; el backend usa `clientId` para no
// duplicar un registro que sí había llegado.

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';

/// Id único por registro (128 bits aleatorios en hex).
String newClientId([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// true si vale la pena reintentar: sin red, sesión vencida o error del servidor.
/// Un 4xx (empleado de baja, datos inválidos) no se arregla reintentando.
bool isRetryable(Object error) {
  if (error is! ApiException) return true;
  final code = error.statusCode;
  return code == null || code == 401 || code == 408 || code == 429 || code >= 500;
}

class FlushResult {
  const FlushResult({this.sent = 0, this.rejected = const [], this.remaining = 0});

  final int sent;

  /// Registros que el servidor rechazó (no se reintentan): "Nombre: motivo".
  final List<String> rejected;
  final int remaining;
}

class AttendanceQueue {
  AttendanceQueue({SharedPreferences? prefs})
      : _prefs = prefs != null ? Future.value(prefs) : SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;
  static const _key = 'attendance_queue_v1';
  static const _employeesKey = 'attendance_employees_v1';

  bool _flushing = false;

  /// Pendientes, el más antiguo primero. Cada uno: {body: {...}, nombre: '...'}.
  Future<List<Map<String, dynamic>>> items() async {
    final raw = (await _prefs).getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map>().map(Map<String, dynamic>.from).toList();
    } catch (_) {
      return [];
    }
  }

  Future<int> count() async => (await items()).length;

  Future<void> _save(List<Map<String, dynamic>> list) async =>
      (await _prefs).setString(_key, jsonEncode(list));

  Future<void> add(Map<String, dynamic> body, {String nombre = ''}) async {
    final list = await items();
    list.add({'body': body, 'nombre': nombre});
    await _save(list);
  }

  /// Último registro en cola de [employeeId] desde [since] (para decidir Entrada/Salida sin red).
  Future<Map<String, dynamic>?> lastFor(String employeeId, DateTime since) async {
    Map<String, dynamic>? last;
    for (final item in await items()) {
      final body = Map<String, dynamic>.from(item['body'] as Map);
      final at = DateTime.tryParse(body['timestamp'] ?? '');
      if (body['employeeId'] == employeeId && at != null && !at.isBefore(since)) last = body;
    }
    return last;
  }

  /// Envía los pendientes en orden. Se detiene en el primer error reintentable
  /// (sigue sin señal); los rechazados por el servidor salen de la cola.
  Future<FlushResult> flush(ApiService api) async {
    if (_flushing) return FlushResult(remaining: await count());
    _flushing = true;
    try {
      final list = await items();
      var sent = 0;
      final rejected = <String>[];
      while (list.isNotEmpty) {
        final item = list.first;
        try {
          await api.post('/attendance', Map<String, dynamic>.from(item['body'] as Map));
          sent++;
        } catch (e) {
          if (isRetryable(e)) break;
          final nombre = (item['nombre'] ?? '').toString();
          rejected.add('${nombre.isEmpty ? 'Registro' : nombre}: ${apiErrorMessage(e)}');
        }
        list.removeAt(0);
        await _save(list);
      }
      return FlushResult(sent: sent, rejected: rejected, remaining: list.length);
    } finally {
      _flushing = false;
    }
  }

  /// Guarda la lista de empleados para poder pasar lista si se abre sin señal.
  Future<void> cacheEmployees(List<dynamic> employees) async {
    const keep = ['_id', 'nombre', 'apellidoPaterno', 'apellidoMaterno', 'puesto', 'isActivo', 'idLocacion'];
    final slim = [
      for (final e in employees)
        if (e is Map) {for (final k in keep) if (e.containsKey(k)) k: e[k] is Map ? (e[k] as Map)['_id'] : e[k]},
    ];
    await (await _prefs).setString(_employeesKey, jsonEncode(slim));
  }

  Future<List<dynamic>> cachedEmployees() async {
    final raw = (await _prefs).getString(_employeesKey);
    if (raw == null) return [];
    try {
      return jsonDecode(raw) as List;
    } catch (_) {
      return [];
    }
  }
}
