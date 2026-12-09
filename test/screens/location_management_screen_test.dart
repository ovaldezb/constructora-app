import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/screens/admin/location_management_screen.dart';
import 'package:luvirex/utils/location.dart';

import 'fake_backend.dart';

void main() {
  late List<Map<String, dynamic>> locations;
  late FakeBackend backend;

  setUp(() {
    locations = [
      {'_id': 'real', 'nombre': 'Obra Centro', 'ubicacion': 'Av. Reforma 123', 'isActivo': true},
      {'_id': 'dup', 'nombre': 'Obra Centro', 'ubicacion': 'Av. Reforma 123', 'isActivo': false},
      {'_id': 'bod', 'nombre': 'Bodega', 'ubicacion': 'Calle 2', 'isActivo': true},
    ];
    backend = FakeBackend({
      'GET /locations?includeInactive=true': (_) => FakeBackend.json(locations),
      'POST /locations': (req) {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (locations.any((l) => l['nombre'] == body['nombre'] && l['isActivo'] == true)) {
          return FakeBackend.json({'error': 'Ya existe una locación activa llamada "${body['nombre']}".'}, 409);
        }
        final created = {'_id': 'n${locations.length}', ...body, 'isActivo': true};
        locations.add(created);
        return FakeBackend.json(created, 201);
      },
      'DELETE /locations/bod': (_) {
        locations.removeWhere((l) => l['_id'] == 'bod');
        return FakeBackend.json({'deleted': true, 'deactivated': false});
      },
      'DELETE /locations/real': (_) {
        locations.firstWhere((l) => l['_id'] == 'real')['isActivo'] = false;
        return FakeBackend.json({'deleted': false, 'deactivated': true});
      },
      'PUT /locations/dup': (_) {
        locations.firstWhere((l) => l['_id'] == 'dup')['isActivo'] = true;
        return FakeBackend.json(locations[1]);
      },
    });
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: LocationManagementScreen(api: backend.api)));
    await tester.pumpAndSettle();
  }

  testWidgets('solo muestra las activas; las inactivas quedan detrás de un botón', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Obra Centro'), findsOneWidget);
    expect(find.text('Bodega'), findsOneWidget);

    await tester.tap(find.text('Inactivas (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Obra Centro'), findsNWidgets(2));
    expect(find.byTooltip('Reactivar'), findsOneWidget);
  });

  testWidgets('eliminar una sin uso la quita de la lista', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.descendant(
        of: find.widgetWithText(Card, 'Bodega'), matching: find.byTooltip('Eliminar')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Eliminar'));
    await tester.pumpAndSettle();

    expect(backend.calls('DELETE', '/locations/bod'), hasLength(1));
    expect(find.text('Locación eliminada.'), findsOneWidget);
    expect(find.text('Bodega'), findsNothing);
  });

  testWidgets('eliminar una con historial avisa que se desactivó y deja de verse', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.descendant(
        of: find.widgetWithText(Card, 'Obra Centro'), matching: find.byTooltip('Eliminar')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Eliminar'));
    await tester.pumpAndSettle();

    expect(find.textContaining('se desactivó'), findsOneWidget);
    expect(find.text('Obra Centro'), findsNothing);
    expect(find.text('Inactivas (2)'), findsOneWidget);
  });

  testWidgets('un doble toque en "Crear" no da de alta dos veces', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('location-nombre')), '  Obra Sur ');
    await tester.enterText(find.byKey(const Key('location-ubicacion')), 'Calle 9');
    await tester.tap(find.text('Crear'));
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
    await tester.pumpAndSettle();

    final posts = backend.calls('POST', '/locations');
    expect(posts, hasLength(1));
    expect(jsonDecode(posts.single.body), {'nombre': 'Obra Sur', 'ubicacion': 'Calle 9'});
    expect(find.text('Obra Sur'), findsOneWidget);
  });

  testWidgets('si ya existe, muestra el error del backend en el diálogo', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('location-nombre')), 'Obra Centro');
    await tester.enterText(find.byKey(const Key('location-ubicacion')), 'x');
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();

    expect(find.text('Ya existe una locación activa llamada "Obra Centro".'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('no deja crear con campos vacíos', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear'));
    await tester.pumpAndSettle();

    expect(find.text('Requerido'), findsNWidgets(2));
    expect(backend.calls('POST', '/locations'), isEmpty);
  });

  testWidgets('reactivar una inactiva', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Inactivas (1)'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Reactivar'));
    await tester.pumpAndSettle();

    expect(jsonDecode(backend.calls('PUT', '/locations/dup').single.body), {'isActivo': true});
    expect(find.text('Locación reactivada.'), findsOneWidget);
  });

  testWidgets('fija el punto GPS de la obra con la ubicación actual y su radio', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: LocationManagementScreen(
        api: backend.api,
        locator: () async => const GpsFix(19.4326, -99.1332, precision: 6),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('location-nombre')), 'Obra Zócalo');
    await tester.enterText(find.byKey(const Key('location-ubicacion')), 'Centro');
    await tester.tap(find.byKey(const Key('location-use-gps')));
    await tester.pumpAndSettle();
    expect(find.text('19.43260, -99.13320'), findsOneWidget);
    expect(find.text('Precisión ±6 m'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('location-radio')), '10');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Entre 20 y 5000'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('location-radio')), '150');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Crear'));
    await tester.pumpAndSettle();

    final body = jsonDecode(backend.calls('POST', '/locations').single.body);
    expect(body['coordenadas'], {'lat': 19.4326, 'lng': -99.1332});
    expect(body['radioMetros'], 150);
  });
}
