import 'dart:async';
import 'screens/resultados_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'admin.dart';
import 'anuncios.dart';
import 'cuenta.dart';
import 'firebase_options.dart';
import 'futbol_api.dart';
import 'importar_vista.dart';
import 'jornada_vista.dart';
import 'models.dart';
import 'partidos_vista.dart';
import 'quiniela_api.dart';
import 'simulador.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  Anuncios.iniciar(); // no hace nada mientras Anuncios.activos sea false
  runApp(const QuinielaApp());
}

const nombreApp = 'quiniSorte';

class QuinielaApp extends StatelessWidget {
  const QuinielaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: nombreApp,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.green, useMaterial3: true),
        home: const Portada(),
      );
}

/// Pantalla de bienvenida con el logo completo.
class Portada extends StatefulWidget {
  const Portada({super.key});
  @override
  State<Portada> createState() => _PortadaState();
}

class _PortadaState extends State<Portada> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1800), _entrar);
  }

  void _entrar() {
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const Inicio()));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF2B2E35),
        body: GestureDetector(
          onTap: _entrar,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset('assets/logo.jpg', fit: BoxFit.contain),
              ),
            ),
          ),
        ),
      );
}

class Inicio extends StatefulWidget {
  const Inicio({super.key});
  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  Jornada? jornada;
  bool cargando = false;
  String? error;
  int pestana = 0;
  bool publicada =
      false; // true si la jornada viene de la publicada por el administrador
  StreamSubscription<User?>? _auth;

  @override
  void initState() {
    super.initState();
    // Al entrar/salir de la cuenta se muestran u ocultan las opciones de administrador
    _auth = FirebaseAuth.instance.authStateChanges().listen((_) {
      if (mounted) setState(() {});
    });
    _inicial();
  }

  @override
  void dispose() {
    _auth?.cancel();
    super.dispose();
  }

  Future<void> _inicial() async {
    jornada = await QuinielaApi.cargarGuardada();
    setState(() {});
    _descargar();
  }

  /// Primero la jornada publicada por el administrador; si no hay, la de Loterías.
  /// [fuente] = true (solo administrador) ignora la publicada y baja la de Loterías.
  Future<void> _descargar({bool fuente = false}) async {
    setState(() {
      cargando = true;
      error = null;
    });
    try {
      final remota =
          fuente ? null : await JornadaRemota.leer().catchError((_) => null);
      if (remota != null) {
        jornada = remota;
        publicada = true;
        await QuinielaApi.guardar(remota);
      } else {
        jornada = await QuinielaApi.descargar();
        publicada = false;
      }
    } catch (e) {
      error = '$e';
      jornada ??= Jornada.demo();
    }
    if (mounted) setState(() => cargando = false);
  }

  Future<void> _publicar() =>
      _publicarCon(() => JornadaRemota.publicar(jornada!), 'Jornada publicada para todos los usuarios.');

  Future<void> _publicarCon(Future<void> Function() escritura, String ok) async {
    try {
      await escritura();
      publicada = true;
      _aviso(ok);
    } catch (e) {
      // Antes salía en un aviso de 4 segundos que pasaba desapercibido
      await _errorDialogo('No se pudo publicar', e);
    }
    if (mounted) setState(() {});
  }

  void _aviso(String t) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = jornada;
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset('assets/icono.png', width: 34, height: 34),
          ),
          const SizedBox(width: 10),
          const Text(nombreApp, style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        actions: [
          if (esAdmin) ...[
            IconButton(
                icon: const Icon(Icons.content_paste),
                tooltip: 'Importar jornada (pegar de Loterías)',
                onPressed: cargando ? null : _importar),
            IconButton(
                icon: const Icon(Icons.download),
                tooltip: 'Bajar de Loterías (sin publicar)',
                onPressed: cargando ? null : () => _descargar(fuente: true)),
            IconButton(
                icon: const Icon(Icons.cloud_upload),
                tooltip: 'Publicar jornada para todos',
                onPressed: cargando || jornada == null ? null : _publicar),
          ],
          IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: cargando ? null : _descargar),
          IconButton(
              icon: const Icon(Icons.account_circle),
              tooltip: 'Mi cuenta (para chatear)',
              onPressed: () => mostrarOpcionesCuenta(context)),
          IconButton(
            icon: const Icon(Icons.scoreboard),
            tooltip: 'Resultados',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Resultados')),
                  body: const ResultadosScreen(),
                ),
              ),
            ),
          ),
          IconButton(icon: const Icon(Icons.settings), onPressed: _ajustes),
        ],
      ),
      body: j == null
          ? const Center(child: CircularProgressIndicator())
          : switch (pestana) {
              0 => _vistaJornada(j),
              1 => SimularVista(jornada: j),
              _ => PartidosVista(jornada: j),
            },
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const BannerAnuncio(),
        NavigationBar(
          selectedIndex: pestana,
          onDestinationSelected: (i) => setState(() => pestana = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.sports_soccer), label: 'Jornada'),
            NavigationDestination(icon: Icon(Icons.casino), label: 'Simular'),
            NavigationDestination(
                icon: Icon(Icons.live_tv), label: 'En directo'),
          ],
        ),
      ]),
    );
  }

  Widget _vistaJornada(Jornada j) => VistaJornada(
        jornada: j,
        esAdmin: esAdmin,
        publicada: publicada,
        cargando: cargando,
        error: error,
        onCerrarError: () => setState(() => error = null),
        onEditarPartido: _editar,
        onEditarTitulo: _editarTitulo,
      );

  Future<void> _editar(Partido p) async {
    try {
      if (!await mostrarEditorPartido(context, p)) return;
      setState(() => jornada!.conPorcentajes = true);
      await QuinielaApi.guardar(jornada!);
      // Si ya estaba publicada, se publica al momento solo este partido
      if (publicada) {
        await _publicarCon(() => JornadaRemota.publicarPartido(jornada!, jornada!.partidos.indexOf(p)),
            'Partido publicado.');
      }
    } catch (e) {
      await _errorDialogo('No se pudo editar el partido', e);
    }
  }

  Future<void> _importar() async {
    final j = await Navigator.push<Jornada>(
      context,
      MaterialPageRoute(
          builder: (_) => ImportarJornadaVista(esAdmin: esAdmin, publicar: JornadaRemota.publicar)),
    );
    if (j == null || !mounted) return;
    await QuinielaApi.guardar(j);
    setState(() {
      jornada = j;
      publicada = true;
      pestana = 0;
    });
    _aviso('Jornada importada y publicada.');
  }

  Future<void> _editarTitulo() async {
    try {
      final t = await mostrarEditorTitulo(context, jornada!.titulo);
      if (t == null) return;
      setState(() => jornada!.titulo = t);
      await QuinielaApi.guardar(jornada!);
      if (publicada) await _publicarCon(() => JornadaRemota.publicarTitulo(t), 'Título publicado.');
    } catch (e) {
      await _errorDialogo('No se pudo cambiar el título', e);
    }
  }

  Future<void> _errorDialogo(String titulo, Object e) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text('$e'.replaceFirst('Exception: ', '')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _ajustes() async {
    final c = TextEditingController(text: await QuinielaApi.getUrl());
    final claveActual = await FutbolApi.getKey();
    // No mostramos la clave incluida en la app, solo la puesta a mano
    final k = TextEditingController(
        text: claveActual == FutbolApi.claveIncluida ? '' : claveActual);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Ajustes'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: c,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'URL de la jornada (JSON)')),
            TextField(
                controller: k,
                decoration: const InputDecoration(
                    labelText: 'Clave API-Football (opcional)')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => c.text = QuinielaApi.urlPorDefecto,
              child: const Text('Por defecto')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true) {
      await QuinielaApi.setUrl(c.text.trim());
      await FutbolApi.setKey(k.text);
      _descargar();
    }
  }
}

class SimularVista extends StatefulWidget {
  final Jornada jornada;
  const SimularVista({super.key, required this.jornada});
  @override
  State<SimularVista> createState() => _SimularVistaState();
}

class _SimularVistaState extends State<SimularVista> {
  String tipo = 'Sencilla';
  Criterio criterio = Criterio.favoritos;
  int dobles = 0, triples = 4, nSencillas = 2;
  Boleto? boleto;
  String? aviso;

  void _generar() {
    final j = widget.jornada;
    setState(() {
      aviso = null;
      try {
        boleto = switch (tipo) {
          'Sencilla' => sencilla(j, criterio, columnas: nSencillas),
          'Múltiple' => multiple(j, dobles, triples, criterio),
          _ => reducida(j, dobles, triples, criterio),
        };
      } catch (e) {
        aviso = '$e';
      }
    });
  }

  int get _combinaciones => (1 << dobles) * _pow3(triples);
  int _pow3(int n) => n == 0 ? 1 : 3 * _pow3(n - 1);

  @override
  Widget build(BuildContext context) {
    final b = boleto;
    return ListView(padding: const EdgeInsets.all(12), children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'Sencilla', label: Text('Sencilla')),
          ButtonSegment(value: 'Múltiple', label: Text('Múltiple')),
          ButtonSegment(value: 'Reducida', label: Text('Reducida')),
        ],
        selected: {tipo},
        onSelectionChanged: (s) => setState(() => tipo = s.first),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<Criterio>(
        value: criterio,
        decoration: const InputDecoration(labelText: 'Criterio de los signos'),
        items: const [
          DropdownMenuItem(
              value: Criterio.favoritos, child: Text('Lo más apostado')),
          DropdownMenuItem(
              value: Criterio.ponderado,
              child: Text('Aleatorio según % apostado')),
          DropdownMenuItem(
              value: Criterio.contrario, child: Text('Contra lo más apostado')),
        ],
        onChanged: (v) => setState(() => criterio = v!),
      ),
      if (tipo == 'Sencilla')
        _contador('Columnas sencillas', nSencillas, 2, 8, (v) => nSencillas = v)
      else ...[
        _contador('Triples', triples, 0, 9, (v) => triples = v),
        _contador('Dobles', dobles, 0, 14 - triples, (v) => dobles = v),
        Text('Múltiple directa: $_combinaciones apuestas '
            '(${(_combinaciones * precioApuesta).toStringAsFixed(2)} €)'),
        if (tipo == 'Reducida')
          const Text(
              'Reducciones exactas: 4 triples → 9 apuestas, 7 dobles → 16. '
              'Otras combinaciones se reducen automáticamente (garantía de 13).',
              style: TextStyle(fontSize: 12)),
      ],
      const SizedBox(height: 12),
      FilledButton.icon(
          onPressed: _generar,
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Generar')),
      if (aviso != null)
        Padding(
            padding: const EdgeInsets.all(8),
            child: Text(aviso!, style: const TextStyle(color: Colors.red))),
      if (b != null) ...[
        const Divider(),
        Text(
            '${b.tipo}: ${b.numApuestas} apuestas · ${b.coste.toStringAsFixed(2)} € · '
            '${b.triples} triples, ${b.dobles} dobles',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _tablaPronostico(b),
        Text('Pleno al 15: ${b.pleno}'),
        if (b.tipo != 'Sencilla' && b.numApuestas <= 200) ...[
          const SizedBox(height: 8),
          const Text('Columnas a jugar:',
              style: TextStyle(fontWeight: FontWeight.bold)),
          _columnas(b),
        ] else if (b.tipo == 'Sencilla')
          _columnas(b)
        else
          const Text(
              'Demasiadas columnas para mostrarlas (márcala como múltiple en el boleto).'),
      ],
      const SizedBox(height: 16),
      const Text(
          'Simulador sin garantía de premio. Juego solo para mayores de 18 años. Juega con responsabilidad.',
          style: TextStyle(fontSize: 11, color: Colors.grey),
          textAlign: TextAlign.center),
    ]);
  }

  Widget _contador(String t, int v, int min, int max, void Function(int) set) =>
      Row(children: [
        Expanded(child: Text('$t: $v')),
        IconButton(
            onPressed: v > min ? () => setState(() => set(v - 1)) : null,
            icon: const Icon(Icons.remove)),
        IconButton(
            onPressed: v < max ? () => setState(() => set(v + 1)) : null,
            icon: const Icon(Icons.add)),
      ]);

  Widget _tablaPronostico(Boleto b) {
    final ps = widget.jornada.partidos;
    return Table(
      columnWidths: const {0: FixedColumnWidth(28), 2: FixedColumnWidth(90)},
      children: [
        for (var i = 0; i < 14; i++)
          TableRow(children: [
            Text('${i + 1}'),
            Text('${ps[i].local} - ${ps[i].visitante}',
                overflow: TextOverflow.ellipsis),
            Row(children: [
              for (final s in signos)
                Container(
                  width: 26,
                  margin: const EdgeInsets.all(1),
                  alignment: Alignment.center,
                  color: (b.tipo == 'Sencilla'
                          ? b.columnas.first[i] == s
                          : b.pronosticos[i].contains(s))
                      ? Colors.green
                      : Colors.grey.shade300,
                  child: Text(s),
                ),
            ]),
          ]),
      ],
    );
  }

  Widget _columnas(Boleto b) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var c = 0; c < b.columnas.length; c++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(children: [
                Text('${c + 1}',
                    style: const TextStyle(fontSize: 10, color: Colors.grey)),
                for (final s in b.columnas[c])
                  Text(s, style: const TextStyle(fontFamily: 'monospace')),
              ]),
            ),
        ]),
      );
}
