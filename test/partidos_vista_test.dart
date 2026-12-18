import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quinisorte/futbol_api.dart';
import 'package:quinisorte/models.dart';
import 'package:quinisorte/partidos_vista.dart';

/// Lo que escribe el Action en directo/{id} (Espanyol 1-1 Celta, recortado).
Map<String, dynamic> ejemplo() =>
    jsonDecode(File('test/datos/directo_ejemplo.json').readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> conEstado(String estado, int? min, int? gl, int? gv) {
  final e = ejemplo();
  (e['fixture'] as Map)['status'] = {'short': estado, 'elapsed': min};
  e['goals'] = {'home': gl, 'away': gv};
  return e;
}

/// Firebase falso: un StreamController por partido.
class DirectoFalso {
  final ctrl = <int, StreamController<InfoPartido?>>{};
  final pedidos = <int>[];
  Stream<InfoPartido?> escuchar(int id) {
    pedidos.add(id);
    return (ctrl[id] ??= StreamController<InfoPartido?>.broadcast()).stream;
  }

  void emitir(int id, Map<String, dynamic>? datos) => ctrl[id]!.add(Directo.desdeFirebase(datos));
}

Jornada jornada() => Jornada(titulo: 'J', partidos: [
      Partido(local: 'Espanyol', visitante: 'Celta', idApi: 1570487, fecha: '2026-12-19T14:00:00+01:00'),
      Partido(local: 'Sin', visitante: 'Enlazar'),
    ]);

void main() {
  test('interpreta lo que escribe el Action (formato de API-Football recortado)', () {
    final d = Directo.desdeFirebase(ejemplo())!;
    expect([d.id, d.local, d.visitante, d.golesLocal, d.golesVisitante, d.estado], [1570487, 'Espanyol', 'Celta Vigo', 1, 1, 'FT']);
    expect(d.signo, 'X');
    expect(d.eventos.length, 6);
    expect(d.eventos.where((e) => e.tipo == 'Goal').length, 2);
    expect(d.estadisticas.map((s) => s.nombre), contains('Posesión'));
    expect(Directo.desdeFirebase(null), isNull);
  });

  testWidgets('se actualiza solo cuando cambia el directo', (t) async {
    final fb = DirectoFalso();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PartidosVista(jornada: jornada(), escuchar: fb.escuchar))));
    expect(fb.pedidos, [1570487]); // solo el partido enlazado
    expect(find.text('sáb 19/12 14:00'), findsOneWidget); // aún sin datos: la hora del partido
    expect(find.text('Sin datos del partido'), findsOneWidget);

    fb.emitir(1570487, conEstado('1H', 23, 1, 0));
    await t.pump();
    expect(find.text('1 - 0'), findsOneWidget);
    expect(find.text("23'"), findsOneWidget);
    expect(find.text('Signo 1'), findsOneWidget);

    fb.emitir(1570487, conEstado('FT', 90, 1, 1));
    await t.pump();
    expect(find.text('1 - 1'), findsOneWidget);
    expect(find.text('Final'), findsOneWidget);
    expect(find.text('Columna real hasta ahora: X'), findsOneWidget);
  });

  testWidgets('con directo/ vacío avisa de que no hay partidos en juego (sin error)', (t) async {
    final fb = DirectoFalso();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PartidosVista(jornada: jornada(), escuchar: fb.escuchar))));
    expect(find.text('No hay partidos en juego ahora mismo'), findsOneWidget);
    fb.emitir(1570487, null); // directo/ vacío
    await t.pump();
    await t.pump(); // el dato llega en el fotograma siguiente
    expect(find.text('No hay partidos en juego ahora mismo'), findsOneWidget);
    expect(find.textContaining('No se pudo'), findsNothing);
    expect(find.text('Espanyol - Celta'), findsOneWidget); // la lista sigue visible

    fb.emitir(1570487, conEstado('2H', 60, 0, 0));
    await t.pump();
    await t.pump(); // el dato llega en el fotograma siguiente
    expect(find.text('No hay partidos en juego ahora mismo'), findsNothing);
    fb.emitir(1570487, conEstado('FT', 90, 0, 0));
    await t.pump();
    await t.pump(); // el dato llega en el fotograma siguiente
    expect(find.text('No hay partidos en juego ahora mismo'), findsOneWidget);
  });

  test('datos raros en directo/ no rompen la app', () {
    expect(Directo.desdeFirebase('basura'), isNull);
    expect(Directo.desdeFirebase({'fixture': 3}), isNull);
  });

  testWidgets('el detalle muestra marcador, incidencias y estadísticas en directo', (t) async {
    final fb = DirectoFalso();
    final p = jornada().partidos.first;
    await t.pumpWidget(MaterialApp(home: DetallePartido(partido: p, id: p.idApi, salaId: 'x', escuchar: fb.escuchar)));
    expect(find.textContaining('unos minutos antes de empezar'), findsOneWidget);

    fb.emitir(1570487, ejemplo());
    await t.pump();
    expect(find.text('1 - 1'), findsOneWidget);
    expect(find.text('Final'), findsOneWidget);
    expect(find.text('⚽'), findsNWidgets(2));

    await t.tap(find.text('Estadísticas'));
    await t.pumpAndSettle();
    expect(find.text('Tiros a puerta'), findsOneWidget); // primera estadística de la lista
  });
}
