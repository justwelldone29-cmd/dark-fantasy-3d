import hashlib,tempfile,unittest,zipfile
from pathlib import Path
from audit_apk import BASELIBS
from compare_staged_payload import check
class PayloadTest(unittest.TestCase):
    def setUp(self):
        d=tempfile.TemporaryDirectory();self.addCleanup(d.cleanup);p=Path(d.name);self.apk=p/'test-payload.zip'
        self.stage=p/'staged';root=self.stage/'source/app/src/main';jni=root/'jniLibs/arm64-v8a';jni.mkdir(parents=True)
        self.files={};self.engine=jni/'libopenmw.so'
        for lib in BASELIBS:
            b=bytes('original test bytes '+lib,'ascii');(jni/lib).write_bytes(b);self.files['lib/arm64-v8a/'+lib]=b
        receipts=self.stage/'source/buildscripts';receipts.mkdir()
        for lib,n in [('libopenmw.so','openmw-052-0001-libopenmw.sha256'),('libGL.so','gl4es-0523-libGL.sha256')]:
            (receipts/n).write_text(hashlib.sha256((jni/lib).read_bytes()).hexdigest()+' marker\n')
        p=root/'assets/libopenmw';p.mkdir(parents=True);(p/'toy.txt').write_bytes(b'original');self.files['assets/libopenmw/toy.txt']=b'original'
    def audit(self):
        with zipfile.ZipFile(self.apk,'w') as z:
            for n,b in self.files.items():z.writestr(n,b)
        return check(self.apk,self.stage,self.engine)
    def test_exact_hashes(self):
        self.assertTrue(self.audit()['exact_payload_match'])
    def test_wrong_packaged_engine(self):
        self.files['lib/arm64-v8a/libopenmw.so']=b'other';r=self.audit();self.assertFalse(r['exact_payload_match']);self.assertFalse(r['local_jni']['independent_checked_engine']['matches_apk'])
    def test_missing_asset(self):
        del self.files['assets/libopenmw/toy.txt'];r=self.audit();self.assertFalse(r['exact_payload_match']);self.assertIn('assets/libopenmw/toy.txt',r['engine_assets']['missing'])

    def test_extra_asset(self):
        self.files['assets/libopenmw/extra.txt']=b'extra';r=self.audit();self.assertFalse(r['exact_payload_match']);self.assertIn('assets/libopenmw/extra.txt',r['engine_assets']['extra_packaged'])
