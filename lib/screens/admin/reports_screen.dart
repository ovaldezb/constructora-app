import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/api_service.dart';
import '../../utils/hours.dart';
import '../../utils/xlsx.dart';

class ReportsScreen extends StatefulWidget {
  /// [api] solo se sustituye en pruebas.
  const ReportsScreen({super.key, this.api});

  final ApiService? api;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  // Por omisión, los últimos 7 días (hoy incluido).
  DateTimeRange? _selectedDateRange = DateTimeRange(
    start: DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 6)),
    end: DateUtils.dateOnly(DateTime.now()),
  );
  bool _isLoading = false;
  late final ApiService _apiService = widget.api ?? ApiService();

  bool _loadingHours = false;
  List<EmployeeHours>? _hours;

  /// Rango con el que se calcularon [_hours].
  DateTimeRange? _hoursRange;

  Future<void> _computeHours() async {
    final range = _selectedDateRange;
    if (range == null) return;
    setState(() => _loadingHours = true);
    try {
      final start = DateTime(range.start.year, range.start.month, range.start.day);
      final end = DateTime(range.end.year, range.end.month, range.end.day + 1)
          .subtract(const Duration(milliseconds: 1));
      final q = 'startDate=${Uri.encodeQueryComponent(start.toUtc().toIso8601String())}'
          '&endDate=${Uri.encodeQueryComponent(end.toUtc().toIso8601String())}';
      final data = await _apiService.get('/attendance?$q');
      if (mounted) {
        setState(() {
          _hours = computeHours(data as List<dynamic>);
          _hoursRange = range;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al calcular horas: ${apiErrorMessage(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingHours = false);
    }
  }

  Future<void> _shareHoursCsv() async {
    final rows = _hours;
    final range = _hoursRange;
    if (rows == null || range == null) return;
    final f = DateFormat('yyyy-MM-dd');
    final csv = hoursCsv(rows, daysInRange(range.start, range.end));
    // BOM para que Excel respete los acentos.
    final bytes = utf8.encode('\uFEFF$csv');
    await Share.shareXFiles(
      [
        XFile.fromData(bytes,
            name: 'horas_${f.format(range.start)}_${f.format(range.end)}.csv', mimeType: 'text/csv'),
      ],
      text: 'Horas trabajadas del ${f.format(range.start)} al ${f.format(range.end)}',
    );
  }

  Widget _hoursSection() {
    final rows = _hours;
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.schedule, color: Colors.teal),
                SizedBox(width: 8),
                Text('Horas trabajadas (nómina)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Suma cada Entrada con su Salida del mismo día. Las marcas sin pareja se muestran como incidencias y no suman horas.',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loadingHours ? null : _computeHours,
                    icon: _loadingHours
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.calculate),
                    label: const Text('Calcular horas'),
                  ),
                ),
                if (rows != null && rows.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _shareHoursCsv,
                      icon: const Icon(Icons.share),
                      label: const Text('Compartir CSV'),
                    ),
                  ),
                ],
              ],
            ),
            if (rows != null && rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No hay registros de asistencia en el rango.', textAlign: TextAlign.center),
              ),
            if (rows != null)
              for (final r in rows)
                ExpansionTile(
                  key: Key('hours-${r.id}'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(r.name.isEmpty ? 'Empleado' : r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${r.puesto.isEmpty ? '' : '${r.puesto} · '}${r.daysWorked} día${r.daysWorked == 1 ? '' : 's'}'
                    '${r.issueCount > 0 ? ' · ${r.issueCount} incidencia${r.issueCount == 1 ? '' : 's'}' : ''}',
                    style: TextStyle(color: r.issueCount > 0 ? Colors.orange.shade800 : null),
                  ),
                  trailing: Text(formatDuration(r.total), style: const TextStyle(fontWeight: FontWeight.bold)),
                  children: [
                    for (final d in r.days.values.toList()..sort((a, b) => a.day.compareTo(b.day)))
                      ListTile(
                        dense: true,
                        title: Text(dayLabel(d.day)),
                        subtitle: d.issues.isEmpty
                            ? null
                            : Text(d.issues.join('\n'), style: TextStyle(color: Colors.orange.shade800)),
                        trailing: Text(formatDuration(d.worked)),
                      ),
                  ],
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectDateRange(BuildContext context) async {
    final initialDateRange = DateTimeRange(
      start: DateTime.now().subtract(const Duration(days: 7)),
      end: DateTime.now(),
    );

    final newDateRange = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: _selectedDateRange ?? initialDateRange,
    );

    if (newDateRange != null) {
      setState(() {
        _selectedDateRange = newDateRange;
        _hours = null; // calculadas con otro rango
      });
    }
  }

  Future<void> _downloadReport() async {
    if (_selectedDateRange == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, selecciona un rango de fechas')),
      );
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final DateFormat formatter = DateFormat('yyyy-MM-dd');
      final String startDateStr = formatter.format(_selectedDateRange!.start);
      final String endDateStr = formatter.format(_selectedDateRange!.end);

      final endpoint = '/attendance/report?startDate=$startDateStr&endDate=$endDateStr';
      // Con el Accept de Excel, API Gateway entrega el binario y no el base64.
      final responseBytes = ensureXlsxBytes(
        await _apiService.getBytes(endpoint, accept: ApiService.xlsxMimeType),
      );

      final xFile = XFile.fromData(
        responseBytes,
        name: 'reporte_asistencia_${startDateStr}_${endDateStr}.xlsx',
        mimeType: ApiService.xlsxMimeType,
      );

      await Share.shareXFiles(
        [xFile],
        text: 'Reporte de Asistencia del $startDateStr al $endDateStr',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al descargar el reporte: ${e is FormatException ? e.message : apiErrorMessage(e)}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes de Asistencia'),
      ),
      body: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            Card(
              elevation: 4,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    const Icon(Icons.calendar_month, size: 48, color: Colors.blue),
                    const SizedBox(height: 16),
                    const Text(
                      'Selecciona el Rango de Fechas',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () => _selectDateRange(context),
                      icon: const Icon(Icons.date_range),
                      label: Text(_selectedDateRange == null
                          ? 'Elegir Fechas'
                          : '${DateFormat('dd/MM/yyyy').format(_selectedDateRange!.start)} - ${DateFormat('dd/MM/yyyy').format(_selectedDateRange!.end)}'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_isLoading)
              const Center(child: CircularProgressIndicator())
            else
              ElevatedButton.icon(
                onPressed: _downloadReport,
                icon: const Icon(Icons.download),
                label: const Text('Descargar Reporte Excel'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(fontSize: 18),
                ),
              ),
            const SizedBox(height: 24),
            _hoursSection(),
            const SizedBox(height: 32),
          ],
      ),
    );
  }
}
