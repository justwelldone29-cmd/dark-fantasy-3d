import tempfile,unittest,zipfile
from pathlib import Path
from compare_apks import compare
class ReproductionTest(unittest.TestCase):
    def test_metadata_only_difference_is_not_binary_identity(self):
        with tempfile.TemporaryDirectory() as t:
            a,b=(Path(t)/s for s in ('a.zip','b.zip'))
            for p,year in ((a,2000),(b,2010)):
                with zipfile.ZipFile(p,'w') as z: z.writestr(zipfile.ZipInfo('payload',(year,1,1,0,0,0)),b'original')
            d=compare(a,b);self.assertFalse(d['byte_identical']);self.assertEqual(d['different_uncompressed_bytes'],[])
            self.assertTrue(compare(a,a)['byte_identical'])
    def test_changed_payload_is_located(self):
        with tempfile.TemporaryDirectory() as t:
            a,b=(Path(t)/s for s in ('a.zip','b.zip'))
            for p,text in ((a,b'one'),(b,b'two')):
                with zipfile.ZipFile(p,'w') as z:z.writestr('x',text)
            self.assertEqual(compare(a,b)['different_uncompressed_bytes'],['x'])
