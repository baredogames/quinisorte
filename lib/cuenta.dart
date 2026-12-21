import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';

/// Registro / inicio de sesión. Solo hace falta para chatear.
class CuentaVista extends StatefulWidget {
  const CuentaVista({super.key});
  @override
  State<CuentaVista> createState() => _CuentaVistaState();
}

class _CuentaVistaState extends State<CuentaVista> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final nick = TextEditingController();
  bool registro = false, ocupado = false;
  String? error;

  String _traducir(FirebaseAuthException e) => switch (e.code) {
        'email-already-in-use' => 'Ese correo ya está registrado.',
        'invalid-email' => 'Correo no válido.',
        'weak-password' => 'La contraseña debe tener al menos 6 caracteres.',
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Correo o contraseña incorrectos.',
        'requires-recent-login' => 'Por seguridad, vuelve a iniciar sesión y repite la acción.',
        _ => e.message ?? e.code,
      };

  Future<void> _enviar() async {
    setState(() {
      ocupado = true;
      error = null;
    });
    try {
      final auth = FirebaseAuth.instance;
      if (registro) {
        final n = nick.text.trim();
        if (n.length < 3 || n.length > 20) throw Exception('El apodo debe tener entre 3 y 20 caracteres.');
        final c = await auth.createUserWithEmailAndPassword(email: email.text.trim(), password: pass.text);
        await c.user!.updateDisplayName(n);
        await FirebaseDatabase.instance.ref('usuarios/${c.user!.uid}').set({'nombre': n});
      } else {
        await auth.signInWithEmailAndPassword(email: email.text.trim(), password: pass.text);
      }
      if (mounted) Navigator.pop(context, true);
    } on FirebaseAuthException catch (e) {
      error = _traducir(e);
    } catch (e) {
      error = '$e'.replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => ocupado = false);
  }

  Future<void> _olvido() async {
    if (email.text.trim().isEmpty) {
      setState(() => error = 'Escribe tu correo primero.');
      return;
    }
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Te hemos enviado un correo para cambiar la contraseña.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(registro ? 'Crear cuenta' : 'Iniciar sesión')),
        body: SafeArea(
            top: false,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              const Text('La cuenta solo es necesaria para chatear en los partidos. '
                  'El resto de la app funciona sin registro.'),
              const SizedBox(height: 16),
              if (registro)
                TextField(controller: nick, decoration: const InputDecoration(labelText: 'Apodo (visible en el chat)')),
              TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo')),
              TextField(
                  controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña')),
              if (error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!, style: const TextStyle(color: Colors.red))),
              const SizedBox(height: 20),
              FilledButton(onPressed: ocupado ? null : _enviar, child: Text(registro ? 'Registrarme' : 'Entrar')),
              TextButton(
                onPressed: () => setState(() => registro = !registro),
                child: Text(registro ? 'Ya tengo cuenta' : 'No tengo cuenta: registrarme'),
              ),
              if (!registro) TextButton(onPressed: _olvido, child: const Text('He olvidado la contraseña')),
              if (registro)
                const Text(
                    'Al registrarte aceptas no publicar insultos, spam ni contenido ilegal. '
                    'Los mensajes se pueden denunciar y los usuarios bloquear.',
                    style: TextStyle(fontSize: 12, color: Colors.grey)),
            ])),
      );
}

/// Opciones de la cuenta (cerrar sesión y eliminar cuenta, obligatorio en Play Store).
Future<void> mostrarOpcionesCuenta(BuildContext context) async {
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const CuentaVista()));
    return;
  }
  await showModalBottomSheet(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
            leading: const Icon(Icons.person),
            title: Text(u.displayName ?? 'Sin apodo'),
            subtitle: Text(u.email ?? '')),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Cerrar sesión'),
          onTap: () async {
            await FirebaseAuth.instance.signOut();
            if (ctx.mounted) Navigator.pop(ctx);
          },
        ),
        ListTile(
          leading: const Icon(Icons.delete_forever, color: Colors.red),
          title: const Text('Eliminar mi cuenta', style: TextStyle(color: Colors.red)),
          onTap: () async {
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (d) => AlertDialog(
                title: const Text('¿Eliminar la cuenta?'),
                content: const Text('Se borrará tu cuenta y tu apodo. No se puede deshacer.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar')),
                ],
              ),
            );
            if (ok != true) return;
            try {
              await FirebaseDatabase.instance.ref('usuarios/${u.uid}').remove();
              await u.delete();
              if (ctx.mounted) Navigator.pop(ctx);
            } on FirebaseAuthException catch (e) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                    content: Text(e.code == 'requires-recent-login'
                        ? 'Cierra sesión, vuelve a entrar y repite para eliminarla.'
                        : '${e.message}')));
              }
            }
          },
        ),
      ]),
    ),
  );
}
