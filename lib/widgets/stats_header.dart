import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../utils/attendance_queue.dart';
import '../utils/dashboard_stats.dart';
import '../utils/products.dart';
import 'motion.dart';

/// Un indicador del panel.
class StatTile {
  const StatTile(this.label, this.value, this.icon, this.color, {this.onTap});
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
}

/// Indicadores del día: asistencia y herramientas (y empleados activos si es admin).
///
/// Cambia [refreshToken] para volver a cargarlos (p. ej. al regresar de otra pantalla).
class StatsHeader extends StatefulWidget {
  const StatsHeader({
    super.key,
    this.api,
    this.showEmployees = false,
    this.refreshToken = 0,
    this.onToolsTap,
    this.onEmployeesTap,
    this.onProductsTap,
    this.queue,
  });

  /// Solo se sustituye en pruebas.
  final ApiService? api;
  final bool showEmployees;
  final int refreshToken;
  final VoidCallback? onToolsTap;
  final VoidCallback? onEmployeesTap;

  /// Con [showEmployees] (admin) también muestra los productos por reabastecer.
  final VoidCallback? onProductsTap;

  /// Asistencias guardadas sin señal (solo se sustituye en pruebas).
  final AttendanceQueue? queue;

  @override
  State<StatsHeader> createState() => _StatsHeaderState();
}

class _StatsHeaderState extends State<StatsHeader> {
  late final ApiService _api = widget.api ?? ApiService();
  late final AttendanceQueue _queue = widget.queue ?? AttendanceQueue();
  List<StatTile>? _tiles;
  bool _failed = false;
  int _pending = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(StatsHeader old) {
    super.didUpdateWidget(old);
    if (old.refreshToken != widget.refreshToken) _load();
  }

  /// Manda las asistencias guardadas sin señal; el panel se abre y se
  /// actualiza seguido, así que es buen momento para reintentar.
  Future<void> _sync({bool manual = false}) async {
    try {
      final before = await _queue.count();
      if (before == 0) {
        if (mounted && _pending != 0) setState(() => _pending = 0);
        return;
      }
      final result = await _queue.flush(_api);
      if (!mounted) return;
      setState(() => _pending = result.remaining);
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (result.sent > 0 || result.rejected.isNotEmpty || manual) {
        messenger?.showSnackBar(SnackBar(
          duration: Duration(seconds: result.rejected.isEmpty ? 4 : 10),
          content: Text([
            if (result.sent > 0) 'Se enviaron ${result.sent} asistencias guardadas sin señal.',
            if (result.rejected.isNotEmpty) 'No aceptadas: ${result.rejected.join('; ')}',
            if (result.remaining > 0) 'Siguen ${result.remaining} pendientes (sin señal).',
          ].join(' ')),
        ));
      }
    } catch (_) {
      // Sin almacenamiento local disponible: no hay nada que reintentar.
    }
  }

  Future<void> _load() async {
    await _sync();
    final now = DateTime.now();
    final from = startOfDay(now).toUtc().toIso8601String();
    try {
      final results = await Future.wait([
        _api.get('/attendance?startDate=${Uri.encodeQueryComponent(from)}'),
        _api.get('/tools'),
        if (widget.showEmployees) _api.get('/employees'),
        if (widget.showEmployees) _api.get('/products'),
      ]);
      final att = attendanceToday(results[0] as List<dynamic>);
      final tools = toolStats(results[1] as List<dynamic>, now: now);
      final tiles = [
        StatTile('Asistencia hoy', att.attended, Icons.how_to_reg, Colors.teal),
        StatTile('En obra ahora', att.onSite, Icons.engineering, Colors.indigo),
        StatTile('Herramientas prestadas', tools.lent, Icons.handyman, Colors.orange,
            onTap: widget.onToolsTap),
        StatTile('Devoluciones vencidas', tools.overdue, Icons.alarm, Colors.red,
            onTap: widget.onToolsTap),
        if (widget.showEmployees)
          StatTile(
            'Empleados activos',
            (results[2] as List<dynamic>).where((e) => e is Map && (e['isActivo'] ?? true)).length,
            Icons.people,
            Colors.blue,
            onTap: widget.onEmployeesTap,
          ),
        if (widget.showEmployees)
          StatTile(
            'Por reabastecer',
            (results[3] as List<dynamic>).whereType<Map>().where(needsRestock).length,
            Icons.inventory_2,
            Colors.brown,
            onTap: widget.onProductsTap,
          ),
      ];
      if (mounted) {
        setState(() {
          _tiles = tiles;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending > 0
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Card(
              key: const Key('pending-sync'),
              color: Colors.indigo.shade50,
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.cloud_off, color: Colors.indigo),
                title: Text('$_pending ${_pending == 1 ? 'asistencia guardada' : 'asistencias guardadas'} sin señal'),
                subtitle: const Text('Se envían solas al volver la conexión.'),
                trailing: TextButton(onPressed: () => _sync(manual: true), child: const Text('Enviar')),
              ),
            ),
          )
        : null;
    final tiles = _tiles == null ? null : _tilesView();
    if (pending == null) return tiles ?? _loading();
    return Column(children: [pending, tiles ?? _loading()]);
  }

  Widget _loading() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: _failed
          ? TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('No se pudieron cargar los indicadores. Reintentar'),
            )
          : const LinearProgressIndicator(),
    );
  }

  Widget _tilesView() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (i, t) in _tiles!.indexed)
            FadeSlideIn(delay: FadeSlideIn.stagger(i, stepMs: 50), child: _StatCard(tile: t)),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.tile});
  final StatTile tile;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 32 - 12) / 2;
    return SizedBox(
      width: width.clamp(140, 220),
      child: PressScale(
        enabled: tile.onTap != null,
        child: Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            onTap: tile.onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: tile.color.withValues(alpha: 0.15),
                    child: Icon(tile.icon, color: tile.color, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CountUpText(tile.value,
                            style: TextStyle(
                                fontSize: 22, fontWeight: FontWeight.bold, color: tile.color)),
                        Text(tile.label,
                            style: const TextStyle(fontSize: 12, color: Colors.black54),
                            maxLines: 2),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
