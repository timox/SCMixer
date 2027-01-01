import base64
import gzip
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from stage import stage
from generate import host_parameters
from native_record import command_entries, check_record


class StageTest(unittest.TestCase):
    def test_stage_ids(self):
        def parameters(order, frozen=False):
            ops = [dict(id=i, family='fx', inserted=True) for i in order]
            graph = dict(lanes=[dict(id='host', ops=ops)])
            layout = dict(interface=dict(constants=['fx.active'] if frozen else []))
            tables = dict(keys=['host:0:gain', 'host:0:@bypass', 'host:1:@bypass'],
                          controls=[dict(value=0)], ops=[dict(bypass=i) for i in (-1, 1, 2)])
            return host_parameters(graph, layout, tables)
        keys, ids, slots, flags = parameters(['a', 'b'])
        self.assertEqual(keys, ['host:0:gain', 'host:0:@bypass', 'host:1:@bypass'])
        self.assertEqual(slots, [(1, 1, False), (2, 2, False)])
        self.assertNotEqual(ids[1], ids[2])
        self.assertEqual(parameters(['b', 'a'])[1], [ids[0], ids[2], ids[1]])
        self.assertEqual(parameters(['a', 'b'], True), (keys[:1], ids[:1], [], [True]))
        with self.assertRaises(ValueError):
            parameters(['a', 'a'])

    def test_explicit_instance_identity(self):
        def parameters(order):
            ops = [dict(id=i, family='fx', inserted=True) for i in order]
            graph = dict(lanes=[dict(id='host', ops=ops)])
            keys = [f'host:{i}:{control}' for i in range(2) for control in ('gain', '@bypass')]
            tables = dict(keys=keys, controls=[dict(value=i) for i in (0, 2)],
                          ops=[dict(bypass=i) for i in (1, 3)])
            interface = [dict(key=keys[2*i+j], identity=json.dumps([instance, control]),
                              automatable=instance == 'a' and control == 'gain')
                         for i, instance in enumerate(order)
                         for j, control in enumerate(('gain', '@bypass'))]
            # Frozen presentation is independent of host automation.
            return host_parameters(graph, dict(interface=dict(constants=['fx.active', 'fx.gain'])),
                                   tables, interface)
        keys, ids, slots, flags = parameters(['a', 'b'])
        self.assertEqual(flags, [True, False, False, False])
        self.assertEqual(parameters(['b', 'a'])[1], [ids[1], ids[0], ids[3], ids[2]])
        self.assertEqual(parameters(['b', 'a'])[3], [False, True, False, False])
        self.assertEqual(len(slots), 2)
        self.assertEqual(len(set(ids)), len(keys))

    def test_native_tracker_commands(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            logs = root / 'Studio.dir/Release/Studio.tlog'
            logs.mkdir(parents=True)
            (logs / 'CL.command.1.tlog').write_text('^PLUGIN.CPP\n/O2 /fp:precise /c PLUGIN.CPP\n', encoding='utf-16')
            (logs / 'link.command.1.tlog').write_text('^PLUGIN.OBJ\n/DLL PLUGIN.OBJ\n', encoding='utf-16')
            entries = list(command_entries(root, 'Studio'))
            self.assertEqual([entry['commandLine'] for entry in entries],
                             ['/O2 /fp:precise /c PLUGIN.CPP', '/DLL PLUGIN.OBJ'])
            with self.assertRaises(ValueError):
                list(command_entries(root, 'StudioWindow'))

    def test_routing_only_record(self):
        record = dict(requestedDefinitions=0, faust=[], generated={'Model.h': 'hash'}, native=[{'target': 'Studio'}])
        check_record(record)
        record['requestedDefinitions'] = 1
        with self.assertRaises(ValueError):
            check_record(record)
        record['faust'] = [{'argv': ['faust', '-o', 'd0.hpp']}]
        record['generated']['d0.hpp'] = 'hash'
        check_record(record)

    def test_roundtrip(self):
        data = {'deliveryTarget': 'vst3', 'modelName': 'LowEnd'}
        payload = 'scmixer.gz64:' + base64.b64encode(gzip.compress(json.dumps(data).encode())).decode()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            (root / 'vst').mkdir()
            with patch('generate.ROOT', root), patch('stage.ROOT', root):
                stage('LowEnd', payload)
                stage('LowEnd', '')
                for name in ('../LowEnd', 'A/B', 'nul', 'lowend', 'Other', 'foo.bar', 'A '):
                    with self.assertRaises(ValueError):
                        stage(name, payload)
                self.assertEqual(json.loads((root / 'vst/LowEnd/model.json').read_bytes()), data)
                self.assertFalse((root / 'models').exists())


if __name__ == '__main__':
    unittest.main()
