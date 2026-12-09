import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/utils/xlsx.dart';

void main() {
  final zip = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x06, 0x00]);

  test('deja pasar un .xlsx (ZIP) tal cual', () {
    expect(ensureXlsxBytes(zip), zip);
  });

  test('si llegó como texto base64 lo decodifica (respuesta de API Gateway sin Accept)', () {
    final asText = Uint8List.fromList(ascii.encode('${base64.encode(zip)}\n'));
    expect(ensureXlsxBytes(asText), zip);
  });

  test('rechaza lo que no es Excel en lugar de guardar un archivo dañado', () {
    final json = Uint8List.fromList(utf8.encode('{"error":"Error generating report"}'));
    expect(() => ensureXlsxBytes(json), throwsFormatException);
    final notZipBase64 = Uint8List.fromList(ascii.encode(base64.encode([1, 2, 3, 4, 5])));
    expect(() => ensureXlsxBytes(notZipBase64), throwsFormatException);
    expect(() => ensureXlsxBytes(Uint8List(0)), throwsFormatException);
  });
}
