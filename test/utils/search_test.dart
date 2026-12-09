import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/search.dart';

void main() {
  test('ignora mayúsculas y acentos', () {
    expect(normalizeSearch('Oficial de ALBAÑIL'), 'oficial de albanil');
    expect(matchesSearch(['José Pérez'], 'jose perez'), isTrue);
    expect(matchesSearch(['Jose Perez'], 'PÉREZ'), isTrue);
  });

  test('cada palabra puede estar en un campo distinto', () {
    expect(matchesSearch(['Juan', 'Pérez', 'Cabo'], 'juan cabo'), isTrue);
    expect(matchesSearch(['Juan', 'Pérez', 'Cabo'], 'juan ayudante'), isFalse);
  });

  test('búsqueda vacía coincide con todo y los campos nulos no fallan', () {
    expect(matchesSearch([null, 'x'], '   '), isTrue);
    expect(matchesSearch([null, 2024], '2024'), isTrue);
  });
}
