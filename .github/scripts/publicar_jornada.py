"""Publica una jornada completa en `jornada/actual` (sustituye la que haya).

Es el equivalente a "Importar jornada" de la app, para hacerlo desde GitHub con la
cuenta de servicio. Valida la jornada antes de escribir y, con --simular, solo la muestra.

Variables de entorno:
  JORNADA_JSON               la jornada en JSON: {"titulo", "conPorcentajes", "partidos": [...]}
  FIREBASE_SERVICE_ACCOUNT   JSON de la cuenta de servicio (GitHub Secret)
  FIREBASE_DATABASE_URL      URL de Realtime Database

Uso:  python .github/scripts/publicar_jornada.py [--simular]
"""
from __future__ import annotations

import json
import os
import sys

RUTA = "jornada/actual"


def validar(j: dict) -> list[str]:
    """Devuelve la lista de errores (vacía si la jornada es correcta)."""
    errores = []
    if not str(j.get("titulo", "")).strip():
        errores.append("falta el título")
    ps = j.get("partidos")
    if not isinstance(ps, list) or len(ps) != 15:
        return errores + [f"tiene que haber 15 partidos (hay {len(ps) if isinstance(ps, list) else 0})"]
    for i, p in enumerate(ps, 1):
        if not str(p.get("local", "")).strip() or not str(p.get("visitante", "")).strip():
            errores.append(f"partido {i}: faltan los equipos")
        if p.get("fuentePct") not in (None, "lae", "estimado"):
            errores.append(f"partido {i}: fuentePct debe ser 'lae' o 'estimado'")
        if i < 15 and p.get("fuentePct"):
            suma = sum(float(p.get(k, 0)) for k in ("p1", "pX", "p2"))
            if abs(suma - 100) > 3:
                errores.append(f"partido {i}: los % suman {suma:g}, no 100")
        if i == 15:
            for lado in ("plenoL", "plenoV"):
                g = p.get(lado)
                if g is None:
                    continue
                if not isinstance(g, list) or len(g) != 4:
                    errores.append(f"Pleno al 15: {lado} debe tener 4 cifras (0/1/2/M)")
                elif abs(sum(g) - 100) > 3:
                    errores.append(f"Pleno al 15: {lado} suma {sum(g):g}, no 100")
    return errores


def resumen(j: dict) -> list[str]:
    lineas = [f"Título: {j['titulo']}", f"conPorcentajes: {j.get('conPorcentajes')}"]
    for i, p in enumerate(j["partidos"], 1):
        marca = " · manual" if p.get("manual") else ""
        fuente = {"lae": "% LAE", "estimado": "% estimado"}.get(p.get("fuentePct"), "sin %")
        if i == 15 and p.get("plenoL"):
            pct = f"goles local {p['plenoL']} · visitante {p['plenoV']}"
        else:
            pct = f"{p.get('p1')}/{p.get('pX')}/{p.get('p2')}"
        lineas.append(f"{i:>2}. {p['local']} - {p['visitante']}: {pct} ({fuente}{marca})"
                      f" · fixture {p.get('idApi', '-')} · {p.get('fecha', '-')}")
    return lineas


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    simular = "--simular" in sys.argv
    j = json.loads(os.environ["JORNADA_JSON"])
    lineas = resumen(j) if isinstance(j.get("partidos"), list) else []
    errores = validar(j)
    for s in lineas:
        print(s)
    if errores:
        print("\nNO SE PUBLICA. Errores:\n- " + "\n- ".join(errores))
        sys.exit(1)

    cuenta = os.environ.get("FIREBASE_SERVICE_ACCOUNT")
    if simular or not cuenta:
        print("\nSIMULACIÓN: la jornada es válida, no se ha escrito nada.")
    else:
        import firebase_admin
        from firebase_admin import credentials, db
        firebase_admin.initialize_app(credentials.Certificate(json.loads(cuenta)),
                                      {"databaseURL": os.environ["FIREBASE_DATABASE_URL"]})
        db.reference(RUTA).set({**j, "actualizado": {".sv": "timestamp"}})
        print(f"\nPublicada en {RUTA}.")

    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            modo = "simulación" if simular or not cuenta else "publicada"
            f.write(f"## Publicar jornada ({modo})\n\n```\n" + "\n".join(lineas) + "\n```\n")


if __name__ == "__main__":
    main()
