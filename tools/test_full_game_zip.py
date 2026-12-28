#!/usr/bin/env python3
"""M3 end-to-end synthetic game ZIP -> native importer -> original-format scene.
No external game archive or real Windows executable is used.
"""
import pathlib, subprocess, tempfile, zipfile, shutil, sys
ROOT = pathlib.Path(__file__).resolve().parents[1]
BIN = ROOT / 'build/host/skyprobe'
with tempfile.TemporaryDirectory(prefix='sky-m3-fullzip-') as tmp:
    tmp = pathlib.Path(tmp)
    subprocess.run([BIN, '--location-test', tmp / 'source'], check=True)
    source = next((tmp / 'source').glob('synthetic-technical-*'))
    esm = source / 'sky_location_probe.esm'
    bsa = source / 'TechnicalLocation.bsa'
    assert esm.is_file() and bsa.is_file()
    archive = tmp / 'full-game.zip'
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED, allowZip64=True) as z:
        prefix = 'GameDistribution/Skyrim Special Edition/'
        z.write(esm, prefix + 'Data/Skyrim.esm')
        z.write(bsa, prefix + 'Data/Skyrim - Meshes0.bsa')
        z.writestr(prefix + 'SkyrimSE.exe', b'SYNTHETIC TEXT ONLY, NOT AN EXECUTABLE')
        z.writestr(prefix + 'Data/SKSE/Plugins/fixture.dll', b'SYNTHETIC TEXT ONLY')
        z.writestr(prefix + 'Readme.txt', b'Invented technical fixture; no real game data.')
    result = subprocess.run([BIN, '--zip-import', archive, tmp / 'imports'], check=True, capture_output=True, text=True)
    print(result.stdout.strip())
    data = list((tmp / 'imports').glob('import-*/Data'))
    assert len(data) == 1, data
    allfiles = {p.relative_to(data[0]).as_posix().lower() for p in data[0].rglob('*') if p.is_file()}
    assert 'skyrim.esm' in allfiles and 'skyrim - meshes0.bsa' in allfiles, allfiles
    assert not any(n.endswith(('.dll', '.exe')) for n in allfiles), allfiles
    assert 'Actual game master exterior preview' in result.stdout and 'LAND vertices' in result.stdout
    print('PASS: whole-game nested ZIP -> private Data -> native BSA/ESM/NIF CELL preview, no EXE/DLL')
