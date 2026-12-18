import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

/// Descarga la jornada de La Quiniela y los % de apuestas.
///
/// La URL es configurable desde la app (Ajustes) porque Loterías y Apuestas
/// no publica una API oficial y sus rutas pueden cambiar.
class QuinielaApi {
  static const urlPorDefecto =
      'https://www.loteriasyapuestas.es/servicios/proximosv3?game_id=LAQU&num=1';
  static const _kUrl = 'api_url';
  static const _kJornada = 'jornada_guardada';

  static Future<String> getUrl() async =>
      (await SharedPreferences.getInstance()).getString(_kUrl) ?? urlPorDefecto;

  static Future<void> setUrl(String url) async =>
      (await SharedPreferences.getInstance()).setString(_kUrl, url);

  static Future<void> guardar(Jornada j) async =>
      (await SharedPreferences.getInstance()).setString(_kJornada, jsonEncode(j.toJson()));

  static Future<Jornada?> cargarGuardada() async {
    final s = (await SharedPreferences.getInstance()).getString(_kJornada);
    if (s == null) return null;
    try {
      return Jornada.fromJson(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  /// Baja la jornada de la URL de Ajustes (la jornada publicada por el
  /// administrador se lee en JornadaRemota, ruta `jornada/actual`).
  static Future<Jornada> descargar() async {
    final url = await getUrl();
    final r = await http.get(Uri.parse(url), headers: {
      // La web suele rechazar peticiones sin cabeceras de navegador
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
      'Accept': 'application/json, text/plain, */*',
      'Referer': 'https://www.loteriasyapuestas.es/es/la-quiniela',
    }).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) {
      throw Exception('El servidor respondió ${r.statusCode}');
    }
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    final j = parsear(data);
    await guardar(j);
    return j;
  }

  /// Parser tolerante: busca en el JSON una lista de partidos con
  /// local/visitante y, si los hay, campos de porcentaje para 1, X y 2.
  static Jornada parsear(dynamic data) {
    final lista = _buscarListaPartidos(data);
    if (lista == null || lista.isEmpty) {
      throw Exception('No encontré partidos en la respuesta. Revisa la URL en Ajustes.');
    }
    var conPct = false;
    final partidos = <Partido>[];
    for (final m in lista) {
      final p = Partido(
        local: _nombre(m, ['local', 'equipo1', 'casa']),
        visitante: _nombre(m, ['visitante', 'equipo2', 'fuera']),
      );
      final pct = _porcentajes(m);
      if (pct != null) {
        conPct = true;
        p.p1 = pct[0];
        p.pX = pct[1];
        p.p2 = pct[2];
      }
      partidos.add(p);
    }
    String titulo = 'Próxima jornada';
    if (data is List && data.isNotEmpty && data.first is Map) {
      final m = data.first as Map;
      final jor = m['jornada'] ?? m['numero_jornada'];
      final fecha = m['fecha'] ?? m['fecha_sorteo'];
      titulo = [if (jor != null) 'Jornada $jor', if (fecha != null) '$fecha']
          .join(' · ')
          .ifEmpty('Próxima jornada');
    }
    return Jornada(titulo: titulo, partidos: partidos, conPorcentajes: conPct);
  }

  static List<Map>? _buscarListaPartidos(dynamic d) {
    if (d is List && d.isNotEmpty && d.every((e) => e is Map)) {
      final ok = d.cast<Map>().every((m) {
        final k = m.keys.map((e) => e.toString().toLowerCase()).join(' ');
        return k.contains('local') && k.contains('visitante');
      });
      if (ok) return d.cast<Map>();
    }
    if (d is Map) {
      for (final v in d.values) {
        final r = _buscarListaPartidos(v);
        if (r != null) return r;
      }
    } else if (d is List) {
      for (final v in d) {
        final r = _buscarListaPartidos(v);
        if (r != null) return r;
      }
    }
    return null;
  }

  static String _nombre(Map m, List<String> claves) {
    for (final e in m.entries) {
      final k = e.key.toString().toLowerCase();
      if (claves.any(k.contains)) {
        final v = e.value;
        if (v is String) return v.trim();
        if (v is Map) return (v['nombre'] ?? v['name'] ?? v.values.first).toString().trim();
      }
    }
    return '?';
  }

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll('%', '').replaceAll(',', '.').trim());
    return null;
  }

  static List<double>? _porcentajes(Map m) {
    double? a, x, b;
    void mirar(Map mm) {
      for (final e in mm.entries) {
        final k = e.key.toString().toLowerCase();
        if (e.value is Map) {
          mirar(e.value as Map);
          continue;
        }
        if (!(k.contains('porc') || k.contains('pct') || k.contains('percent') || k.contains('apuesta'))) {
          continue;
        }
        final v = _num(e.value);
        if (v == null) continue;
        if (k.endsWith('1')) a = v;
        if (k.endsWith('x')) x = v;
        if (k.endsWith('2')) b = v;
      }
    }

    mirar(m);
    if (a == null || x == null || b == null) return null;
    return [a!, x!, b!];
  }
}

extension on String {
  String ifEmpty(String alt) => isEmpty ? alt : this;
}
