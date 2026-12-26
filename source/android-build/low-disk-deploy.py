#!/usr/bin/env python3
"""Avoid creating two extra ~1 GiB copies of the fully linked, unstripped engine ELF."""
import argparse
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__);p.add_argument('build_sh',type=Path);path=p.parse_args().build_sh
s=path.read_text()
a='find build/$ARCH/openmw-prefix/ -iname "libopenmw.so" -exec cp "{}" ../app/src/main/jniLibs/$ABI/libopenmw.so \\;'
new='''OPENMW_FINAL_ELF="build/$ARCH/openmw-prefix/src/openmw-build/libopenmw.so"
test -s "$OPENMW_FINAL_ELF"
# Keep the original with symbols. Strip directly into an independent output file.
llvm-strip --strip-unneeded -o "../app/src/main/jniLibs/$ABI/libopenmw.so" "$OPENMW_FINAL_ELF"'''
b='cp "$OPENMW_SYMBOL_LIB" "./symbols/$ABI/libopenmw.so"'
c='ln "$OPENMW_SYMBOL_LIB" "./symbols/$ABI/libopenmw.so"'
if s.count(a)!=1 or s.count(b)!=1: raise SystemExit('unexpected pinned build.sh layout (or already patched)')
path.write_text(s.replace(a,new).replace(b,c))
