import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import '../theme/app_colors.dart';

/// Lo que se ve cuando la cámara no abre, en vez del cuadro negro con "!".
///
/// Con permiso negado explica qué pasa y ofrece pedirlo otra vez o abrir los
/// ajustes de la app. Al volver de los ajustes reintenta solo.
class ScannerErrorView extends StatefulWidget {
  const ScannerErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    this.hint,
    this.openSettings = openAppSettings,
  });

  final MobileScannerException error;

  /// Vuelve a arrancar la cámara (mobile_scanner pide el permiso de nuevo).
  final Future<void> Function() onRetry;

  /// Alternativa a la cámara, p. ej. "Usa el teclado para capturar el número."
  final String? hint;

  /// Solo se sustituye en pruebas.
  final Future<bool> Function() openSettings;

  @override
  State<ScannerErrorView> createState() => _ScannerErrorViewState();
}

class _ScannerErrorViewState extends State<ScannerErrorView> {
  late final AppLifecycleListener _lifecycle;
  bool _wentToSettings = false;
  bool _retrying = false;

  bool get _denied => widget.error.errorCode == MobileScannerErrorCode.permissionDenied;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_wentToSettings) {
        _wentToSettings = false;
        _retry();
      }
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } catch (_) {
      // El error nuevo lo vuelve a mostrar el MobileScanner.
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _settings() async {
    _wentToSettings = true;
    await widget.openSettings();
  }

  @override
  Widget build(BuildContext context) {
    final title = _denied ? 'La app no tiene permiso de usar la cámara' : 'No se pudo abrir la cámara';
    final body = _denied
        ? 'Toca "Dar permiso" y elige "Permitir". Si ya no aparece la pregunta, '
            'abre los ajustes de la app y activa Cámara en Permisos.'
        : switch (widget.error.errorCode) {
            MobileScannerErrorCode.unsupported => 'Este dispositivo no permite escanear con la cámara.',
            _ => 'Toca "Reintentar". Si sigue igual, cierra otras apps que usen la cámara '
                'o reinicia el teléfono.',
          };
    return ColoredBox(
      color: AppColors.primaryDark,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_denied ? Icons.no_photography_outlined : Icons.videocam_off_outlined,
                  color: AppColors.accentLight, size: 48),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(body,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 14, height: 1.35)),
              const SizedBox(height: 20),
              if (widget.error.errorCode != MobileScannerErrorCode.unsupported)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white),
                  onPressed: _retrying ? null : _retry,
                  icon: Icon(_denied ? Icons.photo_camera_outlined : Icons.refresh),
                  label: Text(_denied ? 'Dar permiso' : 'Reintentar'),
                ),
              if (_denied) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppColors.accentLight),
                  onPressed: _settings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Abrir ajustes de la app'),
                ),
              ],
              if (!_denied) ...[
                const SizedBox(height: 12),
                // Para soporte: con esto en la captura se sabe la causa real.
                SelectableText(technicalDetail(widget.error),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 11)),
              ],
              if (widget.hint != null) ...[
                const SizedBox(height: 12),
                Text(widget.hint!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Código y mensaje del error, p. ej. "genericError · MobileScanner: No camera found…".
String technicalDetail(MobileScannerException error) {
  final d = error.errorDetails;
  return [
    error.errorCode.name,
    if (d?.code != null) d!.code!,
    if (d?.message != null) d!.message!,
  ].join(' · ');
}
