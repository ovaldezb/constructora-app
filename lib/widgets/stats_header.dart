import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../utils/dashboard_stats.dart';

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
  });

  /// Solo se sustituye en pruebas.
  final ApiService? api;
  final bool showEmployees;
  final int refreshToken;
  final VoidCallback? onToolsTap;
  final VoidCallback? onEmployeesTap;

  @override
  State<StatsHeader> createState() => _StatsHeaderState();
}

class _StatsHeaderState extends State<StatsHeader> {
  late final ApiService _api = widget.api ?? ApiService();
  List<StatTile>? _tiles;
  bool _failed = false;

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

  Future<void> _load() async {
    final now = DateTime.now();
    final from = startOfDay(now).toUtc().toIso8601String();
    try {
      final results = await Future.wait([
        _api.get('/attendance?startDate=${Uri.encodeQueryComponent(from)}'),
        _api.get('/tools'),
        if (widget.showEmployees) _api.get('/employees'),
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
    if (_tiles == null) {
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final t in _tiles!) _StatCard(tile: t)],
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
                      Text('${tile.value}',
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
    );
  }
}
