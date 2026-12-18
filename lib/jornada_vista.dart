import 'package:flutter/material.dart';
import 'models.dart';

/// Título que lleva la jornada generada en el móvil cuando no hay datos.
const tituloEjemplo = 'Jornada de ejemplo';

/// Lista de partidos de la jornada (pestaña "Jornada").
///
/// No sabe nada de Firebase: recibe si el usuario es administrador y qué hacer
/// al tocar un partido o el título, así se puede probar con tests.
class VistaJornada extends StatelessWidget {
  final Jornada jornada;
  final bool esAdmin;
  final bool publicada;
  final bool cargando;
  final String? error;
  final VoidCallback? onCerrarError;
  final void Function(Partido p)? onEditarPartido;
  final VoidCallback? onEditarTitulo;

  const VistaJornada({
    super.key,
    required this.jornada,
    this.esAdmin = false,
    this.publicada = false,
    this.cargando = false,
    this.error,
    this.onCerrarError,
    this.onEditarPartido,
    this.onEditarTitulo,
  });

  @override
  Widget build(BuildContext context) {
    final j = jornada;
    final esEjemplo = j.titulo == tituloEjemplo;
    return Column(children: [
      if (cargando) const LinearProgressIndicator(),
      if (error != null)
        MaterialBanner(
          content: Text('No se pudo descargar ($error). Usando datos guardados o de ejemplo.'),
          actions: [TextButton(onPressed: onCerrarError, child: const Text('OK'))],
        ),
      if (esAdmin)
        Container(
          key: const Key('franjaAdmin'),
          width: double.infinity,
          color: esEjemplo ? Colors.red.shade100 : Colors.amber.shade100,
          padding: const EdgeInsets.all(8),
          child: Text([
            publicada
                ? 'Modo administrador · jornada publicada. Toca un partido (✏️) para editarlo; '
                    'se publica al guardar.'
                : 'Modo administrador · jornada SIN publicar. Edita los partidos y pulsa ☁️ '
                    'para publicarla.',
            if (esEjemplo)
              'Atención: el título sigue siendo "$tituloEjemplo". Toca el título para cambiarlo.',
          ].join('\n')),
        )
      else if (!j.conPorcentajes)
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Los % de apuestas de esta jornada aún no están disponibles.'),
        ),
      if (j.partidos.any((p) => p.esEstimado))
        const Padding(
          key: Key('leyendaFuentes'),
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              '% LAE: lo apostado en La Quiniela · % estimado: probabilidad según las cuotas '
              'de las casas de apuestas (no es lo apostado).',
              style: TextStyle(fontSize: 11)),
        ),
      ListTile(
        key: const Key('tituloJornada'),
        title: Text(j.titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
        trailing: esAdmin ? const Icon(Icons.edit, size: 18) : null,
        onTap: esAdmin ? onEditarTitulo : null,
      ),
      Expanded(
        child: ListView.builder(
          itemCount: j.partidos.length,
          itemBuilder: (_, i) {
            final p = j.partidos[i];
            return ListTile(
              key: Key('partido$i'),
              dense: true,
              leading: CircleAvatar(
                  radius: 14,
                  child: Text(i == 14 ? 'P15' : '${i + 1}', style: const TextStyle(fontSize: 11))),
              title: Text('${p.local} - ${p.visitante}'),
              subtitle: i == 14
                  ? Text(textoPleno(p))
                  : Row(children: [
                      Expanded(child: BarraPorcentajes(p)),
                      if (p.fuentePct != null || (esAdmin && p.manual)) ...[
                        const SizedBox(width: 6),
                        Text(etiquetaFuente(p, admin: esAdmin),
                            key: Key('fuente$i'), style: const TextStyle(fontSize: 10)),
                      ],
                    ]),
              trailing: esAdmin ? const Icon(Icons.edit, size: 18) : null,
              onTap: esAdmin && onEditarPartido != null ? () => onEditarPartido!(p) : null,
            );
          },
        ),
      ),
    ]);
  }
}

/// "Pleno al 15 · % LAE goles local 0:5 1:47 2:41 M:7 · visitante 0:8 1:43 2:37 M:12".
String textoPleno(Partido p) {
  if (p.plenoL == null || p.plenoV == null) {
    return 'Pleno al 15${p.fuentePct == null ? '' : ' · ${etiquetaFuente(p)}'}';
  }
  String g(List<double> v) => [for (var i = 0; i < 4; i++) '${['0', '1', '2', 'M'][i]}:${v[i].round()}'].join(' ');
  return 'Pleno al 15 · % LAE goles\nlocal ${g(p.plenoL!)} · visitante ${g(p.plenoV!)}';
}

/// "% LAE", "% estimado" y, para el administrador, "· manual".
String etiquetaFuente(Partido p, {bool admin = false}) {
  final f = switch (p.fuentePct) { 'lae' => '% LAE', 'estimado' => '% estimado', _ => '' };
  final m = admin && p.manual ? (f.isEmpty ? 'manual' : ' · manual') : '';
  return '$f$m';
}

class BarraPorcentajes extends StatelessWidget {
  final Partido p;
  const BarraPorcentajes(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    final pr = p.probs;
    Widget seg(String s, Color c) => Expanded(
          flex: (pr[s]! * 1000).round().clamp(1, 1000),
          child: Container(
            height: 18,
            color: c,
            alignment: Alignment.center,
            child: Text('$s ${(pr[s]! * 100).round()}%',
                style: const TextStyle(fontSize: 10, color: Colors.white),
                overflow: TextOverflow.clip),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [seg('1', Colors.green), seg('X', Colors.orange), seg('2', Colors.blue)]),
    );
  }
}

double? leerNumero(String s) => double.tryParse(s.replaceAll('%', '').replaceAll(',', '.').trim());

/// Diálogo para editar un partido. Devuelve true si se guardó (y entonces
/// [p] ya tiene los valores nuevos); false o null si se canceló.
Future<bool> mostrarEditorPartido(BuildContext context, Partido p) async {
  final cl = TextEditingController(text: p.local);
  final cv = TextEditingController(text: p.visitante);
  final c1 = TextEditingController(text: p.p1.toStringAsFixed(1));
  final cx = TextEditingController(text: p.pX.toStringAsFixed(1));
  final c2 = TextEditingController(text: p.p2.toStringAsFixed(1));
  final ci = TextEditingController(text: p.idApi?.toString() ?? '');
  String? aviso;
  var fuente = p.fuentePct ?? 'lae';
  var manual = true; // lo que edita el administrador queda protegido por defecto
  InputDecoration d(String l) => InputDecoration(labelText: l);

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('Editar partido'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const Key('local'), controller: cl, decoration: d('Local')),
            TextField(key: const Key('visitante'), controller: cv, decoration: d('Visitante')),
            for (final (k, c, l) in [('p1', c1, '% al 1'), ('pX', cx, '% a la X'), ('p2', c2, '% al 2')])
              TextField(
                  key: Key(k),
                  controller: c,
                  decoration: d(l),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              key: const Key('fuentePct'),
              segments: const [
                ButtonSegment(value: 'lae', label: Text('% LAE')),
                ButtonSegment(value: 'estimado', label: Text('% estimado')),
              ],
              selected: {fuente},
              onSelectionChanged: (v) => setD(() => fuente = v.first),
            ),
            CheckboxListTile(
              key: const Key('manual'),
              contentPadding: EdgeInsets.zero,
              value: manual,
              onChanged: (v) => setD(() => manual = v ?? true),
              title: const Text('Manual'),
              subtitle: const Text('La actualización automática no cambiará este partido'),
            ),
            TextField(
                key: const Key('idApi'),
                controller: ci,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'ID partido API-Football (opcional)',
                    helperText: 'Solo si "En directo" no lo encuentra solo')),
            if (aviso != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(aviso!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
              key: const Key('guardar'),
              onPressed: () {
                final v = [c1, cx, c2].map((c) => leerNumero(c.text)).toList();
                final String? fallo;
                if (cl.text.trim().isEmpty || cv.text.trim().isEmpty) {
                  fallo = 'Pon el nombre de los dos equipos.';
                } else if (v.any((x) => x == null || x < 0)) {
                  fallo = 'Los porcentajes tienen que ser números de 0 a 100.';
                } else if (ci.text.trim().isNotEmpty && int.tryParse(ci.text.trim()) == null) {
                  fallo = 'El ID de API-Football tiene que ser un número entero.';
                } else {
                  fallo = null;
                }
                if (fallo != null) {
                  setD(() => aviso = fallo);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Guardar')),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  p.local = cl.text.trim();
  p.visitante = cv.text.trim();
  p.p1 = leerNumero(c1.text)!;
  p.pX = leerNumero(cx.text)!;
  p.p2 = leerNumero(c2.text)!;
  final idNuevo = int.tryParse(ci.text.trim());
  if (idNuevo != p.idApi) p.fecha = null; // el Action volverá a poner la fecha del partido nuevo
  p.idApi = idNuevo;
  p.fuentePct = fuente;
  p.manual = manual;
  if (manual) {
    p.origenPct = 'Editado a mano';
  } else {
    p.estimadoT = null; // que el Action lo recalcule en su próxima pasada
  }
  return true;
}

/// Diálogo para cambiar el título de la jornada. Devuelve el título nuevo o null.
Future<String?> mostrarEditorTitulo(BuildContext context, String actual) async {
  final c = TextEditingController(text: actual == tituloEjemplo ? '' : actual);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Título de la jornada'),
      content: TextField(
          key: const Key('titulo'),
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Ej.: Jornada 27 · 21/12/2026')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
            key: const Key('guardarTitulo'),
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Guardar')),
      ],
    ),
  );
  return (r == null || r.isEmpty) ? null : r;
}
