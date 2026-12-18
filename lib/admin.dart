import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'models.dart';

/// Único correo que puede cambiar nombres de equipos, % e ids de API-Football.
/// La protección de verdad está en firebase/database.rules.json: aunque alguien
/// modifique la app, Firebase rechaza cualquier escritura que no venga de esta cuenta.
const correoAdmin = 'baredogames@baredogames.com';

bool get esAdmin =>
    FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase() == correoAdmin;

bool get adminVerificado => esAdmin && FirebaseAuth.instance.currentUser!.emailVerified;

/// Jornada publicada por el administrador en Realtime Database (`jornada/actual`).
/// Todos los usuarios la leen; solo el administrador la escribe.
class JornadaRemota {
  static DatabaseReference get _ref => FirebaseDatabase.instance.ref('jornada/actual');

  /// Días que una jornada publicada se considera vigente.
  static const vigenciaDias = 7;

  /// Devuelve la jornada publicada si existe y tiene menos de [vigenciaDias].
  static Future<Jornada?> leer() async {
    final snap = await _ref.get().timeout(const Duration(seconds: 10));
    if (!snap.exists || snap.value == null) return null;
    final m = jsonDecode(jsonEncode(snap.value)) as Map<String, dynamic>;
    final t = (m['actualizado'] as num?)?.toInt() ?? 0;
    final edad = DateTime.now().millisecondsSinceEpoch - t;
    if (edad > vigenciaDias * 24 * 3600 * 1000) return null;
    return Jornada.fromJson(m);
  }

  /// Publica la jornada entera para todos. Lanza excepción si no eres el administrador.
  static Future<void> publicar(Jornada j) => _escribir((r) => r.set({
        ...j.toJson(),
        'actualizado': ServerValue.timestamp,
      }));

  /// Publica solo un partido (y el título), sin pisar lo que el Action haya
  /// escrito en los demás partidos mientras tanto.
  static Future<void> publicarPartido(Jornada j, int indice) => _escribir((r) => r.update({
        'partidos/$indice': j.partidos[indice].toJson(),
        'titulo': j.titulo,
        'conPorcentajes': j.conPorcentajes,
        'actualizado': ServerValue.timestamp,
      }));

  /// Cambia solo el título de la jornada publicada.
  static Future<void> publicarTitulo(String titulo) => _escribir((r) => r.update({
        'titulo': titulo,
        'actualizado': ServerValue.timestamp,
      }));

  static Future<void> _escribir(Future<void> Function(DatabaseReference r) escritura) async {
    final u = FirebaseAuth.instance.currentUser;
    if (!esAdmin) throw Exception('Solo $correoAdmin puede publicar la jornada.');
    await u!.reload();
    if (!FirebaseAuth.instance.currentUser!.emailVerified) {
      await FirebaseAuth.instance.currentUser!.sendEmailVerification();
      throw Exception('Antes tienes que verificar el correo. Te he enviado un enlace a '
          '$correoAdmin: ábrelo, cierra sesión y vuelve a entrar.');
    }
    try {
      await escritura(_ref);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw Exception('Firebase ha rechazado la escritura (permiso denegado). Revisa que las '
            'reglas de Realtime Database publicadas en la consola sean las de '
            'firebase/database.rules.json.');
      }
      rethrow;
    }
  }
}
