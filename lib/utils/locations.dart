// Reglas de locaciones compartidas por las pantallas.

bool isActiveLocation(dynamic location) => location is Map && location['isActivo'] != false;

/// Solo las activas: son las únicas que se ofrecen como destino o asignación.
List<dynamic> activeLocations(List<dynamic> locations) =>
    locations.where(isActiveLocation).toList();

/// Activas más la ya seleccionada (aunque se haya desactivado), para que el
/// Dropdown siempre contenga su valor actual.
List<dynamic> selectableLocations(List<dynamic> locations, String? selectedId) =>
    locations
        .where((l) => isActiveLocation(l) || (selectedId != null && l is Map && l['_id'] == selectedId))
        .toList();

/// Texto para el usuario según lo que hizo el backend al "eliminar".
String deleteLocationMessage(dynamic response) {
  if (response is Map && response['deleted'] == true) return 'Locación eliminada.';
  if (response is Map && response['deactivated'] == true) {
    return 'La locación tiene empleados o movimientos registrados: se desactivó y ya no aparecerá en las listas.';
  }
  return 'Locación eliminada.';
}
