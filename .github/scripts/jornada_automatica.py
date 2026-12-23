"""Publica sola la próxima jornada de La Quiniela, leyéndola de quiniela15.com.

Pasos (si cualquiera falla, NO publica y termina con error):
  1. Lee `jornada/actual` y `directo/` de Firebase.
  2. Comprueba en robots.txt que quiniela15.com permite leer /pronostico-quiniela y la
     descarga (UNA petición, con un User-Agent que identifica a quiniSorte).
  3. No hace nada (y termina bien) si esa jornada ya está publicada o si la actual
     aún no ha terminado. Una jornada terminada se sustituye entera, también sus
     partidos "manual"; una jornada que no ha terminado no se toca nunca.
  4. Monta el JSON con el formato de "Publicar jornada" y lo valida:
     - 15 partidos, % que suman 100 (la validación de publicar_jornada.py);
     - todos los nombres están en datos/equipos.json;
     - cada partido es un partido real de API-Football en esa fecha (así se resuelven
       nombres ambiguos como "Dundee") y no hay equipos ni partidos repetidos;
     - todas las fechas son futuras.
  5. Publica en `jornada/actual` (el workflow lanza después "Actualizar jornada").

Variables de entorno: APIFOOTBALL_KEY, FIREBASE_SERVICE_ACCOUNT, FIREBASE_DATABASE_URL.
Uso:  python .github/scripts/jornada_automatica.py [--simular]
  --simular   hace todo menos escribir en Firebase.
Salida: código 0 si ha publicado o no había nada que hacer; 1 si algo ha fallado.
Escribe `publicada=true|false` en $GITHUB_OUTPUT.
"""
from __future__ import annotations

import html
import json
import os
import re
import sys
import urllib.request
import urllib.robotparser
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).parent))
from actualizar_jornada import (  # noqa: E402
    DB_URL_POR_DEFECTO, ApiFootball, Equipos, describir_clave, emparejar, lista)
from directo import TERMINADO  # noqa: E402
from publicar_jornada import resumen, validar  # noqa: E402

FUENTE = "https://www.quiniela15.com/pronostico-quiniela"
ROBOTS = "https://www.quiniela15.com/robots.txt"
UA = "quiniSorte-bot/1.0 (+https://github.com/baredogames/quinisorte)"
MADRID = ZoneInfo("Europe/Madrid")
DURACION = timedelta(hours=3)          # un partido se da por terminado 3 h después de empezar
MESES = {"ene": 1, "feb": 2, "mar": 3, "abr": 4, "may": 5, "jun": 6,
         "jul": 7, "ago": 8, "sep": 9, "oct": 10, "nov": 11, "dic": 12}


class Fallo(Exception):
    """Algo no cuadra: no se publica y el workflow termina en error."""


# ---------------------------------------------------------------- quiniela15

def texto_plano(s: str) -> str:
    s = re.sub(r"<script.*?</script>|<style.*?</style>", " ", s, flags=re.S)
    s = html.unescape(re.sub(r"<[^>]+>", " | ", s))
    s = re.sub(r"(\s*\|\s*)+", " | ", s)
    return re.sub(r"\s+", " ", s)


def fecha_partido(dia: int, mes: str, hora: int, minuto: int, ahora: datetime) -> datetime:
    """'26 dic 13:30' (hora de Madrid) -> datetime con zona. El año es el de la fecha más
    cercana a hoy (una jornada de enero leída en diciembre es del año siguiente)."""
    m = MESES[mes[:3].lower()]
    candidatas = [datetime(ahora.year + d, m, dia, hora, minuto, tzinfo=MADRID) for d in (-1, 0, 1)]
    return min(candidatas, key=lambda f: abs(f - ahora))


def _pct(s: str | None) -> float | None:
    return float(s) if s not in (None, "") else None


def _goles(trozo: str) -> list[float] | None:
    """'| 0 | 24% | 1 | 54% | 2 | 15% | M | % |' -> [24, 54, 15, 7] (la que falte, por diferencia)."""
    vals = [_pct(m[1]) for m in re.finditer(r"\| [012M] \| (\d*)% ", trozo + " ")][:4]
    if len(vals) != 4:
        return None
    faltan = [i for i, v in enumerate(vals) if v is None]
    if len(faltan) > 1:
        return None
    if faltan:
        vals[faltan[0]] = max(0.0, 100 - sum(v for v in vals if v is not None))
    return vals


def leer_quiniela15(pagina: str, ahora: datetime) -> tuple[int, list[dict]]:
    """Devuelve (número de jornada, 15 filas {num, local, visitante, fecha, lae, plenoL, plenoV})."""
    t = texto_plano(pagina)
    m = re.search(r"Pron[oó]stico [Qq]uiniela \| Jornada (\d+) \|", t) or re.search(r"[Jj]ornada (\d+)", t)
    if not m:
        raise Fallo("quiniela15: no encuentro el número de jornada")
    numero = int(m[1])
    cab = re.compile(r"\| (\d{1,2}) \| ([^|]+?) \| \([\d.]+\) \| ([^|]+?) \| \([\d.]+\) \|")
    filas, vistos = [], set()
    cabeceras = [c for c in cab.finditer(t) if 1 <= int(c[1]) <= 15]
    for k, c in enumerate(cabeceras):
        num = int(c[1])
        if num in vistos:
            continue
        vistos.add(num)
        fin = cabeceras[k + 1].start() if k + 1 < len(cabeceras) else c.end() + 3000
        trozo = t[c.end():fin]
        f = re.search(r"\b(?:lunes|martes|miércoles|jueves|viernes|sábado|domingo) (\d{1,2}) ([a-zé]{3})\w* \| "
                      r"(\d{1,2}):(\d{2})h", trozo)
        fila = {"num": num, "local": c[2].strip(), "visitante": c[3].strip(),
                "fecha": fecha_partido(int(f[1]), f[2], int(f[3]), int(f[4]), ahora) if f else None}
        if num < 15:
            lae = re.search(r"LAE: \| (\d+)% \| (\d+)% \| (\d+)%", trozo)
            fila["lae"] = [float(x) for x in lae.groups()] if lae else None
        else:
            gl = re.search(r"Goles LAE Local(.*?)Goles LAE Visitante", trozo)
            gv = re.search(r"Goles LAE Visitante(.*?)\| L \|", trozo)
            fila["plenoL"] = _goles(gl[1]) if gl else None
            fila["plenoV"] = _goles(gv[1]) if gv else None
        filas.append(fila)
    filas.sort(key=lambda x: x["num"])
    if [x["num"] for x in filas] != list(range(1, 16)):
        raise Fallo(f"quiniela15: la jornada {numero} no tiene los 15 partidos "
                    f"(encontrados: {[x['num'] for x in filas]})")
    return numero, filas


def bajar_quiniela15() -> str:
    rp = urllib.robotparser.RobotFileParser(ROBOTS)
    try:
        rp.read()
    except Exception as e:  # noqa: BLE001
        raise Fallo(f"no puedo leer {ROBOTS}: {e}") from None
    if not rp.can_fetch(UA, FUENTE):
        raise Fallo(f"robots.txt de quiniela15.com no permite leer {FUENTE}")
    req = urllib.request.Request(FUENTE, headers={"User-Agent": UA, "Accept-Language": "es-ES,es"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.read().decode("utf-8", errors="replace")
    except Exception as e:  # noqa: BLE001
        raise Fallo(f"no puedo leer {FUENTE}: {e}") from None


# ---------------------------------------------------------------- decisión

def numero_jornada(titulo: str | None) -> int | None:
    m = re.search(r"(\d+)", titulo or "")
    return int(m[1]) if m else None


def sin_terminar(jornada: dict | None, estados: dict[int, str], ahora: datetime) -> list[str]:
    """Partidos de la jornada actual que aún no han terminado (vacía si terminó o no hay)."""
    faltan = []
    for i, p in enumerate(lista((jornada or {}).get("partidos")), 1):
        if not p:
            continue
        if p.get("idApi") and estados.get(int(p["idApi"])) in TERMINADO:
            continue
        inicio = datetime.fromisoformat(p["fecha"]) if p.get("fecha") else None
        if inicio and ahora > inicio + DURACION:
            continue
        faltan.append(f"{i}. {p.get('local')} - {p.get('visitante')}"
                      + ("" if inicio else " (sin fecha)"))
    return faltan


def que_hacer(actual: dict | None, estados: dict[int, str], numero: int, ahora: datetime) -> str | None:
    """None si hay que publicar la jornada `numero`; si no, el motivo para no hacer nada."""
    n_actual = numero_jornada((actual or {}).get("titulo"))
    if n_actual is not None and n_actual >= numero:
        return f"la jornada {numero} ya está publicada (en Firebase está \"{actual.get('titulo')}\")"
    faltan = sin_terminar(actual, estados, ahora)
    if faltan:
        return f"la jornada actual (\"{actual.get('titulo')}\") aún no ha terminado: " + "; ".join(faltan)
    return None


# ---------------------------------------------------------------- jornada nueva

def montar(numero: int, filas: list[dict], equipos: Equipos, fixtures: list[dict],
           ahora: datetime) -> dict:
    """JSON de "Publicar jornada". Lanza Fallo con TODOS los problemas encontrados."""
    errores: list[str] = []
    partidos, usados_eq, usados_fx = [], {}, {}
    for f in filas:
        n, loc, vis = f["num"], f["local"], f["visitante"]
        for nombre in (loc, vis):
            if not equipos.ids_de(nombre):
                errores.append(f"partido {n}: \"{nombre}\" no está en datos/equipos.json")
        if f["fecha"] is None:
            errores.append(f"partido {n}: quiniela15 no da la fecha")
        elif f["fecha"] <= ahora:
            errores.append(f"partido {n}: la fecha {f['fecha']:%d/%m %H:%M} ya ha pasado")
        fx, como = emparejar(loc, vis, fixtures, equipos) if equipos.ids_de(loc) and equipos.ids_de(vis) \
            else (None, "")
        p = {"local": loc, "visitante": vis}
        if fx and como == "tabla":
            ih, ia = fx["teams"]["home"]["id"], fx["teams"]["away"]["id"]
            p["local"], p["visitante"] = equipos.nombre[ih], equipos.nombre[ia]
            p["idApi"] = fx["fixture"]["id"]
            p["fecha"] = fx["fixture"]["date"]
            fapi = datetime.fromisoformat(fx["fixture"]["date"])
            if fapi <= ahora:
                errores.append(f"partido {n}: según API-Football ya se ha jugado ({fapi:%d/%m %H:%M})")
            if f["fecha"] and abs(fapi - f["fecha"]) > timedelta(hours=2):
                errores.append(f"partido {n}: quiniela15 dice {f['fecha']:%d/%m %H:%M} y "
                               f"API-Football {fapi.astimezone(MADRID):%d/%m %H:%M}")
            for eq in (ih, ia):
                if eq in usados_eq:
                    errores.append(f"partido {n}: {equipos.nombre[eq]} ya juega en el partido {usados_eq[eq]}")
                usados_eq.setdefault(eq, n)
            if p["idApi"] in usados_fx:
                errores.append(f"partido {n}: es el mismo partido que el {usados_fx[p['idApi']]}")
            usados_fx.setdefault(p["idApi"], n)
        elif equipos.ids_de(loc) and equipos.ids_de(vis):
            errores.append(f"partido {n}: {loc} - {vis} no aparece en API-Football en esa fecha")
        if n < 15 and f.get("lae") and abs(sum(f["lae"]) - 100) <= 3:
            p.update(p1=f["lae"][0], pX=f["lae"][1], p2=f["lae"][2], fuentePct="lae", origenPct="quiniela15.com")
        if n == 15 and f.get("plenoL") and f.get("plenoV"):
            p.update(plenoL=f["plenoL"], plenoV=f["plenoV"], fuentePct="lae", origenPct="quiniela15.com")
        p["manual"] = False
        partidos.append(p)
    j = {"titulo": f"Jornada {numero}",
         "conPorcentajes": any(p.get("fuentePct") for p in partidos[:14]),
         "partidos": partidos}
    errores += validar(j)
    if errores:
        raise Fallo("la jornada no cuadra:\n- " + "\n- ".join(errores))
    return j


def partidos_api(api: ApiFootball, filas: list[dict]) -> list[dict]:
    """Todos los partidos de API-Football de los días de la jornada (1 petición por día)."""
    dias = sorted({f["fecha"].astimezone(MADRID).date() for f in filas if f["fecha"]})
    fixtures: list[dict] = []
    for d in dias:
        fixtures += api.get("fixtures", date=d.isoformat(), timezone="Europe/Madrid")
    return fixtures


# ---------------------------------------------------------------- main

def leer_firebase(url: str, ruta: str):
    with urllib.request.urlopen(f"{url}/{ruta}.json", timeout=30) as r:
        return json.load(r)


def salida(publicada: bool):
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
            f.write(f"publicada={'true' if publicada else 'false'}\n")


def informe(texto: str):
    print(texto)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(texto + "\n")


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    simular = "--simular" in sys.argv
    ahora = datetime.now(timezone.utc)
    url = (os.environ.get("FIREBASE_DATABASE_URL") or DB_URL_POR_DEFECTO).rstrip("/")
    cuenta = os.environ.get("FIREBASE_SERVICE_ACCOUNT")
    print("Modo:", "SIMULACIÓN (no escribe nada)" if simular or not cuenta else "ESCRITURA")
    salida(False)
    try:
        actual = leer_firebase(url, "jornada/actual")
        directo = leer_firebase(url, "directo") or {}
        estados = {int(k): ((v or {}).get("fixture", {}).get("status", {}) or {}).get("short")
                   for k, v in directo.items()}
        print(f"En Firebase: {(actual or {}).get('titulo', '(nada)')}")

        numero, filas = leer_quiniela15(bajar_quiniela15(), ahora)
        print(f"quiniela15.com: Jornada {numero}")
        motivo = que_hacer(actual, estados, numero, ahora)
        if motivo:
            informe(f"## Jornada automática: no hay nada que hacer\n\nNo publico: {motivo}.")
            return 0

        api = ApiFootball(os.environ.get("APIFOOTBALL_KEY", ""))
        print(f"Clave de API-Football: {describir_clave(api.clave)}")
        j = montar(numero, filas, Equipos(), partidos_api(api, filas), ahora)
        print(f"Peticiones a API-Football: {api.peticiones}")
    except Fallo as e:
        informe(f"## Jornada automática: ERROR, no se publica\n\n{e}")
        return 1

    lineas = resumen(j)
    if simular or not cuenta:
        informe("## Jornada automática (simulación): válida, no se ha escrito nada\n\n```\n"
                + "\n".join(lineas) + "\n```")
        return 0
    import firebase_admin
    from firebase_admin import credentials, db
    firebase_admin.initialize_app(credentials.Certificate(json.loads(cuenta)), {"databaseURL": url})
    db.reference("jornada/actual").set({**j, "actualizado": {".sv": "timestamp"}})
    salida(True)
    informe(f"## Jornada automática: publicada la {j['titulo']}\n\n```\n" + "\n".join(lineas) + "\n```")
    return 0


if __name__ == "__main__":
    sys.exit(main())
