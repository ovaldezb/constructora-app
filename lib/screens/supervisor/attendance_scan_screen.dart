import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../services/api_service.dart';
import '../../utils/attendance.dart';
import '../../utils/tools.dart';

/// Pase de lista en ráfaga: la cámara queda abierta y cada QR de empleado se
/// registra al momento. Devuelve cuántos registros se hicieron.
class AttendanceScanScreen extends StatefulWidget {
  const AttendanceScanScreen({super.key, required this.employees, this.api, this.scanner});

  final List<dynamic> employees;

  /// Solo se sustituyen en pruebas ([scanner] reemplaza la cámara).
  final ApiService? api;
  final Widget? scanner;

  @override
  State<AttendanceScanScreen> createState() => _AttendanceScanScreenState();
}

class _AttendanceScanScreenState extends State<AttendanceScanScreen> {
  late final AttendanceSession _session =
      AttendanceSession(api: widget.api ?? ApiService(), employees: widget.employees);
  MobileScannerController? _controller;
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
      _controller = MobileScannerController(detectionSpeed: DetectionSpeed.normal);
    }
  }

  @override
  void dispose() {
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
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.scanner ?? MobileScanner(controller: _controller, onDetect: _onDetect),
                  IgnorePointer(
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

  Widget _feedback() {
    final r = _last;
    if (r == null) return const SizedBox.shrink();
    final name = personName(r.employee);
    final (Color color, IconData icon, String title, String detail) = switch (r.status) {
      ScanStatus.registered => (
          r.type == 'ENTRADA' ? Colors.green : Colors.orange,
          r.type == 'ENTRADA' ? Icons.login : Icons.logout,
          name,
          '${r.type == 'ENTRADA' ? 'Entrada' : 'Salida'} registrada ${_time.format(r.time!)} ✓',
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
                        leading: Icon(entrada ? Icons.login : Icons.logout,
                            color: entrada ? Colors.green : Colors.orange),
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
