import hashlib,io,json,struct,unittest,unittest.mock as mock,zipfile
import demo1
import stock1
from audit_apk import audit
import test_stock1
import test_audit_apk as fixtures

def sub(tag,b):return tag+struct.pack('<I',len(b))+b
def record(tag,subs):
    body=b''.join(sub(k,v) for k,v in subs);return struct.pack('<4sIII',tag,len(body),0,0)+body
def header(master=False):
    a=[(b'HEDR',b'\0'*300)]
    if master:a.extend([(b'MAST',b'template.omwgame\0'),(b'DATA',struct.pack('<Q',123))])
    return record(b'TES3',a)
def world():
    out=header(True)
    out+=record(b'STAT',[(b'NAME',b'fp_fixture\0'),(b'MODL',b'fantasy/shape.dae\0')])
    out+=record(b'LTEX',[(b'NAME',b'fixture\0'),(b'DATA',b'fantasy/ground.dds\0')])
    for y in range(-1,2):
        for x in range(-1,2):
            out+=record(b'CELL',[(b'NAME',(demo1.START if (x,y)==(0,0) else '').encode()+b'\0'),(b'DATA',struct.pack('<Iii',0,x,y))])
            out+=record(b'LAND',[(b'INTV',struct.pack('<ii',x,y))])
    return out
def toy_dds():
    b=bytearray(136);b[:4]=b'DDS ';struct.pack_into('<I',b,4,124);struct.pack_into('<II',b,12,1,1);return bytes(b)
def create_content():
    f={'data/template.omwgame':header(), 'data/Frostpine.omwaddon':world(),
       'data/meshes/fantasy/shape.dae':b'<?xml version="1.0"?><COLLADA></COLLADA>',
       'data/textures/fantasy/ground.dds':toy_dds(),
       'settings.cfg':b'[Models]\nxbaseanim=meshes/fantasy/shape.dae\nbaseanim=meshes/fantasy/shape.dae\nxbaseanim1st=meshes/fantasy/shape.dae\nxbaseanimkf=meshes/fantasy/shape.dae\nskyatmosphere=meshes/fantasy/shape.dae\nskyclouds=meshes/fantasy/shape.dae\nskynight01=meshes/fantasy/shape.dae\n'}
    return f
def digest(b):return hashlib.sha256(b).hexdigest()

def manifest(files,omit_license=None):
    f=dict(files)
    f['licenses.json']=json.dumps({'schema':1,'files':[{'path':n,'sha256':digest(b),'license':'CC0-1.0','source':'original synthetic fixture'} for n,b in f.items() if n!=omit_license]}).encode()
    f['manifest.json']=json.dumps({'schema':1,'content':demo1.CONTENT,'start':demo1.START,'files':[{'path':n,'sha256':digest(b),'size':len(b)} for n,b in f.items()]}).encode()
    return f
class Checks(unittest.TestCase):
    def validate(self,files,expected=True):
        with mock.patch.object(demo1,'TEMPLATE_SHA256',digest(files.get('data/template.omwgame',b''))), mock.patch.object(demo1,'WORLD_SHA256',digest(files.get('data/Frostpine.omwaddon',b''))), io.BytesIO() as tmp:
            with zipfile.ZipFile(tmp,'w') as z:
                for n,b in files.items():z.writestr(demo1.PREFIX+n,b)
            tmp.seek(0)
            with zipfile.ZipFile(tmp) as z:
                fail=[];unknown=[];r=demo1.bundle(z,digest(files['manifest.json']) if expected else None,fail,unknown)
                return r,fail,unknown
    def test_synthetic_consistency_gate(self):
        r,fail,u=self.validate(manifest(create_content()));self.assertFalse(fail or u,fail);self.assertEqual(len(r['content']['plugins']['Frostpine.omwaddon']['land']),9)
    def test_unpinned_manifest_never_full_pass(self):
        r,fail,u=self.validate(manifest(create_content()),False);self.assertFalse(fail,fail);self.assertTrue(u)
    def test_extra_unmanifested_data(self):
        f=manifest(create_content());f['data/extra.txt']=b'marker';r,fail,u=self.validate(f)
        self.assertIn('data/extra.txt',r['inventory']['extra']);self.assertTrue(fail)
    def test_wrong_digest_after_manifest(self):
        f=manifest(create_content());f['data/meshes/fantasy/shape.dae']+=b'changed';r,fail,u=self.validate(f)
        self.assertIn('data/meshes/fantasy/shape.dae',r['inventory']['different']);self.assertTrue(fail)
    def test_unlicensed_mesh(self):
        f=manifest(create_content(),omit_license='data/meshes/fantasy/shape.dae');r,fail,u=self.validate(f);self.assertIn('data/meshes/fantasy/shape.dae',r['license_inventory']['unlicensed_paths']);self.assertTrue(fail)
    def test_proprietary_filename_without_real_game_data(self):
        f=create_content();f['data/Morrowind.esm']=b'EMPTY SYNTHETIC MARKER';r,fail,u=self.validate(manifest(f));self.assertIn('data/Morrowind.esm',r['suspicious_paths']);self.assertTrue(fail)
    def test_lfs_pointer_rejected(self):
        f=create_content();f['data/foo.txt']=b'version https://git-lfs.github.com/spec/v1\noid sha256:'+b'0'*64+b'\nsize 100\n'
        r,fail,u=self.validate(manifest(f));self.assertIn('unresolved Git LFS pointer: data/foo.txt',fail)
    def test_missing_model_rejected(self):
        f=create_content();del f['data/meshes/fantasy/shape.dae'];r,fail,u=self.validate(manifest(f));self.assertIn('unresolved direct content model/LTEX paths',fail)
    def test_template_header_truncated(self):
        with self.assertRaises(ValueError):demo1.plugin(header()[:-1])
    def test_no_start_cell_rejected(self):
        f=create_content();f['data/Frostpine.omwaddon']=header(True)
        r,fail,u=self.validate(manifest(f));self.assertIn('world start cell not present at (0,0)',fail)
    def test_manifest_content_wrong_order(self):
        f=manifest(create_content());m=json.loads(f['manifest.json']);m['content'].reverse();f['manifest.json']=json.dumps(m).encode();r,fail,u=self.validate(f);self.assertIn('demo manifest schema/start/content order mismatch',fail)
    def test_legacy_fallback_cfg_not_allowed(self):
        f=create_content();f['openmw.cfg']=b'fallback-archive=Oblivion - Meshes.bsa\n';r,fail,u=self.validate(manifest(f));self.assertTrue(any('legacy fallback' in q for q in fail))
    def test_case_alias_collision(self):
        f=create_content();f['data/meshes/fantasy/SHAPE.DAE']=f['data/meshes/fantasy/shape.dae'];r,fail,u=self.validate(manifest(f));self.assertIn('unsafe or ambiguous demo bundle names',fail)
    def test_unsafe_path(self):
        self.assertFalse(demo1.safe_relative('../foo'));self.assertFalse(demo1.safe_relative('/foo'));self.assertFalse(demo1.safe_relative('a//b'))
    def test_no_duplicate_json_keys(self):
        with self.assertRaises(ValueError):demo1.strict_json(b'{"x":1,"x":2}')
    def test_label_profile(self):
        f=[];text=test_stock1.resources().replace('com.ast.openmw.stock',demo1.IDENTITY[0]).replace('OpenMW Stock',demo1.APP_LABEL);stock1.resource_labels(text,f,package_identity=demo1.IDENTITY[0],application_label=demo1.APP_LABEL);self.assertFalse(f)
        stock1.resource_labels(text,f);self.assertTrue(f)
