import hashlib
import json
import os
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

from compile_options import model_options, run_faust, sha256, validate_model_compilation


class CompileOptionsTest(unittest.TestCase):
    def test_selected_model(self):
        model = '{"model":"stress8"}\n'
        sources = ("bench_faust.py", "Headless.cpp", "portable_defs.py", "bench.py")
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "compile-options.json"
            dsp = Path(directory) / "d0.dsp"
            dsp.write_text("process = _;")
            plan = [{"ctrl": None, "dsp": dsp}]
            digest = sha256(dsp)
            record = {"modelSha256": "a" * 64, "toolchain": {"faustVersion": "tested"}}
            chosen = {"candidate": "mcd0-dlt32", "faustOptions": ["-scal", "-mcd", "0", "-dlt", "32"],
                      "cxxFlags": ["-std=c++17", "-O3", "-ffp-contract=off", "-mfma"],
                      "sourceCommit": "b" * 40, "manifestSha256": "c" * 64,
                      "modelSha256": record["modelSha256"], "toolchain": record["toolchain"],
                      "benchmarkSources": {name: sha256(Path(__file__).with_name(name)) for name in sources},
                      "measurement": {"candidate": "mcd0-dlt32", "blocks": 27000},
                      "faustInvocations": [{"source": dsp.name, "sourceSha256": digest}],
                      "generated": {"d0.hpp": "d" * 64}}
            data = {"modelSourceSha256": hashlib.sha256(model.encode()).hexdigest(),
                    "targets": {"windows-x64-fma": chosen}}
            path.write_text(json.dumps(data))
            self.assertEqual(model_options(path, model.replace("\n", "\r\n")), chosen)
            validate_model_compilation(chosen, record, plan)
            # Per-definition options are part of the selected compilation identity.
            plan[0]["environment"] = {"FAUST_OPT": "FAUST_SIG_NO_NORM"}
            with self.assertRaisesRegex(ValueError, "Sources Faust effectives"):
                validate_model_compilation(chosen, record, plan)
            chosen["faustInvocations"][0]["environment"] = plan[0]["environment"]
            validate_model_compilation(chosen, record, plan)
            with self.assertRaisesRegex(ValueError, "correspond pas au modèle"):
                model_options(path, model + " ")
            with self.assertRaisesRegex(ValueError, "Sources Faust effectives"):
                validate_model_compilation(chosen, record, [dict(plan[0], descriptor={"precision": "double"})])
            dsp.write_text("process = +;")
            with self.assertRaisesRegex(ValueError, "Sources Faust effectives"):
                validate_model_compilation(chosen, record, plan)
            chosen["benchmarkSources"]["portable_defs.py"] = "0" * 64
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "Source du générateur"):
                model_options(path, model)
            data["targets"]["windows-x64-fma"] = None
            path.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "absentes"):
                model_options(path, model)


    def test_scoped_faust_environment(self):
        with tempfile.TemporaryDirectory() as directory:
            dsp = Path(directory) / "d0.dsp"
            dsp.write_text("process = _;")
            log = {"faust": []}
            observed = []
            def runner(*args, cwd, env):
                observed.append(env.get("FAUST_OPT"))
            with patch.dict(os.environ, {}, clear=True):
                for env in ({}, {"FAUST_OPT": "FAUST_SIG_NO_NORM"}, {}):
                    run_faust(log, runner, ["faust"], dsp, cwd=directory, environment=env)
                self.assertEqual(observed, [None, "FAUST_SIG_NO_NORM", None])
                self.assertNotIn("FAUST_OPT", os.environ)
                self.assertEqual([x.get("environment", {}) for x in log["faust"]], [{}, {"FAUST_OPT": "FAUST_SIG_NO_NORM"}, {}])
                os.environ["FAUST_OPT"] = "FAUST_SIG_NO_NORM"
                with self.assertRaisesRegex(ValueError, "ambiant interdit"):
                    run_faust(log, runner, ["faust"], dsp, cwd=directory)
                self.assertEqual(len(observed), 3)


if __name__ == "__main__":
    unittest.main()
