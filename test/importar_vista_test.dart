import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quinisorte/importar_vista.dart';
import 'package:quinisorte/models.dart';

const texto = '''Jornada 31
1 SEVILLA - RACING S. 67% 21% 12%
2 VALENCIA - ESPANYOL 52% 32% 16%
15 ATH.CLUB - BETIS''';

void main() {
  testWidgets('pegar, ver la vista previa y publicar', (t) async {
    Jornada? publicada;
    Jornada? devuelta;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => devuelta = await Navigator.push<Jornada>(
              c,
              MaterialPageRoute(
                  builder: (_) => ImportarJornadaVista(esAdmin: true, publicar: (j) async => publicada = j))),
          child: const Text('abrir'),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('texto')), texto);
    await t.tap(find.byKey(const Key('interpretar')));
    await t.pumpAndSettle();
    expect(find.text('Sevilla - Racing Santander'), findsOneWidget); // nombres de datos/equipos.json
    expect(find.textContaining('3 partidos (deberían ser 15)'), findsOneWidget);
    expect(find.text('Jornada 31'), findsOneWidget); // título detectado

    await t.scrollUntilVisible(find.byKey(const Key('publicarImportada')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('publicarImportada')));
    await t.pumpAndSettle();
    expect(find.textContaining('Hay avisos sin resolver'), findsOneWidget);
    await t.tap(find.byKey(const Key('confirmarPublicar')));
    await t.pumpAndSettle();

    expect(publicada!.titulo, 'Jornada 31');
    expect(publicada!.partidos.first.manual, isTrue);
    expect(publicada!.partidos.first.fuentePct, 'lae');
    expect(devuelta, same(publicada));
    expect(find.byType(ImportarJornadaVista), findsNothing);
  });

  testWidgets('si falla la publicación lo dice y no cierra', (t) async {
    await t.pumpWidget(MaterialApp(
        home: ImportarJornadaVista(esAdmin: true, publicar: (_) async => throw Exception('permiso denegado'))));
    await t.enterText(find.byKey(const Key('texto')), texto);
    await t.tap(find.byKey(const Key('interpretar')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const Key('publicarImportada')), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const Key('publicarImportada')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('confirmarPublicar')));
    await t.pumpAndSettle();
    expect(find.text('No se pudo publicar'), findsOneWidget);
    expect(find.text('permiso denegado'), findsOneWidget);
  });

  testWidgets('un usuario normal no puede importar', (t) async {
    await t.pumpWidget(MaterialApp(home: ImportarJornadaVista(esAdmin: false, publicar: (_) async {})));
    expect(find.textContaining('Solo el administrador'), findsOneWidget);
    expect(find.byKey(const Key('pegar')), findsNothing);
  });
}
