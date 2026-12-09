import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../../services/api_service.dart';
import 'qr_scanner_screen.dart';
import '../admin/tool_holders_screen.dart';

class SupervisorToolScreen extends StatefulWidget {
  const SupervisorToolScreen({super.key});

  @override
  State<SupervisorToolScreen> createState() => _SupervisorToolScreenState();
}

class _SupervisorToolScreenState extends State<SupervisorToolScreen> {
  final _apiService = ApiService();
  final _employeeIdController = TextEditingController();
  final _toolIdController = TextEditingController();
  final _commentController = TextEditingController();
  String _type = 'SALIDA';
  bool _isLoading = false;

  /// Fecha de entrega (SALIDA) o de recibido (ENTRADA). Por defecto: ahora.
  DateTime _fechaMovimiento = DateTime.now();

  /// Solo SALIDA: fecha comprometida de devolución (opcional).
  DateTime? _fechaDevolucion;
  final _dateFmt = DateFormat('dd/MM/yyyy HH:mm');
  final _dayFmt = DateFormat('dd/MM/yyyy');
  List<dynamic> _history = [];

  List<File> _imageFiles = [];
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _fetchHistory();
  }

  Future<void> _fetchHistory() async {
    setState(() => _isLoading = true);
    try {
      final data = await _apiService.get('/tool-records');
      if (mounted) {
        setState(() {
          _history = data as List<dynamic>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        // Silent error or simple log for history fetch
        print('Error fetching history: $e');
      }
    }
  }

  Future<void> _pickFechaMovimiento() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _fechaMovimiento,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365)),
      helpText: _type == 'SALIDA' ? 'Fecha de entrega' : 'Fecha de recibido',
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_fechaMovimiento),
    );
    if (!mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(_fechaMovimiento);
    setState(() {
      _fechaMovimiento =
          DateTime(date.year, date.month, date.day, t.hour, t.minute);
      if (_fechaDevolucion != null &&
          _fechaDevolucion!.isBefore(_fechaMovimiento)) {
        _fechaDevolucion = null;
      }
    });
  }

  Future<void> _pickFechaDevolucion() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _fechaDevolucion ??
          _fechaMovimiento.add(const Duration(days: 1)),
      firstDate: DateTime(_fechaMovimiento.year, _fechaMovimiento.month,
          _fechaMovimiento.day),
      lastDate: _fechaMovimiento.add(const Duration(days: 730)),
      helpText: 'Fecha estimada de devolución',
    );
    if (date == null || !mounted) return;
    // Fin del día elegido: así nunca queda antes de la fecha de entrega.
    setState(() => _fechaDevolucion =
        DateTime(date.year, date.month, date.day, 23, 59));
  }

  Widget _dateTile({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          prefixIcon: Icon(icon),
          suffixIcon: onClear != null
              ? IconButton(icon: const Icon(Icons.clear), onPressed: onClear)
              : const Icon(Icons.edit_calendar),
        ),
        child: Text(value),
      ),
    );
  }

  Future<void> _scanQR(TextEditingController controller) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (result != null && result is String) {
      if (mounted) controller.text = result;
    }
  }

  Future<void> _takePhoto() async {
    if (_imageFiles.length >= 5) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Máximo 5 fotos permitidas')));
      return;
    }
    try {
      final pickedFile = await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
      if (pickedFile != null) {
        setState(() {
          _imageFiles.add(File(pickedFile.path));
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error al tomar foto: $e')));
      }
    }
  }

  Future<String?> _uploadPhotoToS3(File image) async {
    try {
      final fileName = image.path.split('/').last;
      final response = await _apiService.get('/upload-url?filename=$fileName&folder=tool-photos');
      final uploadUrl = response['uploadUrl'];
      final readUrl = response['readUrl'];

      if (uploadUrl == null || readUrl == null) throw Exception('No urls returned from backend');

      final bytes = await image.readAsBytes();
      final putResponse = await http.put(
        Uri.parse(uploadUrl),
        headers: {'Content-Type': 'image/jpeg'},
        body: bytes,
      );

      if (putResponse.statusCode == 200) return readUrl;
      throw Exception('S3 upload failed status ${putResponse.statusCode}');
    } catch (e) {
      print('S3 Upload Error: $e');
      return null;
    }
  }

  Future<void> _registerMovement() async {
    final rawEmployeeId = _employeeIdController.text.trim();
    final rawToolId = _toolIdController.text.trim();
    final comment = _commentController.text.trim();

    if (rawEmployeeId.isEmpty || rawToolId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor ingresa ID de Empleado y Herramienta')),
      );
      return;
    }

    // Validation for Employee ID
    if (!rawEmployeeId.startsWith('employee/')) {
       _showErrorDialog('ID de Empleado inválido ❌\nDebe comenzar con "employee/"');
       return;
    }

    // Validation for Tool ID
    if (!rawToolId.startsWith('tool/')) {
       _showErrorDialog('ID de Herramienta inválido ❌\nDebe comenzar con "tool/"');
       return;
    }

    // Extract actual IDs
    final employeeId = rawEmployeeId.split('/')[1];
    final toolId = rawToolId.split('/')[1];

    if (employeeId.isEmpty || toolId.isEmpty) {
       _showErrorDialog('IDs vacíos después del prefijo.');
       return;
    }

    setState(() => _isLoading = true);

    List<String> photoUrls = [];
    if (_imageFiles.isNotEmpty) {
      for (var file in _imageFiles) {
        final url = await _uploadPhotoToS3(file);
        if (url != null) photoUrls.add(url);
      }
      if (photoUrls.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Error subiendo las fotos')));
        setState(() => _isLoading = false);
        return;
      }
    }

    try {
      final payload = {
        'employeeId': employeeId,
        'toolId': toolId,
        'type': _type,
        'comentario': comment,
        if (photoUrls.isNotEmpty) 'photoUrls': photoUrls,
        'timestamp': _fechaMovimiento.toUtc().toIso8601String(),
        if (_type == 'SALIDA' && _fechaDevolucion != null)
          'fechaDevolucionEstimada':
              _fechaDevolucion!.toUtc().toIso8601String(),
      };

      await _apiService.post('/tool-records', payload);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Movimiento registrado: $_type ✅')),
        );
        _employeeIdController.clear();
        _toolIdController.clear();
        _commentController.clear();
        _imageFiles.clear();
        _fechaMovimiento = DateTime.now();
        _fechaDevolucion = null;
        _fetchHistory();
      }
    } catch (e) {
      if (mounted) {
        String errorMessage = e.toString();
        // Try to extract JSON error
        if (errorMessage.contains('{') && errorMessage.contains('}')) {
          try {
             final startIndex = errorMessage.indexOf('{');
             final endIndex = errorMessage.lastIndexOf('}');
             final jsonStr = errorMessage.substring(startIndex, endIndex + 1);
             final errorMap = jsonDecode(jsonStr);
             if (errorMap.containsKey('error')) {
               errorMessage = errorMap['error'];
             } else if (errorMap.containsKey('message')) {
                errorMessage = errorMap['message'];
             }
          } catch (_) {}
        } else if (errorMessage.startsWith('Exception: ')) {
           errorMessage = errorMessage.replaceFirst('Exception: ', '');
        }
        _showErrorDialog('Error al registrar movimiento:\n$errorMessage');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: Colors.red),
            SizedBox(width: 10),
            Text('Error'),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _openHolders() async {
    try {
      final tools = await _apiService.get('/tools');
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ToolHoldersScreen(tools: tools is List ? tools : const [])),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: ${apiErrorMessage(e)}')));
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
            onPressed: _openHolders,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Registrar Movimiento', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _employeeIdController,
                      decoration: InputDecoration(
                        labelText: 'ID Empleado',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.person),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.qr_code_scanner, color: Colors.blue),
                          onPressed: () => _scanQR(_employeeIdController),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _toolIdController,
                      decoration: InputDecoration(
                        labelText: 'ID Herramienta',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.construction),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.qr_code_scanner, color: Colors.blue),
                          onPressed: () => _scanQR(_toolIdController),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _type,
                      decoration: const InputDecoration(
                        labelText: 'Tipo de Movimiento',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'SALIDA', child: Text('Salida (Préstamo) 📤')),
                        DropdownMenuItem(value: 'ENTRADA', child: Text('Entrada (Devolución) 📥')),
                      ],
                      onChanged: (v) => setState(() {
                        _type = v!;
                        if (_type == 'ENTRADA') _fechaDevolucion = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    _dateTile(
                      icon: _type == 'SALIDA'
                          ? Icons.outbox_outlined
                          : Icons.move_to_inbox_outlined,
                      label: _type == 'SALIDA'
                          ? 'Fecha de entrega'
                          : 'Fecha de recibido',
                      value: _dateFmt.format(_fechaMovimiento),
                      onTap: _pickFechaMovimiento,
                    ),
                    if (_type == 'SALIDA') ...[
                      const SizedBox(height: 12),
                      _dateTile(
                        icon: Icons.event_available,
                        label: 'Devolución estimada (opcional)',
                        value: _fechaDevolucion != null
                            ? _dayFmt.format(_fechaDevolucion!)
                            : 'Sin fecha',
                        onTap: _pickFechaDevolucion,
                        onClear: _fechaDevolucion != null
                            ? () => setState(() => _fechaDevolucion = null)
                            : null,
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _commentController,
                      decoration: const InputDecoration(
                        labelText: 'Comentarios',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.comment),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            icon: const Icon(Icons.camera_alt),
                            label: Text('Tomar Foto (${_imageFiles.length}/5)'),
                            onPressed: _imageFiles.length < 5 ? _takePhoto : null,
                            style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.all(16),
                                backgroundColor: Colors.grey[200],
                                foregroundColor: Colors.black
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_imageFiles.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 100,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: _imageFiles.length,
                          itemBuilder: (context, index) => Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.file(_imageFiles[index], width: 100, height: 100, fit: BoxFit.cover),
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: IconButton(
                                  icon: const Icon(Icons.remove_circle, color: Colors.red),
                                  onPressed: () => setState(() => _imageFiles.removeAt(index)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _isLoading ? null : _registerMovement,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                      ),
                      child: _isLoading 
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text('REGISTRAR MOVIMIENTO', style: TextStyle(fontSize: 16)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text('Historial Reciente', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _isLoading && _history.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _history.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('No hay movimientos registrados')))
                    : ListView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        shrinkWrap: true,
                        itemCount: _history.length > 10 ? 10 : _history.length, // Show last 10
                        itemBuilder: (context, index) {
                          final item = _history[index];
                          final isExit = item['type'] == 'SALIDA';
                          final parsed = DateTime.tryParse(item['timestamp'] ?? '');
                          final date = parsed != null ? _dateFmt.format(parsed.toLocal()) : (item['timestamp'] ?? '');
                          final devolucion = DateTime.tryParse(item['fechaDevolucionEstimada'] ?? '');
                          
                          // Handle populated fields or ID strings
                          String toolName = item['toolId'] is Map ? item['toolId']['descripcion'] : (item['toolId'] ?? 'Desconocida');
                          if (item['toolId'] is Map && item['toolId']['numeroSerie'] != null) {
                            toolName += ' (${item['toolId']['numeroSerie']})';
                          }
                          
                          String empName = item['employeeId'] is Map 
                              ? '${item['employeeId']['nombre']} ${item['employeeId']['apellidoPaterno']}' 
                              : (item['employeeId'] ?? 'Desconocido');

                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isExit ? Colors.orange.withOpacity(0.2) : Colors.green.withOpacity(0.2),
                                child: Icon(
                                  isExit ? Icons.arrow_upward : Icons.arrow_downward,
                                  color: isExit ? Colors.orange : Colors.green,
                                ),
                              ),
                              title: Text('$toolName - $empName'),
                              subtitle: Text(
                                '${isExit ? 'Entrega' : 'Recibido'}: $date'
                                '${devolucion != null ? '\nDevolución estimada: ${_dayFmt.format(devolucion.toLocal())}' : ''}'
                                '${(item['comentario'] ?? '').toString().isNotEmpty ? '\n${item['comentario']}' : ''}',
                              ),
                              isThreeLine: true,
                            ),
                          );
                        },
                      ),
          ],
        ),
      ),
    );
  }
}
