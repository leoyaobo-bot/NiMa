#!/usr/bin/env python3
"""Create a signed local catalog from the two ready-to-distribute Happy Horse plugins."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('directory', type=Path)
parser.add_argument('--key', required=True, type=Path)
parser.add_argument('--openssl', default='openssl', help='OpenSSL 3 executable')
args = parser.parse_args()
featured = ['d12893f2-46ff-496d-ad33-2eb10869c44b', '640daf11-8a8c-41c5-948b-31e290a1ad01']
pub = subprocess.check_output([args.openssl,'pkey','-in',args.key,'-pubout','-outform','DER'])
if len(pub) != 44 or pub[:12] != bytes.fromhex('302a300506032b6570032100'):
    raise ValueError('Expected an Ed25519 publisher key')
with tempfile.TemporaryDirectory() as temp:
    temp = Path(temp)
    public_key = temp/'public.der'
    public_key.write_bytes(pub)
    entries = {}
    for path in sorted(args.directory.glob('*.hhplugin')):
        with path.open('rb') as stream:
            if stream.read(8) == b'HHPLUG3\n':
                limit = int.from_bytes(stream.read(4),'big')
                if not 0 < limit <= 1 << 20: raise ValueError(path.name)
                receipt = stream.read(limit)
            else:
                stream.seek(0)
                receipt = stream.read((1 << 20)+1)
                if len(receipt)>1 << 20: raise ValueError(path.name)
            envelope = json.loads(receipt)
            if base64.b64decode(envelope['publicKey'],validate=True) != pub[12:]:
                continue
            manifest = base64.b64decode(envelope['manifest'],validate=True)
            (temp/'manifest').write_bytes(manifest)
            (temp/'signature').write_bytes(base64.b64decode(envelope['signature'],validate=True))
            subprocess.run([args.openssl,'pkeyutl','-verify','-pubin','-keyform','DER','-inkey',public_key,
                            '-sigfile',temp/'signature','-rawin','-in',temp/'manifest'],check=True,stdout=subprocess.DEVNULL)
            m = json.loads(manifest)
            if m['id'] not in featured: continue
            stream.seek(0)
            digest = hashlib.sha256()
            for block in iter(lambda: stream.read(1 << 20), b''): digest.update(block)
        item=dict(id=m['id'],platform='macos',name=m['name'],summary=m.get('summary'),build=m['build'],
                  minimumHostBuild=11,filename=path.name,size=path.stat().st_size,
                  sha256=digest.hexdigest(),receiptSHA256=hashlib.sha256(receipt).hexdigest())
        old=entries.get(item['id'])
        if old and old['build']==item['build'] and old['sha256']!=item['sha256']:
            raise ValueError('Two different releases share a build number: '+path.name)
        if old is None or item['build']>old['build']:
            entries[item['id']]=item
    if set(entries)!=set(featured): raise ValueError('Both PDF Conversion and Keep Awake packages are required')
    for item in entries.values():
        for field, limit in [('name', 50), ('summary', 240)]:
            values = item[field]
            if not isinstance(values, dict) or set(values) != {'en','zh-Hans'} or not all(
                isinstance(v,str) and v.strip() and len(v) <= limit and v.isprintable() for v in values.values()
            ):
                raise ValueError(f"{item['filename']}: provide English and Chinese {field}")
    payload=json.dumps(dict(schema=1, entries=[entries[k] for k in featured]),ensure_ascii=False,separators=(',',':')).encode()
    (temp/'catalog').write_bytes(payload)
    signature=subprocess.check_output([args.openssl,'pkeyutl','-sign','-rawin','-inkey',args.key,'-in',temp/'catalog'])
    with tempfile.NamedTemporaryFile(dir=args.directory,delete=False) as out:
        out.write(json.dumps(dict(catalog=base64.b64encode(payload).decode(),signature=base64.b64encode(signature).decode())).encode())
    os.chmod(out.name,0o644)
    os.replace(out.name,args.directory/'catalog.json')
    for entry in entries.values(): print(entry['filename'], 'build', entry['build'])
