"""Compile the two base classes once for the existing alternating CPU measurements."""
import json
import os
from pathlib import Path
import subprocess

w = Path.cwd()
for e in json.loads(Path("rest.json").read_text())["effects"]:
    d = w/e["id"]
    for n in ("original", "candidate"):
        cmd = ["g++","-std=c++17","-O3","-ffp-contract=off","-I",str(d),"-I",str(w/"benchinc"),"-I",os.environ["FAUST_INCLUDE"],"-DCLASS="+n,'-DHEADER="'+n+'.hpp"',"bench.cpp","-o",str(d/(n+".bench"))]
        subprocess.run(cmd, check=True, timeout=240)
