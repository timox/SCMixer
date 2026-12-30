import os
from pathlib import Path
import subprocess
import sys
import unittest


@unittest.skipUnless(sys.platform == "linux", "Linux process groups")
class CompilerLifetime(unittest.TestCase):
    def test_timeout_reaps_compiler_and_child(self):
        compiler = """import os, subprocess, sys
p = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)'])
print(os.getpid(), p.pid, flush=True)
p.wait()
"""
        with subprocess.Popen([sys.executable, Path(__file__).with_name("audition_supervisor.py"),
                               sys.executable, "-c", compiler], stdout=subprocess.PIPE, text=True) as owner:
            pids = owner.stdout.readline().split()
            self.assertEqual(len(pids), 2)
            owner.terminate()
            self.assertNotEqual(owner.wait(timeout=5), 0)
            for pid in pids:
                with self.assertRaises(ProcessLookupError):
                    os.kill(int(pid), 0)
