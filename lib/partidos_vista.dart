import 'dart:async';
import 'package:flutter/material.dart';
import 'chat_vista.dart';
import 'futbol_api.dart';
import 'models.dart';

/// Fuente de los datos en directo (en la app, Firebase; en los tests, una falsa).
typedef EscucharPartido = Stream<InfoPartido?> Function(int id);

/// "sáb 19/12 14:00"
String fechaCorta(DateTime f) {
  const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
  return '${dias[f.weekday - 1]} ${f.day}/${f.month} ${f.hour}:${f.minute.toString().padLeft(2, '0')}';
}

/// Pestaña "En directo": marcador de los 15 partidos de la Quiniela, en tiempo real.
class PartidosVista extends StatefulWidget {
  final Jornada jornada;
  final EscucharPartido escuchar;
  const PartidosVista({super.key, required this.jornada, this.escuchar = Directo.escuchar});
  @override
  State<PartidosVista> createState() => _PartidosVistaState();
}

class _PartidosVistaState extends State<PartidosVista> {
  final info = <int, InfoPartido>{};
  final _subs = <StreamSubscription>[];
  String? error;

  List<int?> get ids => widget.jornada.partidos.map((p) => p.idApi).toList();

  @override
  void initState() {
    super.initState();
    _suscribir();
  }

  @override
  void didUpdateWidget(PartidosVista old) {
    super.didUpdateWidget(old);
    if (old.jornada != widget.jornada) _suscribir();
  }

  void _suscribir() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    info.clear();
    for (final id in ids.whereType<int>().toSet()) {
      _subs.add(widget.escuchar(id).listen((d) {
        if (!mounted) return;
        setState(() => d == null ? info.remove(id) : info[id] = d);
      }, onError: (e) {
        if (mounted) setState(() => error = 'No se pudo leer el directo ($e).');
      }));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  String _sala(int i) {
    final id = ids[i];
    if (id != null) return 'f$id';
    final p = widget.jornada.partidos[i];
    return 'q_${p.local}_${p.visitante}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  }

  String _subtitulo(Partido p, InfoPartido? d) {
    if (d != null && d.empezado) return d.estadoTexto;
    if (d != null && d.estado != 'NS' && d.estado != 'TBD') return d.estadoTexto; // aplazado, cancelado…
    final f = d?.fecha ?? (p.fecha == null ? null : DateTime.tryParse(p.fecha!)?.toLocal());
    if (f != null) return fechaCorta(f);
    return p.idApi == null ? 'Sin datos del partido' : '';
  }

  @override
  Widget build(BuildContext context) {
    final ps = widget.jornada.partidos;
    final aciertos = <String>[];
    final nadaEnJuego = !info.values.any((d) => d.enJuego);
    return ListView(children: [
      if (nadaEnJuego && error == null)
        const Padding(
          key: Key('sinDirecto'),
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(children: [
            Icon(Icons.sports_soccer, size: 20, color: Colors.grey),
            SizedBox(width: 8),
            Expanded(child: Text('No hay partidos en juego ahora mismo', style: TextStyle(color: Colors.grey))),
          ]),
        ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.all(12),
          child:
              Text('$error\nPuedes seguir usando el chat de cada partido.', style: const TextStyle(color: Colors.red)),
        ),
      for (var i = 0; i < ps.length; i++)
        () {
          final id = ids[i];
          final d = id == null ? null : info[id];
          final s = i == 14 ? d?.pleno : d?.signo;
          if (s != null) aciertos.add(s);
          return ListTile(
            key: Key('directo$i'),
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: d?.enJuego == true ? Colors.red : null,
              child: Text(i == 14 ? 'P15' : '${i + 1}', style: const TextStyle(fontSize: 11)),
            ),
            title: Text('${ps[i].local} - ${ps[i].visitante}'),
            subtitle: Text(_subtitulo(ps[i], d)),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (d != null && d.empezado)
                Text('${d.golesLocal} - ${d.golesVisitante}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              if (s != null) Text(i == 14 ? s : 'Signo $s', style: const TextStyle(fontSize: 11)),
            ]),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => DetallePartido(partido: ps[i], id: id, salaId: _sala(i), escuchar: widget.escuchar)),
            ),
          );
        }(),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('Columna real hasta ahora: ${aciertos.join(' ')}',
            key: const Key('columnaReal'), style: const TextStyle(fontFamily: 'monospace')),
      ),
    ]);
  }
}

/// Detalle: resumen (goles, tarjetas…), estadísticas y chat.
class DetallePartido extends StatefulWidget {
  final Partido partido;
  final int? id;
  final String salaId;
  final EscucharPartido escuchar;
  const DetallePartido(
      {super.key, required this.partido, required this.id, required this.salaId, this.escuchar = Directo.escuchar});
  @override
  State<DetallePartido> createState() => _DetallePartidoState();
}

class _DetallePartidoState extends State<DetallePartido> {
  InfoPartido? d;
  String? error;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    if (widget.id != null) {
      _sub = widget.escuchar(widget.id!).listen((x) {
        if (mounted) setState(() => d = x);
      }, onError: (e) {
        if (mounted) setState(() => error = 'No se pudo leer el directo ($e).');
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Widget _escudo(String? url) => url == null
      ? const SizedBox(width: 40)
      : Image.network(url, width: 40, height: 40, errorBuilder: (_, __, ___) => const SizedBox(width: 40));

  @override
  Widget build(BuildContext context) {
    final p = widget.partido;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${p.local} - ${p.visitante}', style: const TextStyle(fontSize: 16)),
          bottom: const TabBar(tabs: [Tab(text: 'Resumen'), Tab(text: 'Estadísticas'), Tab(text: 'Chat')]),
        ),
        // Sin barra de pestañas abajo: el SafeArea deja libre la barra de gestos
        // (el botón de entrar y la caja de escribir del chat quedan por encima).
        body: SafeArea(
          top: false,
          child: TabBarView(children: [
            _resumen(),
            _estadisticas(),
            ChatPartido(salaId: widget.salaId),
          ]),
        ),
      ),
    );
  }

  Widget _marcador() {
    final x = d!;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        Expanded(child: Column(children: [_escudo(x.escudoLocal), Text(x.local, textAlign: TextAlign.center)])),
        Column(children: [
          Text(x.empezado ? '${x.golesLocal} - ${x.golesVisitante}' : 'vs',
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
          Text(x.estadoTexto, style: TextStyle(color: x.enJuego ? Colors.red : Colors.grey)),
        ]),
        Expanded(child: Column(children: [_escudo(x.escudoVisitante), Text(x.visitante, textAlign: TextAlign.center)])),
      ]),
    );
  }

  Widget _sinDatos() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              error ??
                  (widget.id == null
                      ? 'No hay datos de este partido.'
                      : 'Los datos aparecen unos minutos antes de empezar el partido.'),
              textAlign: TextAlign.center),
        ),
      );

  Widget _resumen() {
    if (d == null) return _sinDatos();
    final ev = d!.eventos;
    return ListView(children: [
      _marcador(),
      const Divider(),
      if (ev.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Sin incidencias todavía.')),
      for (final e in ev)
        ListTile(
          dense: true,
          leading: e.local ? Text(e.icono, style: const TextStyle(fontSize: 20)) : null,
          trailing: e.local ? null : Text(e.icono, style: const TextStyle(fontSize: 20)),
          title: Text(e.texto, textAlign: e.local ? TextAlign.left : TextAlign.right),
        ),
    ]);
  }

  Widget _estadisticas() {
    if (d == null) return _sinDatos();
    final st = d!.estadisticas;
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (st.isEmpty) const Text('Las estadísticas aparecen cuando empieza el partido.'),
      for (final s in st)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            Row(children: [
              Text(s.local, style: const TextStyle(fontWeight: FontWeight.bold)),
              Expanded(child: Text(s.nombre, textAlign: TextAlign.center)),
              Text(s.visitante, style: const TextStyle(fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: s.fraccionLocal,
                minHeight: 6,
                color: Colors.green,
                backgroundColor: Colors.blue.shade300,
              ),
            ),
          ]),
        ),
    ]);
  }
}
