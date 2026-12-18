import 'models.dart';

/// Resultado de interpretar el texto pegado por el administrador.
class Importacion {
  final String? titulo;
  final List<Partido> partidos;
  final List<String> avisos;
  Importacion(this.titulo, this.partidos, this.avisos);

  bool get conPorcentajes => partidos.any((p) => p.fuentePct == 'lae');
}

final _num = RegExp(r'^(\d{1,3}(?:[.,]\d+)?)\s*%?$');
final _separador = RegExp(r'\s+[-–—]\s+|\s*[-–—]\s+|\s+[-–—]\s*|\s+vs\.?\s+', caseSensitive: false);
final _unaLinea = RegExp(
    r'^(?:(\d{1,2})\s*[.)\-:]?\s+)?(.+?)\s*(?:[-–—]|\bvs\.?)\s*(.+?)'
    r'(?:\s+(\d{1,3}(?:[.,]\d+)?)\s*%?\s+(\d{1,3}(?:[.,]\d+)?)\s*%?\s+(\d{1,3}(?:[.,]\d+)?)\s*%?)?\s*$',
    caseSensitive: false);

double? _n(String s) => double.tryParse(s.replaceAll(',', '.'));

/// Interpreta el texto copiado de la web de Loterías (u otra tabla de la jornada).
///
/// Acepta "1 SEVILLA - RACING S. 67% 21% 12%" (una línea por partido) o cada dato
/// en su línea (número, equipos, porcentajes), que es como suele copiarse en el móvil.
/// Los partidos con % quedan como "% LAE" y "manual" (el Action no los toca); los que
/// vienen sin % quedan sin marcar para que el Action calcule el "% estimado".
Importacion interpretarJornada(String texto) {
  final lineas = texto
      .replaceAll('\t', ' ')
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final jornada = RegExp(r'jornada\s*(?:n[º°.]?\s*)?(\d{1,2})', caseSensitive: false).firstMatch(texto);
  final fecha = RegExp(r'\b(\d{1,2}/\d{1,2}/\d{2,4})\b').firstMatch(texto);
  final titulo = jornada == null
      ? null
      : ['Jornada ${jornada[1]}', if (fecha != null) fecha[1]].join(' · ');

  // Se prueban las dos formas y se queda la que encuentra más partidos y, a igualdad, más %.
  int conPct(List<Partido> l) => l.where((p) => p.fuentePct == 'lae').length;
  final a = _porLineas(lineas), b = _porCeldas(lineas);
  final partidos =
      (b.length > a.length || (b.length == a.length && conPct(b) > conPct(a))) ? b : a;

  final avisos = <String>[];
  if (partidos.length != 15) {
    avisos.add('He encontrado ${partidos.length} partidos (deberían ser 15).');
  }
  for (var i = 0; i < partidos.length; i++) {
    final p = partidos[i];
    if (p.fuentePct != 'lae') continue;
    final suma = p.p1 + p.pX + p.p2;
    if ((suma - 100).abs() > 3) {
      avisos.add('Partido ${i + 1}: los % suman ${suma.toStringAsFixed(0)}, no 100.');
    }
  }
  final sinPct = [for (var i = 0; i < partidos.length && i < 14; i++) if (partidos[i].fuentePct != 'lae') i + 1];
  if (sinPct.isNotEmpty && sinPct.length < partidos.length.clamp(0, 14)) {
    avisos.add('Sin %: partido${sinPct.length > 1 ? 's' : ''} ${sinPct.join(', ')} '
        '(se calculará el % estimado).');
  }
  return Importacion(titulo, partidos, avisos);
}

Partido _partido(String local, String visitante, [List<double>? pct]) {
  final p = Partido(local: _limpiar(local), visitante: _limpiar(visitante));
  if (pct != null && pct.length == 3) {
    p
      ..p1 = pct[0]
      ..pX = pct[1]
      ..p2 = pct[2]
      ..fuentePct = 'lae'
      ..origenPct = 'Importado'
      ..manual = true;
  }
  return p;
}

String _limpiar(String s) => s.replaceAll(RegExp(r'^[\d\s.)\-:]+(?=[A-Za-zÁÉÍÓÚÑáéíóúñ])'), '').trim();

/// Una línea por partido.
List<Partido> _porLineas(List<String> lineas) {
  final r = <Partido>[];
  for (final l in lineas) {
    if (!_separador.hasMatch(l)) continue;
    final m = _unaLinea.firstMatch(l);
    if (m == null) continue;
    final local = m[2]!, visitante = m[3]!;
    if (!_pareceEquipo(local) || !_pareceEquipo(visitante)) continue;
    final pct = m[4] == null ? null : [_n(m[4]!)!, _n(m[5]!)!, _n(m[6]!)!];
    r.add(_partido(local, visitante, pct));
    if (r.length == 15) break;
  }
  return r;
}

/// Cada dato en su línea: [nº], local, [-], visitante (o "local - visitante"), %1, %X, %2.
List<Partido> _porCeldas(List<String> lineas) {
  final r = <Partido>[];
  var nombres = <String>[];
  var pct = <double>[];

  void cerrar() {
    if (nombres.length >= 2) r.add(_partido(nombres[0], nombres[1], pct.length >= 3 ? pct.sublist(0, 3) : null));
    nombres = [];
    pct = [];
  }

  for (final l in lineas) {
    if (r.length == 15) break;
    final esNumero = _num.firstMatch(l);
    if (esNumero != null) {
      final v = _n(esNumero[1]!)!;
      // un entero sin % tras completar un partido = número del siguiente partido
      if (!l.contains('%') && v == v.roundToDouble() && v >= 1 && v <= 15 && nombres.length >= 2 &&
          (pct.isEmpty || pct.length >= 3)) {
        cerrar();
        continue;
      }
      if (nombres.length >= 2) pct.add(v);
      if (pct.length == 3) cerrar();
      continue;
    }
    if (l == '-' || l == '–' || RegExp(r'^[12X]$', caseSensitive: false).hasMatch(l)) continue;
    if (!_pareceEquipo(l)) continue;
    if (nombres.length >= 2) cerrar();
    final partes = l.split(_separador);
    if (partes.length == 2 && _pareceEquipo(partes[0]) && _pareceEquipo(partes[1])) {
      nombres = [partes[0], partes[1]];
    } else {
      nombres.add(l);
    }
  }
  cerrar();
  return r;
}

bool _pareceEquipo(String s) {
  final t = _limpiar(s);
  if (t.length < 3 || t.length > 40) return false;
  if (!RegExp(r'[A-Za-zÁÉÍÓÚÑáéíóúñ]{2}').hasMatch(t)) return false;
  const ruido = ['jornada', 'porcentaje', 'partido', 'apuesta', 'pleno', 'resultado', 'fecha', 'local', 'visitante'];
  final low = t.toLowerCase();
  return !ruido.any((w) => low.startsWith(w));
}
