import 'package:flutter_test/flutter_test.dart';
import 'package:quinisorte/importar.dart';

/// Jornada 31 (temporada 2026-27): local, visitante, % LAE.
const j31 = [
  ['SEVILLA', 'RACING S.', 67, 21, 12],
  ['VALENCIA', 'ESPANYOL', 52, 32, 16],
  ['OSASUNA', 'VILLARREAL', 20, 31, 49],
  ['BARCELONA', 'R.SOCIEDAD', 88, 7, 5],
  ['RAYO', 'MÁLAGA', 74, 15, 11],
  ['CELTA', 'AT.MADRID', 11, 20, 69],
  ['ALAVÉS', 'ELCHE', 67, 23, 10],
  ['DEPORTIVO', 'R.MADRID', 7, 8, 85],
  ['BURGOS', 'GIRONA', 35, 36, 29],
  ['CASTELLÓN', 'GRANADA', 70, 19, 11],
  ['CEUTA', 'EIBAR', 15, 23, 62],
  ['SABADELL', 'LAS PALMAS', 30, 36, 34],
  ['SPORTING', 'LEGANÉS', 62, 26, 12],
  ['TENERIFE', 'R.OVIEDO', 42, 34, 24],
];
const pleno = ['ATH.CLUB', 'BETIS'];

void comprobar(Importacion r, {bool conPct = true}) {
  expect(r.partidos.length, 15, reason: r.partidos.map((p) => '${p.local}-${p.visitante}').join(' | '));
  for (var i = 0; i < 14; i++) {
    final p = r.partidos[i], e = j31[i];
    expect([p.local, p.visitante], [e[0], e[1]], reason: 'partido ${i + 1}');
    if (conPct) {
      expect([p.p1, p.pX, p.p2], [e[2], e[3], e[4]], reason: 'partido ${i + 1}');
      expect([p.fuentePct, p.manual], ['lae', true]);
    } else {
      expect([p.fuentePct, p.manual], [null, false]);
    }
  }
  expect([r.partidos[14].local, r.partidos[14].visitante], pleno);
}

void main() {
  test('una línea por partido, con ruido alrededor', () {
    final t = StringBuffer('La Quiniela\nJornada 31 · Domingo 20/12/2026\nPartido 1 X 2\n');
    for (var i = 0; i < 14; i++) {
      final e = j31[i];
      t.writeln('${i + 1} ${e[0]} - ${e[1]} ${e[2]}% ${e[3]}% ${e[4]}%');
    }
    t.writeln('15 ${pleno[0]} - ${pleno[1]}');
    t.writeln('Juega con responsabilidad');
    final r = interpretarJornada(t.toString());
    comprobar(r);
    expect(r.titulo, 'Jornada 31 · 20/12/2026');
    expect(r.avisos, isEmpty);
  });

  test('cada dato en su línea (copiado de una tabla en el móvil)', () {
    final t = StringBuffer('Jornada 31\n');
    for (var i = 0; i < 14; i++) {
      final e = j31[i];
      t.write('${i + 1}\n${e[0]}\n-\n${e[1]}\n${e[2]}%\n${e[3]}%\n${e[4]}%\n');
    }
    t.write('15\n${pleno[0]}\n${pleno[1]}\n');
    comprobar(interpretarJornada(t.toString()));
  });

  test('"local - visitante" en una línea y % con espacio y decimales con coma', () {
    final t = StringBuffer();
    for (var i = 0; i < 14; i++) {
      final e = j31[i];
      t.write('${i + 1}\n${e[0]} - ${e[1]}\n${e[2]},0 %\n${e[3]} %\n${e[4]} %\n');
    }
    t.write('15\n${pleno[0]} - ${pleno[1]}\n');
    comprobar(interpretarJornada(t.toString()));
  });

  test('solo partidos, sin % ni números: quedan para el % estimado', () {
    final t = [for (final e in j31) '${e[0]} - ${e[1]}', '${pleno[0]} - ${pleno[1]}'].join('\n');
    final r = interpretarJornada(t);
    comprobar(r, conPct: false);
    expect(r.conPorcentajes, isFalse);
  });

  test('avisa si faltan partidos o los % no suman 100', () {
    final r = interpretarJornada('1 SEVILLA - RACING S. 67% 21% 2%\n2 VALENCIA - ESPANYOL 52% 32% 16%');
    expect(r.partidos.length, 2);
    expect(r.avisos.join('\n'), allOf(contains('2 partidos'), contains('Partido 1: los % suman 90')));
  });
}
