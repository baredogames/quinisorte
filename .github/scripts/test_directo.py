"""Tests sin conexión del directo.  python -m unittest discover -s .github/scripts"""
import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import directo as d  # noqa: E402

INICIO = datetime(2026, 12, 19, 13, 0, tzinfo=timezone.utc)  # 14:00 en Madrid
EJEMPLO = Path(__file__).resolve().parents[2] / "test" / "datos" / "directo_ejemplo.json"


class Plan(unittest.TestCase):
    partidos = [(1, INICIO), (2, INICIO + timedelta(hours=2, minutes=40))]

    def test_antes_de_tiempo_espera_o_termina(self):
        ids, sig = d.plan(self.partidos, {}, INICIO - timedelta(minutes=30))
        self.assertEqual(ids, [])
        self.assertEqual(sig, INICIO - d.ANTES)          # espera hasta 15 min antes
        ids, sig = d.plan(self.partidos, {}, INICIO - timedelta(hours=3))
        self.assertEqual((ids, sig), ([], None))        # falta mucho: termina, no gasta

    def test_en_juego_cada_minuto(self):
        ahora = INICIO + timedelta(minutes=10)
        ids, sig = d.plan(self.partidos, {1: "1H"}, ahora)
        self.assertEqual(ids, [1])
        self.assertEqual(sig, ahora + timedelta(seconds=d.CADA))
        self.assertEqual(d.plan(self.partidos, {}, INICIO - timedelta(minutes=14))[0], [1])
        self.assertEqual(d.plan(self.partidos, {}, INICIO - timedelta(minutes=20))[0], [])

    def test_terminados_no_se_piden(self):
        ahora = INICIO + timedelta(hours=2)
        ids, sig = d.plan(self.partidos, {1: "FT"}, ahora)
        self.assertEqual(ids, [])
        self.assertEqual(sig, self.partidos[1][1] - d.ANTES)  # espera al siguiente partido

    def test_relleno_de_partidos_terminados_sin_resultado(self):
        ahora = INICIO + timedelta(hours=5)
        # 1: sin datos en directo/ -> se rellena; 2: aún en ventana -> no (lo lleva el bucle)
        self.assertEqual(d.relleno(self.partidos, {}, ahora), [1])
        # se quedó a medias (2H) -> se rellena; ya terminado o aplazado -> no
        self.assertEqual(d.relleno(self.partidos, {1: "2H"}, ahora), [1])
        self.assertEqual(d.relleno(self.partidos, {1: "FT"}, ahora), [])
        self.assertEqual(d.relleno(self.partidos, {1: "PST"}, ahora), [])
        # antes de que acabe su ventana no se rellena
        self.assertEqual(d.relleno(self.partidos, {}, INICIO + timedelta(hours=2)), [])

    def test_como_mucho_3_horas(self):
        ids, sig = d.plan([(1, INICIO)], {1: "2H"}, INICIO + timedelta(hours=3, minutes=1))
        self.assertEqual((ids, sig), ([], None))

    def test_partidos_de_la_jornada(self):
        j = {"partidos": [{"idApi": 5, "fecha": "2026-12-19T14:00:00+01:00"}, {"local": "sin id"}, None]}
        self.assertEqual(d.partidos_jornada(j), [(5, INICIO)])
        self.assertEqual(d.partidos_jornada(None), [])


class Recorte(unittest.TestCase):
    def test_conserva_lo_que_usa_la_app_y_quita_lo_demas(self):
        ejemplo = json.loads(EJEMPLO.read_text(encoding="utf-8"))
        completo = {**ejemplo, "lineups": [{"x": 1}] * 2, "players": [{"x": 1}] * 2, "score": {},
                    "fixture": {**ejemplo["fixture"], "referee": "X", "venue": {"name": "Y"}}}
        r = d.recortar(completo)
        self.assertEqual(set(r), {"fixture", "league", "teams", "goals", "events", "statistics"})
        self.assertEqual(set(r["fixture"]), {"id", "date", "status"})
        self.assertEqual(r["events"], ejemplo["events"])
        self.assertEqual(r["statistics"], ejemplo["statistics"])
        self.assertLess(len(json.dumps(r)), 10_000)


if __name__ == "__main__":
    unittest.main()
