import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../widgets/scanner_error.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../utils/attendance.dart';
import '../../utils/attendance_queue.dart';
import '../../utils/location.dart';
import '../../utils/tools.dart';

/// Pase de lista en ráfaga: la cámara queda abierta y cada QR de empleado se
/// registra al momento. Devuelve cuántos registros se hicieron.
class AttendanceScanScreen extends StatefulWidget {
  const AttendanceScanScreen(
      {super.key, required this.employees, this.api, this.scanner, this.queue, this.locator});

  final List<dynamic> employees;

  /// Solo se sustituyen en pruebas ([scanner] reemplaza la cámara).
  final ApiService? api;
  final Widget? scanner;
  final AttendanceQueue? queue;
  final Locator? locator;

  @override
  State<AttendanceScanScreen> createState() => _AttendanceScanScreenState();
}

class _AttendanceScanScreenState extends State<AttendanceScanScreen> {
  late final ApiService _api = widget.api ?? ApiService();
  late final AttendanceQueue _queue = widget.queue ?? AttendanceQueue();
  late final DeviceLocator? _device = widget.locator == null ? DeviceLocator() : null;
  late final AttendanceSession _session = AttendanceSession(
    api: _api,
    employees: widget.employees,
    queue: _queue,
    locate: widget.locator ?? _device!.call,
    supervisorId: AuthService.instance?.userSub ?? '',
  );
  MobileScannerController? _controller;
  Timer? _syncTimer;
  int _pending = 0;
  bool _syncing = false;
  final _time = DateFormat('HH:mm');

  AttendanceMode _mode = AttendanceMode.auto;
  ScanResult? _last;
  bool _busy = false;

  /// El mismo QR sigue frente a la cámara: no volver a procesarlo enseguida.
  String? _lastCode;
  DateTime _lastCodeAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _clearTimer;

  @override
  void initState() {
    super.initState();
    if (widget.scanner == null) {
      _controller = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        autoStart: false,
      );
    }
    _prepareOffline();
    // Tras el primer frame, cuando el MobileScanner ya está montado.
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCameraThenLocation());
    _syncTimer = Timer.periodic(const Duration(seconds: 30), (_) => _sync(quiet: true));
  }

  /// Abre la cámara y después pide la ubicación, desde el inicio y no a media
  /// ráfaga. Van en orden porque Android atiende una solicitud de permisos a
  /// la vez: si la de ubicación y la de cámara salen juntas, la de cámara se
  /// interrumpe, mobile_scanner la toma como denegada y la vista queda en
  /// negro con un "!".
  Future<void> _startCameraThenLocation() async {
    // start() no lanza por permisos ni fallas de cámara: el error queda en el
    // controller y lo muestra el MobileScanner.
    try {
      await _controller?.start();
    } on MobileScannerException {
      // Solo si se salió de la pantalla mientras abría.
    }
    if (mounted) _device?.call();
  }

  /// Reintenta abrir la cámara (y pide el permiso otra vez si estaba negado).
  Future<void> _restartCamera() async {
    await _controller?.stop();
    await _controller?.start();
  }

  /// Guarda la lista de empleados (o la recupera si se abrió sin señal) y
  /// envía lo que haya quedado pendiente.
  Future<void> _prepareOffline() async {
    if (widget.employees.isNotEmpty) {
      await _queue.cacheEmployees(widget.employees);
    } else {
      _session.addKnownEmployees(await _queue.cachedEmployees());
    }
    await _sync(quiet: true);
  }

  /// Envía los registros guardados sin señal.
  Future<void> _sync({bool quiet = false}) async {
    if (_syncing) return;
    _syncing = true;
    try {
      final before = await _queue.count();
      final result = before == 0 ? const FlushResult() : await _queue.flush(_api);
      if (!mounted) return;
      setState(() => _pending = result.remaining);
      if (result.rejected.isNotEmpty) {
        _showRejected(result.rejected);
      } else if (!quiet && before > 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(result.remaining == 0
              ? 'Se enviaron ${result.sent} registros pendientes.'
              : 'Sigue sin señal: quedan ${result.remaining} por enviar.'),
        ));
      }
    } finally {
      _syncing = false;
    }
  }

  void _showRejected(List<String> rejected) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Registros no aceptados'),
        content: Text('El servidor rechazó estos registros guardados sin señal:\n\n${rejected.join('\n')}'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendido'))],
      ),
    );
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _clearTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw != null) {
        handleCode(raw);
        return;
      }
    }
  }

  /// Procesa un código leído o escrito a mano.
  Future<void> handleCode(String raw) async {
    final now = DateTime.now();
    if (_busy) return;
    if (raw == _lastCode && now.difference(_lastCodeAt) < const Duration(seconds: 4)) return;
    _lastCode = raw;
    _lastCodeAt = now;

    setState(() => _busy = true);
    final result = await _session.process(raw, _mode);
    if (!mounted) return;
    if (result.status == ScanStatus.queued) {
      _pending = await _queue.count();
      if (!mounted) return;
    } else if (result.status == ScanStatus.registered && _pending > 0) {
      // Volvió la señal: aprovecha para mandar lo pendiente.
      unawaited(_sync());
    }

    if (result.ok) {
      HapticFeedback.mediumImpact();
      SystemSound.play(SystemSoundType.click);
    } else {
      HapticFeedback.heavyImpact();
    }
    setState(() {
      _busy = false;
      _last = result;
    });
    _clearTimer?.cancel();
    _clearTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _last = null);
    });
  }

  Future<void> _typeCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Escribir código'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Código del QR', hintText: 'employee/…'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Registrar'),
          ),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) {
      _lastCode = null; // escrito a mano: siempre se procesa
      await handleCode(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _session.registered.length);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pasar lista'),
          actions: [
            if (_controller != null)
              IconButton(
                tooltip: 'Linterna',
                icon: const Icon(Icons.flashlight_on),
                onPressed: () => _controller!.toggleTorch(),
              ),
            IconButton(
              tooltip: 'Escribir código',
              icon: const Icon(Icons.keyboard),
              onPressed: _typeCode,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<AttendanceMode>(
                segments: const [
                  ButtonSegment(value: AttendanceMode.auto, label: Text('Automático'), icon: Icon(Icons.autorenew)),
                  ButtonSegment(value: AttendanceMode.entrada, label: Text('Entrada'), icon: Icon(Icons.login)),
                  ButtonSegment(value: AttendanceMode.salida, label: Text('Salida'), icon: Icon(Icons.logout)),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ),
            Text(
              _mode == AttendanceMode.auto
                  ? 'Entrada si no ha entrado hoy; Salida si ya entró.'
                  : 'Todos los escaneos se registran como ${_mode == AttendanceMode.entrada ? 'Entrada' : 'Salida'}.',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            if (_pending > 0)
              MaterialBanner(
                key: const Key('pending-banner'),
                backgroundColor: Colors.indigo.shade50,
                leading: const Icon(Icons.cloud_off, color: Colors.indigo),
                content: Text('$_pending ${_pending == 1 ? 'registro guardado' : 'registros guardados'} sin señal. '
                    'Se envían solos al volver la conexión.'),
                actions: [TextButton(onPressed: _syncing ? null : _sync, child: const Text('Enviar ahora'))],
              ),
            if (_device?.problem != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('${_device!.problem} La asistencia se registra sin ubicación.',
                    style: const TextStyle(fontSize: 12, color: Colors.deepOrange)),
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.scanner ??
                      MobileScanner(
                        controller: _controller,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => ScannerErrorView(
                          error: error,
                          onRetry: _restartCamera,
                          hint: 'También puedes capturar el número con el teclado (arriba a la derecha).',
                        ),
                      ),
                  // El marco se oculta si la cámara no abrió, para no tapar el aviso.
                  if (_controller == null)
                    _frame()
                  else
                    ValueListenableBuilder<MobileScannerState>(
                      valueListenable: _controller!,
                      builder: (context, state, _) => state.error != null ? const SizedBox.shrink() : _frame(),
                    ),
                  if (_busy) const Center(child: CircularProgressIndicator()),
                  Positioned(left: 12, right: 12, bottom: 12, child: _feedback()),
                ],
              ),
            ),
            _sessionList(),
          ],
        ),
      ),
    );
  }

  Widget _frame() {
    return IgnorePointer(
      child: Center(
        child: Container(
          width: 220,
          height: 220,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white, width: 3),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _feedback() {
    final r = _last;
    if (r == null) return const SizedBox.shrink();
    final name = personName(r.employee);
    final (Color color, IconData icon, String title, String detail) = switch (r.status) {
      ScanStatus.registered => (
          r.outsideSite ? Colors.deepOrange : (r.type == 'ENTRADA' ? Colors.green : Colors.orange),
          r.outsideSite ? Icons.wrong_location : (r.type == 'ENTRADA' ? Icons.login : Icons.logout),
          name,
          '${r.type == 'ENTRADA' ? 'Entrada' : 'Salida'} registrada ${_time.format(r.time!)} ✓'
              '${r.outsideSite ? '\n⚠ Fuera de la obra${r.distance != null ? ' (${r.distance} m)' : ''}' : ''}',
        ),
      ScanStatus.queued => (
          Colors.indigo,
          Icons.cloud_off,
          name,
          '${r.type == 'ENTRADA' ? 'Entrada' : 'Salida'} ${_time.format(r.time!)} guardada sin señal; se enviará sola.',
        ),
      ScanStatus.duplicate => (
          Colors.blueGrey,
          Icons.info_outline,
          name,
          'Ya registrado hace un momento (${r.type == 'ENTRADA' ? 'Entrada' : 'Salida'} ${_time.format(r.time!)}).',
        ),
      _ => (Colors.red, Icons.error_outline, name.isEmpty ? 'No se registró' : name, r.message ?? 'Error'),
    };
    final photo = r.employee?['photoUrl'];
    return Card(
      key: const Key('scan-feedback'),
      color: color,
      child: ListTile(
        leading: photo is String && photo.isNotEmpty
            ? CircleAvatar(backgroundImage: NetworkImage(photo))
            : CircleAvatar(backgroundColor: Colors.white24, child: Icon(icon, color: Colors.white)),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        subtitle: Text(detail, style: const TextStyle(color: Colors.white)),
      ),
    );
  }

  Widget _sessionList() {
    final items = _session.registered;
    return SizedBox(
      height: 170,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Registrados en esta sesión: ${items.length}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(
                    child: Text('Apunta la cámara al QR del empleado.', style: TextStyle(color: Colors.grey)))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final r = items[i];
                      final entrada = r.type == 'ENTRADA';
                      return ListTile(
                        dense: true,
                        leading: Icon(
                            r.status == ScanStatus.queued
                                ? Icons.cloud_off
                                : r.outsideSite
                                    ? Icons.wrong_location
                                    : (entrada ? Icons.login : Icons.logout),
                            color: r.status == ScanStatus.queued
                                ? Colors.indigo
                                : r.outsideSite
                                    ? Colors.deepOrange
                                    : (entrada ? Colors.green : Colors.orange)),
                        title: Text(personName(r.employee)),
                        trailing: Text('${entrada ? 'Entrada' : 'Salida'} ${_time.format(r.time!)}'),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
