"""Marcadores en directo de los partidos de la jornada: API-Football -> Realtime Database.

La app ya no lleva la clave de API-Football: lee `directo/{fixture_id}` de Firebase.

Funcionamiento: mira la jornada publicada (`jornada/actual`, sus `idApi` y `fecha`) y
solo consulta API-Football si algún partido está "en ventana" (desde 15 min antes del
inicio hasta que termina, como mucho 3 h después). Entonces pide todos esos partidos en
UNA petición cada minuto y los escribe en `directo/{id}`. Si no hay partidos cerca,
termina sin gastar peticiones.

Relleno: al empezar, si algún partido de la jornada ya debería haber terminado y en
`directo/` no consta como terminado (porque ninguna ejecución llegó a tiempo), lo pide
en UNA petición y guarda el resultado final. Así un retraso del cron no deja huecos.

Variables de entorno: APIFOOTBALL_KEY, FIREBASE_SERVICE_ACCOUNT, FIREBASE_DATABASE_URL.
Uso:  python .github/scripts/directo.py [--simular] [--minutos N] [--ids 1,2,3]
  --simular   una sola vuelta, sin escribir (muestra qué escribiría)
  --minutos   tiempo máximo de ejecución (por defecto 340, el límite de GitHub es 360)
  --ids       consultar estos fixtures aunque no estén en ventana (para pruebas)
"""
from __future__ import annotations

import json
import os
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from actualizar_jornada import ApiFootball, DB_URL_POR_DEFECTO, describir_clave, lista  # noqa: E402

ANTES = timedelta(minutes=15)          # empezar a mirar 15 min antes del inicio
DURACION_MAX = timedelta(hours=3)      # dejar de mirar 3 h después del inicio
ESPERA_MAX = timedelta(minutes=40)     # si el próximo partido empieza más tarde, terminar
CADA = 60                              # segundos entre consultas con partidos en juego
TERMINADO = {"FT", "AET", "PEN", "PST", "CANC", "ABD", "AWD", "WO"}


# ---------------------------------------------------------------- lógica (sin E/S)

def recortar(f: dict) -> dict:
    """Solo lo que usa la app (InfoPartido.fromJson): ~5 KB en vez de ~48 KB."""
    fx, teams = f["fixture"], f["teams"]

    def equipo(t):
        return {"id": t["id"], "name": t["name"], "logo": t.get("logo")}

    return {
        "fixture": {"id": fx["id"], "date": fx["date"],
                    "status": {k: fx["status"].get(k) for k in ("short", "elapsed", "extra")}},
        "league": {"id": f.get("league", {}).get("id")},
        "teams": {"home": equipo(teams["home"]), "away": equipo(teams["away"])},
        "goals": f.get("goals", {}),
        "events": [{
            "time": e.get("time", {}),
            "team": {"id": (e.get("team") or {}).get("id")},
            "player": {"name": (e.get("player") or {}).get("name")},
            "assist": {"name": (e.get("assist") or {}).get("name")},
            "type": e.get("type"),
            "detail": e.get("detail"),
        } for e in f.get("events") or []],
        "statistics": [{
            "team": {"id": (s.get("team") or {}).get("id")},
            "statistics": [{"type": x.get("type"), "value": x.get("value")} for x in s.get("statistics") or []],
        } for s in f.get("statistics") or []],
    }


def partidos_jornada(jornada: dict | None) -> list[tuple[int, datetime]]:
    r = []
    for p in lista((jornada or {}).get("partidos")):
        if p and p.get("idApi") and p.get("fecha"):
            r.append((int(p["idApi"]), datetime.fromisoformat(p["fecha"])))
    return r


def relleno(partidos: list[tuple[int, datetime]], estados: dict[int, str], ahora: datetime) -> list[int]:
    """Partidos que ya pasaron su ventana y no constan como terminados en directo/."""
    return sorted(fid for fid, inicio in partidos
                  if ahora > inicio + DURACION_MAX and estados.get(fid) not in TERMINADO)


def plan(partidos: list[tuple[int, datetime]], estados: dict[int, str], ahora: datetime):
    """Devuelve (ids a consultar ahora, cuándo volver a mirar o None para terminar)."""
    activos, proximos = [], []
    for fid, inicio in partidos:
        if estados.get(fid) in TERMINADO:
            continue
        if inicio - ANTES <= ahora <= inicio + DURACION_MAX:
            activos.append(fid)
        elif ahora < inicio - ANTES:
            proximos.append(inicio - ANTES)
    if activos:
        return activos, ahora + timedelta(seconds=CADA)
    if proximos and min(proximos) - ahora <= ESPERA_MAX:
        return [], min(proximos)
    return [], None


# ---------------------------------------------------------------- E/S

class Firebase:
    def __init__(self, url: str, cuenta_json: str | None):
        self.url = url.rstrip("/")
        self.db = None
        if cuenta_json:
            import firebase_admin
            from firebase_admin import credentials, db
            firebase_admin.initialize_app(credentials.Certificate(json.loads(cuenta_json)), {"databaseURL": self.url})
            self.db = db

    def leer(self, ruta: str):
        if self.db:
            return self.db.reference(ruta).get()
        import urllib.request
        with urllib.request.urlopen(f"{self.url}/{ruta}.json", timeout=30) as r:
            return json.load(r)

    def estados(self) -> dict[int, str]:
        """Estado guardado de cada partido (para no volver a pedir los terminados)."""
        d = self.leer("directo") or {}
        return {int(k): ((v or {}).get("fixture", {}).get("status", {}) or {}).get("short") for k, v in d.items()}

    def escribir(self, cambios: dict):
        self.db.reference("directo").update(cambios)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    args = sys.argv[1:]
    simular = "--simular" in args
    minutos = int(args[args.index("--minutos") + 1]) if "--minutos" in args else 340
    forzados = [int(x) for x in args[args.index("--ids") + 1].split(",")] if "--ids" in args else []

    clave = os.environ.get("APIFOOTBALL_KEY", "")
    if not clave:
        print("Falta el secreto APIFOOTBALL_KEY: no hago nada.")
        return
    api = ApiFootball(clave)
    print(f"Clave de API-Football: {describir_clave(api.clave)}")
    cuenta = None if simular else os.environ.get("FIREBASE_SERVICE_ACCOUNT") or None
    fb = Firebase(os.environ.get("FIREBASE_DATABASE_URL") or DB_URL_POR_DEFECTO, cuenta)
    print("Modo:", "ESCRITURA" if fb.db else "SIMULACIÓN (no escribe nada)")

    def consultar(ids: list[int], ahora: datetime) -> int:
        respuesta = []
        for i in range(0, len(ids), 20):  # máximo 20 ids por petición
            respuesta += api.get("fixtures", ids="-".join(map(str, ids[i:i + 20])), timezone="Europe/Madrid")
        cambios = {}
        for f in respuesta:
            d = recortar(f)
            d["actualizado"] = int(ahora.timestamp() * 1000)
            cambios[str(d["fixture"]["id"])] = d
            st = d["fixture"]["status"]
            print(f"{ahora:%H:%M:%S} UTC {d['teams']['home']['name']} {d['goals'].get('home')}-"
                  f"{d['goals'].get('away')} {d['teams']['away']['name']} ({st['short']} {st.get('elapsed') or ''}) "
                  f"· {len(json.dumps(d))} bytes")
        if fb.db and cambios:
            fb.escribir(cambios)
        return len(cambios)

    fin = datetime.now(timezone.utc) + timedelta(minutes=minutos)
    limpio = False
    rellenado = False
    while True:
        ahora = datetime.now(timezone.utc)
        jornada = fb.leer("jornada/actual")
        partidos = partidos_jornada(jornada)
        estados = fb.estados()

        # Una vez por ejecución: borrar de directo/ lo que ya no es de esta jornada
        if fb.db and not limpio:
            viejos = set(estados) - {fid for fid, _ in partidos}
            if viejos:
                fb.escribir({str(fid): None for fid in viejos})
                print(f"Borrados de directo/ {len(viejos)} partidos de jornadas anteriores")
            limpio = True

        # Una vez por ejecución: resultados que faltan de partidos ya terminados
        if not rellenado:
            huecos = relleno(partidos, estados, ahora)
            if huecos:
                print(f"Relleno: {len(huecos)} partidos terminados sin resultado en directo/: {huecos}")
                consultar(huecos, ahora)
            rellenado = True

        ids, siguiente = plan(partidos, estados, ahora)
        ids = sorted(set(ids) | set(forzados))
        if ids:
            consultar(ids, ahora)
        else:
            print(f"{ahora:%H:%M:%S} UTC Ningún partido en juego.")

        if simular or (siguiente is None and not forzados):
            break
        if forzados:
            siguiente = ahora + timedelta(seconds=CADA)
        if siguiente >= fin:
            print("Llego al tiempo máximo de esta ejecución; seguirá la siguiente.")
            break
        espera = max(5.0, (siguiente - datetime.now(timezone.utc)).total_seconds())
        if not ids:
            print(f"Próximo partido a las {siguiente.astimezone(timezone.utc):%H:%M} UTC: espero {espera / 60:.0f} min.")
        time.sleep(espera)

    print(f"Peticiones a API-Football en esta ejecución: {api.peticiones}")


if __name__ == "__main__":
    main()
