import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luvirex/screens/supervisor/attendance_scan_screen.dart';

import 'fake_backend.dart';

const id1 = '64b7f0c2a1b2c3d4e5f60001';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('registra un código escrito y lo agrega a la sesión', (tester) async {
    final backend = FakeBackend({
      'GET /attendance': (_) => FakeBackend.json([]),
      'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
    });
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: AttendanceScanScreen(
        api: backend.api,
        scanner: const ColoredBox(color: Colors.black),
        locator: () async => null,
        employees: const [
          {'_id': id1, 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true},
        ],
      ),
    ));

    expect(find.text('Registrados en esta sesión: 0'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'employee/$id1');
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();

    expect(find.text('Registrados en esta sesión: 1'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('scan-feedback')), matching: find.textContaining('Entrada registrada')),
        findsOneWidget);
    expect(backend.calls('POST', '/attendance'), hasLength(1));

    // El aviso se oculta solo.
    await tester.pump(const Duration(seconds: 7));
    expect(find.byKey(const Key('scan-feedback')), findsNothing);
  });

  testWidgets('sin señal guarda el registro, lo avisa y lo envía al volver la conexión', (tester) async {
    final backend = FakeBackend({
      'GET /attendance': (_) => FakeBackend.json([]),
      'POST /attendance': (req) => FakeBackend.json(jsonDecode(req.body), 201),
    })
      ..offline = true;
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: AttendanceScanScreen(
        api: backend.api,
        scanner: const ColoredBox(color: Colors.black),
        locator: () async => null,
        employees: const [
          {'_id': id1, 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'isActivo': true},
        ],
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'employee/$id1');
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byKey(const Key('scan-feedback')), matching: find.textContaining('sin señal')),
        findsOneWidget);
    expect(find.byKey(const Key('pending-banner')), findsOneWidget);
    expect(find.textContaining('1 registro guardado sin señal'), findsOneWidget);

    backend.offline = false;
    await tester.tap(find.text('Enviar ahora'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pending-banner')), findsNothing);
    expect(find.text('Se enviaron 1 registros pendientes.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7)); // deja que se cierren avisos y temporizadores
  });
}
