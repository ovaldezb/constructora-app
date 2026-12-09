import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../utils/tools.dart';

/// ¿Quién tiene qué? Herramientas prestadas agrupadas por persona.
class ToolHoldersScreen extends StatelessWidget {
  const ToolHoldersScreen({super.key, required this.tools, this.now});

  final List<dynamic> tools;

  /// Solo se sustituye en pruebas.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final groups = toolsByHolder(tools, now: now);
    final date = DateFormat('dd/MM/yyyy');
    return Scaffold(
      appBar: AppBar(title: const Text('¿Quién tiene qué?')),
      body: groups.isEmpty
          ? const Center(child: Text('No hay herramientas prestadas.'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final g = groups[i];
                final overdue = g.overdue(now: now);
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ExpansionTile(
                    initiallyExpanded: overdue > 0,
                    leading: CircleAvatar(
                      backgroundColor: overdue > 0 ? Colors.red.shade100 : Colors.orange.shade100,
                      child: Text('${g.tools.length}',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, color: overdue > 0 ? Colors.red : Colors.orange)),
                    ),
                    title: Text(personName(g.holder).isEmpty ? 'Empleado' : personName(g.holder),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text([
                      '${g.tools.length} ${g.tools.length == 1 ? 'herramienta' : 'herramientas'}',
                      if (overdue > 0) '$overdue vencida${overdue == 1 ? '' : 's'}',
                    ].join(' · '),
                        style: TextStyle(color: overdue > 0 ? Colors.red : null)),
                    children: [
                      for (final t in g.tools)
                        ListTile(
                          dense: true,
                          leading: Icon(isOverdueTool(t, now: now) ? Icons.alarm : Icons.handyman,
                              color: isOverdueTool(t, now: now) ? Colors.red : Colors.orange),
                          title: Text('${t['descripcion'] ?? 'Herramienta'}'),
                          subtitle: Text([
                            if ((t['numeroSerie'] ?? '').toString().isNotEmpty) 'Serie ${t['numeroSerie']}',
                            if (DateTime.tryParse(t['fechaPrestamo'] ?? '') != null)
                              'Desde ${date.format(DateTime.parse(t['fechaPrestamo']).toLocal())}',
                            if (DateTime.tryParse(t['fechaDevolucionEstimada'] ?? '') != null)
                              '${isOverdueTool(t, now: now) ? 'Venció' : 'Devolver'} '
                                  '${date.format(DateTime.parse(t['fechaDevolucionEstimada']).toLocal())}',
                          ].join(' · ')),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
