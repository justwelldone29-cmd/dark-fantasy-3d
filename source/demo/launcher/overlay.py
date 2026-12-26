#!/usr/bin/env python3
"""Distinct Frostpine demo app applied only to fresh verified stock1 staging."""
import argparse, pathlib, hashlib, json, shutil
p=argparse.ArgumentParser(description=__doc__);p.add_argument('stage',type=pathlib.Path);a=p.parse_args()
s=a.stage/'source';app=s/'app';j=app/'src/main/java';local=pathlib.Path(__file__).parent
def set_text(file,old,new):
 t=file.read_text();n=t.count(old);assert n==1,(file,n,old[:150]);file.write_text(t.replace(old,new,1))
def section(file,start,end,new):
 t=file.read_text();assert t.count(start)==1 and t.count(end)==1,(start,end);i=t.index(start);k=t.index(end,i);file.write_text(t[:i]+new+t[k:])
g=app/'build.gradle';t=g.read_text();assert 'applicationId "com.ast.openmw.stock"' in t and '0.52.0-1-stock1' in t
g.write_text(t.replace('com.ast.openmw.stock','com.ast.openmw.demo').replace('0.52.0-1-stock1','0.52.0-1-demo1').replace('OpenMW Android stock identity','OpenMW Android demo identity'))
for f in app.glob('src/main/res/values*/strings.xml'):
 t=f.read_text()
 if '<string name="app_name">OpenMW Stock</string>' in t:
  set_text(f,'<string name="app_name">OpenMW Stock</string>','<string name="app_name">Frostpine Demo</string>')
f=j/'ui/activity/MainActivity.kt'
section(f,'    private fun initializeLauncher(savedInstanceState: Bundle?) {','    /**\n     * 0.51.0-24: start screen', '''    private fun initializeLauncher(savedInstanceState: Bundle?) {
        MyApp.app.defaultScaling = determineScaling()
        prefs = PreferenceManager.getDefaultSharedPreferences(this)
        prefs.edit().putString("bugsnag_consent", "false").putBoolean("pref_truetype_fonts", true).apply()
        migrateRetiredShaderSelection()
        window.setBackgroundDrawable(
            android.graphics.drawable.ColorDrawable(ui.launcher.LauncherStyle.PANEL)
        )
        migrateObjectPagingMinSizeDefault()
        migrateOpenMw050SettingsPreferences()
        migrateOpenMw051SettingsPreferences()
        migrateOpenMw051GroundcoverPreferences()
        showBundledDemoHome()
    }

    private fun showBundledDemoHome() {
        val density = resources.displayMetrics.density
        val panel = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER
            setPadding((24*density).toInt(), 0, (24*density).toInt(), 0)
            setBackgroundColor(android.graphics.Color.rgb(24, 33, 38))
        }
        val title = android.widget.TextView(this).apply {
            text = "FROSTPINE"
            gravity = android.view.Gravity.CENTER
            setTextColor(android.graphics.Color.rgb(236, 221, 175))
            textSize = 34f
        }
        val desc = android.widget.TextView(this).apply {
            text = "Standalone world / OpenMW 0.52.0 Android demo"
            gravity = android.view.Gravity.CENTER
            setTextColor(android.graphics.Color.WHITE)
            textSize = 16f
        }
        val play = android.widget.Button(this).apply {
            text = "PLAY · Играть"
            setOnClickListener { checkStartGame() }
        }
        panel.addView(title); panel.addView(desc); panel.addView(play)
        val buttons = android.widget.Button(this).apply {
            text = "CONTROLS · Управление"
            setOnClickListener { startActivity(LauncherPageActivity.intent(this@MainActivity, getString(R.string.launcher_tile_controls), "cat_ui", "cat_ui_onscreen")) }
        }
        panel.addView(buttons)
        setContentView(panel)
        play.requestFocus()
    }

''')
section(f,'    private fun checkStartGame() {','    private fun deleteRecursive(','''    private fun checkStartGame() {
        // Bundled original standalone game. Never use Morrowind.ini or storage picker.
        if (!launchInProgress) startGame()
    }

''')
section(f,'                val inst = GameInstaller(prefs.getString("game_files", "")!!)\n\n                // Regenerate the fallback file','                // Keep the writable CaveBros resource mirror', '''                file.BundledDemo.configure(this@MainActivity)

''')
# Legacy storage migration must never adopt an older install's user data.
f=j/'utils/MyApp.kt'
section(f,'        // A chosen saves folder also holds the user config', '        Log.i(TAG, "OpenMW user storage:', '')
section(f,'    private fun legacyUserStorageMigrationNeeded(): Boolean {','    private fun legacyUserStorageDirectory()', '''    private fun legacyUserStorageMigrationNeeded(): Boolean = false

''')
f=j/'ui/activity/MainActivity.kt'
section(f,'    private fun configuredUserDataDir(): File? {','    /**\n     * Generates openmw.cfg', '''    private fun configuredUserDataDir(): File? = null

''')
shutil.copyfile(local/'BundledDemo.kt',j/'file/BundledDemo.kt')
# Prevent any legacy-storage permission request in the separate standalone APK.
f=app/'src/main/AndroidManifest.xml';t=f.read_text();t=t.replace('    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />\n','').replace('    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" />\n','').replace('        android:requestLegacyExternalStorage="true"\n','');f.write_text(t)
shutil.copyfile(local/'verify_demo.gradle',app/'verify_demo.gradle')
with g.open('a') as out: out.write("\n// Separate Frostpine data+digest gate\napply from: 'verify_demo.gradle'\n")
print("Standalone demo launcher and separate application identity staged.")
