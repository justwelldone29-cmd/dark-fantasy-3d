#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in stock variant for OWN, clean build staging directory; never apply to reference APK tree."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ASSET = 'source/app/src/main/assets/android_stock/android_stock_neutral.omwfx'
GRADLE = 'source/app/build.gradle'
ACTIVITY = 'source/app/src/main/java/ui/activity/MainActivity.kt'
# Separate, independently licensed pass. Exact bytes become part of the build/runtime gate.
NEUTRAL = Path(__file__).with_name('android_stock_neutral.omwfx').read_bytes()
MANIFEST = json.loads(Path(__file__).with_name('manifest.json').read_text(encoding='utf-8'))
SHA = MANIFEST['neutral_sha256']
if hashlib.sha256(NEUTRAL).hexdigest() != SHA:
    raise SystemExit('Independent neutral source does not match pinned manifest')


def once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'expected unique unchanged pinned source anchor: {old[:120]!r}')
    return text.replace(old, new, 1)


def region(text, start, end, new):
    # Strict boundaries; neighboring payload checks remain unchanged.
    if text.count(start) != 1 or text.count(end) != 1:
        raise ValueError('missing unique boundaries: ' + start)
    i, j = text.index(start), text.index(end)
    if i >= j:
        raise ValueError('reversed boundaries: ' + start)
    return text[:i] + new + text[j:]


def gradle(text):
    text = once(text, "def openMwAndroidVersionName = '0.52.0-1'", "def openMwAndroidVersionName = '0.52.0-1-stock1'")
    text = once(text, "        file('src/main/assets/android_omwfx/android_optics_051.omwfx'),", "        file('src/main/assets/android_stock/android_stock_neutral.omwfx'),")
    text = once(text, 'applicationId "com.ast.openmw"', 'applicationId "com.ast.openmw.stock"')
    text = once(text, "calculateVersion() != '0.52.0-1'", "calculateVersion() != '0.52.0-1-stock1'")
    text = once(text, 'release identity must be versionName 0.52.0-1 and versionCode 5201.', 'stock identity must be versionName 0.52.0-1-stock1 and versionCode 5201.')
    text = once(text, "!launcherMainActivity.contains('ui.launcher.LauncherUpdate.check(BuildConfig.VERSION_NAME')", "!launcherMainActivity.contains('OPENMW_STOCK_NO_UPSTREAM_UPDATES')")
    text = once(text, 'launcher, OMWFX consolidation or About information is incomplete.', 'launcher, neutral preset or About information is incomplete.')
    text = region(text, '        // 0.51.0-22: Godrays, Sun Glow, Lens Flare, Bloom and RainLens share one\n', '        def finalWaterVertex =', f'''        // OPENMW_STOCK_VARIANT: original unified-optics asset is not part of this source-only variant.
        // Independent, neutral pass has an exact digest gate; no upstream identities are impersonated.
        def neutral = file('src/main/assets/android_stock/android_stock_neutral.omwfx')
        def neutralHex = java.security.MessageDigest.getInstance('SHA-256').digest(neutral.bytes)
                .collect {{ String.format('%02x', it & 0xff) }}.join()
        if (neutralHex != '{SHA}') {{
            throw new GradleException('Stock neutral shader bytes do not match the independently licensed source')
        }}
        if (!fileTree('src/main/assets/android_omwfx').files.isEmpty() ||
            !fileTree('src/main/assets/libopenmw/resources').matching {{ include '**/android_optics_051.omwfx' }}.files.isEmpty()) {{
            throw new GradleException('Stock package must be staged without the upstream combined-optics resource')
        }}
        def allowedOmwfx = ['android_stock/android_stock_neutral.omwfx',
                'libopenmw/resources/vfs/shaders/adjustments.omwfx',
                'libopenmw/resources/vfs/shaders/bloomlinear.omwfx',
                'libopenmw/resources/vfs/shaders/debug.omwfx',
                'libopenmw/resources/vfs/shaders/internal_distortion.omwfx'] as Set
        def assetRoot = file('src/main/assets')
        def foundOmwfx = fileTree(assetRoot).matching {{ include '**/*.omwfx' }}.files
                .collect {{ assetRoot.toPath().relativize(it.toPath()).toString().replace((char)92, (char)47) }} as Set
        if (!allowedOmwfx.containsAll(foundOmwfx)) {{
            throw new GradleException('Unexpected OMWFX file in stock assets: ' + (foundOmwfx - allowedOmwfx))
        }}
        if (!launcherMainActivity.contains('OPENMW_STOCK_NEUTRAL_SHA256') ||
                !launcherMainActivity.contains('{SHA}')) {{
            throw new GradleException('Stock neutral shader build/runtime digest gates must agree')
        }}

''')
    return text


def activity(text):
    text = once(text, '        val opticsShader = "$OMWFX_OPTICS_TECHNIQUE.omwfx"', '        // OPENMW_STOCK_VARIANT: independent neutral pass, not upstream combined optics.\n        val opticsShader = "$OMWFX_OPTICS_TECHNIQUE.omwfx"')
    text = once(text, 'assets.open("android_omwfx/$opticsShader")','assets.open("android_stock/$opticsShader")')
    text = region(text, '        val opticsText = opticsUserTarget.readText()\n', '        val waterVertexText = File(\n', f'''        // Read both deployed files; reject a missing or mismatched neutral shader.
        for (target in listOf(opticsPrivateTarget, opticsUserTarget)) {{
            val digest = java.security.MessageDigest.getInstance("SHA-256").digest(target.readBytes())
                .joinToString("") {{ "%02x".format(java.util.Locale.ROOT, it.toInt() and 0xff) }}
            if (digest != OPENMW_STOCK_NEUTRAL_SHA256) {{
                throw IOException("Stock neutral shader digest mismatch: ${{target.name}}")
            }}
        }}

''')
    text = once(text, '"Synced OpenMW 0.52 Android OMWFX payload: unified optics (Godrays, Sun Glow, Lens Flare, Bloom, RainLens)"', '"Synced stock OpenMW 0.52 Android: neutral diagnostic pass (no combined-optics preset)"')
    text = once(text, 'private const val OMWFX_OPTICS_TECHNIQUE = "android_optics_051"', f'private const val OMWFX_OPTICS_TECHNIQUE = "android_stock_neutral"\n        private const val OPENMW_STOCK_NEUTRAL_SHA256 = "{SHA}"')
    text = once(text, 'private const val OMWFX_PRESET_VALUE = "omwfx"', 'private const val OMWFX_PRESET_VALUE = "stock_neutral"')
    text = once(text, 'if (prefs.getString(key, null) == "omwfx_plus")', 'if (prefs.getString(key, null) in listOf("omwfx_plus", "omwfx"))')
    # Passthrough does not rely on alpha-tested foliage depth; preserve user setting.
    text = once(text, '"transparent postpass" to if (omwfxSelected) "true" else if (', '"transparent postpass" to if (')
    text = once(text, 'transparentPostpass=${if (omwfxSelected) "forced-on" else "launcher"}', 'transparentPostpass=launcher')
    text = once(text, 'omwfx=${if (omwfxSelected) "enabled" else "off"}', 'neutralPass=${if (omwfxSelected) "selected" else "off"}')
    text = once(text, 'Enabled OMWFX OpenMW 0.52 preset (unified optics: Godrays, Sun Glow, Lens Flare, Bloom, RainLens): $chain', 'Enabled stock neutral diagnostic pass (no additional effects): $chain')
    text = once(text, '''        // Google Play updates the Automotive build itself, so it shows no update button.
        if (!BuildConfig.IS_AUTOMOTIVE_BUILD)
            ui.launcher.LauncherUpdate.check(BuildConfig.VERSION_NAME, updateListener)''', '''        // OPENMW_STOCK_NO_UPSTREAM_UPDATES: this independently named variant is not the author's release.
        // Do not suggest an incompatible upstream update to the user.''')
    text = once(text, '"gateh_bloom051.omwfx",', '"gateh_bloom051.omwfx",\n            "android_optics_051.omwfx",')
    text = text.replace("OMWFX was selected, but", "Stock neutral pass was selected, but").replace("but no OMWFX techniques were found", "but no neutral diagnostic technique was found").replace("Disabled OMWFX post-processing preset.", "Disabled stock neutral diagnostic preset.")
    return text


LABELS = {'values':'Neutral (no effects)', 'values-de':'Neutral (keine Effekte)', 'values-fr':'Neutre (sans effets)', 'values-ko':'중립 (효과 없음)', 'values-pl':'Neutralny (bez efektów)', 'values-ru':'Нейтральный (без эффектов)', 'values-sv':'Neutral (inga effekter)'}


def strings(text, locale):
    text = once(text, '<string name="app_name">OpenMW</string>', '<string name="app_name">OpenMW Stock</string>')
    text = once(text, '<item>OMWFX</item>', f'<item>{LABELS[locale]}</item>')
    if locale=='values': text = once(text, '<item>omwfx</item>', '<item>stock_neutral</item>')
    return text


def plan(root):
    assets = root/'source/app/src/main/assets'
    old = assets/'android_omwfx'
    if old.exists() and any(p.is_file() for p in old.rglob('*')):
        raise ValueError('stock staging still holds upstream combined-optics assets; choose a fresh source-only staging directory')
    if assets.exists() and list(assets.rglob('android_optics_051.omwfx')):
        raise ValueError('stock staging must not hold any packaged upstream combined-optics copy')
    files = {GRADLE:gradle((root/GRADLE).read_text(encoding='utf-8')), ACTIVITY:activity((root/ACTIVITY).read_text(encoding='utf-8'))}
    for loc in LABELS:
        p = f'source/app/src/main/res/{loc}/strings.xml'
        files[p] = strings((root/p).read_text(encoding='utf-8'), loc)
    # Validate all anchors first. Only then create a single known source resource.
    if (root/ASSET).exists():
        raise ValueError('stock asset already exists; use fresh pinned staging')
    return {p:s.encode('utf-8') for p,s in files.items()} | {ASSET:NEUTRAL}


if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('fresh_staging',type=Path);p.add_argument('--apply',action='store_true',help='write to requested staging (default dry-run)');args=p.parse_args()
    try:
        changes=plan(args.fresh_staging)
        if args.apply:
            for name,data in changes.items():
                target=args.fresh_staging/name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(data)
        print(('APPLIED' if args.apply else 'DRY RUN') + ' stock1: ' + str(len(changes)) + ' files; SHA256=' + SHA)
    except (ValueError,OSError) as exc:
        print('FAILED: '+str(exc),file=sys.stderr);sys.exit(1)
