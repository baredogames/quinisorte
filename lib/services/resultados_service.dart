// lib/services/resultados_service.dart
//
// Descarga los resultados de La Quiniela desde Loterías y Apuestas
// (servicio buscadorSorteos) y los devuelve ya limpios.
//
// Requiere en pubspec.yaml:
//   dependencies:
//     http: ^1.2.0

import 'dart:convert';
import 'package:http/http.dart' as http;

/// Un partido de la jornada con su resultado (si ya se ha jugado).
class PartidoResultado {
  final int posicion;     // 1..15
  final String local;
  final String visitante;
  final String? signo;    // "1", "X", "2" (pleno: "0","1","2","M") o null
  final String? marcador; // "2 - 1" o null si no se ha jugado
  final DateTime? fecha;  // fecha y hora del partido

  PartidoResultado({
    required this.posicion,
    required this.local,
    required this.visitante,
    this.signo,
    this.marcador,
    this.fecha,
  });

  bool get jugado => signo != null && signo!.isNotEmpty;

  factory PartidoResultado.fromJson(Map<String, dynamic> j) {
    return PartidoResultado(
      posicion: j['posicion'] is int
          ? j['posicion']
          : int.tryParse('${j['posicion']}') ?? 0,
      local: _limpiarNombre(j['local']),
      visitante: _limpiarNombre(j['visitante']),
      signo: j['signo']?.toString(),
      marcador: j['marcador']?.toString(),
      fecha: DateTime.tryParse('${j['fecha_completa'] ?? ''}'),
    );
  }

  static String _limpiarNombre(dynamic nombre) =>
      (nombre ?? '').toString().replaceAll('(m)', '').trim();
}

/// Una jornada (sorteo) con sus 15 partidos.
class JornadaResultados {
  final String idSorteo;
  final DateTime fechaSorteo;
  final List<PartidoResultado> partidos;

  JornadaResultados({
    required this.idSorteo,
    required this.fechaSorteo,
    required this.partidos,
  });

  int get partidosJugados => partidos.where((p) => p.jugado).length;
}

class ResultadosService {
  static const _base =
      'https://www.loteriasyapuestas.es/servicios/buscadorSorteos';

  /// Construye la URL con las fechas de los últimos [dias] días hasta hoy.
  static Uri construirUrl({int dias = 7}) {
    final hoy = DateTime.now();
    final desde = hoy.subtract(Duration(days: dias));
    return Uri.parse(_base).replace(queryParameters: {
      'game_id': 'LAQU',
      'celebrados': 'true',
      'fechaInicioInclusiva': _aaaammdd(desde),
      'fechaFinInclusiva': _aaaammdd(hoy),
    });
  }

  /// Devuelve la jornada más reciente, o null si no hay ninguna.
  /// Lanza una excepción si falla la red o el servidor.
  static Future<JornadaResultados?> cargarUltimaJornada({int dias = 7}) async {
    final res = await http
        .get(construirUrl(dias: dias), headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Loterías respondió ${res.statusCode}');
    }

    final datos = jsonDecode(utf8.decode(res.bodyBytes));
    if (datos is! List || datos.isEmpty) return null;

    // Ordenar por fecha de sorteo, la más reciente primero
    datos.sort((a, b) =>
        '${b['fecha_sorteo']}'.compareTo('${a['fecha_sorteo']}'));
    final s = datos.first as Map<String, dynamic>;

    final partidos = ((s['partidos'] ?? []) as List)
        .map((p) => PartidoResultado.fromJson(p as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.posicion.compareTo(b.posicion));

    return JornadaResultados(
      idSorteo: '${s['id_sorteo']}',
      fechaSorteo:
          DateTime.tryParse('${s['fecha_sorteo']}') ?? DateTime.now(),
      partidos: partidos,
    );
  }

  static String _aaaammdd(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
}
