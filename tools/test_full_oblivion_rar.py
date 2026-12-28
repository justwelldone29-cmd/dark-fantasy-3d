#!/usr/bin/env python3
"""Original synthetic stored RAR4/RAR5 full-format Oblivion import regression.
No external game archive or real Windows executable is used.
"""
import pathlib, struct,zlib,subprocess,tempfile
U32=lambda n:struct.pack('<I',n)
def vint(n):
 b=bytearray()
 while n>=128:b.append((n&127)|128);n>>=7
 b.append(n);return bytes(b)
def rar5_header(body):
 b=vint(len(body))+body
 return U32(zlib.crc32(b))+b
def rar5_member(name,data,attr):
 body=vint(2)+vint(2)+vint(len(data))+vint(4)+vint(len(data))+vint(attr)+U32(zlib.crc32(data))+vint(0)+vint(1)+vint(len(name))+name
 return rar5_header(body)+data
def rar5(members,main_flags=0):
 return b'Rar!\x1a\x07\x01\x00'+rar5_header(vint(1)+vint(0)+vint(main_flags))+b''.join(rar5_member(*m) for m in members)+rar5_header(vint(5)+vint(0)+vint(0))
def rar4_header(t,flags,data):
 b=struct.pack('<BHH',t,flags,7+len(data))+data
 return struct.pack('<H',zlib.crc32(b)&65535)+b
def rar4_member(name,data,attr):
 return rar4_header(0x74,0x8000,struct.pack('<IIBIIBBHI',len(data),len(data),3,zlib.crc32(data),0x58210000,20,0x30,len(name),attr)+name)+data
def rar4(members,main_flags=0):
 return b'Rar!\x1a\x07\x00'+rar4_header(0x73,main_flags,b'\0'*6)+b''.join(rar4_member(*m) for m in members)+rar4_header(0x7b,0,b'')

ROOT=pathlib.Path(__file__).resolve().parents[1]
BIN=ROOT/'build/host/skyprobe'
with tempfile.TemporaryDirectory(prefix='sky-m4-rar-') as tmp:
    tmp=pathlib.Path(tmp)
    subprocess.run([BIN,'--oblivion-location-test',tmp/'source'],check=True)
    source=next((tmp/'source').glob('synthetic-technical-*'))
    mode=0o100600
    entries=[(b'Synthetic Installation/Data/Oblivion.esm',(source/'sky_oblivion_probe.esm').read_bytes(),mode),
      (b'Synthetic Installation/Data/Oblivion - Technical.bsa',(source/'TechnicalLocation.bsa').read_bytes(),mode),
      (b'Synthetic Installation/Oblivion.exe',b'INVENTED TEXT NOT AN EXECUTABLE',mode)]
    for v,writer in ((4,rar4),(5,rar5)):
        archive=tmp/f'full-game-rar{v}.rar';archive.write_bytes(writer(entries))
        output=tmp/f'import-{v}'
        result=subprocess.run([BIN,'--archive-import',archive,output],check=True,capture_output=True,text=True)
        print(result.stdout.strip())
        assert 'oblivion.esm' in result.stdout.lower() and 'LAND vertices' in result.stdout
        dirs=list(output.glob('import-*/Data'));assert len(dirs)==1,dirs
        names={p.name.lower() for p in dirs[0].rglob('*') if p.is_file()}
        assert names=={'oblivion.esm','oblivion - technical.bsa'},names
        print(f'PASS RAR{v}: actual TES4/BSA103/NIF/LTEX/DDS imported preview; no EXE')
