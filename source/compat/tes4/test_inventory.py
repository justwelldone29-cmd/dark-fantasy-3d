import tempfile
import unittest
from pathlib import Path
from inventory import inventory
from make_fixture import make


class TestInventory(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.data = self.root / 'Data'
        self.data.mkdir()
        self.master = self.data / 'oBLIVION.EsM'
        self.master.write_bytes(make(1.0))

    def test_root_or_data(self):
        self.assertEqual(inventory(self.root), inventory(self.data))
        self.assertEqual(inventory(self.root)['declared_records'], 4)

    def test_archives_and_loose(self):
        (self.data / 'Meshes').mkdir()
        (self.data / 'one.BSA').write_bytes(b'BSA\0\x67\0\0\0' + bytes(28))
        (self.data / 'two.bsa').write_bytes(b'Too short')
        info = inventory(self.root)
        self.assertEqual([x['classic_header_signature'] for x in info['archives']], [True, False])
        self.assertEqual(info['loose_directories'], ['Meshes'])

    def test_missing_data_or_master(self):
        self.master.unlink()
        with self.assertRaisesRegex(ValueError, 'Oblivion.esm'): inventory(self.root)
        self.data.rmdir()
        with self.assertRaisesRegex(ValueError, 'Data directory'): inventory(self.root)

    def test_bad_header(self):
        self.master.write_bytes(b'TES4')
        with self.assertRaisesRegex(ValueError, '20-byte'): inventory(self.root)

    def test_legacy_version_and_other_version(self):
        self.master.write_bytes(make(0.8))
        self.assertEqual(inventory(self.root)['hedr_version'], '0.8')
        self.master.write_bytes(make(2.0))
        with self.assertRaisesRegex(ValueError, 'version'): inventory(self.root)


if __name__ == '__main__': unittest.main()
