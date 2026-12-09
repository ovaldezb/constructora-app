import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/utils/tools.dart';

void main() {
  test('al editar no se puede elegir "Prestado"', () {
    expect(editableEstados('DISPONIBLE'), isNot(contains('PRESTADO')));
    expect(editableEstados(null), ['DISPONIBLE', 'EN_REPARACION', 'BAJA']);
  });

  test('una herramienta prestada conserva su estado hasta recibirla', () {
    expect(editableEstados('PRESTADO'), ['PRESTADO']);
  });

  test('siguiente movimiento: asignar si está disponible, recibir si está prestada', () {
    expect(nextMovementType({'estado': 'DISPONIBLE'}), 'SALIDA');
    expect(nextMovementType({'estado': 'PRESTADO', 'currentHolder': {'_id': 'e1'}}), 'ENTRADA');
    // Dato viejo: "Prestada" sin responsable → se corrige asignándola.
    expect(nextMovementType({'estado': 'PRESTADO'}), 'SALIDA');
    expect(canRegisterMovement({'estado': 'EN_REPARACION'}), isFalse);
    expect(canRegisterMovement({'estado': 'BAJA'}), isFalse);
    expect(canRegisterMovement({}), isTrue);
  });

  test('holderId y personName aceptan el empleado poblado o solo el id', () {
    expect(holderId({'currentHolder': {'_id': 'e1'}}), 'e1');
    expect(holderId({'currentHolder': 'e2'}), 'e2');
    expect(holderId({'currentHolder': null}), isNull);
    expect(personName({'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'apellidoMaterno': ''}), 'Juan Pérez');
    expect(personName(null), '');
  });

  test('vencida: prestada y con la devolución ya pasada', () {
    final now = DateTime.utc(2026, 12, 8);
    final vencida = {'estado': 'PRESTADO', 'fechaDevolucionEstimada': '2026-12-07T23:59:00.000Z'};
    final aTiempo = {'estado': 'PRESTADO', 'fechaDevolucionEstimada': '2026-12-09T23:59:00.000Z'};
    expect(isOverdueTool(vencida, now: now), isTrue);
    expect(isOverdueTool(aTiempo, now: now), isFalse);
    expect(isOverdueTool({'estado': 'PRESTADO'}, now: now), isFalse);
    // Ya recibida: aunque quede la fecha vieja, no está vencida.
    expect(isOverdueTool({...vencida, 'estado': 'DISPONIBLE'}, now: now), isFalse);
  });

  test('filtros de la lista por estado y vencidas', () {
    final now = DateTime.utc(2026, 12, 8);
    final vencida = {'estado': 'PRESTADO', 'fechaDevolucionEstimada': '2026-12-01T00:00:00.000Z'};
    expect(matchesToolFilter(vencida, 'TODAS', now: now), isTrue);
    expect(matchesToolFilter(vencida, 'PRESTADO', now: now), isTrue);
    expect(matchesToolFilter(vencida, 'VENCIDA', now: now), isTrue);
    expect(matchesToolFilter(vencida, 'DISPONIBLE', now: now), isFalse);
    expect(matchesToolFilter({}, 'DISPONIBLE', now: now), isTrue);
  });

  test('¿quién tiene qué?: prestadas por persona, primero quien tiene vencidas', () {
    final now = DateTime.utc(2026, 12, 9);
    final juan = {'_id': 'j', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez'};
    final ana = {'_id': 'a', 'nombre': 'Ana', 'apellidoPaterno': 'Ruiz'};
    final groups = toolsByHolder([
      {'descripcion': 'Taladro', 'estado': 'PRESTADO', 'currentHolder': juan, 'fechaDevolucionEstimada': '2026-12-20T00:00:00.000Z'},
      {'descripcion': 'Pulidora', 'estado': 'PRESTADO', 'currentHolder': juan},
      {'descripcion': 'Esmeril', 'estado': 'PRESTADO', 'currentHolder': ana, 'fechaDevolucionEstimada': '2026-12-01T00:00:00.000Z'},
      {'descripcion': 'Sierra', 'estado': 'DISPONIBLE'},
      {'descripcion': 'Sin responsable', 'estado': 'PRESTADO'},
    ], now: now);

    expect(groups.map((g) => personName(g.holder)), ['Ana Ruiz', 'Juan Pérez']);
    expect(groups.first.overdue(now: now), 1);
    expect(groups.last.tools.map((t) => t['descripcion']), ['Taladro', 'Pulidora']);
  });
}
