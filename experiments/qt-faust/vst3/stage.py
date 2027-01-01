"""Materialize only the requested JSON. No user-controlled executable or path."""
import base64
import gzip
import io
import json
import os
from generate import folder, ROOT


def stage(name, encoded):
    target = folder(name)
    if any(p.name != name and p.name.casefold() == name.casefold() for p in (ROOT / 'models' / 'vst3').iterdir()):
        raise ValueError('Conflit de casse entre dossiers')
    if not encoded:
        if not target.is_file():
            raise ValueError('Modèle absent')
        return
    if not encoded.startswith('scmixer.gz64:'):
        raise ValueError('Encodage inconnu')
    with gzip.GzipFile(fileobj=io.BytesIO(base64.b64decode(encoded[13:], validate=True))) as f:
        raw = f.read(8 * 1024 * 1024 + 1)
    if len(raw) > 8 * 1024 * 1024:
        raise ValueError('Définition supérieure à 8 Mio')
    data = json.loads(raw)
    if data.get('deliveryTarget') != 'vst3' or data.get('modelName') != name:
        raise ValueError('Cible ou nom incohérent')
    target.parent.mkdir(exist_ok=True)
    target.write_bytes((json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + '\n').encode())


if __name__ == '__main__':
    stage(os.environ['MODEL_NAME'], json.loads(open(os.environ['GITHUB_EVENT_PATH'], encoding='utf8').read())
          .get('inputs', {}).get('model', ''))
