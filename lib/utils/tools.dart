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

/// Prestada y con la fecha comprometida de devolución ya pasada.
bool isOverdueTool(Map<String, dynamic> tool, {DateTime? now}) {
  if (tool['estado'] != 'PRESTADO') return false;
  final devolucion = DateTime.tryParse(tool['fechaDevolucionEstimada'] ?? '');
  return devolucion != null && devolucion.isBefore(now ?? DateTime.now());
}

/// Filtros de la lista de herramientas: 'TODAS', 'VENCIDA' o un estado.
const toolFilters = ['TODAS', 'DISPONIBLE', 'PRESTADO', 'VENCIDA', 'EN_REPARACION', 'BAJA'];

const toolFilterLabels = {
  'TODAS': 'Todas',
  'DISPONIBLE': 'Disponibles',
  'PRESTADO': 'Prestadas',
  'VENCIDA': 'Vencidas',
  'EN_REPARACION': 'En reparación',
  'BAJA': 'Baja',
};

bool matchesToolFilter(Map<String, dynamic> tool, String filter, {DateTime? now}) {
  switch (filter) {
    case 'TODAS':
      return true;
    case 'VENCIDA':
      return isOverdueTool(tool, now: now);
    default:
      return (tool['estado'] ?? 'DISPONIBLE') == filter;
  }
}

/// Herramientas prestadas a una persona.
class HolderTools {
  HolderTools(this.holder, this.tools);

  /// Empleado (poblado) que las tiene.
  final Map holder;
  final List<Map<String, dynamic>> tools;

  int overdue({DateTime? now}) => tools.where((t) => isOverdueTool(t, now: now)).length;
}

/// "¿Quién tiene qué?": las prestadas agrupadas por responsable, primero quien
/// tiene más vencidas y luego quien tiene más herramientas.
List<HolderTools> toolsByHolder(List<dynamic> tools, {DateTime? now}) {
  final groups = <String, HolderTools>{};
  for (final raw in tools.whereType<Map>()) {
    final tool = Map<String, dynamic>.from(raw);
    if (tool['estado'] != 'PRESTADO') continue;
    final id = holderId(tool);
    if (id == null) continue;
    final holder = tool['currentHolder'] is Map ? tool['currentHolder'] as Map : {'_id': id};
    groups.putIfAbsent(id, () => HolderTools(holder, [])).tools.add(tool);
  }
  final list = groups.values.toList()
    ..sort((a, b) {
      final byOverdue = b.overdue(now: now).compareTo(a.overdue(now: now));
      if (byOverdue != 0) return byOverdue;
      final byCount = b.tools.length.compareTo(a.tools.length);
      return byCount != 0 ? byCount : personName(a.holder).compareTo(personName(b.holder));
    });
  for (final g in list) {
    // Dentro de cada persona: vencidas primero, luego por fecha de devolución.
    g.tools.sort((a, b) {
      final ov = (isOverdueTool(b, now: now) ? 1 : 0) - (isOverdueTool(a, now: now) ? 1 : 0);
      if (ov != 0) return ov;
      final da = DateTime.tryParse(a['fechaDevolucionEstimada'] ?? '') ?? DateTime(9999);
      final db = DateTime.tryParse(b['fechaDevolucionEstimada'] ?? '') ?? DateTime(9999);
      return da.compareTo(db);
    });
  }
  return list;
}
