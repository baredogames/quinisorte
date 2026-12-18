import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// Tabla de equipos (datos/equipos.json, la misma que usa el Action) para mostrar
/// nombres completos aunque la web de Loterías los dé recortados ("Real Mad...").
class Equipos {
  final Map<String, int> _alias = {};
  final Map<int, String> _nombre = {};
  final Set<int> _filiales = {};

  Equipos.desdeJson(String texto) {
    final d = jsonDecode(texto) as Map<String, dynamic>;
    for (final e in (d['equipos'] as List).cast<Map<String, dynamic>>()) {
      final id = e['id'] as int;
      _nombre[id] = e['nombre'] as String;
      if (e['filial'] == true) _filiales.add(id);
      for (final a in [e['nombre'], e['api'], ...(e['alias'] as List)]) {
        _alias[normalizar(a as String)] = id;
      }
    }
  }

  static Equipos? _cache;
  static Future<Equipos> cargar() async =>
      _cache ??= Equipos.desdeJson(await rootBundle.loadString('datos/equipos.json'));

  /// Nombre para mostrar: el de la tabla si el texto encaja con un solo equipo
  /// (exacto o recortado); si no, el texto limpio de "(M)" y "...".
  String nombre(String texto) {
    final n = normalizar(texto);
    var id = _alias[n];
    if (id == null && n.length >= 3) {
      var ids = {for (final e in _alias.entries) if (e.key.startsWith(n)) e.value};
      final primeros = ids.difference(_filiales);
      if (primeros.isNotEmpty) ids = primeros;
      if (ids.length == 1) id = ids.first;
    }
    return id != null ? _nombre[id]! : limpiarNombre(texto);
  }
}

/// Quita lo que añade la web de Loterías: "Valencia (M)", "Barcelon...", "Valencia (...".
String limpiarNombre(String s) => s
    .replaceAll(RegExp(r'\((?:m|f)\)', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'\(\s*(?:\.\.\.|…)?\s*$'), ' ')
    .replaceAll(RegExp(r'(?:\.\.\.|…)\s*$'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// "AT.MADRID" -> "at madrid"; "Málaga (M)" -> "malaga" (igual que en el Action).
String normalizar(String s) {
  const acentos = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c', 'à': 'a', 'è': 'e', 'ò': 'o', 'ï': 'i'};
  var t = limpiarNombre(s).toLowerCase();
  acentos.forEach((k, v) => t = t.replaceAll(k, v));
  return t.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}
