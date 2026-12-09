import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../utils/location.dart';
import '../../utils/locations.dart';
import '../../widgets/searchable_list.dart';

class LocationManagementScreen extends StatefulWidget {
  /// [api] solo se sustituye en pruebas.
  const LocationManagementScreen({super.key, this.api, this.locator});

  final ApiService? api;

  /// GPS del teléfono para fijar el punto de la obra (se sustituye en pruebas).
  final Locator? locator;

  @override
  State<LocationManagementScreen> createState() => _LocationManagementScreenState();
}

class _LocationManagementScreenState extends State<LocationManagementScreen> {
  late final ApiService _apiService = widget.api ?? ApiService();
  List<dynamic> _locations = [];
  bool _isLoading = true;
  bool _showInactive = false;

  List<dynamic> get _visible =>
      _showInactive ? _locations : activeLocations(_locations);

  int get _inactiveCount => _locations.length - activeLocations(_locations).length;

  @override
  void initState() {
    super.initState();
    _fetchLocations();
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? Colors.red : null),
    );
  }

  Future<void> _fetchLocations() async {
    setState(() => _isLoading = _locations.isEmpty);
    try {
      // Incluye las inactivas para poder reactivarlas desde aquí.
      final data = await _apiService.get('/locations?includeInactive=true');
      if (mounted) {
        setState(() {
          _locations = data as List<dynamic>;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        _toast('Error: ${apiErrorMessage(e)}', error: true);
      }
    }
  }

  Future<void> _showLocationDialog({Map<String, dynamic>? location}) async {
    final isEditing = location != null;
    final formKey = GlobalKey<FormState>();
    final nombreController = TextEditingController(text: location?['nombre'] ?? '');
    final ubicacionController = TextEditingController(text: location?['ubicacion'] ?? '');
    bool isActivo = location?['isActivo'] ?? true;
    bool saving = false;
    String? error;
    // Punto de la obra para validar la asistencia por GPS.
    final hadCoords = location?['coordenadas'] is Map;
    Map<String, dynamic>? coords =
        hadCoords ? Map<String, dynamic>.from(location!['coordenadas'] as Map) : null;
    final hadRadius = location?['radioMetros'] is num;
    final radioController = TextEditingController(text: hadRadius ? '${location!['radioMetros']}' : '');
    bool locating = false;
    String? gpsNote;

    await showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> save() async {
            if (saving || !formKey.currentState!.validate()) return;
            // Evita el doble toque que creaba la misma locación dos veces.
            setDialogState(() {
              saving = true;
              error = null;
            });
            final radio = int.tryParse(radioController.text.trim());
            final payload = {
              'nombre': nombreController.text.trim(),
              'ubicacion': ubicacionController.text.trim(),
              if (isEditing) 'isActivo': isActivo,
              if (coords != null)
                'coordenadas': {'lat': coords!['lat'], 'lng': coords!['lng']}
              else if (hadCoords)
                'coordenadas': null,
              if (radio != null)
                'radioMetros': radio
              else if (hadRadius)
                'radioMetros': null,
            };
            try {
              if (isEditing) {
                await _apiService.put('/locations/${location['_id']}', payload);
              } else {
                await _apiService.post('/locations', payload);
              }
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              _toast(isEditing ? 'Locación actualizada.' : 'Locación guardada.');
              _fetchLocations();
            } catch (e) {
              setDialogState(() {
                saving = false;
                error = apiErrorMessage(e);
              });
            }
          }

          Future<void> useHere() async {
            setDialogState(() {
              locating = true;
              gpsNote = null;
            });
            final device = widget.locator == null ? DeviceLocator(maxAge: Duration.zero) : null;
            final fix = await (widget.locator ?? device!.call)();
            setDialogState(() {
              locating = false;
              if (fix != null) {
                coords = {'lat': fix.lat, 'lng': fix.lng};
                gpsNote = fix.precision != null ? 'Precisión ±${fix.precision!.round()} m' : null;
              } else {
                gpsNote = device?.problem ?? 'No se pudo obtener la ubicación.';
              }
            });
          }

          return AlertDialog(
            title: Text(isEditing ? 'Editar Locación' : 'Nueva Locación'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
               child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const Key('location-nombre'),
                    controller: nombreController,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
                  ),
                  TextFormField(
                    key: const Key('location-ubicacion'),
                    controller: ubicacionController,
                    decoration: const InputDecoration(labelText: 'Ubicación / Dirección'),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
                  ),
                  if (isEditing)
                    SwitchListTile(
                      title: const Text('Activa'),
                      value: isActivo,
                      onChanged: (val) => setDialogState(() => isActivo = val),
                    ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Punto GPS de la obra (opcional)', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const Text('Sirve para avisar si la asistencia se registra lejos de la obra. '
                      'Fíjalo estando en la obra.',
                      style: TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          coords == null
                              ? 'Sin punto GPS'
                              : '${(coords!['lat'] as num).toStringAsFixed(5)}, ${(coords!['lng'] as num).toStringAsFixed(5)}',
                          key: const Key('location-coords'),
                        ),
                      ),
                      if (coords != null)
                        IconButton(
                          tooltip: 'Quitar punto GPS',
                          icon: const Icon(Icons.close),
                          onPressed: () => setDialogState(() => coords = null),
                        ),
                    ],
                  ),
                  OutlinedButton.icon(
                    key: const Key('location-use-gps'),
                    onPressed: locating ? null : useHere,
                    icon: locating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: const Text('Usar mi ubicación actual'),
                  ),
                  if (gpsNote != null)
                    Text(gpsNote!, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  TextFormField(
                    key: const Key('location-radio'),
                    controller: radioController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Radio de la obra (metros)',
                      hintText: '300 si se deja vacío',
                    ),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return null;
                      final n = int.tryParse(t);
                      return n == null || n < 20 || n > 5000 ? 'Entre 20 y 5000' : null;
                    },
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  ],
                ],
              ),
             ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                onPressed: saving ? null : save,
                child: saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(isEditing ? 'Guardar' : 'Crear'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _deleteLocation(Map<String, dynamic> location) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar locación'),
        content: Text(
          '¿Eliminar "${location['nombre']}"?\n\n'
          'Si ya tiene empleados o movimientos de inventario, se desactivará para conservar ese historial.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    try {
      final response = await _apiService.delete('/locations/${location['_id']}');
      _toast(deleteLocationMessage(response));
      _fetchLocations();
    } catch (e) {
      _toast('Error al eliminar: ${apiErrorMessage(e)}', error: true);
    }
  }

  Future<void> _reactivate(Map<String, dynamic> location) async {
    try {
      await _apiService.put('/locations/${location['_id']}', {'isActivo': true});
      _toast('Locación reactivada.');
      _fetchLocations();
    } catch (e) {
      _toast('Error: ${apiErrorMessage(e)}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de Locaciones'),
        actions: [
          if (_inactiveCount > 0)
            TextButton.icon(
              onPressed: () => setState(() => _showInactive = !_showInactive),
              icon: Icon(_showInactive ? Icons.visibility_off : Icons.visibility),
              label: Text(_showInactive ? 'Ocultar inactivas' : 'Inactivas ($_inactiveCount)'),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showLocationDialog(),
        child: const Icon(Icons.add),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SearchableList(
                  items: visible,
                  hintText: 'Buscar por nombre o ubicación',
                  emptyText: 'No hay locaciones.',
                  searchFields: (l) => [l['nombre'], l['ubicacion']],
                  onRefresh: _fetchLocations,
                  itemBuilder: (context, item) {
                      final loc = item as Map<String, dynamic>;
                      final active = isActiveLocation(loc);
                      return Card(
                        color: active ? Colors.white : Colors.grey[200],
                        child: ListTile(
                          title: Text(
                            loc['nombre'] ?? '',
                            style: TextStyle(
                              color: active ? Colors.black : Colors.grey,
                              decoration: active ? null : TextDecoration.lineThrough,
                            ),
                          ),
                          subtitle: Text([
                            loc['ubicacion'] ?? '',
                            if (loc['coordenadas'] is Map) '📍 GPS · radio ${loc['radioMetros'] ?? 300} m',
                          ].join('\n')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Editar',
                                icon: const Icon(Icons.edit, color: Colors.blue),
                                onPressed: () => _showLocationDialog(location: loc),
                              ),
                              if (active)
                                IconButton(
                                  tooltip: 'Eliminar',
                                  icon: const Icon(Icons.delete, color: Colors.red),
                                  onPressed: () => _deleteLocation(loc),
                                )
                              else
                                IconButton(
                                  tooltip: 'Reactivar',
                                  icon: const Icon(Icons.restore, color: Colors.green),
                                  onPressed: () => _reactivate(loc),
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
