#!/usr/bin/env python3
"""Generate synthetic classic TES4 ESP test data, not a game/demo or converted asset."""
import argparse
import struct as s
from pathlib import Path
import zlib


def sub(name, data):
    return s.pack('<4sH', name, len(data)) + data


def rec(name, form, data, compress=False):
    flags = 0
    if compress:
        data = s.pack('<I', len(data)) + zlib.compress(data)
        flags = 0x40000
    return s.pack('<4sIIII', name, len(data), flags, form, 0) + data


def group(tag, children):
    return s.pack('<4sI4sIHH', b'GRUP', 20 + len(children), tag, 0, 0, 0) + children


def make(version):
    header = rec(b'TES4', 0, sub(b'HEDR', s.pack('<fII', version, 4, 0x802))
                 + sub(b'CNAM', b'Synthetic fixture\x00') + sub(b'SNAM', b'No game assets\x00'))
    glob = rec(b'GLOB', 0x800, sub(b'EDID', b'ProbeValue\x00')
               + sub(b'FNAM', b'f') + sub(b'FLTV', s.pack('<f', 12.5)))
    stat = rec(b'STAT', 0x801, sub(b'EDID', b'ProbeMarker\x00')
               + sub(b'MODL', b'Synthetic\\Marker.nif\x00') + sub(b'MODB', s.pack('<f', 9.5)), True)
    return header + group(b'GLOB', glob) + group(b'STAT', stat)


if __name__ == '__main__':
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('output', type=Path)
    args.add_argument('--version', type=float, choices=(0.8, 1.0), default=1.0)
    a = args.parse_args()
    a.output.write_bytes(make(a.version))
