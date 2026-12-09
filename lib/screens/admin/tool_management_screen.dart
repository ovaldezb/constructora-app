import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';
import '../../services/api_service.dart';
import '../../utils/tools.dart';
import '../../widgets/searchable_list.dart';
import 'tool_form_screen.dart';
import 'tool_holders_screen.dart';
import 'tool_movement_dialog.dart';

class ToolManagementScreen extends StatefulWidget {
  /// [api] solo se sustituye en pruebas.
  const ToolManagementScreen({super.key, this.api});

  final ApiService? api;

  @override
  State<ToolManagementScreen> createState() => _ToolManagementScreenState();
}

class _ToolManagementScreenState extends State<ToolManagementScreen> {
  late final ApiService _apiService = widget.api ?? ApiService();
  List<dynamic> _tools = [];
  List<dynamic> _employees = [];
  bool _isLoading = true;
  String _filter = 'TODAS';

  @override
  void initState() {
    super.initState();
    _fetchTools();
  }

  Future<void> _fetchTools() async {
    setState(() => _isLoading = _tools.isEmpty);
    try {
      final results = await Future.wait([
        _apiService.get('/tools'),
        // Para elegir a quién se asigna; si falla, la lista de herramientas igual se muestra.
        _apiService.get('/employees').catchError((_) => <dynamic>[]),
      ]);
      if (mounted) {
        setState(() {
          _tools = results[0] as List<dynamic>;
          _employees = results[1] as List<dynamic>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: ${apiErrorMessage(e)}')));
      }
    }
  }

  Future<void> _registerMovement(Map<String, dynamic> tool) async {
    final lending = nextMovementType(tool) == 'SALIDA';
    final ok = await showToolMovementDialog(context, api: _apiService, tool: tool, employees: _employees);
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(lending ? 'Herramienta asignada ✅' : 'Herramienta recibida ✅')),
    );
    _fetchTools();
  }

  Future<void> _deleteTool(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar Eliminación'),
        content: const Text('¿Estás seguro de eliminar (dar de baja) esta herramienta?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar', style: TextStyle(color: Colors.red))),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _apiService.delete('/tools/$id');
        _fetchTools(); // Refresh list
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al eliminar: $e')));
        }
      }
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'DISPONIBLE': return Colors.green;
      case 'PRESTADO': return Colors.red;
      case 'EN_REPARACION': return Colors.orange;
      case 'BAJA': return Colors.black54;
      default: return Colors.grey;
    }
  }

  Future<void> _saveQrImage(GlobalKey key, String name) async {
    try {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final pngBytes = byteData!.buffer.asUint8List();

      final directory = await getTemporaryDirectory();
      final path = '${directory.path}/qr_$name.png';
      final file = File(path);
      await file.writeAsBytes(pngBytes);

      await Gal.putImage(path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Código QR guardado en la galería ✅')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al guardar: $e')),
        );
      }
    }
  }

  void _showQRDialog(Map<String, dynamic> tool) {
    final GlobalKey qrKey = GlobalKey();
    final String qrData = tool['qrUrl'] ?? 'tool/${tool['_id']}';
    final String name = tool['descripcion'];

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('QR: $name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              key: qrKey,
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 200,
                      height: 200,
                      child: QrImageView(
                        data: qrData,
                        version: QrVersions.auto,
                        size: 200.0,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      tool['numeroSerie'] ?? 'S/N',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Guardar en Galería'),
              onPressed: () => _saveQrImage(qrKey, tool['_id']),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  /// Quién la tiene, desde cuándo y cuándo debe devolverla.
  List<Widget> _loanInfo(Map<String, dynamic> tool) {
    final holder = tool['currentHolder'];
    final prestamo = DateTime.tryParse(tool['fechaPrestamo'] ?? '');
    final devolucion = DateTime.tryParse(tool['fechaDevolucionEstimada'] ?? '');
    final vencida = devolucion != null && devolucion.isBefore(DateTime.now());
    final fmt = DateFormat('dd/MM/yyyy');
    return [
      if (holder is Map)
        Text('Con: ${personName(holder)}', style: const TextStyle(fontWeight: FontWeight.w600))
      else
        const Text(
          'Sin responsable registrado: usa "Asignar"',
          style: TextStyle(color: Colors.orange, fontWeight: FontWeight.w600),
        ),
      if (prestamo != null) Text('Entregada: ${fmt.format(prestamo.toLocal())}'),
      if (devolucion != null)
        Text(
          'Devolver: ${fmt.format(devolucion.toLocal())}${vencida ? ' (vencida)' : ''}',
          style: TextStyle(
            color: vencida ? Colors.red : null,
            fontWeight: vencida ? FontWeight.bold : null,
          ),
        ),
    ];
  }

  Future<void> _showHistoryDialog(Map<String, dynamic> tool) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final String toolId = tool['_id'];
      final data = await _apiService.get('/tool-records?toolId=$toolId&limit=20');
      final List<dynamic> records = data as List<dynamic>;

      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        
        final String name = tool['descripcion'];

        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Historial: $name', style: const TextStyle(fontSize: 18)),
            content: SizedBox(
              width: double.maxFinite,
              child: records.isEmpty
                  ? const Text('No hay registros de movimientos.')
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: records.length,
                      itemBuilder: (context, index) {
                        final record = records[index];
                        final isEntrada = record['type'] == 'ENTRADA';
                        final timestamp = DateTime.parse(record['timestamp']).toLocal();
                        final formattedDate = DateFormat('dd/MM/yyyy HH:mm').format(timestamp);
                        
                        // En listToolRecords populaste a 'employeeId' completo. 
                        // Verificamos si existe el nombre.
                        final workerName = record['employeeId'] is Map
                            ? personName(record['employeeId'])
                            : 'Desconocido';
                        final comentario = (record['comentario'] ?? '').toString().trim();

                        return ListTile(
                          leading: Icon(
                            isEntrada ? Icons.arrow_downward : Icons.arrow_upward,
                            color: isEntrada ? Colors.green : Colors.orange,
                          ),
                          title: Text('${isEntrada ? 'Recibida de' : 'Entregada a'} $workerName', style: const TextStyle(fontSize: 14)),
                          subtitle: Text(
                            '${isEntrada ? 'Recibido' : 'Entrega'}: $formattedDate'
                            '${DateTime.tryParse(record['fechaDevolucionEstimada'] ?? '') != null ? '\nDevolución estimada: ${DateFormat('dd/MM/yyyy').format(DateTime.parse(record['fechaDevolucionEstimada']).toLocal())}' : ''}'
                            '${comentario.isNotEmpty ? '\n$comentario' : ''}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al cargar historial: ${apiErrorMessage(e)}')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de Herramientas'),
        actions: [
          IconButton(
            tooltip: '¿Quién tiene qué?',
            icon: const Icon(Icons.groups),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ToolHoldersScreen(tools: _tools)),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ToolFormScreen()),
          );
          _fetchTools();
        },
        child: const Icon(Icons.add),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SearchableList(
              items: _tools.where((t) => matchesToolFilter(t, _filter)).toList(),
              hintText: 'Buscar por descripción, tipo, serie o responsable',
              emptyText: 'No hay herramientas registradas.',
              searchFields: (t) => [t['descripcion'], t['tipo'], t['numeroSerie'], t['comentario'], personName(t['currentHolder'])],
              onRefresh: _fetchTools,
              filters: FilterChipsBar<String>(
                options: {
                  for (final f in toolFilters)
                    f: '${toolFilterLabels[f]} (${_tools.where((t) => matchesToolFilter(t, f)).length})',
                },
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
              ),
              itemBuilder: (context, tool) {
                final isActive = tool['isActivo'] ?? true;
                final status = tool['estado'] ?? 'DISPONIBLE';
                
                return Card(
                  color: isActive ? Colors.white : Colors.grey[200],
                  child: ListTile(
                    title: Text(
                      tool['descripcion'],
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        decoration: isActive ? null : TextDecoration.lineThrough,
                        color: isActive ? Colors.black : Colors.grey,
                      ),
                    ),
                    subtitle: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tipo: ${tool['tipo']}'),
                        if (tool['numeroSerie'] != null && tool['numeroSerie'].toString().isNotEmpty)
                          Text('Serie: ${tool['numeroSerie']}'),
                        Text(status, style: TextStyle(color: _getStatusColor(status), fontWeight: FontWeight.bold)),
                        if (status == 'PRESTADO') ..._loanInfo(tool),
                        if (isActive && canRegisterMovement(tool))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: Key('movement-${tool['_id']}'),
                              style: TextButton.styleFrom(padding: EdgeInsets.zero),
                              onPressed: () => _registerMovement(tool),
                              icon: Icon(nextMovementType(tool) == 'ENTRADA' ? Icons.move_to_inbox : Icons.outbox),
                              label: Text(nextMovementType(tool) == 'ENTRADA' ? 'Recibir' : 'Asignar'),
                            ),
                          ),
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.blue),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => ToolFormScreen(tool: tool)),
                            );
                            _fetchTools();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.qr_code, color: Colors.black),
                          onPressed: () => _showQRDialog(tool),
                        ),
                        IconButton(
                          icon: const Icon(Icons.history, color: Colors.teal),
                          onPressed: () => _showHistoryDialog(tool),
                        ),
                        if (isActive)
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () => _deleteTool(tool['_id']),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
