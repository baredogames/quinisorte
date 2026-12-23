"""Tests sin conexión de "Jornada automática".  python -m unittest discover -s .github/scripts

El HTML es un ejemplo inventado con la misma estructura que la tabla de quiniela15.com
(no se guarda la página real en el repositorio).
"""
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import jornada_automatica as ja  # noqa: E402
from actualizar_jornada import Equipos  # noqa: E402

AHORA = datetime(2026, 12, 23, 10, 0, tzinfo=timezone.utc)

# (local, visitante, día, hora, id local, id visitante) — ids de API-Football
PARTIDOS = [
    ("Aston Villa FC", "Leeds", 26, "13:30", 66, 63),
    ("Everton FC", "Sunderland AFC", 26, "16:00", 45, 746),
    ("Fulham", "Brighton", 26, "16:00", 36, 51),
    ("Ipswich Town", "Brentford", 26, "16:00", 57, 55),
    ("Tottenham", "Bournemouth", 26, "16:00", 47, 35),
    ("Hull City AFC", "Liverpool", 26, "18:30", 64, 40),
    ("Newcastle", "Man. City", 26, "21:00", 34, 50),
    ("Coventry", "Chelsea", 27, "15:00", 1346, 49),
    ("Man. United", "Nottingham Forest", 27, "17:30", 33, 65),
    ("Celtic", "Motherwell", 26, "16:00", 247, 256),
    ("Dundee", "Saint Mirren FC", 26, "16:00", 253, 251),
    ("Falkirk FC", "Dundee", 26, "16:00", 1389, 1386),   # este "Dundee" es el Dundee United
    ("St Johnstone", "Aberdeen FC", 26, "16:00", 258, 252),
    ("Kilmarnock FC", "Glasgow Rangers", 26, "18:45", 250, 257),
    ("Crystal Palace", "Arsenal", 27, "20:00", 52, 42),
]


def html_ejemplo(partidos=PARTIDOS, jornada=32):
    dias = {26: "sábado 26 dic", 27: "domingo 27 dic"}
    filas = []
    for n, (l, v, d, h, *_ids) in enumerate(partidos, 1):
        if n < 15:
            pct = ("<td>Q15:</td><td>60%</td><td>22%</td><td>18%</td>"
                   "<td>LAE:</td><td>55%</td><td>25%</td><td>20%</td>")
        else:
            pct = ("<td>Goles LAE Local</td><td>0</td><td>24%</td><td>1</td><td>54%</td><td>2</td><td>15%</td>"
                   "<td>M</td><td>%</td><td>Goles LAE Visitante</td><td>0</td><td>7%</td><td>1</td><td>16%</td>"
                   "<td>2</td><td>34%</td><td>M</td><td>43%</td><td>L</td><td>0</td>")
        filas.append(f"<tr><td>{n}</td><td>{l}</td><td>(1700.0)</td><td>{v}</td><td>(1700.0)</td>"
                     f"{pct}<td>{dias[d]}</td><td>{h}h</td></tr>")
    return (f"<html><body><h1>Pronóstico Quiniela</h1><h2>Jornada {jornada}</h2>"
            f"<table>{''.join(filas)}</table></body></html>")


def fixtures(partidos=PARTIDOS):
    r = []
    for n, (l, v, d, h, il, iv) in enumerate(partidos, 1):
        r.append({"fixture": {"id": 1000 + n, "date": f"2026-12-{d}T{h}:00+01:00"},
                  "teams": {"home": {"id": il, "name": l}, "away": {"id": iv, "name": v}}})
    return r


def jornada_31(terminada=True):
    fecha = "2026-12-21T21:00:00+01:00" if terminada else "2026-12-23T21:00:00+01:00"
    return {"titulo": "Jornada 31", "partidos": [
        {"local": "Sevilla", "visitante": "Racing Santander", "idApi": 1, "fecha": "2026-12-19T14:00:00+01:00",
         "manual": True},
        {"local": "Athletic", "visitante": "Betis", "idApi": 2, "fecha": fecha, "manual": True}]}


class LeerQuiniela15(unittest.TestCase):
    def test_lee_los_15_partidos_con_fechas_y_porcentajes(self):
        numero, filas = ja.leer_quiniela15(html_ejemplo(), AHORA)
        self.assertEqual(numero, 32)
        self.assertEqual(len(filas), 15)
        self.assertEqual((filas[0]["local"], filas[0]["visitante"]), ("Aston Villa FC", "Leeds"))
        self.assertEqual(filas[0]["fecha"], datetime(2026, 12, 26, 13, 30, tzinfo=ja.MADRID))
        self.assertEqual(filas[0]["lae"], [55, 25, 20])
        self.assertEqual(filas[14]["plenoL"], [24, 54, 15, 7])   # la "M" vacía sale por diferencia
        self.assertEqual(filas[14]["plenoV"], [7, 16, 34, 43])

    def test_enero_leido_en_diciembre_es_del_año_siguiente(self):
        f = ja.fecha_partido(3, "ene", 18, 30, AHORA)
        self.assertEqual(f.year, 2027)

    def test_si_faltan_partidos_falla(self):
        with self.assertRaises(ja.Fallo):
            ja.leer_quiniela15(html_ejemplo(PARTIDOS[:14]), AHORA)


class QueHacer(unittest.TestCase):
    def test_publica_si_la_actual_ha_terminado(self):
        self.assertIsNone(ja.que_hacer(jornada_31(), {}, 32, AHORA))

    def test_no_hace_nada_si_ya_esta_publicada(self):
        self.assertIn("ya está publicada", ja.que_hacer({"titulo": "Jornada 32"}, {}, 32, AHORA))

    def test_no_hace_nada_si_la_actual_no_ha_terminado(self):
        motivo = ja.que_hacer(jornada_31(terminada=False), {}, 32, AHORA)
        self.assertIn("aún no ha terminado", motivo)
        self.assertIn("Athletic - Betis", motivo)

    def test_un_partido_terminado_segun_directo_cuenta_como_terminado(self):
        j = jornada_31(terminada=False)
        self.assertIsNone(ja.que_hacer(j, {2: "FT"}, 32, AHORA))

    def test_sin_jornada_en_firebase_publica(self):
        self.assertIsNone(ja.que_hacer(None, {}, 32, AHORA))


class Montar(unittest.TestCase):
    eq = Equipos()

    def montar(self, partidos=PARTIDOS, fx=None, ahora=AHORA):
        _, filas = ja.leer_quiniela15(html_ejemplo(partidos), ahora)
        return ja.montar(32, filas, self.eq, fixtures(partidos) if fx is None else fx, ahora)

    def test_jornada_correcta(self):
        j = self.montar()
        self.assertEqual(j["titulo"], "Jornada 32")
        ps = j["partidos"]
        self.assertEqual(len(ps), 15)
        # "Dundee" se resuelve con el partido de API-Football
        self.assertEqual((ps[10]["local"], ps[11]["visitante"]), ("Dundee FC", "Dundee Utd"))
        self.assertEqual(ps[0]["idApi"], 1001)
        self.assertEqual((ps[0]["fuentePct"], ps[0]["origenPct"], ps[0]["manual"]), ("lae", "quiniela15.com", False))
        self.assertTrue(all(p["manual"] is False for p in ps))
        self.assertTrue(j["conPorcentajes"])

    def test_equipo_que_no_esta_en_la_tabla(self):
        mal = [("Equipo Inventado", *PARTIDOS[0][1:])] + PARTIDOS[1:]
        with self.assertRaisesRegex(ja.Fallo, "Equipo Inventado.*no está en datos/equipos.json"):
            self.montar(mal)

    def test_equipo_repetido(self):
        mal = PARTIDOS[:2] + [("Aston Villa FC", "Brighton", 26, "16:00", 66, 51)] + PARTIDOS[3:]
        with self.assertRaisesRegex(ja.Fallo, "Aston Villa ya juega en el partido 1"):
            self.montar(mal)

    def test_fecha_pasada(self):
        with self.assertRaisesRegex(ja.Fallo, "ya ha pasado"):
            self.montar(ahora=datetime(2026, 12, 27, 12, 0, tzinfo=timezone.utc))

    def test_partido_que_no_existe_en_api_football(self):
        fx = [f for f in fixtures() if f["fixture"]["id"] != 1001]
        with self.assertRaisesRegex(ja.Fallo, "partido 1: .* no aparece en API-Football"):
            self.montar(fx=fx)

    def test_fecha_distinta_en_api_football(self):
        fx = fixtures()
        fx[0]["fixture"]["date"] = "2026-12-26T20:30:00+01:00"
        with self.assertRaisesRegex(ja.Fallo, "quiniela15 dice 26/12 13:30 y API-Football 26/12 20:30"):
            self.montar(fx=fx)

    def test_avisa_de_todos_los_errores_a_la_vez(self):
        mal = [("Equipo Inventado", *PARTIDOS[0][1:])] + PARTIDOS[1:]
        try:
            self.montar(mal, ahora=datetime(2026, 12, 27, 12, 0, tzinfo=timezone.utc))
        except ja.Fallo as e:
            self.assertIn("no está en datos/equipos.json", str(e))
            self.assertIn("ya ha pasado", str(e))
        else:
            self.fail("debía fallar")


if __name__ == "__main__":
    unittest.main()
