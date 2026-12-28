#!/usr/bin/env python3
"""Synthetic reproduction of the reported FormID out-of-range preview failure.
A malformed unrelated header must not block valid exterior records. No original data.
"""
from pathlib import Path
import struct,subprocess,tempfile,shutil
ROOT=Path(__file__).resolve().parents[1];BIN=ROOT/'build/host/skyprobe'
with tempfile.TemporaryDirectory(prefix='m41-preview-') as name:
 d=Path(name);subprocess.run([BIN,'--oblivion-location-test',d/'source'],check=True)
 src=next((d/'source').glob('synthetic-technical-*'));data=d/'Data';data.mkdir()
 master=bytearray((src/'sky_oblivion_probe.esm').read_bytes())
 assert master[:4]==b'TES4' and master[20:24]==b'HEDR'
 # Header says no MAST; out-of-range high byte deliberately has no declared namespace.
 payload=b'EDID'+struct.pack('<H',len(b'SyntheticInvalid\0'))+b'SyntheticInvalid\0'
 record=struct.pack('<4sIIII',b'GMST',len(payload),0,0x7f000abc,0)+payload
 group=struct.pack('<4sI4sII',b'GRUP',20+len(record),b'GMST',0,0)+record
 count=struct.unpack_from('<I',master,30)[0];struct.pack_into('<I',master,30,count+2)
 master+=group;(data/'Oblivion.esm').write_bytes(master)
 shutil.copyfile(src/'TechnicalLocation.bsa',data/'Oblivion - Technical.bsa')
 r=subprocess.run([BIN,'--preview-data',data],capture_output=True,text=True,check=True)
 print(r.stdout.strip());assert 'oblivion.esm cell' in r.stdout.lower()
 assert '1089 LAND vertices' in r.stdout and '12/12 references' in r.stdout
 assert '1 unmapped IDs' in r.stdout and 'no IDs remapped' in r.stdout
 print('PASS: malformed unrelated FormID skipped and reported; real classic synthetic CELL geometry retained')
