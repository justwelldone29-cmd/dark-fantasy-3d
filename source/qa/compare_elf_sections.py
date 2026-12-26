#!/usr/bin/env python3
"""Compare on-disk AArch64 ELF section hashes in specified APKs without loading code."""
import argparse,hashlib,json,struct,zipfile
from pathlib import Path
from audit_apk import elf
def inspect(path,member):
    with zipfile.ZipFile(path) as z:data=z.read(member)
    elf(data)
    h=struct.unpack_from('<16sHHIQQQIHHHHHH',data);start,step,count,index=h[6],h[11],h[12],h[13]
    if step<64 or count==0 or index>=count or start+step*count>len(data):raise ValueError('unsupported ELF section table')
    rows=[struct.unpack_from('<IIQQQQIIQQ',data,start+i*step) for i in range(count)]
    off,n=rows[index][4:6];strings=data[off:off+n]
    sections={}
    for row in rows:
        beg=row[0];end=strings.find(b'\x00',beg)
        if end<beg or row[1]!=8 and row[4]+row[5]>len(data):raise ValueError('invalid section')
        name=strings[beg:end].decode('ascii','replace')
        if name in sections:raise ValueError('duplicate ELF section name')
        sections[name]={'sha256':hashlib.sha256(data[row[4]:row[4]+row[5]]).hexdigest() if row[1]!=8 else 'NOBITS','flags':row[2],'bytes':row[5]}
    return {'size':len(data),'sha256':hashlib.sha256(data).hexdigest(),'sections':sections}
def compare(a,b,member):
    x=inspect(a,member);y=inspect(b,member);names=set(x['sections'])|set(y['sections']);changed=sorted(n for n in names if x['sections'].get(n)!=y['sections'].get(n))
    return {'member':member,'baseline':x,'stock1':y,'different_sections':changed,
      'scope':'Byte hashes and section-size/flags comparison only; nonsection metadata or padding may also differ, not a proof of bit-reproducible linking.'}
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('a',type=Path);p.add_argument('b',type=Path);p.add_argument('member');p.add_argument('--out',type=Path);a=p.parse_args()
    d=compare(a.a,a.b,a.member);out=json.dumps(d,sort_keys=True,indent=2)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
