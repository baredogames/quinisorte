import 'dart:convert';
import 'package:firebase_database/firebase_database.dart';

/// Datos de los partidos en directo.
///
/// La app ya NO consulta API-Football ni lleva su clave: un GitHub Action
/// (.github/scripts/directo.py) los descarga y los escribe en Realtime Database,
/// en `directo/{fixture_id}`, con el mismo formato que devuelve API-Football.
class Directo {
  /// Escucha un partido en tiempo real. Emite null mientras no haya datos.
  static Stream<InfoPartido?> escuchar(int id) =>
      FirebaseDatabase.instance.ref('directo/$id').onValue.map((e) => desdeFirebase(e.snapshot.value));

  /// Convierte lo leído de Firebase (mapas sin tipo) en un InfoPartido.
  static InfoPartido? desdeFirebase(Object? valor) {
    if (valor is! Map) return null;
    try {
      return InfoPartido.fromJson(jsonDecode(jsonEncode(valor)) as Map<String, dynamic>);
    } catch (_) {
      return null; // datos incompletos: mejor no mostrar nada que dar error
    }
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
