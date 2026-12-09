// Reglas de inventario compartidas por las pantallas.

num _num(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

/// Existencia mínima configurada (0 = sin aviso).
num stockMinimo(Map product) => _num(product['stockMinimo']);

/// true si el producto llegó a su stock mínimo (o menos) y hay que reabastecer.
bool needsRestock(Map product) {
  final min = stockMinimo(product);
  return min > 0 && _num(product['cantidad']) <= min;
}
