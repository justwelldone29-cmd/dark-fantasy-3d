#!/usr/bin/env python3
import binascii,pathlib,subprocess,tempfile,struct,zlib
# libarchive pinned official test fixture: generated integer sequence, not game data.
# Import only the standalone format fixture functions, not the integration test.
p=pathlib.Path('tools/test_full_oblivion_rar.py').read_text();ns={'struct':struct,'zlib':zlib,'U32':lambda n:struct.pack('<I',n)};exec(p[p.index('def vint'):p.index('ROOT=')],ns)
vint,header,member=ns['vint'],ns['rar5_header'],ns['rar5_member']
fixture=pathlib.Path('tools/third-party-cache/source/libarchive-3.8.12/libarchive/test/test_read_format_rar5_compressed.rar.uu')
b=b''.join(binascii.a2b_uu(l) for l in fixture.read_bytes().splitlines()[1:] if l and l not in (b'end',b'`'))
def v(b,p):
 a=0;s=0
 while True:
  x=b[p];p+=1;a|=(x&127)<<s;s+=7
  if x<128:return a,p
pos=8; blocks=[]
while pos<len(b):
 n,p=v(b,pos+4);h=b[p:p+n];t,q=v(h,0);f,q=v(h,q);extra=0;data=0
 if f&1:extra,q=v(h,q)
 if f&2:data,q=v(h,q)
 if t==2:
  old=b'\x08test.bin';assert old in h; name=b'textures/compressed_probe.dds';new=h.replace(old,vint(len(name))+name,1);blocks.append(header(new)+b[p+n:p+n+data]);assert data>0
 pos=p+n+data
assert len(blocks)==1
expected=b''.join(struct.pack('<I',max(0,k*k-3*k+1)) for k in range(1,301))
with tempfile.TemporaryDirectory(prefix='m4-compressed-rar5-') as name:
 d=pathlib.Path(name);subprocess.run(['build/host/skyprobe','--oblivion-location-test',d/'source'],check=True);src=next((d/'source').glob('synthetic-technical-*'));mode=0o100600
 full=b'Rar!\x1a\x07\x01\x00'+header(vint(1)+vint(0)+vint(0))+member(b'Oblivion.esm',(src/'sky_oblivion_probe.esm').read_bytes(),mode)+member(b'Oblivion - Technical.bsa',(src/'TechnicalLocation.bsa').read_bytes(),mode)+blocks[0]+header(vint(5)+vint(0)+vint(0))
 archive=d/'mixed-stored-compressed.rar';archive.write_bytes(full);subprocess.run(['build/host/skyprobe','--archive-import',archive,d/'imports'],check=True)
 data=next((d/'imports').glob('import-*/Data'));assert (data/'textures/compressed_probe.dds').read_bytes()==expected
 print('PASS upstream libarchive RAR5 compressed 361-byte data decoded to exact 1200-byte originally generated test payload, in synthetic full-game archive with actual TES4/BSA103/NIF/LAND preview')
