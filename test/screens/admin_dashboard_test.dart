import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/admin/admin_dashboard.dart';

import 'fake_backend.dart';

void main() {
  testWidgets('el panel muestra los indicadores del día', (tester) async {
    final backend = FakeBackend({
      'GET /attendance': (_) => FakeBackend.json([
            {'employeeId': {'_id': 'e1'}, 'type': 'ENTRADA', 'timestamp': DateTime.now().toUtc().toIso8601String()},
          ]),
      'GET /tools': (_) => FakeBackend.json([
            {'estado': 'PRESTADO', 'fechaDevolucionEstimada': '2020-01-01T00:00:00.000Z'},
            {'estado': 'PRESTADO'},
            {'estado': 'DISPONIBLE'},
          ]),
      'GET /employees': (_) => FakeBackend.json([
            {'_id': 'e1', 'isActivo': true},
            {'_id': 'e2', 'isActivo': false},
          ]),
    });
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AdminDashboard(api: backend.api))));
    await tester.pumpAndSettle();

    Finder tile(String label) => find.ancestor(of: find.text(label), matching: find.byType(Card));
    expect(find.descendant(of: tile('Asistencia hoy'), matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: tile('Herramientas prestadas'), matching: find.text('2')), findsOneWidget);
    expect(find.descendant(of: tile('Devoluciones vencidas'), matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: tile('Empleados activos'), matching: find.text('1')), findsOneWidget);
    // La asistencia se pide desde el inicio del día.
    expect(backend.calls('GET', '/attendance').single.url.queryParameters['startDate'], isNotNull);
  });
}
