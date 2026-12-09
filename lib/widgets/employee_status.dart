import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../utils/tools.dart' show personName;

/// Da de baja (o reactiva) a un empleado después de confirmarlo.
///
/// Nunca borra: el backend solo marca `isActivo: false`, así se conservan su
/// asistencia y sus préstamos. Devuelve true si cambió.
Future<bool> setEmployeeActive(BuildContext context, ApiService api, Map emp, {required bool active}) async {
  final name = personName(emp);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(active ? 'Reactivar empleado' : 'Dar de baja'),
      content: Text(active
          ? '¿Reactivar a $name? Podrá volver a registrar asistencia.'
          : '¿Dar de baja a $name?\n\nYa no podrá registrar asistencia. Su historial se conserva '
              'y un administrador puede reactivarlo.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(active ? 'Reactivar' : 'Dar de baja',
              style: TextStyle(color: active ? Colors.green : Colors.red)),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    if (active) {
      await api.put('/employees/${emp['_id']}', {'isActivo': true});
    } else {
      await api.delete('/employees/${emp['_id']}');
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(active ? '$name reactivado.' : '$name dado de baja.')));
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo: ${apiErrorMessage(e)}')));
    }
    return false;
  }
}
