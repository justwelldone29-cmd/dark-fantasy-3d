#!/usr/bin/env python3
"""Exercise independent source-stage audit on a minimal subset of pinned source, not a build."""
import argparse,json,subprocess,tempfile
from pathlib import Path
from check_stock_sources import blob,check,PORT_COMMIT
from stock1 import LABELS

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('coord',type=Path);p.add_argument('engine',type=Path);p.add_argument('port',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    with tempfile.TemporaryDirectory() as t:
        t=Path(t)
        # Work only on necessary source files to avoid competing with build's disk/RAM.
        names=['source/app/build.gradle','source/app/src/main/java/ui/activity/MainActivity.kt']
        for c in LABELS:
            names.append('source/app/src/main/res/'+('values' if c=='(default)' else 'values-'+c)+'/strings.xml')
        for n in names:
            p=t/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(blob(a.port,PORT_COMMIT,n))
        # Use the known local source transformation and independently check the resulting files.
        log=subprocess.check_output(['python3','-B',str(a.coord/'render/stock_variant/apply.py'),str(t),'--apply'],text=True,timeout=60)
        good=check(a.coord,a.engine,a.port,t)
        # Deliberately break a runtime check on this temporary source-only fixture.
        p=t/'source/app/src/main/java/ui/activity/MainActivity.kt';text=p.read_text()
        assert 'if (digest != OPENMW_STOCK_NEUTRAL_SHA256)' in text
        p.write_text(text.replace('if (digest != OPENMW_STOCK_NEUTRAL_SHA256)','if (digest != "fixture-wrong-value")',1))
        bad=check(a.coord,a.engine,a.port,t)
    r={'scope':'real pinned source fragments and reviewed transformation, temporary fixture, no native or Android assembly; not the actual stock stage.',
       'apply_log':log,'pass':good['pass'] and not bad['pass'] and 'kotlin-shader-checks' in bad['failures'],'positive':good,'negative':bad}
    out=json.dumps(r,indent=2,ensure_ascii=False)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    raise SystemExit(0 if r['pass'] else 1)
if __name__=='__main__':main()
