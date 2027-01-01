"""Append the actual MSBuild compile/link commands to the shared build record."""
import argparse
import json
from pathlib import Path
import re
import sys


def command_entries(build, target):
    """MSBuild's tracker logs contain the executed command lines, not inferred flags."""
    for tool in ('CL', 'link'):
        logs = [p for p in build.rglob('*.command.*.tlog')
                if p.name.lower().startswith(tool.lower() + '.') and target + '.tlog' in p.parts]
        if not logs:
            raise ValueError(f'Commandes natives absentes : {target}/{tool}')
        for log in sorted(logs):
            roots = None
            for line in log.read_text(encoding='utf-16').splitlines():
                if line.startswith('^'):
                    roots = line[1:]
                elif line.strip():
                    if roots is None:
                        raise ValueError(f'Journal MSBuild invalide : {log}')
                    yield dict(target=target, tool=tool, inputs=roots, commandLine=line,
                               tracker=str(log.relative_to(build)))


def check_record(record):
    # Each requested definition has a primary generated header. Extra Faust
    # invocations (EQ controls and shared spectral kernels) are separate.
    expected = {f'd{i}.hpp' for i in range(record['requestedDefinitions'])}
    outputs = [Path(arg).name for entry in record['faust']
               for i, arg in enumerate(entry['argv']) if i > 0 and entry['argv'][i - 1] == '-o']
    actual = [name for name in outputs if re.fullmatch(r'd[0-9]+\.hpp', name)]
    if set(actual) != expected or len(actual) != len(expected) or not expected <= record['generated'].keys() or not record['generated'] or not record['native']:
        raise ValueError('Preuve de compilation incomplète')
    if not expected and record['faust']:
        raise ValueError('Compilation Faust inattendue pour un graphe sans DSP')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--generated', required=True, type=Path)
    parser.add_argument('--build', required=True, type=Path)
    args = parser.parse_args()
    generated, build = args.generated.resolve(), args.build.resolve()
    sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'experiments/qt-faust/portable'))
    from compile_options import write_record
    path = generated / 'compile-options.json'
    record = json.loads(path.read_bytes())
    if record['native']:
        raise ValueError('Compilation native déjà enregistrée')
    compiler_files = list((build / 'CMakeFiles').glob('*/CMakeCXXCompiler.cmake'))
    if len(compiler_files) != 1:
        raise ValueError('Identification du compilateur CMake absente ou ambiguë')
    cmake = compiler_files[0].read_text(encoding='utf-8')
    for key, field in [('CMAKE_CXX_COMPILER', 'cxxPath'), ('CMAKE_CXX_COMPILER_VERSION', 'cxxVersion')]:
        match = re.search(r'set\(' + key + r' "([^"]+)"\)', cmake)
        if not match:
            raise ValueError(f'Identité du compilateur absente : {key}')
        record['toolchain'][field] = match[1]
    record['native'] = [entry for target in ('Studio', 'StudioWindow') for entry in command_entries(build, target)]
    check_record(record)
    write_record(record, path)


if __name__ == '__main__':
    main()
