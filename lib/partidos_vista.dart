import 'dart:async';
import 'package:flutter/material.dart';
import 'chat_vista.dart';
import 'futbol_api.dart';
import 'models.dart';

/// Pestaña "En directo": marcador de los 15 partidos de la Quiniela.
class PartidosVista extends StatefulWidget {
  final Jornada jornada;
  const PartidosVista({super.key, required this.jornada});
  @override
  State<PartidosVista> createState() => _PartidosVistaState();
}

class _PartidosVistaState extends State<PartidosVista> {
  List<int?> ids = [];
  Map<int, InfoPartido> info = {};
  String? error;
  bool cargando = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _cargar({bool forzar = false}) async {
    if (cargando) return;
    setState(() {
      cargando = true;
      error = null;
    });
    try {
      ids = await FutbolApi.emparejar(widget.jornada, forzar: forzar);
      final lista = await FutbolApi.detalles(ids.whereType<int>().toList());
      info = {for (final p in lista) p.id: p};
    } catch (e) {
      error = '$e'.replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    setState(() => cargando = false);
    // Si hay partidos en juego, se actualiza cada 60 s
    timer?.cancel();
    if (info.values.any((p) => p.enJuego)) {
      timer = Timer(const Duration(seconds: 60), _cargar);
    }
  }

  String _sala(int i) {
    final id = i < ids.length ? ids[i] : null;
    if (id != null) return 'f$id';
    final p = widget.jornada.partidos[i];
    return 'q_${p.local}_${p.visitante}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  }

  @override
  Widget build(BuildContext context) {
    final ps = widget.jornada.partidos;
    final aciertos = <String>[];
    return RefreshIndicator(
      onRefresh: () => _cargar(forzar: true),
      child: ListView(children: [
        if (cargando) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('$error\nPuedes seguir usando el chat de cada partido.',
                style: const TextStyle(color: Colors.red)),
          ),
        for (var i = 0; i < ps.length; i++)
          () {
            final id = i < ids.length ? ids[i] : null;
            final d = id == null ? null : info[id];
            final s = i == 14 ? d?.pleno : d?.signo;
            if (s != null) aciertos.add(s);
            return ListTile(
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: d?.enJuego == true ? Colors.red : null,
                child: Text(i == 14 ? 'P15' : '${i + 1}', style: const TextStyle(fontSize: 11)),
              ),
              title: Text('${ps[i].local} - ${ps[i].visitante}'),
              subtitle: Text(d == null
                  ? (id == null ? 'Sin datos del partido' : '')
                  : d.empezado
                      ? d.estadoTexto
                      : '${d.fecha.day}/${d.fecha.month} ${d.fecha.hour}:${d.fecha.minute.toString().padLeft(2, '0')}'),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (d != null && d.empezado)
                  Text('${d.golesLocal} - ${d.golesVisitante}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                if (s != null) Text(i == 14 ? s : 'Signo $s', style: const TextStyle(fontSize: 11)),
              ]),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => DetallePartido(partido: ps[i], id: id, salaId: _sala(i))),
              ),
            );
          }(),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Columna real hasta ahora: ${aciertos.join(' ')}',
              style: const TextStyle(fontFamily: 'monospace')),
        ),
      ]),
    );
  }
}

/// Detalle: resumen (goles, tarjetas…), estadísticas y chat.
class DetallePartido extends StatefulWidget {
  final Partido partido;
  final int? id;
  final String salaId;
  const DetallePartido({super.key, required this.partido, required this.id, required this.salaId});
  @override
  State<DetallePartido> createState() => _DetallePartidoState();
}

class _DetallePartidoState extends State<DetallePartido> {
  InfoPartido? d;
  String? error;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    if (widget.id == null) return;
    try {
      final l = await FutbolApi.detalles([widget.id!]);
      if (l.isNotEmpty) d = l.first;
    } catch (e) {
      error = '$e'.replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    setState(() {});
    timer?.cancel();
    if (d?.enJuego == true) timer = Timer(const Duration(seconds: 45), _cargar);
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
        body: TabBarView(children: [
          _resumen(),
          _estadisticas(),
          ChatPartido(salaId: widget.salaId),
        ]),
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
        Expanded(
            child: Column(children: [_escudo(x.escudoVisitante), Text(x.visitante, textAlign: TextAlign.center)])),
      ]),
    );
  }

  Widget _sinDatos() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error ?? (widget.id == null ? 'No hay datos de este partido.' : 'Cargando…'),
              textAlign: TextAlign.center),
        ),
      );

  Widget _resumen() {
    if (d == null) return _sinDatos();
    final ev = d!.eventos;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(children: [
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
      ]),
    );
  }

  Widget _estadisticas() {
    if (d == null) return _sinDatos();
    final st = d!.estadisticas;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(padding: const EdgeInsets.all(12), children: [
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
      ]),
    );
  }
}
