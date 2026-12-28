#!/usr/bin/env python3
"""Synthetic classic Oblivion TES4 ESM+BSA103 -> whole-game ZIP -> native preview."""
import pathlib, subprocess, tempfile, zipfile
ROOT=pathlib.Path(__file__).resolve().parents[1]
BIN=ROOT/'build/host/skyprobe'
with tempfile.TemporaryDirectory(prefix='sky-m4-oblivion-') as tmp:
    tmp=pathlib.Path(tmp)
    subprocess.run([BIN,'--oblivion-location-test',tmp/'source'],check=True)
    source=next((tmp/'source').glob('synthetic-technical-*'))
    esm=source/'sky_oblivion_probe.esm';bsa=source/'TechnicalLocation.bsa'
    assert esm.is_file() and bsa.is_file()
    archive=tmp/'whole-legal-test.zip'
    with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED,allowZip64=True) as z:
        prefix='Synthetic Game Installation/Oblivion/'
        z.write(esm,prefix+'Data/Oblivion.esm')
        z.write(bsa,prefix+'Data/Oblivion - Technical.bsa')
        z.writestr(prefix+'Oblivion.exe',b'INVENTED TEXT NOT AN EXE')
        z.writestr(prefix+'Data/OBSE/Plugins/fixture.dll',b'INVENTED TEXT NOT A DLL')
    result=subprocess.run([BIN,'--zip-import',archive,tmp/'imports'],check=True,capture_output=True,text=True)
    print(result.stdout.strip())
    assert 'oblivion.esm' in result.stdout.lower()
    assert 'LAND vertices' in result.stdout and 'resource diagnostics' in result.stdout
    data=list((tmp/'imports').glob('import-*/Data'));assert len(data)==1
    names={f.name.lower() for f in data[0].rglob('*') if f.is_file()}
    assert names=={'oblivion.esm','oblivion - technical.bsa'},names
    print('PASS synthetic classic full-game ZIP -> TES4 ESM/BSA103/NIF/LTEX/DDS cell preview; no EXE/DLL')
