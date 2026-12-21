import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'equipos.dart';
import 'importar.dart';
import 'jornada_vista.dart';
import 'models.dart';

/// Pantalla "Importar jornada" (solo administrador): pegar el texto copiado de la web
/// de Loterías, revisar la vista previa y publicar.
///
/// [esAdmin] y [publicar] se reciben de fuera para poder probarla sin Firebase.
/// Devuelve (Navigator.pop) la jornada publicada.
class ImportarJornadaVista extends StatefulWidget {
  final bool esAdmin;
  final Future<void> Function(Jornada j) publicar;
  const ImportarJornadaVista({super.key, required this.esAdmin, required this.publicar});

  @override
  State<ImportarJornadaVista> createState() => _ImportarJornadaVistaState();
}

class _ImportarJornadaVistaState extends State<ImportarJornadaVista> {
  final texto = TextEditingController();
  final titulo = TextEditingController();
  Importacion? resultado;
  bool publicando = false;
  Equipos? equipos; // para mostrar completos los nombres recortados ("Real Mad...")

  Future<void> _pegar() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text == null || d!.text!.trim().isEmpty) {
      _aviso('El portapapeles está vacío. Copia antes la jornada en la web de Loterías.');
      return;
    }
    texto.text = d.text!;
    await _interpretar();
  }

  Future<void> _interpretar() async {
    try {
      equipos ??= await Equipos.cargar();
    } catch (_) {} // sin tabla se muestran los nombres tal cual
    final r = interpretarJornada(texto.text, equipos: equipos);
    if (!mounted) return;
    setState(() {
      resultado = r;
      if (r.titulo != null || titulo.text.isEmpty) titulo.text = r.titulo ?? '';
    });
  }

  Future<void> _publicar() async {
    final r = resultado!;
    final t = titulo.text.trim();
    if (t.isEmpty) {
      _aviso('Pon un título a la jornada (por ejemplo "Jornada 31").');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Publicar la jornada?'),
        content: Text('Se sustituirá la jornada publicada por "$t" con ${r.partidos.length} partidos.'
            '${r.avisos.isEmpty ? '' : '\n\nHay avisos sin resolver:\n· ${r.avisos.join('\n· ')}'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
              key: const Key('confirmarPublicar'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Publicar')),
        ],
      ),
    );
    if (ok != true) return;
    final j = Jornada(titulo: t, partidos: r.partidos, conPorcentajes: r.conPorcentajes);
    setState(() => publicando = true);
    try {
      await widget.publicar(j);
      if (mounted) Navigator.pop(context, j);
    } catch (e) {
      if (!mounted) return;
      setState(() => publicando = false);
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('No se pudo publicar'),
          content: Text('$e'.replaceFirst('Exception: ', '')),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    }
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    if (!widget.esAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Importar jornada')),
        body:
            const SafeArea(top: false, child: Center(child: Text('Solo el administrador puede importar la jornada.'))),
      );
    }
    final r = resultado;
    return Scaffold(
      appBar: AppBar(title: const Text('Importar jornada')),
      body: SafeArea(
          top: false,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            const Text('1. En la web de Loterías abre "Pronósticos más apostados", selecciona la tabla '
                '(partidos y %) y cópiala.\n2. Pulsa "Pegar" y revisa la vista previa.\n3. Publica.'),
            const SizedBox(height: 8),
            Row(children: [
              FilledButton.icon(
                  key: const Key('pegar'),
                  onPressed: _pegar,
                  icon: const Icon(Icons.content_paste),
                  label: const Text('Pegar')),
              const SizedBox(width: 8),
              OutlinedButton(key: const Key('interpretar'), onPressed: _interpretar, child: const Text('Interpretar')),
            ]),
            const SizedBox(height: 8),
            TextField(
              key: const Key('texto'),
              controller: texto,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Texto copiado…'),
            ),
            if (r != null) ...[
              const SizedBox(height: 16),
              TextField(
                  key: const Key('tituloImportar'),
                  controller: titulo,
                  decoration: const InputDecoration(labelText: 'Título de la jornada')),
              const SizedBox(height: 8),
              for (final a in r.avisos)
                Card(
                  color: Colors.amber.shade100,
                  child: Padding(padding: const EdgeInsets.all(8), child: Text('⚠️ $a')),
                ),
              for (var i = 0; i < r.partidos.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                      radius: 14, child: Text(i == 14 ? 'P15' : '${i + 1}', style: const TextStyle(fontSize: 11))),
                  title: Text('${r.partidos[i].local} - ${r.partidos[i].visitante}'),
                  subtitle: r.partidos[i].fuentePct == 'lae' && i < 14
                      ? Row(children: [
                          Expanded(child: BarraPorcentajes(r.partidos[i])),
                          const SizedBox(width: 6),
                          const Text('% LAE', style: TextStyle(fontSize: 10)),
                        ])
                      : Text(i == 14 ? textoPleno(r.partidos[i]) : 'Sin % → se calculará el % estimado'),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('publicarImportada'),
                onPressed: r.partidos.isEmpty || publicando ? null : _publicar,
                icon: publicando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.cloud_upload),
                label: Text('Publicar ${r.partidos.length} partidos'),
              ),
            ],
          ])),
    );
  }
}
