#!/usr/bin/env python3
"""Actual SDK aapt/aapt2 positive and negative check using original non-launchable test resource APK.
No game content, engine code, DEX, or Android signing identity is produced. Fixture is temporary.
"""
import argparse,json,subprocess,tempfile,xml.etree.ElementTree as ET
from pathlib import Path
import stock1

def call(*args):
    return subprocess.check_output([str(x) for x in args],stderr=subprocess.STDOUT,text=True,timeout=60)
def build(base, jar, tools, bad):
    base.mkdir();src=base/'res';compiled=base/'compiled.zip';output=base/'resource-test-only.apk'
    # Manifest application id deliberately tested at the real target ID in a temporary
    # noninstallable fragment with no implementation of MainActivity at all.
    manifest=base/'AndroidManifest.xml';manifest.write_text('''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.ast.openmw.stock" android:versionCode="5201" android:versionName="0.52.0-1-stock1"><uses-sdk android:minSdkVersion="21" android:targetSdkVersion="29"/><application android:hasCode="false" android:label="@string/app_name"><activity android:name="ui.activity.MainActivity" android:exported="true" android:label="@string/app_name"><intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter></activity></application></manifest>''')
    for locale,value in stock1.LABELS.items():
        d=src/('values' if locale=='(default)' else 'values-'+locale);d.mkdir(parents=True)
        r=ET.Element('resources');ET.SubElement(r,'string',name='app_name').text='OpenMW Stock'
        labels=ET.SubElement(r,'string-array',name='pref_shadersDir_entries')
        # Last entry mock intentionally reverts just one locale for negative fixture.
        for x in ('Original','Modified','Zesterer','OMWFX' if bad and locale=='ru' else value):ET.SubElement(labels,'item').text=x
        if locale=='(default)':
            v=ET.SubElement(r,'string-array',name='pref_shadersDir_values')
            for x in ('none','modified','zesterer','stock_neutral'):ET.SubElement(v,'item').text=x
        ET.ElementTree(r).write(d/'strings.xml',encoding='utf-8')
    call(tools/'aapt2','compile','--dir',src,'-o',compiled)
    call(tools/'aapt2','link','-I',jar,'--manifest',manifest,'-o',output,compiled)
    f=[];stock1.badging_labels(call(tools/'aapt','dump','badging',output),f)
    result=stock1.resource_labels(call(tools/'aapt','dump','--values','resources',output),f)
    result['failures']=f;return result
def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('sdk',type=Path);p.add_argument('--out',type=Path);a=p.parse_args()
    with tempfile.TemporaryDirectory() as t:
        t=Path(t);jar=a.sdk/'platforms/android-35/android.jar';tools=a.sdk/'build-tools/35.0.0'
        good=build(t/'good',jar,tools,False);bad=build(t/'bad',jar,tools,True)
    result={'scope':'real Android Build Tools on synthetic compiled resource table only. APK lacks game, DEX and signing. Not installable or distributed.', 'passes':not good['failures'] and 'bad preset entries: ru' in bad['issues'], 'positive':good,'negative':bad}
    out=json.dumps(result,ensure_ascii=False,indent=2)+'\n'
    if a.out:a.out.write_text(out)
    else:print(out,end='')
    raise SystemExit(0 if result['passes'] else 1)
if __name__=='__main__':main()
