"""Compile one checked SCMixer host model using the shared Faust toolchain."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent


def folder(name):
    if (not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 _-]{0,59}', name) or name.endswith(' ')
            or re.fullmatch(r'con|prn|aux|nul|com[1-9]|lpt[1-9]', name, re.I)):
        raise ValueError("Nom de modèle invalide")
    path = ROOT / 'vst' / name / 'model.json'
    if path.resolve() != path:
        raise ValueError("Lien symbolique interdit")
    return path


def uid(key):
    digest = hashlib.sha256(('timox/SCMixer/vst/' + key).encode()).hexdigest()
    return ','.join('0x' + digest[i:i+8] for i in range(0, 32, 8))


def host_parameters(graph, layout, tables, interface=None):
    """Keep legacy DSP keys. Each editable insert gets its own executor switch."""
    keys = [tables['keys'][c['value']] for c in tables['controls']]
    identities = keys.copy()
    extras = []
    by_key = {key: i for i, key in enumerate(tables['keys'])}
    constants = set(layout.get('interface', {}).get('constants', []))
    slots = {tables['keys'][row['bypass']]: row['bypass']
             for row in tables['ops'] if row['bypass'] >= 0}
    for lane in graph['lanes']:
        for index, op in enumerate(lane['ops']):
            if not op.get('inserted') or (interface is None and op['family'] + '.active' in constants):
                continue
            key = f"{lane['id']}:{index}:@bypass"
            if key not in slots or key in keys or not op.get('id'):
                raise ValueError(f'Contournement sans liaison unique : {key}')
            extras.append((slots[key], index + 1, False))
            keys.append(key)
            # The slot belongs to this build, but automation follows the stable step.
            identities.append(f"step:{op['id']}:@bypass")
        # The dry/wet gain is an executor value of the summing operation.
        if interface is not None or 'band.level' not in constants:
            for index, band in enumerate(lane.get('bands', [])):
                gain = band['gain']
                key = f"{lane['id']}:{gain['op']}:{gain['control']}"
                if key not in by_key or key in keys or not band.get('id'):
                    raise ValueError(f'Niveau de branche sans liaison unique : {key}')
                extras.append((by_key[key], index + 1, True))
                keys.append(key)
                identities.append(f"band:{band['id']}:level")
    automatable = [True] * len(keys)
    if interface is not None:
        bindings = {binding['key']: binding for binding in interface}
        if len(bindings) != len(interface) or set(bindings) != set(keys):
            raise ValueError('Interface hôte différente des slots exécutables')
        identities = [bindings[key]['identity'] for key in keys]
        automatable = [bindings[key]['automatable'] for key in keys]
    ids = []
    for identity in identities:
        tag = int(hashlib.sha256(identity.encode()).hexdigest()[:8], 16) & 0x7fffffff
        if not tag or tag in ids:
            raise ValueError(f'Collision ParamID {identity}')
        ids.append(tag)
    return keys, ids, extras, automatable


def fixed_lookahead(definitions, descriptor_dir):
    """Use the compiler-resolved trusted descriptors, not names in the model."""
    result = []
    for i, definition in enumerate(definitions):
        latency = {}
        if definition.get('faust'):
            descriptor = json.loads((descriptor_dir / f'd{i}.native.json').read_bytes())
            latency = descriptor.get('latency', {})
        window = latency.get('lookaheadWindowMs', 0)
        windows = latency.get('lookaheadWindows', 0)
        if bool(window) != bool(windows) or window < 0 or windows < 0 or type(windows) is not int:
            raise ValueError('Contrat de lookahead fixe incomplet')
        result.append((window / 1000, windows))
    return result


def main():
    parser = argparse.ArgumentParser()
    for arg in ('scmixer', 'tools', 'fc', 'out'):
        parser.add_argument('--' + arg, required=True, type=lambda s: Path(s).resolve())
    parser.add_argument('name')
    args = parser.parse_args()
    model = folder(args.name)
    subprocess.run(['node', HERE / 'check.mjs', model, args.name], cwd=args.scmixer, check=True)
    data = json.loads(model.read_bytes())
    graph = data['graph']
    tools = json.loads(args.tools.read_bytes())
    portable = args.scmixer / 'experiments/qt-faust/portable'
    sys.path.insert(0, str(portable))
    from portable_defs import generate_dsps
    from graph_data import write_graph_data
    from compile_options import new_record, record_generated, write_record, faust_libraries
    out = args.out
    out.mkdir(parents=True, exist_ok=False)
    record = new_record(model, 'vst3-windows-x64', tools['faust'], None, args.fc)
    record.update(engine='Faust', scope='faust-and-native-vst3', requestedDefinitions=len(graph['defs']))
    controls = generate_dsps(graph['defs'], out / 'work', out, tools['sclang'], tools['faust'],
                             tools['lib'], args.fc, vectorize=False, record=record)
    from profile_data import probe_points
    points = probe_points(graph, data['layout'])
    tables = write_graph_data(graph, controls, out, points)
    # Frame 0 is always the actual plugin output (including host bypass).
    # All other strips have their own signals, in graph order, after the points.
    lanes = graph['lanes']
    output = next(i for i, lane in enumerate(lanes) if lane['id'] == graph['host']['output']['lane'])
    widths = ','.join(str(lane['width']) for lane in lanes)
    (out / 'MeterConfig.h').write_text(
        '#pragma once\nnamespace studio {\n'
        f'inline constexpr int meterPoints = {len(points)}, outputStrip = {output}, stripCount = {len(lanes)};\n'
        f'inline constexpr int stripWidths[] = {{{widths}}};\n'
        'constexpr int stripAt(int i) { return i < outputStrip ? i : i + 1; }\n'
        '}\n')
    studio = {k: data[k] for k in ('graph', 'layout', 'modelName')}
    interface = data.get('hostInterface')
    studio['keys'], ids, extras, automatable = host_parameters(graph, data['layout'], tables, interface)
    studio['explicitInterface'] = interface is not None
    if interface is not None:
        studio['parameterSlots'] = interface
    studio['eq'] = json.loads((args.scmixer / 'engine/src/contract/portable-eq.json').read_bytes())
    (out / 'studio.json').write_text(json.dumps(studio, allow_nan=False), encoding='utf8')
    rows = ','.join(f'{{{slot},{number},{int(level)}}}' for slot, number, level in extras)
    lookahead = fixed_lookahead(graph['defs'], out / 'work/build/synthdefs')
    latency_rows = ','.join(f'{{{seconds}f,{windows}}}' for seconds, windows in lookahead)
    identity_suffix = '/instance-interface-v1' if interface is not None else ''
    (out / 'Model.h').write_text(
        f'#define MODEL_NAME "{args.name}"\n'
        f'static DECLARE_UID(ProcessorUid,{uid(args.name + identity_suffix + "/processor")});\n'
        f'static DECLARE_UID(ControllerUid,{uid(args.name + identity_suffix + "/controller")});\n'
        'struct ExecutorControl { int value, number; bool level; };\n'
        'struct FixedLookahead { float seconds; int windows; };\n'
        f'inline constexpr std::array<FixedLookahead, {len(lookahead)}> lookahead = {{{{{latency_rows}}}}};\n'
        f'inline constexpr std::array<ExecutorControl, {len(extras)}> extras = {{{{{rows}}}}};\n'
        'inline constexpr unsigned tags[] = {' + ','.join(map(str, ids or [0])) + '};\n'
        'inline constexpr bool hostAutomatable[] = {' + ','.join(str(int(v)) for v in automatable or [False]) + '};\n')
    (out / 'config.cmake').write_text(
        f'set(MODEL "{args.name}")\nset(PORTABLE "{portable.as_posix()}")\n'
        f'set(FAUST_INCLUDE "{Path(tools["include"]).as_posix()}")\n', encoding='utf8')
    record_generated(record, sorted([*out.glob('*.h'), *out.glob('*.hpp')]))
    record['faustLibraries'] = faust_libraries(out / 'work/build/faust')
    # The record is finalized only after successful native compilation.
    write_record(record, out / 'compile-options.json')


if __name__ == '__main__':
    main()
