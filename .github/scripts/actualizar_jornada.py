"""Completa la jornada publicada (Realtime Database, `jornada/actual`) con API-Football.

Para cada partido de la jornada:
  1. Busca su fixture_id de API-Football (campo `idApi`) usando datos/equipos.json.
  2. Si no tiene % LAE ni es "manual", calcula el "% estimado" con las cuotas 1X2:
     probabilidad = 1/cuota, normalizada para que 1+X+2 sume 100 (media de las casas).

Solo consulta API-Football cuando hace falta (ver `necesita_cuotas`): si no hay nada
que hacer, no gasta ninguna petición.

Variables de entorno:
  APIFOOTBALL_KEY            clave de API-Football (GitHub Secret)
  FIREBASE_SERVICE_ACCOUNT   JSON de la cuenta de servicio (GitHub Secret).
                             Si falta, se ejecuta en modo SIMULACIÓN: lee la jornada
                             pública y muestra qué cambiaría, sin escribir nada.
  FIREBASE_DATABASE_URL      URL de Realtime Database.

Uso:  python .github/scripts/actualizar_jornada.py [--simular]
"""
from __future__ import annotations

import json
import os
import re
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

API = "https://v3.football.api-sports.io"
LIGAS = [(140, "Primera"), (141, "Segunda"), (39, "Premier League"), (179, "Premiership escocesa")]
DB_URL_POR_DEFECTO = "https://quinisorte-default-rtdb.europe-west1.firebasedatabase.app"
RUTA_JORNADA = "jornada/actual"
TABLA_EQUIPOS = Path(__file__).resolve().parents[2] / "datos" / "equipos.json"

REFRESCO_ESTIMADO = timedelta(hours=12)   # recalcular el % estimado como mucho cada 12 h
REINTENTO_SIN_CUOTAS = timedelta(hours=6)  # si aún no hay cuotas, volver a mirar en 6 h
HORIZONTE_CUOTAS = timedelta(days=8)       # antes de esto las casas no suelen dar cuotas


# ---------------------------------------------------------------- equipos

def limpiar_nombre(s: str) -> str:
    """Quita lo que añade la web de Loterías: 'Valencia (M)', 'Barcelon...', 'Valencia (...'."""
    s = re.sub(r"\((?:m|f)\)", " ", s or "", flags=re.I)
    s = re.sub(r"\(\s*(?:\.\.\.|…)?\s*$", " ", s)
    s = re.sub(r"(?:\.\.\.|…)\s*$", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def normalizar(s: str) -> str:
    """'AT.MADRID' -> 'at madrid'; 'Málaga (M)' -> 'malaga'."""
    s = unicodedata.normalize("NFKD", limpiar_nombre(s)).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


class Equipos:
    def __init__(self, ruta: Path = TABLA_EQUIPOS):
        datos = json.loads(ruta.read_text(encoding="utf-8"))
        self.alias: dict[str, int] = {}
        self.nombre: dict[int, str] = {}
        self.filiales: set[int] = set()
        for e in datos["equipos"]:
            self.nombre[e["id"]] = e["nombre"]
            if e.get("filial"):
                self.filiales.add(e["id"])
            for a in [e["nombre"], e["api"], *e["alias"]]:
                self.alias[normalizar(a)] = e["id"]

    def ids_de(self, nombre: str) -> set[int]:
        """Ids posibles. Exacto por alias; si no, nombre recortado ('real mad' -> Real Madrid):
        todos los equipos con un alias que empiece así, sin filiales si hay otro."""
        n = normalizar(nombre)
        if n in self.alias:
            return {self.alias[n]}
        if len(n) < 3:
            return set()
        ids = {i for a, i in self.alias.items() if a.startswith(n)}
        primeros = ids - self.filiales
        return primeros or ids

    def id_de(self, nombre: str) -> int | None:
        ids = self.ids_de(nombre)
        return next(iter(ids)) if len(ids) == 1 else None


def _tokens(s: str) -> set[str]:
    vacias = {"real", "rc", "rcd", "cf", "fc", "ud", "cd", "sd", "ad", "club", "de", "la", "el"}
    return {t for t in normalizar(s).split() if t not in vacias}


def parecido(a: str, b: str) -> float:
    ta, tb = _tokens(a), _tokens(b)
    if not ta or not tb:
        return 0.0
    comunes = sum(1 for x in ta if any(x == y or (len(x) >= 4 and (y.startswith(x) or x.startswith(y))) for y in tb))
    return (comunes / len(ta) + comunes / len(tb)) / 2


def emparejar(local: str, visitante: str, fixtures: list[dict], equipos: Equipos):
    """Devuelve (fixture, metodo) o (None, motivo). Primero por id de equipo (tabla); si un
    equipo no está en la tabla, por parecido del nombre (y avisa para añadir el alias)."""
    il, iv = equipos.ids_de(local), equipos.ids_de(visitante)
    for f in fixtures:
        h, a = f["teams"]["home"], f["teams"]["away"]
        if il and iv and h["id"] in il and a["id"] in iv:
            return f, "tabla"
    if il and iv:
        return None, "no está entre los partidos consultados"
    mejor, puntos = None, 0.0
    for f in fixtures:
        h, a = f["teams"]["home"], f["teams"]["away"]
        ok_l = (h["id"] in il) if il else parecido(local, h["name"]) >= 0.5
        ok_v = (a["id"] in iv) if iv else parecido(visitante, a["name"]) >= 0.5
        if ok_l and ok_v:
            p = (1 if il else parecido(local, h["name"])) + (1 if iv else parecido(visitante, a["name"]))
            if p > puntos:
                mejor, puntos = f, p
    if mejor:
        falta = [n for n, i in ((local, il), (visitante, iv)) if not i]
        return mejor, f"parecido (añade a datos/equipos.json: {', '.join(falta)})"
    return None, "equipo sin equivalencia en datos/equipos.json"


# ---------------------------------------------------------------- cuotas

def estimar(odds_response: list[dict]) -> tuple[list[float], int] | None:
    """% estimado [1, X, 2] (suma 100) como media de las casas, y nº de casas."""
    probs = []
    for item in odds_response:
        for casa in item.get("bookmakers", []):
            for apuesta in casa.get("bets", []):
                if apuesta.get("id") != 1:  # 1 = Match Winner (1X2)
                    continue
                v = {x["value"]: float(x["odd"]) for x in apuesta["values"]}
                if not all(k in v and v[k] > 1 for k in ("Home", "Draw", "Away")):
                    continue
                inv = [1 / v["Home"], 1 / v["Draw"], 1 / v["Away"]]
                t = sum(inv)
                probs.append([x / t for x in inv])
    if not probs:
        return None
    media = [sum(p[i] for p in probs) / len(probs) for i in range(3)]
    t = sum(media)
    return [round(100 * m / t, 1) for m in media], len(probs)


def ms(d: datetime) -> int:
    return int(d.timestamp() * 1000)


def desde_ms(v) -> datetime | None:
    return datetime.fromtimestamp(v / 1000, timezone.utc) if isinstance(v, (int, float)) and v > 0 else None


def necesita_cuotas(p: dict, ahora: datetime) -> tuple[bool, str]:
    if p.get("manual"):
        return False, "manual"
    if p.get("fuentePct") == "lae":
        return False, "ya tiene % LAE"
    if not p.get("idApi"):
        return False, "sin fixture_id"
    fecha = datetime.fromisoformat(p["fecha"]) if p.get("fecha") else None
    if fecha is None:
        return False, "sin fecha"
    if fecha <= ahora:
        return False, "ya empezó"
    if fecha - ahora > HORIZONTE_CUOTAS:
        return False, "falta mucho"
    t = desde_ms(p.get("estimadoT"))
    if t and ahora - t < REFRESCO_ESTIMADO:
        return False, "estimado reciente"
    i = desde_ms(p.get("estimadoIntento"))
    if i and ahora - i < REINTENTO_SIN_CUOTAS:
        return False, "sin cuotas hace poco"
    return True, "toca"


# ---------------------------------------------------------------- servicios

def limpiar_clave(clave: str) -> str:
    """Quita espacios y comillas que se cuelan al pegar el secreto."""
    return (clave or "").strip().strip("\"'").strip()


def describir_clave(clave: str) -> str:
    """Comprueba el formato SIN mostrar la clave (solo longitud y tipo de caracteres)."""
    if not clave:
        return "vacía"
    hexa = re.fullmatch(r"[0-9a-fA-F]+", clave) is not None
    ok = hexa and len(clave) == 32
    return (f"{len(clave)} caracteres, {'solo hexadecimales' if hexa else 'con caracteres no hexadecimales'}"
            f" → {'formato correcto' if ok else 'FORMATO RARO: revisa el secreto APIFOOTBALL_KEY'}")


class ApiFootball:
    def __init__(self, clave: str):
        self.clave = limpiar_clave(clave)
        self.peticiones = 0

    def get(self, ruta: str, **q) -> list[dict]:
        if not self.clave:
            raise RuntimeError("falta APIFOOTBALL_KEY")
        url = f"{API}/{ruta}?{urllib.parse.urlencode(q)}"
        req = urllib.request.Request(url, headers={"x-apisports-key": self.clave})
        self.peticiones += 1
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                d = json.load(r)
        except urllib.error.HTTPError as e:
            cuerpo = e.read().decode("utf-8", errors="replace")
            try:
                detalle = json.loads(cuerpo).get("errors")
            except ValueError:
                detalle = cuerpo[:200]
            raise RuntimeError(f"API-Football respondió HTTP {e.code} en /{ruta}: {detalle}") from None
        if d.get("errors"):
            raise RuntimeError(f"API-Football: {d['errors']}")
        return d.get("response", [])


def temporada(d: datetime) -> int:
    return d.year if d.month >= 7 else d.year - 1


def lista(v) -> list:
    """RTDB devuelve lista, o mapa {"0":..} si faltan índices."""
    if isinstance(v, list):
        return v
    if isinstance(v, dict):
        return [v[k] for k in sorted(v, key=lambda k: int(k))]
    return []


class Firebase:
    """Escritura con la cuenta de servicio (firebase-admin); sin ella, solo lectura pública."""

    def __init__(self, url: str, cuenta_json: str | None):
        self.url = url.rstrip("/")
        self.ref = None
        if cuenta_json:
            import firebase_admin
            from firebase_admin import credentials, db
            cred = credentials.Certificate(json.loads(cuenta_json))
            firebase_admin.initialize_app(cred, {"databaseURL": self.url})
            self.ref = db.reference(RUTA_JORNADA)

    @property
    def puede_escribir(self) -> bool:
        return self.ref is not None

    def leer(self) -> dict | None:
        if self.ref is not None:
            return self.ref.get()
        with urllib.request.urlopen(f"{self.url}/{RUTA_JORNADA}.json", timeout=30) as r:
            return json.load(r)

    def actualizar(self, cambios: dict):
        self.ref.update(cambios)


# ---------------------------------------------------------------- proceso

def procesar(jornada: dict, api: ApiFootball, equipos: Equipos, ahora: datetime, log) -> dict:
    """Devuelve las rutas a cambiar ({'partidos/3/idApi': 123, ...}). No escribe nada."""
    partidos = lista(jornada.get("partidos"))
    cambios: dict = {}

    def poner(i, campo, valor):
        cambios[f"partidos/{i}/{campo}"] = valor
        partidos[i][campo] = valor

    # 1) fixture_id de los partidos que no lo tienen (un "manual" con id puesto no se toca)
    sin_id = [i for i, p in enumerate(partidos) if p and not p.get("idApi")]
    if sin_id:
        desde = (ahora - timedelta(days=3)).strftime("%Y-%m-%d")
        hasta = (ahora + timedelta(days=10)).strftime("%Y-%m-%d")
        candidatos: list[dict] = []
        pendientes = list(sin_id)
        for liga, nombre in LIGAS:
            if not pendientes:
                break
            candidatos += api.get("fixtures", league=liga, season=temporada(ahora),
                                  **{"from": desde, "to": hasta, "timezone": "Europe/Madrid"})
            pendientes = [i for i in pendientes
                          if not emparejar(partidos[i]["local"], partidos[i]["visitante"], candidatos, equipos)[0]]
        # último recurso: buscar por el equipo local (cubre Copa, Champions, otras ligas)
        for i in pendientes:
            il = equipos.id_de(partidos[i]["local"])
            if il:
                candidatos += api.get("fixtures", team=il, **{"from": desde, "to": hasta, "timezone": "Europe/Madrid"})
        for i in sin_id:
            p = partidos[i]
            f, como = emparejar(p["local"], p["visitante"], candidatos, equipos)
            if f:
                poner(i, "idApi", f["fixture"]["id"])
                poner(i, "fecha", f["fixture"]["date"])
                log(f"{i + 1:>2}. {p['local']} - {p['visitante']}: fixture {f['fixture']['id']} "
                    f"({f['teams']['home']['name']} - {f['teams']['away']['name']}, {f['fixture']['date'][:16]}) [{como}]")
            else:
                log(f"{i + 1:>2}. {p['local']} - {p['visitante']}: SIN fixture ({como})")

    # 1b) partidos con id puesto a mano pero sin fecha: una sola petición para todos
    sin_fecha = [i for i, p in enumerate(partidos) if p and p.get("idApi") and not p.get("fecha")]
    if sin_fecha:
        ids = "-".join(str(partidos[i]["idApi"]) for i in sin_fecha[:20])
        por_id = {f["fixture"]["id"]: f for f in api.get("fixtures", ids=ids, timezone="Europe/Madrid")}
        for i in sin_fecha:
            f = por_id.get(partidos[i]["idApi"])
            if f:
                poner(i, "fecha", f["fixture"]["date"])

    # 2) % estimado con cuotas, solo donde hace falta
    for i, p in enumerate(partidos):
        if not p:
            continue
        toca, motivo = necesita_cuotas(p, ahora)
        if not toca:
            log(f"{i + 1:>2}. {p['local']} - {p['visitante']}: cuotas no ({motivo})")
            continue
        r = estimar(api.get("odds", fixture=p["idApi"], bet=1))
        if r is None:
            poner(i, "estimadoIntento", ms(ahora))
            log(f"{i + 1:>2}. {p['local']} - {p['visitante']}: aún sin cuotas")
            continue
        (p1, px, p2), casas = r
        poner(i, "p1", p1)
        poner(i, "pX", px)
        poner(i, "p2", p2)
        poner(i, "fuentePct", "estimado")
        poner(i, "origenPct", f"API-Football · media de {casas} casas")
        poner(i, "estimadoT", ms(ahora))
        log(f"{i + 1:>2}. {p['local']} - {p['visitante']}: % estimado {p1}/{px}/{p2} ({casas} casas)")

    if any(k.endswith("/fuentePct") for k in cambios):
        cambios["conPorcentajes"] = True
    if cambios:
        cambios["actualizadoAuto"] = ms(ahora)
    return cambios


def main():
    simular = "--simular" in sys.argv
    lineas: list[str] = []

    def log(s):
        print(s)
        lineas.append(s)

    if not os.environ.get("APIFOOTBALL_KEY"):
        log("Falta el secreto APIFOOTBALL_KEY: no hago nada. Añádelo en GitHub → Settings → "
            "Secrets and variables → Actions.")
        return
    cuenta = None if simular else os.environ.get("FIREBASE_SERVICE_ACCOUNT") or None
    fb = Firebase(os.environ.get("FIREBASE_DATABASE_URL") or DB_URL_POR_DEFECTO, cuenta)
    modo = "ESCRITURA" if fb.puede_escribir else "SIMULACIÓN (no escribe nada)"
    log(f"Modo: {modo}")

    jornada = fb.leer()
    if not jornada or not jornada.get("partidos"):
        log("No hay jornada publicada en jornada/actual: nada que hacer.")
        return
    log(f"Jornada: {jornada.get('titulo')}")

    api = ApiFootball(os.environ.get("APIFOOTBALL_KEY", ""))
    log(f"Clave de API-Football: {describir_clave(api.clave)}")
    cambios = procesar(jornada, api, Equipos(), datetime.now(timezone.utc), log)
    log(f"Peticiones a API-Football en esta ejecución: {api.peticiones}")
    log(f"Campos a cambiar: {len(cambios)}")
    if cambios and fb.puede_escribir:
        fb.actualizar(cambios)
        log("Guardado en Firebase.")

    resumen = os.environ.get("GITHUB_STEP_SUMMARY")
    if resumen:
        with open(resumen, "a", encoding="utf-8") as f:
            f.write("## Actualización de la jornada\n\n```\n" + "\n".join(lineas) + "\n```\n")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
