#!/usr/bin/env python3
"""Read-only Phase-1 audit of Andiweli/OpenMW-Android 0.52.0-1 mainline. Never loads APK native code."""
import argparse, hashlib, json, os, re, shutil, struct, subprocess, sys, tempfile, time, zipfile, zlib
from pathlib import Path, PurePosixPath
import stock1
import demo1

BASELIBS = {"libopenmw.so","libopenal.so","libSDL2.so","libGL.so","libcollada-dom2.5-dp.so","libc++_shared.so"}
SYS = {"libc.so","libm.so","libdl.so","liblog.so","libandroid.so","libEGL.so","libGLESv1_CM.so","libGLESv2.so","libGLESv3.so","libz.so","libOpenSLES.so","libaaudio.so","libmediandk.so","libjnigraphics.so","libvulkan.so","libnativewindow.so","libstdc++.so","libcamera2ndk.so","libOpenMAXAL.so"}
VERSION = "assets/libopenmw/resources/version"
PIN = "6624b6b9355a58d3f6f79a629c9694d904dc1b3c"
PINFILE = "assets/libopenmw/openmw/openmw-engine-version.txt"
ASSETS = [VERSION, PINFILE, "assets/libopenmw/openmw/defaults.bin","assets/libopenmw/openmw/openmw.base.cfg","assets/libopenmw/3rdparty-licenses.txt",
          "assets/libopenmw/resources/shaders/compatibility/water.vert","assets/libopenmw/resources/shaders/compatibility/water.frag","assets/libopenmw/resources/vfs/shaders/adjustments.omwfx"]
KNOWN = re.compile(r"^(?:(?:morrowind|tribunal|bloodmoon|oblivion|knights|dlcshiveringisles)\.(?:esm|esp|bsa)|(?:oblivion|dlcshiveringisles)\s*-\s*.+\.bsa)$",re.I)

def elf(data):
    if len(data)<64 or data[:6]!=b'\x7fELF\x02\x01':
        raise ValueError('not an ELF64 little-endian file')
    v=struct.unpack_from('<16sHHIQQQIHHHHHH', data)
    if v[1:4]!=(3,183,1): raise ValueError('not an AArch64 ET_DYN library')
    start, size, cnt=v[5],v[9],v[10]
    if v[8]!=64 or size<56 or start<64 or cnt<1 or start+size*cnt>len(data): raise ValueError('invalid program header table')
    loads=[]; dynamic=False
    for i in range(cnt):
        typ,flags,off,va,_,filesz,memsz,align=struct.unpack_from('<IIQQQQQQ',data,start+i*size)
        if typ==2: dynamic=filesz>0
        if typ!=1: continue
        if off+filesz>len(data) or filesz>memsz or align<1 or align&(align-1) or (va-off)%align: raise ValueError('invalid PT_LOAD layout')
        loads.append((align,flags))
    if not loads or not any(flags&1 for _,flags in loads) or not dynamic: raise ValueError('missing executable PT_LOAD or PT_DYNAMIC')
    return min(a for a,_ in loads)

def run(args):
    p=subprocess.run(args,capture_output=True,text=True,errors='replace',timeout=150,env={**os.environ,'LC_ALL':'C'})
    return p.returncode,(p.stdout+p.stderr).strip()

def locate(name, directory):
    p=directory/name if directory else None
    return str(p) if p and p.is_file() else shutil.which(name)

def filehash(f):
    h=hashlib.sha256()
    for b in iter(lambda:f.read(1<<20),b''): h.update(b)
    return h.hexdigest()

def audit(path,tools_dir=None,expected_hash=None,expected_cert=None,profile='reference',expected_demo_manifest=None):
    profiles={'reference':('com.ast.openmw','5201','0.52.0-1'),'stock1':stock1.IDENTITY,'demo1':demo1.IDENTITY}
    if profile not in profiles: raise ValueError('unknown audit profile '+profile)
    identity=profiles[profile]
    begin=time.monotonic(); fail=[]; unknown=[]; warnings=[]
    r={'file':path.name,'bytes':path.stat().st_size,'failures':fail,'not_verified':unknown,'notes':warnings,
       'profile':profile,'expected_identity':identity,'scope':'static mainline '+identity[2]+' package; not an installation, game-data, or FPS test'}
    with path.open('rb') as f: r['sha256']=filehash(f)
    if expected_hash and expected_hash.lower()!=r['sha256']: fail.append('APK hash does not match expected value')
    libs={}; deps={}; readelf=shutil.which('readelf')
    with zipfile.ZipFile(path) as z, path.open('rb') as raw:
        infos=z.infolist(); names=set(z.namelist()); r['zip_entries']=len(infos)
        if len(infos)>100000 or sum(i.file_size for i in infos)>3*1024**3 or any(i.file_size>512*1024**2 for i in infos): raise ValueError('file exceeds offline audit limits')
        if len(infos)!=len(names): fail.append('duplicate archive entries')
        if any('..' in PurePosixPath(n).parts or '\\' in n or n.startswith('/') for n in names): fail.append('unsafe member name')
        bad=z.testzip(); r['zip_crc']='ok' if bad is None else 'failed'
        if bad: fail.append('CRC failure: '+bad)
        abis=sorted({n.split('/')[1] for n in names if re.fullmatch(r'lib/[^/]+/[^/]+\.so',n)})
        r['abis']=abis
        if abis!=['arm64-v8a']: fail.append('pinned mainline release requires ARM64-only native package')
        dexes = sorted(n for n in names if re.fullmatch(r'classes(?:[2-9]|[1-9]\d+)?\.dex',n))
        r['dex'] = {}
        if 'classes.dex' not in dexes: fail.append('no primary classes.dex')
        for n in dexes:
            b=z.read(n)
            ok=(len(b)>=112 and re.fullmatch(rb'dex\n0[34]\d\x00',b[:8]) is not None
                and struct.unpack_from('<I',b,32)[0]==len(b)
                and hashlib.sha1(b[32:]).digest()==b[12:32]
                and zlib.adler32(b[12:])==struct.unpack_from('<I',b,8)[0])
            r['dex'][n]={'bytes':len(b),'header_and_checksums_valid':ok}
            if not ok: fail.append('DEX header/checksum failed: '+n)
        if profile in ('stock1','demo1'):
            r['stock1_shaders']=stock1.assets(z,fail)
            r['stock1_dex_markers']=stock1.dex_markers([z.read(n) for n in dexes],fail)
        if profile=='demo1':
            r['demo1_dex_markers']=demo1.markers([z.read(n) for n in dexes],fail)
            try: r['demo1_bundle']=demo1.bundle(z,expected_demo_manifest,fail,unknown)
            except (ValueError,TypeError,UnicodeError,RuntimeError,zipfile.BadZipFile) as e:
                fail.append('demo asset bundle parser rejected: '+str(e))
        if PINFILE in names:
            record=z.read(PINFILE).decode('utf-8','replace').strip().splitlines()
            r['engine_commit_label']=record
            if 'commit='+PIN not in record: fail.append('packager engine commit label does not match pinned engine')

        if 'AndroidManifest.xml' not in names: fail.append('missing AndroidManifest.xml')
        missing=[s for s in ASSETS if s not in names or not z.getinfo(s).file_size]
        if missing: fail.append('missing required upstream resources: '+', '.join(missing))
        if VERSION in names:
            version=z.read(VERSION).decode('utf-8','replace').strip().splitlines(); r['engine_version_file']=version[:3]
            if not version or version[0].strip()!='0.52.0': fail.append('resource version does not identify engine 0.52.0')
        present_sorted=sorted(n for n in names if re.fullmatch(r'lib/arm64-v8a/[^/]+\.so',n)); present={n.split('/')[-1] for n in present_sorted}
        if BASELIBS-present: fail.append('missing pinned libraries: '+', '.join(sorted(BASELIBS-present)))
        for n in present_sorted:
            i=z.getinfo(n); raw.seek(i.header_offset); h=raw.read(30)
            if len(h)!=30 or h[:4]!=b'PK\x03\x04': raise ValueError('invalid local ZIP header')
            a,b=struct.unpack_from('<HH',h,26); off=i.header_offset+30+a+b
            lib=n.split('/')[-1]; data=z.read(n); rec={'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'zip_stored':i.compress_type==zipfile.ZIP_STORED,'zip_data_offset':off}
            try: rec['min_PT_LOAD_align']=elf(data)
            except ValueError as e: fail.append(lib+': '+str(e))
            if readelf:
                with tempfile.NamedTemporaryFile() as tmp:
                    tmp.write(data);tmp.flush();ret,s=run([readelf,'-d','-W',tmp.name])
                needed=re.findall(r'\(NEEDED\).*?\[([^\]]+)\]',s); rec['DT_NEEDED']=needed
                if ret or not re.search('Dynamic section at offset',s): fail.append(lib+': invalid or unreadable dynamic table')
                deps[lib]=sorted(set(needed)-present-SYS)
                if deps[lib]: unknown.append(lib+': dynamic dependencies outside bundled names/system allowlist: '+', '.join(deps[lib]))
            libs[lib]=rec
        if not readelf: unknown.append('readelf unavailable: DT_NEEDED not inspected')
        r['native']=libs
        if profile=='demo1' and libs.get('libopenmw.so',{}).get('sha256')!=demo1.ENGINE_SHA256:
            fail.append('demo native engine differs from checked stock1 source-built engine')
        r['native_bytes_uncompressed']=sum(v['bytes'] for v in libs.values())
        r['archive_bytes_uncompressed']=sum(i.file_size for i in infos)
        r['commercial_asset_filename_scan']={'known_names':sorted(x for x in names if KNOWN.fullmatch(PurePosixPath(x).name)),
             'review_plugin_archive_names':sorted(x for x in names if PurePosixPath(x).suffix.lower() in {'.esm','.esp','.bsa','.ba2','.esl'}),'scope':'Filename triage only; renamed data and licensing require separate provenance review.'}
        if r['commercial_asset_filename_scan']['known_names']: fail.append('known commercial game-data name(s) bundled; stop redistribution')
    aapt=locate('aapt',tools_dir)
    if aapt:
        rc,s=run([aapt,'dump','badging',str(path)]); r['badging']=[l for l in s.splitlines() if l.startswith(('package:','sdkVersion:','targetSdkVersion:','launchable-activity:','native-code:'))]
        package=re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']*)'",s,re.M)
        if rc or not package or package.groups()!=identity: fail.append('could not verify pinned applicationId/versionCode/versionName')
        if not re.search(r"^sdkVersion:'21'$",s,re.M) or not re.search(r"^targetSdkVersion:'29'$",s,re.M): fail.append('manifest differs from pinned mainline minSDK21/targetSDK29')
        if not re.search(r"^launchable-activity: name='ui.activity.MainActivity'",s,re.M): fail.append('launcher activity missing or unexpected')
        if profile in ('stock1','demo1'):
            label=demo1.APP_LABEL if profile=='demo1' else 'OpenMW Stock'
            r['stock1_application_labels']=stock1.badging_labels(s,fail,application_label=label)
            rr,res=run([aapt,'dump','--values','resources',str(path)])
            if rr: fail.append('could not read compiled stock shader preset resources')
            r['stock1_preset_labels']=stock1.resource_labels(res,fail,package_identity=identity[0],application_label=label)
        rc,tree=run([aapt,'dump','xmltree',str(path),'AndroidManifest.xml'])
        flag=re.search(r'android:extractNativeLibs[^\n]*?\(type 0x12\)(0x[a-fA-F0-9]+)',tree)
        extraction = bool(int(flag.group(1),16)) if flag else None
        r['extract_native_libs']=extraction
        if rc: fail.append('could not parse binary manifest')
        if extraction is False and any(not item['zip_stored'] or item['zip_data_offset']%4096 for item in libs.values()): fail.append('direct-mapped native libraries are compressed or not 4KiB ZIP-aligned')
    else: unknown.append('aapt unavailable: application identity and launcher not verified')
    if libs:
        align=[v.get('min_PT_LOAD_align',0) for v in libs.values()]
        zbad=[n for n,v in libs.items() if not v['zip_stored'] or v['zip_data_offset']%16384]
        r['page_size_16k']={'all_ELF_aligned':min(align)>=16384,'direct_mapping_unaligned_or_compressed':zbad,
          'extractNativeLibs':r.get('extract_native_libs'),'warning':'A successful 4KiB build/install does not prove 16KiB device compatibility.'}
        if min(align)<4096: fail.append('PT_LOAD alignment below 4096')
        elif min(align)<16384: warnings.append('16KiB PT_LOAD alignment not met by all native libraries; not a 16KiB-device pass')
    signer=locate('apksigner',tools_dir)
    if signer:
        rc,s=run([signer,'verify','--verbose','--print-certs',str(path)])
        r['signature']={'verified':rc==0,'details':[l for l in s.splitlines() if l.startswith(('Verifies','Verified using','Signer #','DOES NOT VERIFY','ERROR:'))][:30]}
        if rc: fail.append('apksigner rejected package')
        if profile in ('stock1','demo1') and re.search(r'certificate SHA-256 digest: '+stock1.ORIGINAL_CERT+r'\b',s,re.I): fail.append('stock1 must not claim original release signing identity')
        if expected_cert and not any(l.lower().endswith(': '+expected_cert.lower()) and 'certificate sha-256 digest:' in l.lower() for l in s.splitlines()): fail.append('signer SHA-256 differs')
    else: unknown.append('apksigner unavailable: APK signature not verified')
    r['elapsed_s']=round(time.monotonic()-begin,3)
    r['static_gate']='fail' if fail else ('incomplete' if unknown else 'pass')
    return r

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('apk',type=Path);p.add_argument('--build-tools',type=Path);p.add_argument('--profile',choices=('reference','stock1','demo1'),default='reference');p.add_argument('--expected-sha256');p.add_argument('--expected-cert-sha256');p.add_argument('--expected-demo-manifest-sha256');p.add_argument('--out',type=Path)
    a=p.parse_args()
    try: result=audit(a.apk,a.build_tools,a.expected_sha256,a.expected_cert_sha256,a.profile,a.expected_demo_manifest_sha256)
    except (OSError,ValueError,RuntimeError,zipfile.BadZipFile,subprocess.TimeoutExpired) as e: result={'file':a.apk.name,'static_gate':'fail','error':str(e)}
    out=json.dumps(result,ensure_ascii=False,indent=2,sort_keys=True)+'\n'
    if a.out: a.out.write_text(out)
    else: print(out,end='')
    return {'pass':0,'fail':1,'incomplete':2}[result['static_gate']]

if __name__=='__main__': sys.exit(main())
