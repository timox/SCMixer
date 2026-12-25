import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

from bench_model import prepare_model
from catalog import MODELS, selection
from test_profile import default, REFERENCE


class CatalogTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        self.folder = self.out / "models"
        self.folder.mkdir()
        patcher = patch("catalog.MODELS", self.folder)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_batch(self):
        with self.assertRaisesRegex(ValueError, "vide"):
            selection("all")
        for name in ("mix-4", "mix-4-vcf"):
            (self.folder / (name + ".json")).touch()
        self.assertEqual(selection("mix-4.json"), ["mix-4"])
        self.assertEqual(selection("mix-4-vcf, mix-4.json"), ["mix-4-vcf", "mix-4"])
        self.assertEqual(selection("all"), ["mix-4", "mix-4-vcf"])
        for invalid in ["", "mix-4,", "../mix-4", "mix-4,mix-4.json", "mix-4,all", "missing"]:
            with self.assertRaises(ValueError):
                selection(invalid)
        (self.folder / "all.json").touch()
        with self.assertRaises(ValueError):
            selection("all")

    def test_isolation(self):
        payload = default() | dict(model=REFERENCE, modelName="Mes platines")
        file = self.folder / "mix-4.json"
        file.write_text(json.dumps(payload), encoding="utf-8")
        graph = prepare_model({"library": "mix-4"}, self.out, False)
        self.assertEqual(graph, payload["graph"])
        result = json.loads((self.out / "model.json").read_bytes())
        self.assertEqual(result["name"], "mix-4")
        self.assertEqual(result["model"], REFERENCE)
        self.assertEqual(result["layout"], payload["layout"])
        for invalid in ["../mix-4", "missing", "mix-4.json"]:
            with self.assertRaises(ValueError):
                prepare_model({"library": invalid}, self.out, False)
        with self.assertRaises(ValueError):
            prepare_model({"library": "mix-4", "model": "{}"}, self.out, False)
        with self.assertRaises(ValueError):
            prepare_model({"library": "mix-4"}, self.out, True)
        file.write_text(json.dumps(default()), encoding="utf-8")
        self.assertEqual(prepare_model({"library": "mix-4"}, self.out, False), default()["graph"])
        with self.assertRaises(ValueError):
            prepare_model({"model": file.read_text(encoding="utf-8")}, self.out, False)
        file.write_text(json.dumps(default() | dict(model={})), encoding="utf-8")
        with self.assertRaises(ValueError):
            prepare_model({"library": "mix-4"}, self.out, False)


class PublishedModels(unittest.TestCase):
    def test_published_exports(self):
        if any(MODELS.glob("*.json")):
            for name in selection("all"):
                with self.subTest(name=name), TemporaryDirectory() as tmp:
                    prepare_model({"library": name}, Path(tmp), False)
