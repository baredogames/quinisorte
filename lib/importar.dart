import 'equipos.dart';
import 'models.dart';

/// Resultado de interpretar el texto pegado por el administrador.
class Importacion {
  final String? titulo;
  final List<Partido> partidos;
  final List<String> avisos;
  Importacion(this.titulo, this.partidos, this.avisos);

  bool get conPorcentajes => partidos.any((p) => p.fuentePct == 'lae');
}

const _letra = r'A-Za-zÁÉÍÓÚÜÑáéíóúüñÀÈÒàèòÇç';
final _soloNumeros = RegExp(r'^(?:\d{1,3}(?:[.,]\d+)?\s*%?\s*)+$');
final _numero = RegExp(r'\d{1,3}(?:[.,]\d+)?');
final _numeroPartido = RegExp(r'^(\d{1,2})(\.)?$');
final _numerosAlFinal = RegExp(r'((?:\s+\d{1,3}(?:[.,]\d+)?\s*%?)+)\s*$');
final _numeroDelante = RegExp(r'^(\d{1,2})\s*[.)]?\s+');
final _separador = RegExp(r'\s+[-–—]\s*|\s*[-–—]\s+|\s+vs\.?\s+', caseSensitive: false);

double _n(String s) => double.parse(s.replaceAll(',', '.'));
List<double> _numeros(String s) => _numero.allMatches(s).map((m) => _n(m[0]!)).toList();

/// Interpreta el texto copiado de "Pronósticos más apostados" de la web de Loterías
/// (u otra tabla de la jornada). Formatos aceptados, con o sin texto alrededor:
///  - una línea por partido: "1. Sevilla (M) - Racing S... 67 21 12"
///  - cada dato en su línea: "1." / "Sevilla (M) - Racing S..." / "67" / "21" / "12"
///  - local y visitante en líneas separadas si el partido va numerado
///  - Pleno al 15 con 8 cifras: goles 0/1/2/M del local y del visitante
/// Con [equipos], los nombres recortados ("Real Mad...") se muestran completos.
/// Los partidos con % quedan como "% LAE" y "manual" (el Action no los toca); los que
/// vienen sin % quedan sin marcar para que el Action calcule el "% estimado".
Importacion interpretarJornada(String texto, {Equipos? equipos}) {
  final lineas = texto
      .replaceAll('\t', ' ')
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .toList();
  // Si la numeración lleva punto ("1."), un número suelto sin punto siempre es un %.
  final conPunto = lineas.any((l) => RegExp(r'^\d{1,2}\.(\s|$)').hasMatch(l));

  final leidos = <_Leido>[];
  _Leido? actual;
  void cerrar() {
    if (actual != null && actual!.nombres.length >= 2 && leidos.length < 15) leidos.add(actual!);
    actual = null;
  }

  int siguiente() => leidos.length + (actual != null && actual!.nombres.length >= 2 ? 2 : 1);

  for (final l in lineas) {
    if (leidos.length >= 15) break;

    // "[N.] local - visitante [cifras]"
    final par = _partidoEnLinea(l);
    if (par != null) {
      if (actual != null && actual!.nombres.isEmpty) {
        actual!.nombres.addAll(par.nombres);
        actual!.numeros.addAll(par.numeros);
      } else {
        cerrar();
        actual = par;
      }
      continue;
    }

    // Número de partido suelto: "1." (o "1" si la tabla no usa punto)
    final np = _numeroPartido.firstMatch(l);
    if (np != null) {
      final n = int.parse(np[1]!);
      final completo = actual == null || actual!.numeros.length >= (leidos.length == 14 ? 8 : 3);
      if (n == siguiente() && (np[2] != null || (!conPunto && completo))) {
        cerrar();
        actual = _Leido();
        continue;
      }
    }

    // Cifras: "67" / "67%" / "67 21 12" / "5 47 41 7"
    if (_soloNumeros.hasMatch(l)) {
      if (actual != null && actual!.nombres.length >= 2) actual!.numeros.addAll(_numeros(l));
      continue;
    }

    // Local y visitante en líneas separadas (solo dentro de un partido numerado)
    if (actual != null && actual!.nombres.length < 2 && _pareceEquipo(l)) {
      actual!.nombres.add(l);
    }
  }
  cerrar();

  final partidos = <Partido>[];
  final avisos = <String>[];
  for (var i = 0; i < leidos.length; i++) {
    final r = leidos[i];
    String nombre(String s) => equipos?.nombre(s) ?? limpiarNombre(s);
    final p = Partido(local: nombre(r.nombres[0]), visitante: nombre(r.nombres[1]));
    final x = r.numeros;
    if (i == 14 && x.length >= 8) {
      p
        ..plenoL = x.sublist(0, 4)
        ..plenoV = x.sublist(4, 8);
      _marcarLae(p);
      for (final (lado, g) in [('local', p.plenoL!), ('visitante', p.plenoV!)]) {
        final suma = g.reduce((a, b) => a + b);
        if ((suma - 100).abs() > 3) avisos.add('Pleno al 15 ($lado): los % suman ${suma.toStringAsFixed(0)}, no 100.');
      }
    } else if (x.length >= 3) {
      p
        ..p1 = x[0]
        ..pX = x[1]
        ..p2 = x[2];
      _marcarLae(p);
      final suma = x[0] + x[1] + x[2];
      if ((suma - 100).abs() > 3) avisos.add('Partido ${i + 1}: los % suman ${suma.toStringAsFixed(0)}, no 100.');
    }
    partidos.add(p);
  }

  if (partidos.length != 15) avisos.insert(0, 'He encontrado ${partidos.length} partidos (deberían ser 15).');
  final sinPct = [for (var i = 0; i < partidos.length && i < 14; i++) if (partidos[i].fuentePct != 'lae') i + 1];
  if (sinPct.isNotEmpty && sinPct.length < partidos.length.clamp(0, 14)) {
    avisos.add('Sin %: partido${sinPct.length > 1 ? 's' : ''} ${sinPct.join(', ')} (se calculará el % estimado).');
  }
  return Importacion(_titulo(texto), partidos, avisos);
}

class _Leido {
  final nombres = <String>[];
  final numeros = <double>[];
}

void _marcarLae(Partido p) => p
  ..fuentePct = 'lae'
  ..origenPct = 'Importado'
  ..manual = true;

_Leido? _partidoEnLinea(String l) {
  var resto = l.replaceFirst(_numeroDelante, '');
  final numeros = <double>[];
  final fin = _numerosAlFinal.firstMatch(resto);
  if (fin != null) {
    numeros.addAll(_numeros(fin[1]!));
    resto = resto.substring(0, fin.start);
  }
  final partes = resto.split(_separador);
  if (partes.length != 2 || !_pareceEquipo(partes[0]) || !_pareceEquipo(partes[1])) return null;
  return _Leido()
    ..nombres.addAll(partes.map((e) => e.trim()))
    ..numeros.addAll(numeros);
}

bool _pareceEquipo(String s) {
  final t = limpiarNombre(s);
  if (t.length < 3 || t.length > 40) return false;
  if (!RegExp('[$_letra]{3}').hasMatch(t)) return false;
  if (RegExp(r'[>|€:=]|\d').hasMatch(t)) return false;
  const ruido = [
    'jornada', 'porcentaje', 'partido', 'apuesta', 'apostar', 'pleno', 'resultado', 'fecha', 'local',
    'visitante', 'total', 'seleccionados', 'millones', 'sencilla', 'condicionada', 'reducida',
    'pronósticos', 'ver equipos', 'página', 'el juego', 'elige', 'la quiniela', 'primera división',
  ];
  final low = t.toLowerCase();
  return !ruido.any(low.startsWith);
}

String? _titulo(String texto) {
  final j = RegExp(r'jornada\s*(?:n[º°.]?\s*)?(\d{1,2})', caseSensitive: false).firstMatch(texto);
  if (j == null) return null;
  final f = RegExp(r'\b(\d{1,2}/\d{1,2}/\d{2,4})\b').firstMatch(texto);
  return ['Jornada ${j[1]}', if (f != null) f[1]].join(' · ');
}
