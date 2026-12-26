#!/usr/bin/env python3
"""A 2x2, 32-bit BGRA DDS in a classic BSA; all pixels and bytes generated here."""
import argparse
from pathlib import Path
import struct as s
import zlib


def texture():
    hdr = s.pack('<7I11I', 124, 0x100f, 2, 2, 8, 0, 0, *([0] * 11))
    fmt = s.pack('<8I', 32, 0x41, 0, 32, 0xff0000, 0xff00, 0xff, 0xff000000)
    caps = s.pack('<5I', 0x1000, 0, 0, 0, 0)
    # red, green, blue, white pixels. This is wholly synthetic, not an extracted commercial texture.
    return b'DDS ' + hdr + fmt + caps + bytes.fromhex('0000ffff 00ff00ff ff0000ff ffffffff')


def key(stem, ext=''):
    # Bethesda archive filename index, not a cryptographic digest.
    def chain(chars):
        x = 0
        for c in chars.encode('ascii'):
            x = (0x1003f * x + c) & 0xffffffff
        return x
    low = ord(stem[-1]) | (len(stem) << 16) | (ord(stem[0]) << 24)
    if len(stem) >= 3: low |= ord(stem[-2]) << 8
    if ext == '.dds': low |= 0x8080
    return low | (((chain(stem[1:-2]) + chain(ext)) & 0xffffffff) << 32)


def archive(dds, compressed):
    folder = b'textures\0'; name = b'probe.dds\0'
    data = s.pack('<I', len(dds)) + zlib.compress(dds) if compressed else dds
    hdr = s.pack('<4s8I', b'BSA\0', 0x67, 36, 3 | (4 if compressed else 0), 1, 1, len(folder), len(name), 2)
    folder_rec = s.pack('<QII', key('textures'), 1, 52 + len(name))
    start = len(hdr) + len(folder_rec) + 1 + len(folder) + 16 + len(name)
    file_rec = s.pack('<QII', key('probe', '.dds'), len(data), start)
    return hdr + folder_rec + bytes([len(folder)]) + folder + file_rec + name + data


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('existing_output_folder', type=Path)
    dest = p.parse_args().existing_output_folder
    dds = texture()
    (dest/'reference.dds').write_bytes(dds)
    for flag in (False, True):
        (dest/('zlib.bsa' if flag else 'raw.bsa')).write_bytes(archive(dds, flag))
