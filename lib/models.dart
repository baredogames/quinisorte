import 'dart:math';

/// Un partido de la jornada con el % de lo apostado a cada signo.
class Partido {
  String local;
  String visitante;
  double p1; // % apostado al 1
  double pX; // % apostado a la X
  double p2; // % apostado al 2
  int? idApi; // fixture_id de API-Football (lo pone el Action o el administrador)

  /// De dónde salen p1/pX/p2: 'lae' (lo apostado en La Quiniela) o 'estimado'
  /// (cuotas de casas de apuestas vía API-Football). null = sin dato de origen.
  String? fuentePct;

  /// Detalle del origen, p. ej. "API-Football · media de 6 casas" o "Importado".
  String? origenPct;

  /// Editado o importado a mano: el Action no cambia sus % (ni su id si ya lo tiene).
  bool manual;

  /// Fecha y hora del partido (ISO 8601), la pone el Action.
  String? fecha;

  /// Solo Pleno al 15: % LAE de goles [0, 1, 2, M] del local y del visitante.
  List<double>? plenoL;
  List<double>? plenoV;

  /// Campos internos del Action (se conservan al publicar desde la app).
  int? estimadoT;
  int? estimadoIntento;

  Partido({
    required this.local,
    required this.visitante,
    this.p1 = 33.3,
    this.pX = 33.3,
    this.p2 = 33.4,
    this.idApi,
    this.fuentePct,
    this.origenPct,
    this.manual = false,
    this.fecha,
    this.estimadoT,
    this.estimadoIntento,
    this.plenoL,
    this.plenoV,
  });

  bool get esLae => fuentePct == 'lae';
  bool get esEstimado => fuentePct == 'estimado';

  /// Probabilidades normalizadas (suman 1) en orden 1, X, 2.
  Map<String, double> get probs {
    final t = p1 + pX + p2;
    if (t <= 0) return {'1': 1 / 3, 'X': 1 / 3, '2': 1 / 3};
    return {'1': p1 / t, 'X': pX / t, '2': p2 / t};
  }

  /// Signos ordenados de más apostado a menos.
  List<String> get signosOrdenados {
    final e = probs.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return e.map((x) => x.key).toList();
  }

  /// Incertidumbre (entropía): alta = partido muy repartido.
  double get incertidumbre =>
      probs.values.where((p) => p > 0).fold(0.0, (s, p) => s - p * log(p));

  Map<String, dynamic> toJson() => {
        'local': local,
        'visitante': visitante,
        'p1': p1,
        'pX': pX,
        'p2': p2,
        if (idApi != null) 'idApi': idApi,
        if (fuentePct != null) 'fuentePct': fuentePct,
        if (origenPct != null) 'origenPct': origenPct,
        if (manual) 'manual': true,
        if (fecha != null) 'fecha': fecha,
        if (estimadoT != null) 'estimadoT': estimadoT,
        if (estimadoIntento != null) 'estimadoIntento': estimadoIntento,
        if (plenoL != null) 'plenoL': plenoL,
        if (plenoV != null) 'plenoV': plenoV,
      };

  factory Partido.fromJson(Map<String, dynamic> j) => Partido(
        local: j['local'] ?? '',
        visitante: j['visitante'] ?? '',
        p1: _num(j['p1']) ?? 33.3,
        pX: _num(j['pX']) ?? 33.3,
        p2: _num(j['p2']) ?? 33.4,
        idApi: _num(j['idApi'])?.toInt(),
        fuentePct: j['fuentePct'] as String?,
        origenPct: j['origenPct'] as String?,
        manual: j['manual'] == true,
        fecha: j['fecha'] as String?,
        estimadoT: _num(j['estimadoT'])?.toInt(),
        estimadoIntento: _num(j['estimadoIntento'])?.toInt(),
        plenoL: _goles(j['plenoL']),
        plenoV: _goles(j['plenoV']),
      );

  static List<double>? _goles(dynamic v) {
    final l = v is List ? v.map(_num).toList() : null;
    return l != null && l.length == 4 && l.every((x) => x != null) ? l.cast<double>() : null;
  }

  static double? _num(dynamic v) =>
      v is num ? v.toDouble() : (v is String ? double.tryParse(v.replaceAll(',', '.')) : null);
}

class Jornada {
  String titulo;
  List<Partido> partidos; // 14 partidos + el 15 (Pleno al 15)
  bool conPorcentajes;

  Jornada({required this.titulo, required this.partidos, this.conPorcentajes = true});

  Map<String, dynamic> toJson() => {
        'titulo': titulo,
        'conPorcentajes': conPorcentajes,
        'partidos': partidos.map((p) => p.toJson()).toList(),
      };

  factory Jornada.fromJson(Map<String, dynamic> j) => Jornada(
        titulo: j['titulo'] ?? 'Jornada',
        conPorcentajes: j['conPorcentajes'] ?? true,
        partidos: _lista(j['partidos'])
            .where((e) => e != null)
            .map((e) => Partido.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  /// Realtime Database devuelve un mapa {"0":…, "1":…} en vez de una lista
  /// si falta algún índice; aquí se aceptan las dos formas.
  static List _lista(dynamic v) {
    if (v is List) return v;
    if (v is Map) {
      final ks = v.keys.map((k) => int.tryParse('$k')).whereType<int>().toList()..sort();
      return [for (final k in ks) v['$k'] ?? v[k]];
    }
    return const [];
  }

  /// Datos de ejemplo para probar sin conexión.
  factory Jornada.demo() {
    final r = Random(7);
    final equipos = [
      'Real Madrid', 'Getafe', 'Barcelona', 'Sevilla', 'Atlético', 'Valencia',
      'Betis', 'Osasuna', 'Villarreal', 'Celta', 'Athletic', 'Mallorca',
      'R. Sociedad', 'Alavés', 'Girona', 'Rayo', 'Espanyol', 'Elche',
      'Levante', 'Oviedo', 'Zaragoza', 'Sporting', 'Racing', 'Deportivo',
      'Málaga', 'Granada', 'Almería', 'Cádiz', 'Huesca', 'Leganés',
    ];
    final ps = <Partido>[];
    for (var i = 0; i < 15; i++) {
      final a = 20 + r.nextInt(55).toDouble();
      final x = 10 + r.nextInt((100 - a - 10).toInt().clamp(1, 60)).toDouble();
      ps.add(Partido(
          local: equipos[i * 2], visitante: equipos[i * 2 + 1], p1: a, pX: x, p2: 100 - a - x));
    }
    return Jornada(titulo: 'Jornada de ejemplo', partidos: ps);
  }
}
