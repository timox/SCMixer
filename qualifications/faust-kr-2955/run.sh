#!/usr/bin/env bash
set -euo pipefail
ulimit -s 262144
python3 -B prepare.py
python3 -B compile_rest.py
python3 -B rest.py
python3 -B compile_speed.py
python3 -B speed.py
python3 -B filter-base.py
python3 -B compile-filter-mod.py
python3 -B filter-mod.py
python3 -B filter-sc.py
python3 -B verdict.py
python3 -B base-bench.py
python3 -B bench_speed.py
python3 -B bench_filter.py
