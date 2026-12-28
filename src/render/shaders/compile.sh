#!/bin/sh
# Regenerate checked-in SPIR-V C++ words; no shader compiler needed on target.
set -eu
cd "$(dirname "$0")"
: "${GLSLANG:=glslangValidator}"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT INT TERM
"$GLSLANG" -V --target-env vulkan1.0 mesh.vert -o "$temp/mesh.vert.spv"
"$GLSLANG" -V --target-env vulkan1.0 mesh.frag -o "$temp/mesh.frag.spv"
python3 - "$temp" <<'PY'
from pathlib import Path
import struct
import sys
src = Path(sys.argv[1])
out = ["// Generated from mesh.vert and mesh.frag by compile.sh.\n",
       "// Original shader source, SPIR-V 1.0 / Vulkan 1.0.\n",
       "#pragma once\n#include <cstdint>\n\nnamespace sky::render::shaders {\n"]
for file, symbol in [('mesh.vert.spv', 'kMeshVertex'), ('mesh.frag.spv', 'kMeshFragment')]:
    raw = (src / file).read_bytes()
    words = struct.unpack('<' + 'I' * (len(raw)//4), raw)
    assert words[0] == 0x07230203
    out.append('inline constexpr std::uint32_t ' + symbol + '[] = {\n')
    for start in range(0, len(words), 8):
        out.append('    ' + ', '.join(f'0x{x:08x}u' for x in words[start:start+8]) + ',\n')
    out.append('};\n')
out.append('} // namespace sky::render::shaders\n')
Path('mesh_spirv.hpp').write_text(''.join(out))
PY
