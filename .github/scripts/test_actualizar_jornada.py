"""Tests sin conexión del Action.  python -m unittest discover -s .github/scripts"""
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import actualizar_jornada as aj  # noqa: E402

AHORA = datetime(2026, 12, 18, 18, 0, tzinfo=timezone.utc)
EQ = aj.Equipos()


def fixture(fid, h, hn, a, an, fecha="2026-12-19T14:00:00+01:00"):
    return {"fixture": {"id": fid, "date": fecha},
            "teams": {"home": {"id": h, "name": hn}, "away": {"id": a, "name": an}}}


class ApiFalsa:
    """Simula API-Football y cuenta las peticiones."""

    def __init__(self, fixtures=None, odds=None):
        self.fixtures, self.odds, self.peticiones, self.llamadas = fixtures or {}, odds or {}, 0, []

    def get(self, ruta, **q):
        self.peticiones += 1
        self.llamadas.append((ruta, q))
        if ruta == "fixtures":
            return self.fixtures.get(q.get("league") or ("team", q.get("team")), [])
        if ruta == "odds":
            return self.odds.get(q["fixture"], [])
        return []


def odds(*casas):
    return [{"bookmakers": [{"name": f"c{i}", "bets": [{"id": 1, "values": [
        {"value": "Home", "odd": str(h)}, {"value": "Draw", "odd": str(d)}, {"value": "Away", "odd": str(a)}]}]}
        for i, (h, d, a) in enumerate(casas)]}]


class TablaEquipos(unittest.TestCase):
    def test_nombres_de_la_jornada_31_en_todas_las_fuentes(self):
        lae = ["SEVILLA", "RACING S.", "VALENCIA", "ESPANYOL", "OSASUNA", "VILLARREAL", "BARCELONA",
               "R.SOCIEDAD", "RAYO", "MÁLAGA", "CELTA", "AT.MADRID", "ALAVÉS", "ELCHE", "DEPORTIVO",
               "R.MADRID", "BURGOS", "GIRONA", "CASTELLÓN", "GRANADA", "CEUTA", "EIBAR", "SABADELL",
               "LAS PALMAS", "SPORTING", "LEGANÉS", "TENERIFE", "R.OVIEDO", "ATH.CLUB", "BETIS"]
        q15 = ["R. Santander", "R. Sociedad", "At. Madrid", "Real Madrid", "Sporting Gijón",
               "Real Oviedo", "Athletic", "Málaga", "Alavés", "Castellón", "Leganés"]
        app = ["Racing Santander", "Villareal", "R.Sociedad", "Rayo Vallecano", "Malaga"]
        for n in lae + q15 + app:
            with self.subTest(n=n):
                self.assertIsNotNone(EQ.id_de(n), f"'{n}' no está en datos/equipos.json")
        self.assertEqual(EQ.id_de("RACING S."), EQ.id_de("R. Santander"))
        self.assertEqual(EQ.id_de("Villareal"), 533)

    def test_nombres_recortados_de_la_web_de_loterias(self):
        # Tal como salen en "Pronósticos más apostados" (jornada 31)
        web = {"Sevilla (M)": 536, "Racing S...": 4665, "Valencia (...": 532, "Espanyol ...": 540,
               "Osasuna (...": 727, "Villarreal ...": 533, "Barcelon...": 529, "Real Soci...": 548,
               "Rayo Vall...": 728, "Málaga (M)": 535, "Celta (M)": 538, "At. Madri...": 530,
               "Alavés (M)": 542, "Elche (M)": 797, "Deportivo...": 544, "Real Mad...": 541,
               "Burgos (M)": 9580, "Girona (M)": 547, "Castellón...": 5254, "Granada (...": 715,
               "Ceuta (M)": 10139, "Eibar (M)": 545, "Sabadell ...": 9593, "Las Palm...": 534,
               "Sporting ...": 731, "Leganés (...": 537, "Tenerife (...": 719, "R. Oviedo ...": 718,
               "Athletic ...": 531, "Betis (M)": 543}
        for n, i in web.items():
            with self.subTest(n=n):
                self.assertEqual(EQ.id_de(n), i)

    def test_celta_no_se_confunde_con_el_filial(self):
        fx = [fixture(1, 9571, "Celta de Vigo II", 999, "Otro"), fixture(2, 538, "Celta Vigo", 530, "Atletico Madrid")]
        f, como = aj.emparejar("CELTA", "AT.MADRID", fx, EQ)
        self.assertEqual(f["fixture"]["id"], 2)
        self.assertEqual(como, "tabla")

    def test_equipo_desconocido_por_parecido_y_avisa(self):
        fx = [fixture(7, 5000, "Real Murcia", 541, "Real Madrid")]
        f, como = aj.emparejar("Murcia", "R.MADRID", fx, EQ)
        self.assertEqual(f["fixture"]["id"], 7)
        self.assertIn("Murcia", como)


class Estimacion(unittest.TestCase):
    def test_normaliza_y_suma_100(self):
        (p1, px, p2), casas = aj.estimar(odds((2.2, 3.3, 3.4)))
        self.assertEqual(casas, 1)
        self.assertAlmostEqual(p1 + px + p2, 100, delta=0.15)
        self.assertEqual((round(p1), round(px), round(p2)), (43, 29, 28))

    def test_media_de_varias_casas_y_sin_cuotas(self):
        (p1, _, _), casas = aj.estimar(odds((1.5, 4, 6), (1.6, 4, 5.5)))
        self.assertEqual(casas, 2)
        self.assertGreater(p1, 60)
        self.assertIsNone(aj.estimar([]))


class CuandoConsultar(unittest.TestCase):
    base = {"local": "A", "visitante": "B", "idApi": 1, "fecha": "2026-12-20T21:00:00+01:00"}

    def caso(self, **extra):
        return aj.necesita_cuotas({**self.base, **extra}, AHORA)[0]

    def test_reglas(self):
        self.assertTrue(self.caso())
        self.assertFalse(self.caso(manual=True))
        self.assertFalse(self.caso(fuentePct="lae"))
        self.assertFalse(self.caso(idApi=None))
        self.assertFalse(self.caso(fecha="2026-12-18T12:00:00+01:00"))  # ya empezó
        self.assertFalse(self.caso(fecha="2027-01-10T12:00:00+01:00"))  # falta mucho
        self.assertFalse(self.caso(estimadoT=aj.ms(AHORA - timedelta(hours=2))))
        self.assertTrue(self.caso(estimadoT=aj.ms(AHORA - timedelta(hours=13))))
        self.assertFalse(self.caso(estimadoIntento=aj.ms(AHORA - timedelta(hours=1))))


class Clave(unittest.TestCase):
    def test_limpia_y_describe_sin_mostrarla(self):
        k = "0123456789abcdef0123456789abcdef"
        self.assertEqual(aj.limpiar_clave(f' "{k}"\n'), k)
        self.assertIn("formato correcto", aj.describir_clave(k))
        self.assertIn("FORMATO RARO", aj.describir_clave("APIFOOTBALL_KEY=" + k))
        self.assertNotIn(k, aj.describir_clave(k))


class Proceso(unittest.TestCase):
    def test_sin_nada_que_hacer_no_gasta_peticiones(self):
        j = {"partidos": [
            {"local": "SEVILLA", "visitante": "RACING S.", "idApi": 1, "fecha": "2026-12-19T14:00:00+01:00",
             "estimadoT": aj.ms(AHORA - timedelta(hours=1)), "fuentePct": "estimado"},
            {"local": "BETIS", "visitante": "ELCHE", "idApi": 2, "fecha": "2026-12-19T14:00:00+01:00", "manual": True},
            {"local": "GETAFE", "visitante": "LEVANTE", "idApi": 3, "fecha": "2026-12-19T14:00:00+01:00", "fuentePct": "lae"},
        ]}
        api = ApiFalsa()
        self.assertEqual(aj.procesar(j, api, EQ, AHORA, lambda s: None), {})
        self.assertEqual(api.peticiones, 0)

    def test_busca_ids_y_estima_sin_tocar_manual(self):
        j = {"partidos": [
            {"local": "SEVILLA", "visitante": "RACING S.", "p1": 33, "pX": 33, "p2": 34},
            {"local": "BURGOS", "visitante": "GIRONA", "p1": 33, "pX": 33, "p2": 34},
            {"local": "BETIS", "visitante": "ELCHE", "p1": 50, "pX": 30, "p2": 20, "manual": True, "fuentePct": "lae"},
        ]}
        api = ApiFalsa(
            fixtures={140: [fixture(10, 536, "Sevilla", 4665, "Racing Santander"),
                            fixture(30, 543, "Real Betis", 797, "Elche")],
                      141: [fixture(20, 9580, "Burgos", 547, "Girona", "2026-12-19T18:30:00+01:00")]},
            odds={10: odds((1.53, 4.5, 5.5)), 20: []})
        c = aj.procesar(j, api, EQ, AHORA, lambda s: None)
        self.assertEqual(c["partidos/0/idApi"], 10)
        self.assertEqual(c["partidos/1/idApi"], 20)
        self.assertEqual(c["partidos/0/fuentePct"], "estimado")
        self.assertIn("partidos/1/estimadoIntento", c)       # Burgos aún sin cuotas
        self.assertEqual(c["partidos/2/idApi"], 30)          # al manual solo se le rellena el id que faltaba
        self.assertFalse([k for k in c if k.startswith("partidos/2/") and k != "partidos/2/idApi"
                          and k != "partidos/2/fecha"])      # ...y sus % no se tocan
        # 2 de fixtures (Primera, Segunda) + 2 de cuotas (Sevilla, Burgos)
        self.assertEqual(api.peticiones, 4)

    def test_no_pide_segunda_si_todo_esta_en_primera(self):
        j = {"partidos": [{"local": "SEVILLA", "visitante": "RACING S.", "manual": True}]}
        api = ApiFalsa(fixtures={140: [fixture(10, 536, "Sevilla", 4665, "Racing Santander")]})
        aj.procesar(j, api, EQ, AHORA, lambda s: None)
        self.assertEqual([q.get("league") for _, q in api.llamadas], [140])


if __name__ == "__main__":
    unittest.main()
