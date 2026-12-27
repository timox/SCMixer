import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from compile_options import model_options


class CompileOptionsTest(unittest.TestCase):
    def test_selected_model(self):
        model = '{"model":"stress8"}\n'
        chosen = {"candidate": "mcd0-dlt32", "faustOptions": ["-scal", "-mcd", "0", "-dlt", "32"],
                  "cxxFlags": ["-std=c++17", "-O3", "-ffp-contract=off", "-mfma"]}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "compile-options.json"
            data = {"modelSourceSha256": hashlib.sha256(model.encode()).hexdigest(),
                    "targets": {"windows-x64-fma": chosen}}
            path.write_text(json.dumps(data))
            self.assertEqual(model_options(path, model.replace("\n", "\r\n")), chosen)
            with self.assertRaises(ValueError):
                model_options(path, model + " ")
            data["targets"]["windows-x64-fma"] = None
            path.write_text(json.dumps(data))
            with self.assertRaises(ValueError):
                model_options(path, model)


if __name__ == "__main__":
    unittest.main()
