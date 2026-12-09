import 'package:flutter/material.dart';
import '../utils/search.dart';

/// Lista con buscador arriba, filtros opcionales y "deslizar para actualizar".
///
/// [searchFields] devuelve los textos de cada elemento en los que se busca.
/// Los filtros de la pantalla (p. ej. por estado) se aplican antes de pasar
/// [items]; este widget solo aplica la búsqueda de texto.
class SearchableList extends StatefulWidget {
  const SearchableList({
    super.key,
    required this.items,
    required this.searchFields,
    required this.itemBuilder,
    required this.onRefresh,
    this.hintText = 'Buscar…',
    this.emptyText = 'No hay registros.',
    this.filters,
    this.padding = const EdgeInsets.only(bottom: 88),
  });

  final List<dynamic> items;
  final Iterable<Object?> Function(dynamic item) searchFields;
  final Widget Function(BuildContext context, dynamic item) itemBuilder;
  final Future<void> Function() onRefresh;
  final String hintText;
  final String emptyText;
  final Widget? filters;

  /// Espacio al final para que el botón flotante no tape el último elemento.
  final EdgeInsets padding;

  @override
  State<SearchableList> createState() => _SearchableListState();
}

class _SearchableListState extends State<SearchableList> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.items
        .where((item) => matchesSearch(widget.searchFields(item), _query))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _controller,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: widget.hintText,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpiar búsqueda',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _controller.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        if (widget.filters != null) widget.filters!,
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: visible.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          _query.isEmpty && widget.items.isEmpty
                              ? widget.emptyText
                              : 'Sin resultados para la búsqueda o el filtro.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.grey),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: widget.padding,
                    itemCount: visible.length,
                    itemBuilder: (context, index) =>
                        widget.itemBuilder(context, visible[index]),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Fila deslizable de chips para filtrar una lista por una sola opción.
class FilterChipsBar<T> extends StatelessWidget {
  const FilterChipsBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  /// Valor → etiqueta (puede incluir el conteo).
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final entry in options.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(entry.value),
                selected: entry.key == selected,
                onSelected: (_) => onSelected(entry.key),
              ),
            ),
        ],
      ),
    );
  }
}
