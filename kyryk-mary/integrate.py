from pathlib import Path
import shutil
root=Path('clean')
def edit(file,old,new):
 p=root/file
 s=p.read_text()
 assert old in s, old
 p.write_text(s.replace(old,new,1))
edit('apktool.yml','versionCode: 24','versionCode: 26')
edit('apktool.yml','versionName: 25.0','versionName: 26.0')
edit('AndroidManifest.xml','<application ','<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application ')
alias='''
        <activity-alias android:name=".{name}" android:targetActivity=".MainActivity" android:icon="@drawable/{icon}" android:enabled="{enabled}" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity-alias>'''
p=root/'AndroidManifest.xml'
s=p.read_text()
s=s[:s.index('<intent-filter>')]+'''</activity>'''+alias.format(name='Day',icon='kyryk_mary',enabled='true')+alias.format(name='Night',icon='night',enabled='false')+'''
        <receiver android:name=".Streak" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
                <action android:name="android.intent.action.TIME_SET"/>
            </intent-filter>
        </receiver>
    </application>
</manifest>
'''
p.write_text(s)
edit('smali/com/kyrykmry/learn/MainActivity.smali','    invoke-virtual {p1, v0}, Landroid/webkit/WebView;->loadUrl','    invoke-static {p1}, Lcom/kyrykmry/learn/Streak;->attach(Landroid/webkit/WebView;)V\n\n    invoke-virtual {p1, v0}, Landroid/webkit/WebView;->loadUrl')
edit('assets/app.js','function persist() {','function persist() {\n  syncSeries();')
with (root/'assets/app.js').open('a') as f:f.write('\n'+Path('streak.js').read_text())
with (root/'assets/home.css').open('a') as f:f.write('\n.stat.fire.atRisk{color:#ff4848;filter:drop-shadow(0 0 5px #ff2828aa)}.atRisk path:first-child{fill:#ff3939}\n')
shutil.copy('night.webp',root/'res/drawable-nodpi/night.webp')
shutil.copy('night.webp',root/'assets/night.webp')
for name in ['index.html','app.js','home.css']:
 p=root/'assets'/name
 p.write_text(p.read_text().replace('icon.png','day.webp'))
shutil.copy('day.webp',root/'assets/day.webp')
(root/'assets/icon.png').unlink()
