import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/tools.dart';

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
}
