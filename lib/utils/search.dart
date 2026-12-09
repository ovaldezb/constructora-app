// Búsqueda de texto en las listas: sin distinguir mayúsculas ni acentos.

const _accents = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ñ': 'n',
};

/// Minúsculas y sin acentos, para comparar "Albañil" con "albanil".
String normalizeSearch(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    out.write(_accents[ch] ?? ch);
  }
  return out.toString();
}

/// Verdadero si cada palabra de [query] aparece en alguno de los [fields].
/// Una búsqueda vacía coincide con todo.
bool matchesSearch(Iterable<Object?> fields, String query) {
  final words = normalizeSearch(
    query,
  ).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final haystack = normalizeSearch(
    fields.where((f) => f != null).map((f) => f.toString()).join(' '),
  );
  return words.every(haystack.contains);
}
