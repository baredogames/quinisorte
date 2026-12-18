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
}
