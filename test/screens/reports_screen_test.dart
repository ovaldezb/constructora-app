import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/admin/reports_screen.dart';

import 'fake_backend.dart';

void main() {
  testWidgets('calcula las horas del rango y muestra incidencias', (tester) async {
    final today = DateUtils.dateOnly(DateTime.now());
    String t(int h) => today.add(Duration(hours: h)).toUtc().toIso8601String();
    final juan = {'_id': 'e1', 'nombre': 'Juan', 'apellidoPaterno': 'Pérez', 'puesto': 'Cabo'};
    final ana = {'_id': 'e2', 'nombre': 'Ana', 'apellidoPaterno': 'López', 'puesto': 'Ayudante'};
    final backend = FakeBackend({
      'GET /attendance': (_) => FakeBackend.json([
            {'employeeId': juan, 'type': 'SALIDA', 'timestamp': t(17)},
            {'employeeId': juan, 'type': 'ENTRADA', 'timestamp': t(8)},
            {'employeeId': ana, 'type': 'ENTRADA', 'timestamp': t(9)},
          ]),
    });
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(home: ReportsScreen(api: backend.api)));
    await tester.tap(find.text('Calcular horas'));
    await tester.pumpAndSettle();

    final q = backend.calls('GET', '/attendance').single.url.queryParameters;
    expect(q['startDate'], isNotNull);
    expect(q['endDate'], isNotNull);
    expect(find.text('Juan Pérez'), findsOneWidget);
    expect(find.text('9 h'), findsOneWidget);
    expect(find.textContaining('1 incidencia'), findsOneWidget); // Ana sin salida
    expect(find.text('Compartir CSV'), findsOneWidget);
  });
}
