"""Original toy fixtures; never claim an OpenMW build or expose a real binary."""
import hashlib, struct, zlib, tempfile, unittest, unittest.mock as mock, warnings, zipfile
from pathlib import Path
import audit_apk as a

def fake_elf(machine=183, align=16384):
    n=192
    hdr=struct.pack('<16sHHIQQQIHHHHHH',b'\x7fELF\x02\x01\x01'+9*b'\0',3,machine,1,0,64,0,0,64,56,2,0,0,0)
    load=struct.pack('<IIQQQQQQ',1,5,0,0,0,n,n,align)
    dyn=struct.pack('<IIQQQQQQ',2,4,176,176,176,16,16,8)
    return hdr+load+dyn+16*b'\0'

def dex_header():
    # A toy checksum-correct header only; this does not contain runnable bytecode.
    b=bytearray(112);b[:8]=b'dex\n035\0';struct.pack_into('<III',b,32,len(b),112,0x12345678)
    b[12:32]=hashlib.sha1(b[32:]).digest();struct.pack_into('<I',b,8,zlib.adler32(b[12:]));return bytes(b)

class AuditTest(unittest.TestCase):
    def setUp(self):
        d=tempfile.TemporaryDirectory();self.addCleanup(d.cleanup);self.p=Path(d.name)/'original-test-fixture.apk'
        self.entries={'lib/arm64-v8a/'+n:fake_elf() for n in a.BASELIBS}
        self.entries.update({n:b'original test' for n in a.ASSETS})
        self.entries.update({a.VERSION:b'0.52.0\nfixture','AndroidManifest.xml':b'placeholder; aapt must reject','classes.dex':dex_header(),a.PINFILE:('commit='+a.PIN).encode()})
    def make(self):
        with zipfile.ZipFile(self.p,'w') as z:
            for n,v in self.entries.items(): z.writestr(n,v)
    def audit(self,**kwargs):
        self.make()
        with mock.patch.object(a,'locate',return_value=None):
            return a.audit(self.p,**kwargs)
    def test_dex_header_corruption_rejected(self):
        self.entries['classes.dex']=dex_header()[:-1]+b'X'
        self.assertIn('DEX header/checksum failed',str(self.audit()['failures']))
    def test_incorrect_engine_source_label_rejected(self):
        self.entries[a.PINFILE]=b'commit=none'
        self.assertIn('packager engine commit label',str(self.audit()['failures']))
    def test_unresolved_dynamic_dependency_never_a_pass(self):
        # Exercise classification without needing a deliberately broken executable.
        with mock.patch.object(a.shutil,'which',return_value='/usr/bin/readelf'), mock.patch.object(a,'run',return_value=(0,'Dynamic section at offset 128:\n 0x1 (NEEDED) Shared library: [libunresolved_fixture.so]')):
            r=self.audit()
        self.assertIn('libunresolved_fixture.so',str(r['not_verified']))
    def test_detector_reports_unverified_without_android_tools(self):
        r=self.audit();self.assertEqual(r['static_gate'],'incomplete');self.assertEqual(r['zip_crc'],'ok')
        self.assertIn('apksigner unavailable',str(r['not_verified']))
    def test_wrong_architecture_detected(self):
        self.entries['lib/arm64-v8a/libopenmw.so']=fake_elf(62)
        self.assertIn('not an AArch64',str(self.audit()['failures']))
    def test_missing_engine_rejected(self):
        del self.entries['lib/arm64-v8a/libopenmw.so'];self.assertIn('missing pinned libraries',str(self.audit()['failures']))
    def test_4k_distinguished_from_16k(self):
        self.entries['lib/arm64-v8a/libopenmw.so']=fake_elf(align=4096)
        r=self.audit();self.assertFalse(r['page_size_16k']['all_ELF_aligned']);self.assertEqual(r['failures'],[])
    def test_sub4k_rejected(self):
        self.entries['lib/arm64-v8a/libopenmw.so']=fake_elf(align=1024)
        self.assertIn('below 4096',str(self.audit()['failures']))
    def test_malformed_header_table(self):
        with self.assertRaisesRegex(ValueError,'program header table'): a.elf(fake_elf()[:100])
    def test_known_commercial_filename_flagged(self):
        self.entries['assets/Data Files/Oblivion - Textures - Compressed.bsa']=b'EMPTY TEST MARKER'
        self.assertIn('known commercial game-data name',str(self.audit()['failures']))
    def test_original_content_filename_only_flagged_for_review(self):
        self.entries['assets/example.esp']=b'original marker'
        r=self.audit();self.assertEqual(r['failures'],[])
        self.assertEqual(r['commercial_asset_filename_scan']['review_plugin_archive_names'],['assets/example.esp'])
    def test_crc_and_hash_identity(self):
        r=self.audit(expected_hash='0'*64);self.assertEqual(r['sha256'],hashlib.sha256(self.p.read_bytes()).hexdigest());self.assertIn('APK hash does not match expected value',r['failures'])
    def test_crc_corruption_rejected(self):
        self.make();data=self.p.read_bytes();self.p.write_bytes(data.replace(b'placeholder;',b'placeHolder;',1))
        with self.assertRaises(zipfile.BadZipFile):
            # testzip records failure; reading AndroidManifest in ZIP is not required when tools are absent.
            with zipfile.ZipFile(self.p) as z: z.read('AndroidManifest.xml')
        with mock.patch.object(a,'locate',return_value=None): self.assertIn('CRC failure: AndroidManifest.xml',a.audit(self.p)['failures'])
    def test_missing_resources_detected(self):
        del self.entries[a.VERSION];self.assertIn('missing required upstream resources',str(self.audit()['failures']))
    def test_wrong_engine_metadata_detected(self):
        self.entries[a.VERSION]=b'0.51.0';self.assertIn('does not identify engine 0.52.0',str(self.audit()['failures']))
    def test_unsafe_path_detected_without_extracting(self):
        self.entries['../unsafe.txt']=b'marker';self.assertIn('unsafe member name',self.audit()['failures'])
    def test_duplicate_entry_detected(self):
        self.make()
        with warnings.catch_warnings(), zipfile.ZipFile(self.p,'a') as z:
            warnings.simplefilter('ignore');z.writestr('classes.dex',b'duplicate test marker')
        with mock.patch.object(a,'locate',return_value=None): self.assertIn('duplicate archive entries',a.audit(self.p)['failures'])
    def test_invalid_load_rejected(self):
        data=bytearray(fake_elf());struct.pack_into('<Q',data,64+32,1000000000)
        with self.assertRaisesRegex(ValueError,'PT_LOAD'): a.elf(data)
if __name__=='__main__': unittest.main()
