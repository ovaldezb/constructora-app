// Reglas de préstamo de herramientas compartidas por las pantallas.

const toolEstados = {
  'DISPONIBLE': 'Disponible 🟢',
  'PRESTADO': 'Prestado 🔴',
  'EN_REPARACION': 'En Reparación 🟠',
  'BAJA': 'Baja ⚫',
};

/// Estados que se pueden elegir al editar. "Prestado" no: el préstamo se
/// registra con Asignar/Recibir para que quede quién la tiene y su historial.
/// Si ya está prestada, el estado queda fijo hasta recibirla.
List<String> editableEstados(String? current) {
  if (current == 'PRESTADO') return const ['PRESTADO'];
  return const ['DISPONIBLE', 'EN_REPARACION', 'BAJA'];
}

/// Se puede asignar (si está disponible) o recibir (si está prestada).
bool canRegisterMovement(Map<String, dynamic> tool) {
  final estado = tool['estado'] ?? 'DISPONIBLE';
  return estado == 'DISPONIBLE' || estado == 'PRESTADO';
}

/// ENTRADA (recibir) si está prestada a alguien; si no, SALIDA (asignar).
/// Una "Prestada" sin responsable (se cambió el estado a mano) se corrige asignándola.
String nextMovementType(Map<String, dynamic> tool) =>
    tool['estado'] == 'PRESTADO' && holderId(tool) != null ? 'ENTRADA' : 'SALIDA';

String personName(dynamic person) {
  if (person is! Map) return '';
  return [person['nombre'], person['apellidoPaterno'], person['apellidoMaterno']]
      .where((p) => p != null && p.toString().trim().isNotEmpty)
      .join(' ');
}

/// Id del empleado que la tiene, venga poblado o como id.
String? holderId(Map<String, dynamic> tool) {
  final holder = tool['currentHolder'];
  if (holder is Map) return holder['_id'] as String?;
  if (holder is String && holder.isNotEmpty) return holder;
  return null;
}
