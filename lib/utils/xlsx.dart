import 'dart:convert';
import 'dart:typed_data';

/// Un .xlsx es un ZIP: empieza con "PK\x03\x04".
bool isZip(List<int> bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4B &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

/// Regresa los bytes del Excel listos para guardarse.
///
/// Si API Gateway lo entregó como texto base64 (pasa cuando la petición no
/// manda el `Accept` correcto) lo decodifica; si no es un Excel lanza
/// [FormatException] en lugar de guardar un archivo dañado.
Uint8List ensureXlsxBytes(Uint8List bytes) {
  if (isZip(bytes)) return bytes;
  try {
    final decoded = base64.decode(ascii.decode(bytes).trim());
    if (isZip(decoded)) return decoded;
  } catch (_) {}
  throw const FormatException('El servidor no regresó un archivo de Excel válido.');
}
