# Frostpine Village • original standalone world

`Frostpine.omwaddon` is a deterministic classic-format OpenMW addon, not an Oblivion or Morrowind asset. Loads after the exact official OpenMW **Game Template** `template.omwgame` (5cfb3cf53db4e744ef7a2f0b37f59e53719f2ad9; master SHA-256 `376ed9ee516e26f05a95aae247eaaff49b5f1e51b8bbd0c334994c22ecb29116`, 150647 bytes). The template provides player definitions and basic game infrastructure; the original forest island, village layout and terrain are created by `generate.py`.

## Data layout & entry

- Overlay asset agent data with `meshes/fantasy/{pine_01,cottage_01,moss_rock_01,fern_01,ruin_wall_01}.dae` and `textures/fantasy/{grass,path}.dds` into the application's demo data directory. These references are not commercial game assets. Keep the same lowercase names.
- `template.omwgame`, then `Frostpine.omwaddon`, in this order; existing template's sole exterior (0,0) intentionally gets named `Frostpine Village` and replaced terrain. No template reference objects were present in that cell.
- For a native CLI launch bypassing the original initial-game sequence: `--content=template.omwgame --content=Frostpine.omwaddon --skip-menu=1 --new-game=0 --start='Frostpine Village'`. OpenMW `World::startNewGame` and `findExteriorPosition` choose the named exterior center (4096,4096); ground sample at spawn is 256. The actual engine should adjust Z. Launcher/device behavior must be separately tested. OpenMW template has no teleport start script.
- A small settlement with four cottages, a gently curved road north, and a ruined gate, framed by an island forest. Nine 8192-unit cells, matching 65×65 terrain samples, hill/water edges; 257 static placements; `placements.json` records actual world coordinates, rotations and scales. This is a walkable environmental prototype, not an authored story/NPC economy or complete RPG; no claim of validated collisions, GPU frames, or Android gameplay.

## Rebuild and verify

```sh
python3 -B demo/world/generate.py
# GNU C++20 with OpenSceneGraph header files available
OSG_INCLUDE_DIR=/path/to/osg/include bash demo/world/run.sh /path/to/openmw-0.52.0 /path/to/template.omwgame
```

The second command regenerates both plugin and placement file and byte-compares them with checked-in files. It compiles actual (`6624b6b9355a58d3f6f79a629c9694d904dc1b3c`) ESMReader, Cell, CellRef, Land, Static, LandTexture, Region and dependency sources; no replacement parser. Uses OSG headers for inline types only, and does not link Android libraries or render a scene. The native test checks the actual named start, master bytes/metadata and Player record, record counts, texture palette, unambiguous placement IDs and cell assignment, fully decoded LAND vertices/normals/colours and 780 matching seam vertices. See `test-run.txt`.

The world script intentionally has no assets copied from a proprietary game. Existing source asset licensing for the OpenMW template and original mesh/texture creation belongs in the corresponding upstream/asset manifests. `placements.json` and `Frostpine.omwaddon` may be redistributed with this generator.
