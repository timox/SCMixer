"""Compile the editor's temporary file host in an empty working directory."""
import json
import os
from pathlib import Path
import subprocess
import sys

from portable_defs import generate_dsps, ROOT, HERE
from graph_data import write_graph_data
import spectral_fft


def build(content, tools, out, auxiliary):
    plan = json.loads(subprocess.check_output(
        ['node', ROOT / 'engine/tools/audition-vst.mjs', *(['--sidechain'] if auxiliary else [])],
        input=content, timeout=30))
    graph = plan['graph']
    definitions = graph['defs'] + plan['readers']
    controls = generate_dsps(definitions, out / 'work', out, tools['sclang'], tools['faust'],
                             tools['lib'], Path(tools['fc']) if tools['fc'] else None, vectorize=False)
    write_graph_data(graph, controls, out)
    subprocess.run([tools['cxx'], '-std=c++20', '-pthread', '-O2', '-ffp-contract=off', '-DNOMINMAX',
                    *(['-municode'] if os.name == 'nt' else []),
                    '-I', out, '-I', HERE, '-I', tools['include'],
                    *(f'-I{path}' for path in tools['includes']), HERE / 'Audition.cpp',
                    *spectral_fft.flags(out), *tools['libraries'], '-o', out / 'audition.exe'],
                   check=True, timeout=600)


if __name__ == '__main__':
    if sys.platform == 'linux' and '--worker' not in sys.argv[2:]:
        from audition_supervisor import supervise_linux
        sys.exit(supervise_linux([sys.executable, *sys.argv, '--worker']))
    if os.name == 'nt':
        from audition_supervisor import own_windows_job
        own_windows_job()
    try:
        build(sys.stdin.buffer.read(), json.loads(Path(sys.argv[1]).read_bytes()), Path.cwd(),
              '--sidechain' in sys.argv[2:])
    except subprocess.CalledProcessError as error:
        # Keep the originating tool's stderr visible in the editor.
        sys.exit(error.returncode)
