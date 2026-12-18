import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cuenta.dart';

/// Chat de un partido. Leer es libre; escribir requiere cuenta.
class ChatPartido extends StatefulWidget {
  final String salaId;
  const ChatPartido({super.key, required this.salaId});
  @override
  State<ChatPartido> createState() => _ChatPartidoState();
}

class _ChatPartidoState extends State<ChatPartido> {
  final texto = TextEditingController();
  Set<String> bloqueados = {};

  DatabaseReference get _ref => FirebaseDatabase.instance.ref('chats/${widget.salaId}/mensajes');

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) =>
        setState(() => bloqueados = (p.getStringList('bloqueados') ?? []).toSet()));
  }

  Future<void> _enviar() async {
    final u = FirebaseAuth.instance.currentUser;
    final t = texto.text.trim();
    if (u == null || t.isEmpty) return;
    texto.clear();
    await _ref.push().set({
      'uid': u.uid,
      'nombre': u.displayName ?? 'Anónimo',
      'texto': t.length > 500 ? t.substring(0, 500) : t,
      't': ServerValue.timestamp,
    });
  }

  Future<void> _opciones(String id, Map m) async {
    final yo = FirebaseAuth.instance.currentUser?.uid;
    final mio = m['uid'] == yo;
    final accion = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (mio)
            ListTile(
                leading: const Icon(Icons.delete),
                title: const Text('Borrar mi mensaje'),
                onTap: () => Navigator.pop(c, 'borrar')),
          if (!mio && yo != null)
            ListTile(
                leading: const Icon(Icons.flag),
                title: const Text('Denunciar mensaje'),
                onTap: () => Navigator.pop(c, 'denunciar')),
          if (!mio)
            ListTile(
                leading: const Icon(Icons.block),
                title: Text('Bloquear a ${m['nombre']}'),
                onTap: () => Navigator.pop(c, 'bloquear')),
        ]),
      ),
    );
    if (accion == 'borrar') await _ref.child(id).remove();
    if (accion == 'denunciar') {
      await FirebaseDatabase.instance.ref('reportes').push().set({
        'sala': widget.salaId,
        'mensaje': id,
        'autor': m['uid'],
        'texto': m['texto'],
        'denuncia': yo,
        't': ServerValue.timestamp,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Denuncia enviada. Gracias.')));
      }
    }
    if (accion == 'bloquear') {
      setState(() => bloqueados.add(m['uid'].toString()));
      (await SharedPreferences.getInstance()).setStringList('bloqueados', bloqueados.toList());
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: StreamBuilder<DatabaseEvent>(
            stream: _ref.orderByChild('t').limitToLast(150).onValue,
            builder: (_, snap) {
              if (snap.hasError) return Center(child: Text('Error del chat: ${snap.error}'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final v = snap.data!.snapshot.value;
              final lista = <MapEntry<String, Map>>[];
              if (v is Map) {
                v.forEach((k, m) {
                  if (m is Map && !bloqueados.contains(m['uid'])) lista.add(MapEntry(k.toString(), m));
                });
              }
              lista.sort((a, b) => ((b.value['t'] ?? 0) as num).compareTo((a.value['t'] ?? 0) as num));
              if (lista.isEmpty) return const Center(child: Text('Nadie ha escrito todavía. ¡Empieza tú!'));
              final yo = FirebaseAuth.instance.currentUser?.uid;
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(8),
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final e = lista[i];
                  final mio = e.value['uid'] == yo;
                  final t = DateTime.fromMillisecondsSinceEpoch(((e.value['t'] ?? 0) as num).toInt());
                  return Align(
                    alignment: mio ? Alignment.centerRight : Alignment.centerLeft,
                    child: GestureDetector(
                      onLongPress: () => _opciones(e.key, e.value),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.all(10),
                        constraints: const BoxConstraints(maxWidth: 290),
                        decoration: BoxDecoration(
                          color: mio ? Colors.green.shade100 : Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${e.value['nombre']} · ${t.hour}:${t.minute.toString().padLeft(2, '0')}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          Text('${e.value['texto']}'),
                        ]),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (_, snap) => snap.data == null
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.login),
                    label: const Text('Regístrate o entra para chatear'),
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const CuentaVista())),
                  ),
                )
              : SafeArea(
                  child: Row(children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: TextField(
                          controller: texto,
                          maxLength: 500,
                          decoration: const InputDecoration(hintText: 'Escribe un mensaje…', counterText: ''),
                          onSubmitted: (_) => _enviar(),
                        ),
                      ),
                    ),
                    IconButton(icon: const Icon(Icons.send), onPressed: _enviar),
                  ]),
                ),
        ),
      ]);
}
