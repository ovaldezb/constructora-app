// Ubicación del teléfono para la asistencia. Nunca bloquea el registro: si no
// hay permiso, GPS apagado o tarda demasiado, simplemente no se manda.

import 'dart:async';

import 'package:geolocator/geolocator.dart';

class GpsFix {
  const GpsFix(this.lat, this.lng, {this.precision});

  final double lat;
  final double lng;

  /// Metros.
  final double? precision;

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        if (precision != null) 'precision': precision,
      };
}

/// Devuelve la ubicación actual o null.
typedef Locator = Future<GpsFix?> Function();

/// Locator del teléfono con caché corta: en una ráfaga de escaneos no se pide
/// el GPS en cada uno.
class DeviceLocator {
  DeviceLocator({this.maxAge = const Duration(minutes: 1), this.timeout = const Duration(seconds: 8)});

  final Duration maxAge;
  final Duration timeout;

  GpsFix? _last;
  DateTime? _lastAt;
  Future<GpsFix?>? _pending;

  /// Motivo de la última falla, para mostrarlo (p. ej. "Permiso de ubicación denegado").
  String? problem;

  Future<GpsFix?> call() {
    final at = _lastAt;
    if (_last != null && at != null && DateTime.now().difference(at) < maxAge) {
      return Future.value(_last);
    }
    return _pending ??= _read().whenComplete(() => _pending = null);
  }

  Future<GpsFix?> _read() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        problem = 'La ubicación del teléfono está apagada.';
        return null;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        problem = 'Sin permiso de ubicación.';
        return null;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeout),
      );
      problem = null;
      _last = GpsFix(p.latitude, p.longitude, precision: p.accuracy);
      _lastAt = DateTime.now();
      return _last;
    } catch (_) {
      problem = 'No se pudo obtener la ubicación.';
      return null;
    }
  }
}
