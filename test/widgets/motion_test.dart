import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/widgets/motion.dart';

Widget _app(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

double _opacity(WidgetTester tester) =>
    tester.widget<Opacity>(find.descendant(of: find.byType(FadeSlideIn), matching: find.byType(Opacity))).opacity;

void main() {
  testWidgets('CountUpText cuenta hasta el valor y se queda ahí', (tester) async {
    await tester.pumpWidget(_app(const CountUpText(42)));
    expect(find.text('0'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('42'), findsNothing); // va a medio camino
    await tester.pumpAndSettle();
    expect(find.text('42'), findsOneWidget);
  });

  testWidgets('CountUpText muestra el valor directo si el sistema pide menos movimiento', (tester) async {
    await tester.pumpWidget(_app(const CountUpText(7), reduce: true));
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('FadeSlideIn respeta el retraso y termina visible', (tester) async {
    await tester.pumpWidget(_app(const FadeSlideIn(delay: Duration(milliseconds: 200), child: Text('hola'))));
    await tester.pump(const Duration(milliseconds: 150));
    expect(_opacity(tester), 0); // aún dentro del retraso
    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);
  });

  testWidgets('FadeSlideIn aparece de inmediato con menos movimiento', (tester) async {
    await tester.pumpWidget(_app(const FadeSlideIn(child: Text('hola')), reduce: true));
    expect(_opacity(tester), 1);
  });

  testWidgets('PressScale no estorba al toque del hijo', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_app(PressScale(child: TextButton(onPressed: () => taps++, child: const Text('tocar')))));
    await tester.tap(find.text('tocar'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  test('el escalonado tiene tope para listas largas', () {
    expect(FadeSlideIn.stagger(0), Duration.zero);
    expect(FadeSlideIn.stagger(2), const Duration(milliseconds: 120));
    expect(FadeSlideIn.stagger(100), const Duration(milliseconds: 480));
  });
}
