import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/admin/tool_form_screen.dart';
import 'package:frontend/screens/admin/tool_management_screen.dart';
import 'package:frontend/screens/admin/tool_movement_dialog.dart';

import 'fake_backend.dart';

final juan = {'_id': 'e1', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'apellidoMaterno': 'López', 'isActivo': true};
final ana = {'_id': 'e2', 'nombre': 'Ana', 'apellidoPaterno': 'Ruiz', 'apellidoMaterno': '', 'isActivo': true};
final baja = {'_id': 'e3', 'nombre': 'Pedro', 'apellidoPaterno': 'Baja', 'isActivo': false};

void main() {
  group('diálogo Asignar / Recibir', () {
    late FakeBackend backend;
    bool? result;

    setUp(() {
      result = null;
      backend = FakeBackend({'POST /tool-records': (_) => FakeBackend.json({'message': 'Movement registered'}, 201)});
    });

    Future<void> open(WidgetTester tester, Map<String, dynamic> tool) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showToolMovementDialog(context,
                  api: backend.api, tool: tool, employees: [juan, ana, baja]);
            },
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('asignar exige empleado y registra la SALIDA con quién la tiene', (tester) async {
      await open(tester, {'_id': 't1', 'descripcion': 'Taladro', 'estado': 'DISPONIBLE'});
      expect(find.text('Asignar herramienta'), findsOneWidget);

      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();
      expect(find.text('Selecciona un empleado'), findsOneWidget);
      expect(backend.requests, isEmpty);

      await tester.tap(find.byKey(const Key('movement-employee')));
      await tester.pumpAndSettle();
      expect(find.text('Pedro Baja'), findsNothing); // dados de baja no se ofrecen
      await tester.tap(find.text('Juan Pérez López').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Comentarios'), 'Para la losa');
      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();

      final body = jsonDecode(backend.calls('POST', '/tool-records').single.body) as Map<String, dynamic>;
      expect(body, containsPair('toolId', 't1'));
      expect(body, containsPair('employeeId', 'e1'));
      expect(body, containsPair('type', 'SALIDA'));
      expect(body, containsPair('comentario', 'Para la losa'));
      expect(DateTime.parse(body['timestamp'] as String).isUtc, isTrue);
      expect(result, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('recibir preselecciona a quien la tiene y registra la ENTRADA', (tester) async {
      await open(tester, {'_id': 't1', 'descripcion': 'Taladro', 'estado': 'PRESTADO', 'currentHolder': juan});
      expect(find.text('Recibir herramienta'), findsOneWidget);
      expect(find.text('Juan Pérez López'), findsOneWidget);

      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();

      final body = jsonDecode(backend.calls('POST', '/tool-records').single.body) as Map<String, dynamic>;
      expect(body['type'], 'ENTRADA');
      expect(body['employeeId'], 'e1');
      expect(body.containsKey('fechaDevolucionEstimada'), isFalse);
      expect(result, isTrue);
    });

    testWidgets('al recibir, quien la tiene aparece aunque esté dado de baja', (tester) async {
      await open(tester, {'_id': 't1', 'descripcion': 'Taladro', 'estado': 'PRESTADO', 'currentHolder': baja});
      expect(find.text('Pedro Baja'), findsOneWidget);
    });

    testWidgets('si el backend lo rechaza, muestra el motivo y no cierra', (tester) async {
      backend = FakeBackend({
        'POST /tool-records': (_) => FakeBackend.json(
            {'error': 'La herramienta ya está prestada: regístrala como recibida antes de asignarla de nuevo.'}, 409),
      });
      await open(tester, {'_id': 't1', 'descripcion': 'Taladro', 'estado': 'PRESTADO', 'currentHolder': juan});

      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ya está prestada'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(result, isNull);
    });
  });

  group('lista de herramientas (admin)', () {
    testWidgets('muestra quién la tiene y ofrece Asignar / Recibir', (tester) async {
      final backend = FakeBackend({
        'GET /tools': (_) => FakeBackend.json([
              {'_id': 't1', 'descripcion': 'Taladro', 'tipo': 'Eléctrica', 'estado': 'PRESTADO', 'isActivo': true,
                'currentHolder': juan, 'fechaPrestamo': '2026-12-01T15:00:00.000Z'},
              {'_id': 't2', 'descripcion': 'Pulidora', 'tipo': 'Eléctrica', 'estado': 'DISPONIBLE', 'isActivo': true},
              {'_id': 't3', 'descripcion': 'Revolvedora', 'tipo': 'Obra', 'estado': 'PRESTADO', 'isActivo': true},
              {'_id': 't4', 'descripcion': 'Esmeril', 'tipo': 'Eléctrica', 'estado': 'EN_REPARACION', 'isActivo': true},
            ]),
        'GET /employees': (_) => FakeBackend.json([juan, ana]),
        'GET /tool-records': (_) => FakeBackend.json([
              {'_id': 'r1', 'type': 'SALIDA', 'timestamp': '2026-12-01T15:00:00.000Z', 'comentario': 'Losa',
                'employeeId': {'_id': 'e1', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez'}},
            ]),
      });
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: ToolManagementScreen(api: backend.api)));
      await tester.pumpAndSettle();

      expect(find.text('Con: Juan Pérez López'), findsOneWidget);
      expect(find.textContaining('Sin responsable registrado'), findsOneWidget); // dato viejo: se corrige con Asignar
      expect(find.byKey(const Key('movement-t1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('movement-t1')), matching: find.text('Recibir')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('movement-t2')), matching: find.text('Asignar')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('movement-t3')), matching: find.text('Asignar')), findsOneWidget);
      expect(find.byKey(const Key('movement-t4')), findsNothing);

      await tester.tap(find.byIcon(Icons.history).first);
      await tester.pumpAndSettle();
      expect(find.text('Entregada a Juan Pérez'), findsOneWidget);
      expect(find.textContaining('Losa'), findsOneWidget);
      expect(backend.requests.last.url.queryParameters, {'toolId': 't1', 'limit': '20'});
    });
  });

  group('formulario de herramienta', () {
    DropdownButton<String> estadoDropdown(WidgetTester tester) => tester.widget<DropdownButton<String>>(
        find.descendant(of: find.byKey(const Key('tool-estado')), matching: find.byType(DropdownButton<String>)));

    testWidgets('no ofrece "Prestado" en una herramienta disponible', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: ToolFormScreen(tool: {'_id': 't1', 'descripcion': 'Taladro', 'tipo': 'x', 'estado': 'DISPONIBLE'})));
      final items = estadoDropdown(tester).items!.map((i) => i.value).toList();
      expect(items, ['DISPONIBLE', 'EN_REPARACION', 'BAJA']);
    });

    testWidgets('si está prestada el estado queda fijo', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: ToolFormScreen(tool: {'_id': 't1', 'descripcion': 'Taladro', 'tipo': 'x', 'estado': 'PRESTADO'})));
      expect(estadoDropdown(tester).onChanged, isNull);
      expect(find.textContaining('usa "Recibir"'), findsOneWidget);
    });
  });

  group('búsqueda y filtros de herramientas', () {
    testWidgets('filtra por texto y por estado', (tester) async {
      final backend = FakeBackend({
        'GET /tools': (_) => FakeBackend.json([
              {'_id': 't1', 'descripcion': 'Taladro', 'tipo': 'Eléctrica', 'estado': 'PRESTADO', 'isActivo': true,
                'currentHolder': juan, 'fechaDevolucionEstimada': '2020-01-01T00:00:00.000Z'},
              {'_id': 't2', 'descripcion': 'Pulidora', 'tipo': 'Eléctrica', 'estado': 'DISPONIBLE', 'isActivo': true},
              {'_id': 't3', 'descripcion': 'Carretilla', 'tipo': 'Obra', 'estado': 'DISPONIBLE', 'isActivo': true},
            ]),
        'GET /employees': (_) => FakeBackend.json([juan]),
      });
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(home: ToolManagementScreen(api: backend.api)));
      await tester.pumpAndSettle();
      expect(find.text('Vencidas (1)'), findsOneWidget);

      // Busca por responsable, sin acentos.
      await tester.enterText(find.byType(TextField).first, 'perez');
      await tester.pumpAndSettle();
      expect(find.text('Taladro'), findsOneWidget);
      expect(find.text('Pulidora'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.text('Disponibles (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Taladro'), findsNothing);
      expect(find.text('Pulidora'), findsOneWidget);
      expect(find.text('Carretilla'), findsOneWidget);
    });
  });
}
