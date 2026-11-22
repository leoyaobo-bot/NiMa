"""Build a signed native plugin. Supply the publisher's existing Ed25519 PEM."""
import argparse
import base64
import json
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--key', required=True, type=Path)
parser.add_argument('--openssl', default='openssl', help='OpenSSL 3 executable')
parser.add_argument('--build', type=int, required=True)
parser.add_argument('--out', required=True, type=Path)
args = parser.parse_args()
src = Path(__file__).resolve().parent
manifest = json.loads((src / 'manifest.json').read_text())
for field, limit in [('name', 50), ('summary', 240)]:
    values = manifest.get(field)
    if not isinstance(values, dict) or set(values) != {'zh-Hans', 'en'} or not all(
        isinstance(v, str) and v.strip() and len(v) <= limit and v.isprintable() for v in values.values()
    ):
        parser.error(f'Provide a Chinese and an English {field} (up to {limit} characters each).')
with tempfile.TemporaryDirectory() as stage:
    worker = Path(stage) / 'worker'
    label = f'Happy Horse: Keep Awake plugin build {args.build}'
    subprocess.run(['xcrun','clang','-Os','-target','arm64-apple-macos15.0',
                    f'-DASSERTION_LABEL="{label}"', str(src / 'worker.c'),'-framework','IOKit',
                    '-framework','CoreFoundation','-o',str(worker)], check=True)
    subprocess.run(['codesign','--verify','--strict',str(worker)], check=True)
    manifest.update(build=args.build, program=base64.b64encode(worker.read_bytes()).decode())
    payload = Path(stage) / 'manifest.json'
    payload.write_text(json.dumps(manifest, ensure_ascii=False, separators=(',',':')))
    pub = subprocess.check_output([args.openssl,'pkey','-in',str(args.key),'-pubout','-outform','DER'])
    if len(pub) != 44 or pub[:12] != bytes.fromhex('302a300506032b6570032100'):
        raise ValueError('An Ed25519 signing key is required')
    signature = subprocess.check_output([args.openssl,'pkeyutl','-sign','-rawin','-inkey',str(args.key),'-in',str(payload)])
    contents = dict(manifest=payload.read_bytes(), publicKey=pub[12:], signature=signature)
    args.out.write_text(json.dumps({k:base64.b64encode(v).decode() for k,v in contents.items()})+'\n')
