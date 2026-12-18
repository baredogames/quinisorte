import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quinisorte/jornada_vista.dart';
import 'package:quinisorte/models.dart';

/// Pantalla mínima que reproduce lo que hace main.dart al tocar un partido.
class _Prueba extends StatefulWidget {
  final Jornada jornada;
  final bool esAdmin;
  final List<String> registro;
  const _Prueba(this.jornada, this.esAdmin, this.registro);
  @override
  State<_Prueba> createState() => _PruebaState();
}

class _PruebaState extends State<_Prueba> {
  @override
  Widget build(BuildContext context) => Scaffold(
        body: VistaJornada(
          jornada: widget.jornada,
          esAdmin: widget.esAdmin,
          publicada: true,
          onEditarPartido: (p) async {
            widget.registro.add('tocado ${p.local}');
            if (await mostrarEditorPartido(context, p)) {
              widget.registro.add('guardado');
              setState(() {});
            }
          },
          onEditarTitulo: () async {
            final t = await mostrarEditorTitulo(context, widget.jornada.titulo);
            if (t != null) setState(() => widget.jornada.titulo = t);
          },
        ),
      );
}

Future<List<String>> _montar(WidgetTester t, Jornada j, {required bool admin}) async {
  final registro = <String>[];
  await t.pumpWidget(MaterialApp(home: _Prueba(j, admin, registro)));
  return registro;
}

void main() {
  testWidgets('el administrador toca un partido, lo edita y se guarda', (t) async {
    final j = Jornada.demo();
    final registro = await _montar(t, j, admin: true);

    expect(find.byKey(const Key('franjaAdmin')), findsOneWidget);
    await t.tap(find.byKey(const Key('partido0')));
    await t.pumpAndSettle();
    expect(find.text('Editar partido'), findsOneWidget);

    await t.enterText(find.byKey(const Key('local')), 'Sevilla');
    await t.enterText(find.byKey(const Key('visitante')), 'Racing Santander');
    await t.enterText(find.byKey(const Key('p1')), '53,5');
    await t.enterText(find.byKey(const Key('pX')), '27');
    await t.enterText(find.byKey(const Key('p2')), '19.5');
    await t.tap(find.byKey(const Key('guardar')));
    await t.pumpAndSettle();

    expect(find.text('Editar partido'), findsNothing);
    expect(registro, [startsWith('tocado'), 'guardado']);
    final p = j.partidos[0];
    expect([p.local, p.visitante, p.p1, p.pX, p.p2], ['Sevilla', 'Racing Santander', 53.5, 27, 19.5]);
    expect(find.text('Sevilla - Racing Santander'), findsOneWidget);
  });

  testWidgets('el editor no guarda porcentajes inválidos', (t) async {
    final j = Jornada.demo();
    final antes = j.partidos[1].p1;
    final registro = await _montar(t, j, admin: true);
    await t.tap(find.byKey(const Key('partido1')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('p1')), 'abc');
    await t.tap(find.byKey(const Key('guardar')));
    await t.pumpAndSettle();
    expect(find.textContaining('números de 0 a 100'), findsOneWidget);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(registro, isNot(contains('guardado')));
    expect(j.partidos[1].p1, antes);
  });

  testWidgets('el administrador cambia el título de la jornada de ejemplo', (t) async {
    final j = Jornada.demo();
    await _montar(t, j, admin: true);
    expect(find.textContaining('Toca el título para cambiarlo'), findsOneWidget);
    await t.tap(find.byKey(const Key('tituloJornada')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('titulo')), 'Jornada 27');
    await t.tap(find.byKey(const Key('guardarTitulo')));
    await t.pumpAndSettle();
    expect(j.titulo, 'Jornada 27');
    expect(find.textContaining('Toca el título para cambiarlo'), findsNothing);
  });

  testWidgets('un usuario normal no puede editar', (t) async {
    final registro = await _montar(t, Jornada.demo(), admin: false);
    expect(find.byKey(const Key('franjaAdmin')), findsNothing);
    await t.tap(find.byKey(const Key('partido0')));
    await t.pumpAndSettle();
    expect(find.text('Editar partido'), findsNothing);
    expect(registro, isEmpty);
  });

  test('lee la jornada aunque Firebase devuelva mapa o números como texto', () {
    final j = Jornada.fromJson({
      'titulo': 'J',
      'partidos': {
        '0': {'local': 'A', 'visitante': 'B', 'p1': '50', 'pX': 30, 'p2': 20.0},
        '2': {'local': 'C', 'visitante': 'D', 'p1': 40, 'pX': 30, 'p2': 30, 'idApi': 123},
      },
    });
    expect(j.partidos.length, 2);
    expect(j.partidos[0].p1, 50);
    expect(j.partidos[1].idApi, 123);
  });

  testWidgets('al guardar queda marcado como manual con el origen elegido', (t) async {
    final j = Jornada.demo();
    j.partidos[2]
      ..fuentePct = 'estimado'
      ..estimadoT = 123;
    await _montar(t, j, admin: true);
    await t.tap(find.byKey(const Key('partido2')));
    await t.pumpAndSettle();
    await t.tap(find.text('% LAE').last);
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('guardar')));
    await t.tap(find.byKey(const Key('guardar')));
    await t.pumpAndSettle();
    final p = j.partidos[2];
    expect([p.manual, p.fuentePct, p.origenPct], [true, 'lae', 'Editado a mano']);
    expect(find.text('% LAE · manual'), findsOneWidget);
  });

  testWidgets('desmarcar "Manual" deja que el Action lo recalcule', (t) async {
    final j = Jornada.demo();
    j.partidos[0]
      ..manual = true
      ..fuentePct = 'estimado'
      ..estimadoT = 123;
    await _montar(t, j, admin: true);
    await t.tap(find.byKey(const Key('partido0')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('manual')));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('guardar')));
    await t.tap(find.byKey(const Key('guardar')));
    await t.pumpAndSettle();
    expect([j.partidos[0].manual, j.partidos[0].estimadoT], [false, null]);
  });

  testWidgets('el usuario ve "% LAE" o "% estimado" y la leyenda', (t) async {
    final j = Jornada.demo();
    j.partidos[0].fuentePct = 'lae';
    j.partidos[1]
      ..fuentePct = 'estimado'
      ..manual = true;
    await _montar(t, j, admin: false);
    expect(find.byKey(const Key('leyendaFuentes')), findsOneWidget);
    expect(find.text('% LAE'), findsOneWidget);
    expect(find.text('% estimado'), findsOneWidget); // "manual" solo lo ve el administrador
  });

  test('publicar desde la app conserva los campos que escribe el Action', () {
    final datos = {
      'local': 'Sevilla', 'visitante': 'Racing', 'p1': 62.0, 'pX': 20.7, 'p2': 17.3, 'idApi': 1570501,
      'fuentePct': 'estimado', 'origenPct': 'API-Football · media de 6 casas', 'manual': true,
      'fecha': '2026-12-19T14:00:00+01:00', 'estimadoT': 1797620000000, 'estimadoIntento': 1797610000000,
    };
    expect(Partido.fromJson(datos).toJson(), datos);
  });
}
