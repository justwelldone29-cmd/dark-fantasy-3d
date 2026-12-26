#!/usr/bin/env python3
"""Map debug source paths before hashing libhandheld build IDs, not after linking/signing."""
from pathlib import Path
import argparse
p=argparse.ArgumentParser(description=__doc__);p.add_argument('source',type=Path);source=p.parse_args().source
f=source/'app/src/main/cpp/Android.mk'
old='LOCAL_SRC_FILES := handheld.c\n'
extra='''# Absolute build/staging paths must not perturb the helper ELF build ID.
LOCAL_CFLAGS += -ffile-prefix-map=$(abspath $(LOCAL_PATH)/../../../..)=/src -ffile-prefix-map=$(abspath $(NDK_ROOT))=/ndk -fdebug-compilation-dir=/src
'''
s=f.read_text()
if s.count(old)!=1 or extra in s:raise SystemExit('unexpected/already-normalized JNI build file')
f.write_text(s.replace(old,old+extra))
