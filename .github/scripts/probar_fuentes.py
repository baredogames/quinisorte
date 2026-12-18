"""Prueba de fuentes de la jornada de La Quiniela desde GitHub Actions.

Solo LEE las fuentes y escribe un informe. No escribe en Firebase y no usa claves.
Loterías y Apuestas solo se consulta como diagnóstico (¿bloquea?); NO es fuente de datos.

Uso local:  python .github/scripts/probar_fuentes.py
"""
import html
import os
import re
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

UA = "quiniSorte-bot/1.0 (+https://github.com/baredogames/quinisorte)"
sys.stdout.reconfigure(encoding="utf-8")


def bajar(url, timeout=25):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "es-ES,es"})
    t = time.time()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        cuerpo = r.read().decode("utf-8", errors="replace")
        return r.status, cuerpo, time.time() - t


def texto_plano(s):
    s = re.sub(r"<script.*?</script>|<style.*?</style>", " ", s, flags=re.S)
    s = html.unescape(re.sub(r"<[^>]+>", " | ", s))
    s = re.sub(r"(\s*\|\s*)+", " | ", s)
    return re.sub(r"\s+", " ", s)


# ---------- Fuentes ----------

def eduardolosilla():
    """Página de porcentajes -> jornada/temporada -> API XML con % LAE."""
    _, pagina, _ = bajar("https://www.eduardolosilla.es/quiniela/ayudas/porcentajes")
    m = re.search(r"porcentajes_lae\?jornada=(\d+)&(?:amp;)?temporada=(\d+)", pagina)
    if not m:
        raise RuntimeError("no encuentro jornada/temporada en la página")
    jornada, temporada = m.groups()
    url = f"https://api.eduardolosilla.es/servicios/v1/porcentajes_lae?jornada={jornada}&temporada={temporada}"
    _, xml, seg = bajar(url)
    raiz = ET.fromstring(xml)
    partidos = []
    for p in raiz.iter("partido"):
        a = p.attrib
        if a.get("num") == "15":
            pct = "P15 L " + "/".join(a.get(f"porc_15L_{k}", "?") for k in "012M") + \
                  " V " + "/".join(a.get(f"porc_15V_{k}", "?") for k in "012M")
        else:
            pct = f"{a.get('porc_1')}/{a.get('porc_X')}/{a.get('porc_2')}"
        partidos.append((a.get("num"), a.get("local"), a.get("visitante"), pct))
    return f"jornada {jornada} (temporada {temporada})", partidos, True, seg


def quiniela15():
    _, s, seg = bajar("https://www.quiniela15.com/pronostico-quiniela")
    t = texto_plano(s)
    jornada = re.search(r"[Jj]ornada (\d+)", t)
    patron = re.compile(r"\| (\d{1,2}) \| ([^|]+?) \| \([\d.]+\) \| ([^|]+?) \| \([\d.]+\) \|")
    partidos, vistos = [], set()
    for m in patron.finditer(t):
        num = m[1]
        if num in vistos or not 1 <= int(num) <= 15:
            continue
        vistos.add(num)
        resto = t[m.end(): m.end() + 600]
        lae = re.search(r"LAE: \| (\d+)% \| (\d+)% \| (\d+)%", resto)
        pct = "/".join(lae.groups()) if lae and num != "15" else ("P15 (goles)" if num == "15" else "-")
        partidos.append((num, m[2].strip(), m[3].strip(), pct))
    con_lae = sum(1 for p in partidos if "/" in p[3]) >= 14
    return f"jornada {jornada[1] if jornada else '?'}", partidos, con_lae, seg


def dondeverlo():
    _, s, seg = bajar("https://dondeverlo.com/quiniela/pronostico/")
    t = texto_plano(s)
    jornada = re.search(r"[Jj]ornada (\d+)", t)
    i = t.find("| Nº | Partido |")
    tabla = t[i: i + 3000] if i >= 0 else t
    patron = re.compile(r"\| (\d{1,2}) \| ([^|]+?) \| [–-] \| ([^|]+?) \| ([12X]|\d-\d) \|")
    partidos = [(m[1], m[2].strip(), m[3].strip(), "voto comunidad") for m in patron.finditer(tabla)]
    return f"jornada {jornada[1] if jornada else '?'}", partidos, False, seg


def loteriasyapuestas_diagnostico():
    """SOLO diagnóstico: ver si LAE bloquea también desde GitHub. No es una fuente de datos."""
    url = "https://www.loteriasyapuestas.es/servicios/proximosv3?game_id=LAQU&num=1"
    req = urllib.request.Request(url, headers={
        "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0 Safari/537.36",
        "Accept": "application/json, text/plain, */*",
        "Referer": "https://www.loteriasyapuestas.es/es/la-quiniela",
    })
    t = time.time()
    try:
        with urllib.request.urlopen(req, timeout=25) as r:
            cuerpo = r.read().decode("utf-8", errors="replace")
            estado = r.status
    except urllib.error.HTTPError as e:
        cuerpo = e.read().decode("utf-8", errors="replace")
        estado = e.code
    seg = time.time() - t
    es_json = cuerpo.lstrip()[:1] in ("[", "{")
    bloqueo = re.search(r"captcha|access denied|forbidden|blocked|incapsula|akamai|cloudflare", cuerpo, re.I)
    resumen = f"HTTP {estado}, {'JSON' if es_json else 'HTML/otro'}, {len(cuerpo)} bytes"
    if bloqueo:
        resumen += f", señal de bloqueo: '{bloqueo[0]}'"
    return f"diagnóstico: {resumen}", [], False, seg


FUENTES = [
    ("eduardolosilla.es (API XML)", eduardolosilla),
    ("quiniela15.com", quiniela15),
    ("dondeverlo.com", dondeverlo),
    ("loteriasyapuestas.es (solo diagnóstico)", loteriasyapuestas_diagnostico),
]


def main():
    filas = []
    detalle = []
    for nombre, fn in FUENTES:
        try:
            jornada, partidos, con_lae, seg = fn()
            n = len({p[0] for p in partidos})
            filas.append(f"| {nombre} | ✅ {seg:.1f}s | {jornada} | {n}/15 | {'sí' if con_lae else 'no'} |")
            detalle.append(f"\n### {nombre} — {jornada}\n")
            detalle += [f"- {num}. {l} - {v}: {pct}" for num, l, v, pct in partidos]
        except Exception as e:  # noqa: BLE001 - es un informe, queremos ver cualquier fallo
            filas.append(f"| {nombre} | ❌ {type(e).__name__}: {str(e)[:80]} | - | - | - |")
    informe = "\n".join([
        "## Prueba de fuentes de La Quiniela",
        "",
        "| Fuente | Responde | Jornada | Partidos | % LAE |",
        "|---|---|---|---|---|",
        *filas,
        *detalle,
    ])
    print(informe)
    resumen = os.environ.get("GITHUB_STEP_SUMMARY")
    if resumen:
        with open(resumen, "a", encoding="utf-8") as f:
            f.write(informe + "\n")


if __name__ == "__main__":
    main()
