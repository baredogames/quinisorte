import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

/// Datos de partidos desde API-Football (api-sports.io).
/// La clave se pone en Ajustes de la app.
class FutbolApi {
  static const base = 'https://v3.football.api-sports.io';
  /// 140 LaLiga · 141 Segunda · 143 Copa del Rey · 142 Liga F (Primera femenina)
  /// 2 Champions League · 3 Europa League
  static const ligas = [140, 141, 143, 142, 2, 3];
  static const ligaFemenina = 142;
  static const _kKey = 'apifootball_key';
  static const _kMapa = 'apifootball_mapa_v2';

  /// La clave NO está en el código (el repositorio es público). Se pasa al
  /// compilar desde claves.json, que está en .gitignore:
  ///   flutter build apk --release --dart-define-from-file=claves.json
  /// Ver claves.example.json.
  static const claveIncluida = String.fromEnvironment('APIFOOTBALL_KEY');

  /// La clave de Ajustes (si se rellena) tiene prioridad: útil para pruebas.
  static Future<String> getKey() async {
    final k = (await SharedPreferences.getInstance()).getString(_kKey) ?? '';
    return k.isNotEmpty ? k : claveIncluida;
  }

  static Future<void> setKey(String k) async =>
      (await SharedPreferences.getInstance()).setString(_kKey, k.trim());

  static Future<List<dynamic>> _get(String path, Map<String, String> q) async {
    final key = await getKey();
    if (key.isEmpty) throw Exception('Falta la clave de API-Football (⚙️ Ajustes).');
    final r = await http
        .get(Uri.parse('$base/$path').replace(queryParameters: q), headers: {'x-apisports-key': key})
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('API-Football respondió ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final err = j['errors'];
    if (err is Map && err.isNotEmpty) throw Exception(err.values.join(' '));
    if (err is List && err.isNotEmpty) throw Exception(err.join(' '));
    return (j['response'] as List?) ?? [];
  }

  /// Temporada en curso (la 2026-27 es "2026").
  static int temporada(DateTime d) => d.month >= 7 ? d.year : d.year - 1;

  static String _fecha(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Partidos de todas las [ligas] de -3 a +5 días (1 petición por liga).
  static Future<List<InfoPartido>> partidosSemana() async {
    final hoy = DateTime.now();
    final res = <InfoPartido>[];
    for (final liga in ligas) {
      final l = await _get('fixtures', {
        'league': '$liga',
        'season': '${temporada(hoy)}',
        'from': _fecha(hoy.subtract(const Duration(days: 3))),
        'to': _fecha(hoy.add(const Duration(days: 5))),
        'timezone': 'Europe/Madrid',
      });
      res.addAll(l.map((e) => InfoPartido.fromJson(e)));
    }
    return res;
  }

  /// Detalle completo (eventos + estadísticas) de hasta 20 partidos en 1 petición.
  static Future<List<InfoPartido>> detalles(List<int> ids) async {
    if (ids.isEmpty) return [];
    final l = await _get('fixtures', {'ids': ids.take(20).join('-'), 'timezone': 'Europe/Madrid'});
    return l.map((e) => InfoPartido.fromJson(e)).toList();
  }

  /// Empareja cada partido de la Quiniela con su id de API-Football.
  /// El emparejamiento se guarda 6 h para ahorrar peticiones.
  static Future<List<int?>> emparejar(Jornada j, {bool forzar = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final clave = j.partidos.map((p) => '${p.local}|${p.visitante}|${p.idApi ?? ''}').join(';');
    // Si el administrador puso todos los ids a mano, no hace falta buscar nada
    if (j.partidos.every((p) => p.idApi != null)) return j.partidos.map((p) => p.idApi).toList();
    final guardado = prefs.getString(_kMapa);
    if (!forzar && guardado != null) {
      final m = jsonDecode(guardado);
      final edad = DateTime.now().millisecondsSinceEpoch - (m['t'] as int);
      final ids = (m['ids'] as List).map((e) => e as int?).toList();
      // Si faltó algún partido, se reintenta cada hora en vez de cada 6 h
      final limite = ids.contains(null) ? 3600 * 1000 : 6 * 3600 * 1000;
      if (m['clave'] == clave && edad < limite) return ids;
    }
    final candidatos = await partidosSemana();
    final ids = j.partidos.map((p) {
      if (p.idApi != null) return p.idApi;
      InfoPartido? mejor;
      var mejorPuntos = 0.0;
      final pideFemenino = esFemenino(p.local) || esFemenino(p.visitante);
      for (final c in candidatos) {
        final a = similitud(p.local, c.local), b = similitud(p.visitante, c.visitante);
        if (a < 0.3 || b < 0.3) continue;
        var puntos = a + b;
        // Barcelona - Madrid puede existir en masculino y femenino el mismo fin de semana
        final candFemenino = c.liga == ligaFemenina || esFemenino(c.local);
        if (candFemenino != pideFemenino) puntos -= 1;
        if (puntos > mejorPuntos) {
          mejorPuntos = puntos;
          mejor = c;
        }
      }
      return mejor?.id;
    }).toList();
    await prefs.setString(
        _kMapa, jsonEncode({'clave': clave, 't': DateTime.now().millisecondsSinceEpoch, 'ids': ids}));
    return ids;
  }

  // ---------- Comparación de nombres de equipos ----------
  /// Nombres de la Quiniela que no se parecen al de API-Football.
  /// Clave: nombre de la Quiniela en minúsculas y sin acentos.
  /// Valor: nombre tal como lo devuelve API-Football.
  static const alias = {
    'at madrid': 'Atletico Madrid',
    'atletico': 'Atletico Madrid',
    'athletic': 'Athletic Club',
    'r sociedad': 'Real Sociedad',
    'r madrid': 'Real Madrid',
    'r oviedo': 'Oviedo',
    'r zaragoza': 'Zaragoza',
    'r racing': 'Racing Santander',
    'racing s': 'Racing Santander',
    'dep coruna': 'Deportivo La Coruna',
    'deportivo': 'Deportivo La Coruna',
    'r sporting': 'Sporting Gijon',
    'sporting': 'Sporting Gijon',
    'r valladolid': 'Valladolid',
    'rayo': 'Rayo Vallecano',
    'r vallecano': 'Rayo Vallecano',
  };

  static String _normalizar(String s) {
    const acentos = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c'};
    // "LasPalmas" -> "Las Palmas"
    var t = s.replaceAllMapped(RegExp(r'([a-záéíóúñ])([A-ZÁÉÍÓÚÑ])'), (m) => '${m[1]} ${m[2]}');
    t = t.toLowerCase();
    acentos.forEach((k, v) => t = t.replaceAll(k, v));
    return t.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  static const _abrev = {
    'at': 'atletico', 'atl': 'atletico', 'ath': 'athletic', 'dep': 'deportivo',
    'r': 'real', 'rva': 'rayo', 'sp': 'sporting', 'u': 'union',
  };
  static const _vacias = {
    'real', 'rc', 'rcd', 'cf', 'fc', 'ud', 'cd', 'sd', 'sad', 'club', 'de', 'del', 'la', 'el',
    'balompie', 'futbol', 'cp', 'ad', 'sl', 'las', 'los',
    'w', 'women', 'fem', 'femenino', 'femenina', 'f',
  };

  static bool esFemenino(String s) =>
      RegExp(r'\b(w|women|fem|femenino|femenina|f)\b').hasMatch(_normalizar(s));

  static List<String> _tokens(String s) {
    var t = _normalizar(s);
    final a = alias[t];
    if (a != null) t = _normalizar(a);
    return t
        .split(' ')
        .where((x) => x.isNotEmpty)
        .map((x) => _abrev[x] ?? x)
        .where((x) => !_vacias.contains(x))
        .toList();
  }

  static double similitud(String a, String b) {
    final ta = _tokens(a), tb = _tokens(b);
    if (ta.isEmpty || tb.isEmpty) return 0;
    bool casa(String x, String y) =>
        x == y || (x.length >= 3 && y.length >= 3 && (x.startsWith(y) || y.startsWith(x)));
    final m = ta.where((x) => tb.any((y) => casa(x, y))).length;
    return (m / ta.length + m / tb.length) / 2;
  }
}

class Evento {
  final int minuto;
  final int? extra;
  final bool local;
  final String jugador;
  final String? asistencia;
  final String tipo; // Goal, Card, subst, Var
  final String detalle;

  Evento(this.minuto, this.extra, this.local, this.jugador, this.asistencia, this.tipo, this.detalle);

  String get icono => switch (tipo) {
        'Goal' => detalle == 'Missed Penalty' ? '❌' : '⚽',
        'Card' => detalle.contains('Red') ? '🟥' : '🟨',
        'subst' => '🔁',
        'Var' => '📺',
        _ => '•',
      };

  String get texto {
    final min = extra != null && extra! > 0 ? "$minuto+$extra'" : "$minuto'";
    final nota = switch (detalle) {
      'Penalty' => ' (penalti)',
      'Own Goal' => ' (en propia)',
      'Missed Penalty' => ' (penalti fallado)',
      _ => '',
    };
    if (tipo == 'subst') return '$min Cambio: $jugador ↔ ${asistencia ?? ''}';
    if (tipo == 'Var') return '$min VAR: $detalle';
    final asis = tipo == 'Goal' && asistencia != null ? ' (asist. $asistencia)' : '';
    return '$min $jugador$nota$asis';
  }
}

class Estadistica {
  final String nombre;
  final String local;
  final String visitante;
  Estadistica(this.nombre, this.local, this.visitante);

  static const traduccion = {
    'Ball Possession': 'Posesión',
    'Total Shots': 'Tiros totales',
    'Shots on Goal': 'Tiros a puerta',
    'Shots off Goal': 'Tiros fuera',
    'Blocked Shots': 'Tiros bloqueados',
    'Shots insidebox': 'Tiros dentro del área',
    'Shots outsidebox': 'Tiros fuera del área',
    'Fouls': 'Faltas',
    'Corner Kicks': 'Córners',
    'Offsides': 'Fueras de juego',
    'Yellow Cards': 'Tarjetas amarillas',
    'Red Cards': 'Tarjetas rojas',
    'Goalkeeper Saves': 'Paradas',
    'Total passes': 'Pases',
    'Passes accurate': 'Pases buenos',
    'Passes %': '% de pases',
    'expected_goals': 'Goles esperados (xG)',
    'goals_prevented': 'Goles evitados',
  };

  double _n(String s) => double.tryParse(s.replaceAll('%', '')) ?? 0;
  double get fraccionLocal {
    final a = _n(local), b = _n(visitante);
    return a + b == 0 ? 0.5 : a / (a + b);
  }
}

class InfoPartido {
  final int id;
  final int? liga;
  final DateTime fecha;
  final String estado; // NS, 1H, HT, 2H, FT, ...
  final int? minuto;
  final String local, visitante;
  final String? escudoLocal, escudoVisitante;
  final int? golesLocal, golesVisitante;
  final List<Evento> eventos;
  final List<Estadistica> estadisticas;

  InfoPartido({
    required this.id,
    this.liga,
    required this.fecha,
    required this.estado,
    this.minuto,
    required this.local,
    required this.visitante,
    this.escudoLocal,
    this.escudoVisitante,
    this.golesLocal,
    this.golesVisitante,
    this.eventos = const [],
    this.estadisticas = const [],
  });

  bool get enJuego => const ['1H', 'HT', '2H', 'ET', 'BT', 'P', 'LIVE', 'INT'].contains(estado);
  bool get terminado => const ['FT', 'AET', 'PEN'].contains(estado);
  bool get empezado => enJuego || terminado;

  String get estadoTexto => switch (estado) {
        'NS' || 'TBD' => 'Sin empezar',
        'HT' => 'Descanso',
        'FT' => 'Final',
        'AET' => 'Final (prórroga)',
        'PEN' => 'Final (penaltis)',
        'PST' => 'Aplazado',
        'CANC' => 'Cancelado',
        'SUSP' || 'INT' => 'Interrumpido',
        _ => enJuego ? "${minuto ?? ''}'" : estado,
      };

  /// Signo de la Quiniela según el marcador actual.
  String? get signo {
    if (!empezado || golesLocal == null || golesVisitante == null) return null;
    if (golesLocal! > golesVisitante!) return '1';
    if (golesLocal! < golesVisitante!) return '2';
    return 'X';
  }

  /// Para el Pleno al 15: 0, 1, 2 o M (3 o más).
  String? get pleno {
    if (!empezado || golesLocal == null || golesVisitante == null) return null;
    String g(int n) => n >= 3 ? 'M' : '$n';
    return '${g(golesLocal!)}-${g(golesVisitante!)}';
  }

  factory InfoPartido.fromJson(Map<String, dynamic> j) {
    final f = j['fixture'] as Map<String, dynamic>;
    final teams = j['teams'] as Map<String, dynamic>;
    final idLocal = teams['home']['id'];
    final goals = j['goals'] as Map<String, dynamic>? ?? {};

    final eventos = ((j['events'] as List?) ?? []).map((e) {
      final t = e['time'] ?? {};
      return Evento(
        (t['elapsed'] ?? 0) as int,
        t['extra'] as int?,
        e['team']?['id'] == idLocal,
        (e['player']?['name'] ?? '?').toString(),
        e['assist']?['name']?.toString(),
        (e['type'] ?? '').toString(),
        (e['detail'] ?? '').toString(),
      );
    }).toList();

    final stats = <Estadistica>[];
    final lista = (j['statistics'] as List?) ?? [];
    if (lista.length == 2) {
      final casa = lista.firstWhere((s) => s['team']?['id'] == idLocal, orElse: () => lista[0]);
      final fuera = identical(casa, lista[0]) ? lista[1] : lista[0];
      final mapaFuera = {
        for (final s in (fuera['statistics'] as List)) s['type'].toString(): s['value']
      };
      for (final s in (casa['statistics'] as List)) {
        final tipo = s['type'].toString();
        String v(dynamic x) => x == null ? '0' : x.toString();
        stats.add(Estadistica(
            Estadistica.traduccion[tipo] ?? tipo, v(s['value']), v(mapaFuera[tipo])));
      }
    }

    return InfoPartido(
      id: f['id'] as int,
      liga: (j['league']?['id'] as num?)?.toInt(),
      fecha: DateTime.tryParse(f['date'] ?? '')?.toLocal() ?? DateTime.now(),
      estado: (f['status']?['short'] ?? 'NS').toString(),
      minuto: f['status']?['elapsed'] as int?,
      local: teams['home']['name'].toString(),
      visitante: teams['away']['name'].toString(),
      escudoLocal: teams['home']['logo']?.toString(),
      escudoVisitante: teams['away']['logo']?.toString(),
      golesLocal: goals['home'] as int?,
      golesVisitante: goals['away'] as int?,
      eventos: eventos,
      estadisticas: stats,
    );
  }
}
