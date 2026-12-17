"""Insert the minimum Android local-network permission into Veira's AXML.
Preserve all original string and resource indices, attributes, and components.
Use only against the reviewed, known exported manifest; fail closed on variation.
"""
from struct import pack, pack_into, unpack_from
from pathlib import Path
import argparse

NO_INDEX = 0xffffffff
ANDROID = "http://schemas.android.com/apk/res/android"
INTERNET = "android.permission.INTERNET"
NAME_RESOURCE = 0x01010003
AUTHORITY_RESOURCE = 0x01010018
APP_ID = "org.veira.hollowmoon.magic.preview"
FILE_PROVIDER = "androidx.core.content.FileProvider"
STARTUP_PROVIDER = "androidx.startup.InitializationProvider"

def header(data, offset=0):
    return unpack_from("<HHI", data, offset)

def lan_permission(doc: bytes) -> bytes:
    assert header(doc) == (3, 8, len(doc)), "not the expected compiled Android XML"
    typed = []
    off = 8
    while off < len(doc):
        tag, h, n = header(doc, off)
        assert 8 <= h <= n and off + n <= len(doc)
        typed.append((tag, doc[off:off+n]))
        off += n
    assert off == len(doc)
    pools = [c for c in typed if c[0] == 1]
    ids = [c for c in typed if c[0] == 0x180]
    assert len(pools) == 1 and len(ids) == 1
    old = pools[0][1]
    tag,h,n = header(old)
    count, nstyles, flags, strings_start, styles_start = unpack_from("<IIIII", old, 8)
    assert h == 28 and (nstyles, flags, styles_start) == (0,0,0), "unexpected string-pool encoding"
    assert strings_start == h + count * 4
    offsets = list(unpack_from("<" + "I"*count, old, h))
    buf=bytearray(old[strings_start:])
    strings=[]
    for offset in offsets:
        (length,) = unpack_from("<H",buf,offset)
        assert length < 0x8000 and buf[offset+2+2*length:offset+4+2*length] == b"\0\0"
        strings.append(buf[offset+2:offset+2+length*2].decode("utf-16le"))
    assert not INTERNET in strings, "existing network string requires review"
    android = strings.index(ANDROID)
    app = strings.index("application")
    root = strings.index("manifest")
    for item in ["uses-permission", INTERNET, APP_ID+".androidx-startup"]:
        if item in strings: continue
        offsets.append(len(buf))
        utf16=item.encode("utf-16le")
        buf.extend(pack("<H",len(utf16)//2)+utf16+b"\0\0")
        strings.append(item)
    buf.extend(b"\0"*((-len(buf))%4))
    pool_size = h + len(offsets) * 4 + len(buf)
    new_pool = (pack("<HHIIIIII",1,h,pool_size,len(offsets),0,0,h+len(offsets)*4,0)
                + pack("<"+"I"*len(offsets),*offsets)+buf)
    rid = ids[0][1]
    _, rh, rn = header(rid)
    assert rh==8 and (rn-rh)%4==0
    names = unpack_from("<"+"I"*((rn-rh)//4), rid, rh)
    name = names.index(NAME_RESOURCE)
    auth = names.index(AUTHORITY_RESOURCE)
    elem = strings.index("uses-permission")
    value = strings.index(INTERNET)
    # Node+extension+one standard android:name typed-string attribute.
    start = (pack("<HHIII",0x102,16,56,1,NO_INDEX)
             +pack("<IIHHHHHH",NO_INDEX,elem,20,20,1,0,0,0)
             +pack("<IIIHBBI",android,name,value,8,0,3,value))
    end = pack("<HHIIIII",0x103,16,24,1,NO_INDEX,NO_INDEX,elem)
    assert len(start)==56 and len(end)==24
    depth=0
    result=[]
    inserted=False
    startup_changed=0
    file_provider_preserved=0
    for tag,c in typed:
        if tag==1:
            result.append(bytes(new_pool))
            continue
        if tag==0x102:
            (_,element)=unpack_from("<II",c,16)
            if depth==0: assert element==root
            if depth==1 and element==app:
                assert not inserted
                result.extend([start,end])
                inserted=True
            assert element!=elem
            if depth==2 and strings[element]=="provider":
                attr_start,stride,count = unpack_from("<HHH",c,24)
                assert attr_start==20 and stride==20
                attrs={}
                for j in range(count):
                    k=16+attr_start+j*stride
                    ns, attr_name, raw, size, _, kind, data=unpack_from("<IIIHBBI",c,k)
                    if ns==android and attr_name in (name,auth):
                        assert size==8 and kind==3 and raw==data and data<len(strings)
                        attrs[attr_name]=(k,strings[data])
                provider=attrs.get(name,(0,""))[1]
                if provider in (FILE_PROVIDER, STARTUP_PROVIDER):
                    k,old_authority=attrs[auth]
                    assert old_authority==APP_ID+".fileprovider"
                    if provider==FILE_PROVIDER:
                        file_provider_preserved+=1
                    else:
                        changed=bytearray(c)
                        idx=strings.index(APP_ID+".androidx-startup")
                        pack_into("<I",changed,k+8,idx)
                        pack_into("<I",changed,k+16,idx)
                        c=bytes(changed)
                        startup_changed+=1
            depth+=1
        elif tag==0x103:
            depth-=1
            assert depth>=0
        result.append(c)
    assert depth==0 and inserted and startup_changed==file_provider_preserved==1
    body=b"".join(result)
    return pack("<HHI",3,8,8+len(body))+body

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("input",type=Path)
    p.add_argument("output",type=Path)
    args=p.parse_args()
    args.output.write_bytes(lan_permission(args.input.read_bytes()))
