import 'dart:math';
import 'models.dart';

/// Cómo se eligen los signos.
enum Criterio {
  favoritos, // lo más apostado
  ponderado, // aleatorio según el % apostado
  contrario, // evita lo más apostado (premios más repartidos si aciertas)
}

const double precioApuesta = 0.75; // € por apuesta (compruébalo y ajústalo)
const signos = ['1', 'X', '2'];
const golesPleno = ['0', '1', '2', 'M'];

String _elegir(Partido p, Criterio c, Random r) {
  final probs = p.probs;
  switch (c) {
    case Criterio.favoritos:
      return p.signosOrdenados.first;
    case Criterio.ponderado:
      var t = r.nextDouble();
      for (final s in signos) {
        t -= probs[s]!;
        if (t <= 0) return s;
      }
      return '2';
    case Criterio.contrario:
      // Aleatorio con pesos invertidos (1 - p)
      final w = {for (final s in signos) s: 1 - probs[s]!};
      var t = r.nextDouble() * w.values.reduce((a, b) => a + b);
      for (final s in signos) {
        t -= w[s]!;
        if (t <= 0) return s;
      }
      return '2';
  }
}

/// Pronóstico de cada partido: conjunto de signos (1 = fijo, 2 = doble, 3 = triple).
class Boleto {
  final List<List<String>> pronosticos; // 14 partidos
  final String pleno; // Pleno al 15, p. ej. "1-M"
  List<List<String>> columnas; // apuestas que se juegan realmente
  final String tipo;

  Boleto(this.pronosticos, this.pleno, this.columnas, this.tipo);

  int get numApuestas => columnas.length;
  double get coste => numApuestas * precioApuesta;
  int get dobles => pronosticos.where((p) => p.length == 2).length;
  int get triples => pronosticos.where((p) => p.length == 3).length;
}

String _pleno(Random r, [Partido? p15]) {
  // Con los % LAE del Pleno (importados) se usan esos; si no, un reparto típico de goles
  const tipico = [0.30, 0.37, 0.20, 0.13];
  List<double> pesos(List<double>? v) {
    final t = v?.fold<double>(0, (a, b) => a + b) ?? 0;
    return t > 0 ? v!.map((x) => x / t).toList() : tipico;
  }

  String uno(List<double> pesos) {
    var t = r.nextDouble();
    for (var i = 0; i < 4; i++) {
      t -= pesos[i];
      if (t <= 0) return golesPleno[i];
    }
    return 'M';
  }
  return '${uno(pesos(p15?.plenoL))}-${uno(pesos(p15?.plenoV))}';
}

/// Columna sencilla. En la Quiniela el mínimo son 2 apuestas sencillas,
/// así que por defecto genera 2 columnas.
Boleto sencilla(Jornada j, Criterio c, {int columnas = 2, int? semilla}) {
  final r = Random(semilla);
  final partidos = j.partidos.take(14).toList();
  final cols = List.generate(columnas, (_) => partidos.map((p) => _elegir(p, c, r)).toList());
  return Boleto(cols.first.map((s) => [s]).toList(), _pleno(r, j.partidos.length > 14 ? j.partidos[14] : null), cols, 'Sencilla');
}

/// Pronósticos con dobles y triples. Los triples van a los partidos más
/// repartidos en apuestas, los dobles a los siguientes, y el resto fijos.
List<List<String>> _pronosticosMultiples(
    List<Partido> partidos, int dobles, int triples, Criterio c, Random r) {
  final orden = List.generate(partidos.length, (i) => i)
    ..sort((a, b) => partidos[b].incertidumbre.compareTo(partidos[a].incertidumbre));
  final res = List<List<String>>.filled(partidos.length, const []);
  for (var k = 0; k < orden.length; k++) {
    final i = orden[k];
    final p = partidos[i];
    if (k < triples) {
      res[i] = List.of(signos);
    } else if (k < triples + dobles) {
      final o = p.signosOrdenados;
      res[i] = c == Criterio.contrario ? [o[1], o[2]] : [o[0], o[1]];
      res[i].sort((a, b) => signos.indexOf(a).compareTo(signos.indexOf(b)));
    } else {
      res[i] = [_elegir(p, c, r)];
    }
  }
  return res;
}

List<List<String>> _desarrollar(List<List<String>> pron) {
  var cols = <List<String>>[[]];
  for (final opciones in pron) {
    cols = [for (final col in cols) for (final s in opciones) [...col, s]];
  }
  return cols;
}

/// Múltiple directa: se juegan todas las combinaciones.
Boleto multiple(Jornada j, int dobles, int triples, Criterio c, {int? semilla}) {
  final r = Random(semilla);
  final pron = _pronosticosMultiples(j.partidos.take(14).toList(), dobles, triples, c, r);
  final total = pron.fold<int>(1, (a, p) => a * p.length);
  if (total > 50000) {
    throw ArgumentError('$total apuestas es demasiado. Baja dobles o triples.');
  }
  return Boleto(pron, _pleno(r, j.partidos.length > 14 ? j.partidos[14] : null), _desarrollar(pron), 'Múltiple');
}

/// Reducida: subconjunto de la múltiple que GARANTIZA 13 aciertos si los
/// fijos están bien y como mucho fallas 1 de los partidos con doble/triple
/// (es decir, si los 14 resultados caen dentro de lo marcado).
Boleto reducida(Jornada j, int dobles, int triples, Criterio c, {int? semilla}) {
  final r = Random(semilla);
  final pron = _pronosticosMultiples(j.partidos.take(14).toList(), dobles, triples, c, r);
  final variables = [for (var i = 0; i < pron.length; i++) if (pron[i].length > 1) i];
  final radices = variables.map((i) => pron[i].length).toList();

  final codigos = codigoReductor(radices);
  final cols = codigos.map((cod) {
    final col = pron.map((p) => p.first).toList();
    for (var k = 0; k < variables.length; k++) {
      col[variables[k]] = pron[variables[k]][cod[k]];
    }
    return col;
  }).toList();
  return Boleto(pron, _pleno(r, j.partidos.length > 14 ? j.partidos[14] : null), cols, 'Reducida');
}

/// Máximo de combinaciones que se reducen en el móvil.
const int maxCombinacionesReducibles = 6561; // 3^8

/// Devuelve un conjunto de vectores (índice de opción por partido variable)
/// que cubre todas las combinaciones con como mucho 1 diferencia.
List<List<int>> codigoReductor(List<int> radices) {
  final nT = radices.where((x) => x == 3).length;
  final nD = radices.where((x) => x == 2).length;

  // Reducciones perfectas clásicas
  if (nT == 4 && nD == 0) {
    // Tetracode ternario [4,2,3]: 81 -> 9 apuestas
    return [
      for (var a = 0; a < 3; a++)
        for (var b = 0; b < 3; b++) [a, b, (a + b) % 3, (a + 2 * b) % 3]
    ];
  }
  if (nD == 7 && nT == 0) {
    // Hamming binario [7,4,3]: 128 -> 16 apuestas
    return [
      for (var m = 0; m < 16; m++)
        () {
          final d = [for (var k = 0; k < 4; k++) (m >> k) & 1];
          return [
            d[0], d[1], d[2], d[3],
            d[0] ^ d[1] ^ d[3],
            d[0] ^ d[2] ^ d[3],
            d[1] ^ d[2] ^ d[3],
          ];
        }()
    ];
  }

  // Cualquier otra combinación: cobertura voraz (greedy)
  final total = radices.fold<int>(1, (a, b) => a * b);
  if (total > maxCombinacionesReducibles) {
    throw ArgumentError(
        'Demasiadas combinaciones ($total). Usa menos dobles/triples para reducir.');
  }
  if (radices.isEmpty) return [[]];

  List<int> decode(int n) {
    final v = <int>[];
    for (final rd in radices) {
      v.add(n % rd);
      n ~/= rd;
    }
    return v;
  }

  int encode(List<int> v) {
    var n = 0, mult = 1;
    for (var k = 0; k < radices.length; k++) {
      n += v[k] * mult;
      mult *= radices[k];
    }
    return n;
  }

  List<int> bola(int n) {
    final v = decode(n);
    final res = [n];
    for (var k = 0; k < v.length; k++) {
      for (var o = 0; o < radices[k]; o++) {
        if (o == v[k]) continue;
        final w = List.of(v)..[k] = o;
        res.add(encode(w));
      }
    }
    return res;
  }

  final bolas = List.generate(total, bola);
  final cubierto = List<bool>.filled(total, false);
  var pendientes = total;
  final elegidos = <List<int>>[];
  while (pendientes > 0) {
    var mejor = -1, mejorGanancia = -1;
    for (var n = 0; n < total; n++) {
      var g = 0;
      for (final m in bolas[n]) {
        if (!cubierto[m]) g++;
      }
      if (g > mejorGanancia) {
        mejorGanancia = g;
        mejor = n;
        if (g == bolas[n].length) break; // no puede haber nada mejor
      }
    }
    for (final m in bolas[mejor]) {
      if (!cubierto[m]) {
        cubierto[m] = true;
        pendientes--;
      }
    }
    elegidos.add(decode(mejor));
  }
  return elegidos;
}
