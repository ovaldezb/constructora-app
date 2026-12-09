import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/utils/products.dart';

void main() {
  test('avisa reabastecer al llegar al mínimo (o menos); sin mínimo nunca', () {
    expect(needsRestock({'cantidad': 10, 'stockMinimo': 20}), isTrue);
    expect(needsRestock({'cantidad': 20, 'stockMinimo': 20}), isTrue);
    expect(needsRestock({'cantidad': 21, 'stockMinimo': 20}), isFalse);
    expect(needsRestock({'cantidad': 0, 'stockMinimo': 0}), isFalse);
    expect(needsRestock({'cantidad': 0}), isFalse);
    expect(needsRestock({'cantidad': '5', 'stockMinimo': '7.5'}), isTrue);
  });
}
