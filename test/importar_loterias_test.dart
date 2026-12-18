// Jornada 31 (cierre 19/12/2026 14:00) tal como aparece en "Pronósticos más apostados"
// de la web de Loterías en el móvil (captura del administrador). Los nombres salen
// recortados ("Barcelon...", "Real Mad...") y con "(M)"; los % sin signo; el Pleno al 15
// con dos filas de 4 cifras (goles 0/1/2/M de local y visitante).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quinisorte/equipos.dart';
import 'package:quinisorte/importar.dart';

const web = [
  ['Sevilla (M)', 'Racing S...', 67, 21, 12],
  ['Valencia (...', 'Espanyol ...', 52, 32, 16],
  ['Osasuna (...', 'Villarreal ...', 20, 31, 49],
  ['Barcelon...', 'Real Soci...', 88, 7, 5],
  ['Rayo Vall...', 'Málaga (M)', 74, 15, 11],
  ['Celta (M)', 'At. Madri...', 11, 20, 69],
  ['Alavés (M)', 'Elche (M)', 67, 23, 10],
  ['Deportivo...', 'Real Mad...', 7, 8, 85],
  ['Burgos (M)', 'Girona (M)', 35, 36, 29],
  ['Castellón...', 'Granada (...', 70, 19, 11],
  ['Ceuta (M)', 'Eibar (M)', 15, 23, 62],
  ['Sabadell ...', 'Las Palm...', 30, 36, 34],
  ['Sporting ...', 'Leganés (...', 62, 26, 12],
  ['Tenerife (...', 'R. Oviedo ...', 42, 34, 24],
];
const plenoWeb = ['Athletic ...', 'Betis (M)'];
const plenoL = [5.0, 47.0, 41.0, 7.0], plenoV = [8.0, 43.0, 37.0, 12.0];

/// Nombres completos ("Ver equipos completos").
const completos = [
  ['Sevilla (M)', 'Racing Santander (M)'], ['Valencia (M)', 'Espanyol (M)'], ['Osasuna (M)', 'Villarreal (M)'],
  ['Barcelona (M)', 'Real Sociedad (M)'], ['Rayo Vallecano (M)', 'Málaga (M)'], ['Celta (M)', 'At. Madrid (M)'],
  ['Alavés (M)', 'Elche (M)'], ['Deportivo (M)', 'Real Madrid (M)'], ['Burgos (M)', 'Girona (M)'],
  ['Castellón (M)', 'Granada (M)'], ['Ceuta (M)', 'Eibar (M)'], ['Sabadell (M)', 'Las Palmas (M)'],
  ['Sporting (M)', 'Leganés (M)'], ['Tenerife (M)', 'R. Oviedo (M)'], ['Athletic Club (M)', 'Betis (M)'],
];

/// Cómo debe verse en la app (campo "nombre" de datos/equipos.json).
const esperados = [
  ['Sevilla', 'Racing Santander'], ['Valencia', 'Espanyol'], ['Osasuna', 'Villarreal'],
  ['Barcelona', 'Real Sociedad'], ['Rayo Vallecano', 'Málaga'], ['Celta', 'At. Madrid'],
  ['Alavés', 'Elche'], ['Deportivo', 'Real Madrid'], ['Burgos', 'Girona'], ['Castellón', 'Granada'],
  ['Ceuta', 'Eibar'], ['Sabadell', 'Las Palmas'], ['Sporting', 'Leganés'], ['Tenerife', 'Real Oviedo'],
  ['Athletic', 'Betis'],
];

const cabecera = '''1,3
MILLONES DE €
0d. 18h. 27m.
LA QUINIELA
Página inicial > Apostar La Quiniela
SENCILLA O MÚLTIPLE
CONDICIONADA
REDUCIDA
PRONÓSTICOS MÁS APOSTADOS
Primera División (M) | Se...
El juego opcional con tu Quiniela
ELIGE 8
Seleccionados: 0 de 8
Ver equipos completos
%
%
%
''';
const pie = 'Total: 0,00€\njuegos.loteriasyapuestas.es\n';

late Equipos equipos;

void comprobar(Importacion r) {
  expect(r.partidos.length, 15, reason: r.partidos.map((p) => '${p.local}-${p.visitante}').join(' | '));
  for (var i = 0; i < 15; i++) {
    final p = r.partidos[i];
    expect([p.local, p.visitante], esperados[i], reason: 'partido ${i + 1}');
    expect([p.fuentePct, p.manual], ['lae', true], reason: 'partido ${i + 1}');
    if (i < 14) expect([p.p1, p.pX, p.p2], [web[i][2], web[i][3], web[i][4]], reason: 'partido ${i + 1}');
  }
  expect(r.partidos[14].plenoL, plenoL);
  expect(r.partidos[14].plenoV, plenoV);
  expect(r.avisos, isEmpty);
}

void main() {
  setUpAll(() => equipos = Equipos.desdeJson(File('datos/equipos.json').readAsStringSync()));

  test('cada celda en su línea, con todo el texto de la página alrededor', () {
    final t = StringBuffer(cabecera);
    for (var i = 0; i < 14; i++) {
      final e = web[i];
      t.write('${i + 1}.\n${e[0]} - ${e[1]}\n${e[2]}\n${e[3]}\n${e[4]}\n');
    }
    t.write('15.\n${plenoWeb[0]} - ${plenoWeb[1]}\n${[...plenoL, ...plenoV].map((x) => x.round()).join('\n')}\n');
    t.write(pie);
    comprobar(interpretarJornada(t.toString(), equipos: equipos));
  });

  test('una línea por partido separada por tabuladores', () {
    final t = StringBuffer(cabecera.replaceAll('%\n%\n%\n', '%\t%\t%\n'));
    for (var i = 0; i < 14; i++) {
      final e = web[i];
      t.write('${i + 1}.\t${e[0]}\t-\t${e[1]}\t${e[2]}\t${e[3]}\t${e[4]}\n');
    }
    t.write('15.\t${plenoWeb[0]}\t-\t${plenoWeb[1]}\t${[...plenoL, ...plenoV].map((x) => x.round()).join('\t')}\n');
    comprobar(interpretarJornada(t.toString(), equipos: equipos));
  });

  test('con "Ver equipos completos"', () {
    final t = StringBuffer();
    for (var i = 0; i < 14; i++) {
      final e = web[i], c = completos[i];
      t.write('${i + 1}. ${c[0]} - ${c[1]} ${e[2]} ${e[3]} ${e[4]}\n');
    }
    t.write('15. ${completos[14][0]} - ${completos[14][1]}\n5 47 41 7\n8 43 37 12\n');
    comprobar(interpretarJornada(t.toString(), equipos: equipos));
  });

  test('local, guion y visitante en líneas separadas', () {
    final t = StringBuffer(cabecera);
    for (var i = 0; i < 14; i++) {
      final e = web[i];
      t.write('${i + 1}.\n${e[0]}\n-\n${e[1]}\n${e[2]}\n${e[3]}\n${e[4]}\n');
    }
    t.write('15.\n${plenoWeb[0]}\n-\n${plenoWeb[1]}\n5 47 41 7\n8 43 37 12\n$pie');
    comprobar(interpretarJornada(t.toString(), equipos: equipos));
  });

  test('sin la tabla de equipos, los nombres se limpian de "(M)" y "..."', () {
    final r = interpretarJornada('1. Sevilla (M) - Racing S... 67 21 12\n2. Valencia (... - Espanyol ... 52 32 16');
    expect([r.partidos[0].local, r.partidos[0].visitante, r.partidos[1].local], ['Sevilla', 'Racing S', 'Valencia']);
  });
}
