import hashlib,io,unittest,unittest.mock as mock,zipfile
from pathlib import Path
import stock1
from audit_apk import audit
import test_audit_apk as fixtures

def resources(overrides=None, values=('none','modified','zesterer','stock_neutral')):
    overrides=overrides or {}
    text=''
    for config,label in stock1.LABELS.items():
        text+=f'      config {config}:\n'
        text+='        resource 0x7f01 com.ast.openmw.stock:string/app_name: t=0x03\n'
        text+='          (string8) "OpenMW Stock"\n'
        text+='        resource 0x7f02 com.ast.openmw.stock:array/pref_shadersDir_entries: <bag>\n'
        for i,v in enumerate(['Original','Modified','Zesterer',overrides.get(config,label)]):text+=f'          #{i} (Key=0x01000004): (string8) "{v}"\n'
        if config=='(default)':
            text+='        resource 0x7f03 com.ast.openmw.stock:array/pref_shadersDir_values: <bag>\n'
            for i,v in enumerate(values):text+=f'          #{i} (Key=0x01000004): (string8) "{v}"\n'
    return text

def badging(package='com.ast.openmw.stock',version='0.52.0-1-stock1'):
    return "package: name='%s' versionCode='5201' versionName='%s'\nsdkVersion:'21'\ntargetSdkVersion:'29'\nlaunchable-activity: name='ui.activity.MainActivity' label='OpenMW Stock'\napplication-label:'OpenMW Stock'\napplication-label-ru:'OpenMW Stock'"%(package,version)

class StockChecks(unittest.TestCase):
    def assets(self, entries, expect):
        with mock.patch.object(stock1,'EXPECTED_FX',expect),io.BytesIO() as data:
            with zipfile.ZipFile(data,'w') as z:
                for k,v in entries.items():z.writestr(k,v)
            data.seek(0)
            with zipfile.ZipFile(data) as z:
                fail=[];r=stock1.assets(z,fail)
                return r,fail
    def test_exact_hashes_and_path_set(self):
        data={'assets/android_stock/toy.omwfx':b'original synthetic shader'}
        exp={p:hashlib.sha256(v).hexdigest() for p,v in data.items()}
        _,fail=self.assets(data,exp);self.assertEqual(fail,[])
        r,fail=self.assets({'assets/android_stock/toy.omwfx':b'wrong'},exp);self.assertTrue(fail);self.assertEqual(r['digest_mismatches'],list(data))
    def test_old_path_detected_even_if_extension_renamed(self):
        r,fail=self.assets({'assets/android_omwfx/toy.bin':b'fixture'},{});self.assertTrue(fail);self.assertEqual(r['retired_paths'],['assets/android_omwfx/toy.bin'])
    def test_missing_and_unexpected_shaders(self):
        r,fail=self.assets({'foo.omwfx':b'fixture'}, {'required.omwfx':'0'*64});self.assertTrue(fail);self.assertEqual(r['unexpected'],['foo.omwfx']);self.assertEqual(r['missing'],['required.omwfx'])
    def test_renamed_fixture_fingerprint(self):
        b=b'x'*21671
        with mock.patch.object(stock1,'OLD_FX_HASH',hashlib.sha256(b).hexdigest()):
            r,fail=self.assets({'assets/renamed.txt':b},{});self.assertTrue(fail);self.assertEqual(r['old_exact_hash_matches'],['assets/renamed.txt'])
    def test_allowed_legacy_cleanup_basename(self):
        fail=[];stock1.dex_markers([b' '.join(stock1.NEEDED_DEX)+b' android_optics_051.omwfx'],fail);self.assertEqual(fail,[])
    def test_still_opens_legacy_path(self):
        fail=[];stock1.dex_markers([b' '.join(stock1.NEEDED_DEX)+b' android_omwfx/'],fail);self.assertTrue(fail)
    def test_compiled_resource_labels_all_locales(self):
        fail=[];r=stock1.resource_labels(resources(),fail);self.assertEqual(fail,[]);self.assertEqual(len(r['resources']['array/pref_shadersDir_entries']),7)
    def test_localized_preset_leakage(self):
        fail=[];r=stock1.resource_labels(resources({'ru':'OMWFX'}),fail);self.assertTrue(fail);self.assertIn('bad preset entries: ru',r['issues'])
    def test_preset_value_mismatch(self):
        fail=[];r=stock1.resource_labels(resources(values=('none','modified','zesterer','omwfx')),fail);self.assertIn('preset values mismatch',r['issues'])
    def test_launcher_label_leakage(self):
        fail=[];stock1.badging_labels(badging().replace("application-label-ru:'OpenMW Stock'","application-label-ru:'OpenMW'"),fail);self.assertTrue(fail)

class ProfileChecks(unittest.TestCase):
    def fake_audit(self, profile, identity):
        fixture=fixtures.AuditTest();fixture.setUp();self.addCleanup(fixture.doCleanups);fixture.make()
        signature="Verifies\nVerified using v2 scheme (APK Signature Scheme v2): true\nSigner #1 certificate SHA-256 digest: "+'9'*64
        def fake_run(args):
            if args[0]=='aapt':
                if 'badging' in args:return 0,badging(*identity)
                if 'resources' in args:return 0,resources()
                return 0,'A: android:extractNativeLibs=(type 0x12)0xffffffff'
            if args[0]=='apksigner':return 0,signature
            return 0,'Dynamic section at offset 128:\n'
        with mock.patch('audit_apk.locate',side_effect=lambda n,p:n),mock.patch('audit_apk.run',side_effect=fake_run), mock.patch.object(stock1,'assets',return_value={}),mock.patch.object(stock1,'dex_markers',return_value={}):
            return audit(fixture.p,profile=profile)
    def test_reference_profile_rejects_stock1_identity(self):
        self.assertIn('could not verify pinned applicationId/versionCode/versionName',self.fake_audit('reference',('com.ast.openmw.stock','0.52.0-1-stock1'))['failures'])
    def test_stock1_profile_rejects_baseline_identity(self):
        self.assertIn('could not verify pinned applicationId/versionCode/versionName',self.fake_audit('stock1',('com.ast.openmw','0.52.0-1'))['failures'])
    def test_stock1_identity_happy_path_with_synthetic_mocked_tools(self):
        r=self.fake_audit('stock1',('com.ast.openmw.stock','0.52.0-1-stock1'));self.assertEqual(r['static_gate'],'pass')
