import base64
import gzip
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from stage import stage
from generate import host_parameters


class StageTest(unittest.TestCase):
    def test_stage_ids(self):
        def parameters(order, frozen=False):
            ops = [dict(id=i, family='fx', inserted=True) for i in order]
            graph = dict(lanes=[dict(id='host', ops=ops)])
            layout = dict(interface=dict(constants=['fx.active'] if frozen else []))
            tables = dict(keys=['host:0:gain', 'host:0:@bypass', 'host:1:@bypass'],
                          controls=[dict(value=0)], ops=[dict(bypass=i) for i in (-1, 1, 2)])
            return host_parameters(graph, layout, tables)
        keys, ids, slots = parameters(['a', 'b'])
        self.assertEqual(keys, ['host:0:gain', 'host:0:@bypass', 'host:1:@bypass'])
        self.assertEqual(slots, [(1, 1, False), (2, 2, False)])
        self.assertNotEqual(ids[1], ids[2])
        self.assertEqual(parameters(['b', 'a'])[1], [ids[0], ids[2], ids[1]])
        self.assertEqual(parameters(['a', 'b'], True), (keys[:1], ids[:1], []))
        with self.assertRaises(ValueError):
            parameters(['a', 'a'])

    def test_roundtrip(self):
        data = {'deliveryTarget': 'vst3', 'modelName': 'LowEnd'}
        payload = 'scmixer.gz64:' + base64.b64encode(gzip.compress(json.dumps(data).encode())).decode()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            (root / 'models' / 'vst3').mkdir(parents=True)
            with patch('generate.ROOT', root), patch('stage.ROOT', root):
                stage('LowEnd', payload)
                stage('LowEnd', '')
                for name in ('../LowEnd', 'A/B', 'nul', 'lowend', 'Other', 'foo.bar', 'A '):
                    with self.assertRaises(ValueError):
                        stage(name, payload)
                self.assertEqual(json.loads((root / 'models/vst3/LowEnd/model.json').read_bytes()), data)
                self.assertEqual(list((root / 'models').iterdir()), [root / 'models' / 'vst3'])


if __name__ == '__main__':
    unittest.main()
