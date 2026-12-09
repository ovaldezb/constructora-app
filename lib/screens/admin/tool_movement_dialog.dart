import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/api_service.dart';
import '../../utils/tools.dart';

/// Asignar (SALIDA) o recibir (ENTRADA) una herramienta desde administración.
///
/// Registra el movimiento en POST /tool-records, que es lo que guarda quién la
/// tiene y el historial. Regresa `true` si se registró.
Future<bool> showToolMovementDialog(
  BuildContext context, {
  required ApiService api,
  required Map<String, dynamic> tool,
  required List<dynamic> employees,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ToolMovementDialog(api: api, tool: tool, employees: employees),
  );
  return result == true;
}

class ToolMovementDialog extends StatefulWidget {
  const ToolMovementDialog({
    super.key,
    required this.api,
    required this.tool,
    required this.employees,
    this.now,
  });

  final ApiService api;
  final Map<String, dynamic> tool;
  final List<dynamic> employees;

  /// Solo para pruebas.
  final DateTime? now;

  @override
  State<ToolMovementDialog> createState() => _ToolMovementDialogState();
}

class _ToolMovementDialogState extends State<ToolMovementDialog> {
  final _formKey = GlobalKey<FormState>();
  final _commentController = TextEditingController();
  final _dateFmt = DateFormat('dd/MM/yyyy HH:mm');
  final _dayFmt = DateFormat('dd/MM/yyyy');

  late final String _type = nextMovementType(widget.tool);
  late DateTime _fecha = widget.now ?? DateTime.now();
  DateTime? _devolucion;
  String? _employeeId;
  bool _saving = false;
  String? _error;

  bool get _isSalida => _type == 'SALIDA';

  late final List<dynamic> _employees = () {
    final active = widget.employees
        .where((e) => e is Map && e['isActivo'] != false)
        .toList()
      ..sort((a, b) => personName(a).compareTo(personName(b)));
    // Al recibir, quien la tiene puede estar dado de baja: igual debe aparecer.
    final holder = widget.tool['currentHolder'];
    if (!_isSalida && holder is Map && !active.any((e) => e['_id'] == holder['_id'])) {
      active.insert(0, holder);
    }
    return active;
  }();

  @override
  void initState() {
    super.initState();
    if (!_isSalida) {
      final id = holderId(widget.tool);
      if (_employees.any((e) => e['_id'] == id)) _employeeId = id;
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _pickFecha() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365)),
      helpText: _isSalida ? 'Fecha de entrega' : 'Fecha de recibido',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_fecha));
    if (!mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(_fecha);
    setState(() {
      _fecha = DateTime(date.year, date.month, date.day, t.hour, t.minute);
      if (_devolucion != null && _devolucion!.isBefore(_fecha)) _devolucion = null;
    });
  }

  Future<void> _pickDevolucion() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _devolucion ?? _fecha.add(const Duration(days: 1)),
      firstDate: DateTime(_fecha.year, _fecha.month, _fecha.day),
      lastDate: _fecha.add(const Duration(days: 730)),
      helpText: 'Fecha estimada de devolución',
    );
    if (date == null || !mounted) return;
    // Fin del día elegido: nunca queda antes de la entrega.
    setState(() => _devolucion = DateTime(date.year, date.month, date.day, 23, 59));
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.post('/tool-records', {
        'toolId': widget.tool['_id'],
        'employeeId': _employeeId,
        'type': _type,
        'comentario': _commentController.text.trim(),
        'timestamp': _fecha.toUtc().toIso8601String(),
        if (_isSalida && _devolucion != null)
          'fechaDevolucionEstimada': _devolucion!.toUtc().toIso8601String(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isSalida ? 'Asignar herramienta' : 'Recibir herramienta'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.tool['descripcion'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('movement-employee'),
                value: _employeeId,
                isExpanded: true,
                decoration: InputDecoration(labelText: _isSalida ? 'Entregar a' : 'Devuelve'),
                items: _employees
                    .map<DropdownMenuItem<String>>((e) => DropdownMenuItem(
                          value: e['_id'] as String,
                          child: Text(personName(e), overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _employeeId = v),
                validator: (v) => v == null ? 'Selecciona un empleado' : null,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(_isSalida ? Icons.outbox_outlined : Icons.move_to_inbox_outlined),
                title: Text(_isSalida ? 'Fecha de entrega' : 'Fecha de recibido'),
                subtitle: Text(_dateFmt.format(_fecha)),
                trailing: const Icon(Icons.edit_calendar),
                onTap: _pickFecha,
              ),
              if (_isSalida)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_available),
                  title: const Text('Devolución estimada (opcional)'),
                  subtitle: Text(_devolucion != null ? _dayFmt.format(_devolucion!) : 'Sin fecha'),
                  trailing: _devolucion != null
                      ? IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _devolucion = null))
                      : const Icon(Icons.edit_calendar),
                  onTap: _pickDevolucion,
                ),
              TextField(
                controller: _commentController,
                decoration: const InputDecoration(labelText: 'Comentarios'),
                maxLines: 2,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Registrar'),
        ),
      ],
    );
  }
}
