// lib/screens/resultados_screen.dart
//
// Pantalla de ejemplo que muestra los resultados y se refresca
// sola cada 3 minutos. Adáptala a tu diseño de quiniSorte.

import 'dart:async';
import 'package:flutter/material.dart';
import '../services/resultados_service.dart';

class ResultadosScreen extends StatefulWidget {
  const ResultadosScreen({super.key});

  @override
  State<ResultadosScreen> createState() => _ResultadosScreenState();
}

class _ResultadosScreenState extends State<ResultadosScreen> {
  JornadaResultados? _jornada;
  String? _error;
  bool _cargando = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cargar();
    _timer = Timer.periodic(const Duration(minutes: 3), (_) => _cargar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final j = await ResultadosService.cargarUltimaJornada();
      if (!mounted) return;
      setState(() {
        _jornada = j;
        _error = null;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudieron cargar los resultados: $e';
        _cargando = false;
      });
    }
  }

  Color _colorSigno(String? s) {
    switch (s) {
      case '1':
        return Colors.green;
      case 'X':
        return Colors.orange;
      case '2':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _jornada == null) {
      return Center(child: Text(_error!));
    }
    if (_jornada == null) {
      return const Center(child: Text('No hay jornadas recientes'));
    }

    final j = _jornada!;
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Resultados · ${j.partidosJugados}/${j.partidos.length} jugados',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          ...j.partidos.map((p) => ListTile(
                leading: CircleAvatar(child: Text('${p.posicion}')),
                title: Text('${p.local} - ${p.visitante}'),
                subtitle: Text(p.marcador ?? 'Pendiente'),
                trailing: CircleAvatar(
                  backgroundColor: _colorSigno(p.signo),
                  child: Text(
                    p.signo ?? '-',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              )),
        ],
      ),
    );
  }
}
