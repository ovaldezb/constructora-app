import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/locations.dart';

void main() {
  final real = {'_id': 'a', 'nombre': 'Obra Centro', 'isActivo': true};
  final borrada = {'_id': 'b', 'nombre': 'Obra Centro', 'isActivo': false};
  final sinCampo = {'_id': 'c', 'nombre': 'Bodega'};

  test('activeLocations deja fuera las desactivadas (no se ofrecen como destino)', () {
    expect(activeLocations([real, borrada, sinCampo]), [real, sinCampo]);
  });

  test('selectableLocations conserva la seleccionada aunque esté inactiva', () {
    expect(selectableLocations([real, borrada], 'b'), [real, borrada]);
    expect(selectableLocations([real, borrada], 'a'), [real]);
    expect(selectableLocations([real, borrada], null), [real]);
  });

  test('deleteLocationMessage distingue borrado de desactivación', () {
    expect(deleteLocationMessage({'deleted': true}), 'Locación eliminada.');
    expect(deleteLocationMessage({'deleted': false, 'deactivated': true}), contains('se desactivó'));
  });
}
