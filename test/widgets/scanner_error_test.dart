import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luvirex/widgets/scanner_error.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

const _denied = MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied);
const _generic = MobileScannerException(errorCode: MobileScannerErrorCode.genericError);
const _unsupported = MobileScannerException(errorCode: MobileScannerErrorCode.unsupported);

void main() {
  testWidgets('sin permiso explica qué hacer y "Dar permiso" reintenta la cámara', (tester) async {
    var retries = 0;
    await tester.pumpWidget(MaterialApp(
      home: ScannerErrorView(error: _denied, onRetry: () async => retries++, hint: 'Usa el teclado.'),
    ));
    expect(find.text('La app no tiene permiso de usar la cámara'), findsOneWidget);
    expect(find.text('Usa el teclado.'), findsOneWidget);
    await tester.tap(find.text('Dar permiso'));
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('al volver de los ajustes reintenta solo', (tester) async {
    var retries = 0;
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: ScannerErrorView(
        error: _denied,
        onRetry: () async => retries++,
        openSettings: () async {
          opened++;
          return true;
        },
      ),
    ));
    await tester.tap(find.text('Abrir ajustes de la app'));
    await tester.pump();
    expect(opened, 1);
    expect(retries, 0);

    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('otro error ofrece reintentar, sin botón de ajustes', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ScannerErrorView(error: _generic, onRetry: () async {})));
    expect(find.text('No se pudo abrir la cámara'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Abrir ajustes de la app'), findsNothing);
  });

  testWidgets('sin cámara compatible no ofrece reintentar', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ScannerErrorView(error: _unsupported, onRetry: () async {})));
    expect(find.text('Reintentar'), findsNothing);
    expect(find.textContaining('no permite escanear'), findsOneWidget);
  });

  testWidgets('otro error muestra el código técnico para soporte', (tester) async {
    const err = MobileScannerException(
      errorCode: MobileScannerErrorCode.genericError,
      errorDetails: MobileScannerErrorDetails(code: 'MobileScanner', message: 'No camera found'),
    );
    await tester.pumpWidget(MaterialApp(home: ScannerErrorView(error: err, onRetry: () async {})));
    expect(find.text('genericError · MobileScanner · No camera found'), findsOneWidget);
  });

  testWidgets('sin permiso no muestra el código técnico', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ScannerErrorView(error: _denied, onRetry: () async {})));
    expect(find.textContaining('permissionDenied'), findsNothing);
  });
}
