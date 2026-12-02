"""Source-closure negatives only; no Native/compiler/installed acceptance."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from python_host_bootstrap_source import INPUTS, verify_source


class SourceClosureTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.head = '0' * 40
        self.status = b''
        self.calls = []
        for name in INPUTS:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'abc')

    def git_blob(self, args, *, cwd):
        self.assertEqual(cwd, self.root)
        self.calls.append(args)
        if args == ['git', 'rev-parse', 'HEAD']:
            return self.head.encode() + b'\n'
        if args == ['git', 'status', '--porcelain', '--untracked-files=normal']:
            return self.status
        self.assertEqual(args[:2], ['git', 'show'])
        return b'abc'

    def check(self):
        with patch('python_host_bootstrap_source.subprocess.check_output', self.git_blob):
            return verify_source(self.root, '0' * 40)

    def test_selected_inputs_exist_in_this_repository(self):
        root = Path(__file__).resolve().parents[1]
        self.assertEqual(len(set(INPUTS)), len(INPUTS))
        for name in INPUTS:
            with self.subTest(path=name):
                self.assertTrue((root / name).is_file())

    def test_source_closure_does_not_claim_physical_or_installed_success(self):
        result = self.check()
        self.assertEqual(result['verified_inputs'], len(INPUTS))
        self.assertEqual(result['native_execution'], 0)
        self.assertIs(result['installed_capability'], False)

    def test_modified_source_blob_is_rejected(self):
        (self.root / INPUTS[-1]).write_bytes(b'abd')
        with self.assertRaisesRegex(ValueError, 'source mismatch'):
            self.check()

    def test_missing_input_and_symlink_are_rejected(self):
        path = self.root / INPUTS[0]
        path.unlink()
        with self.assertRaisesRegex(ValueError, 'Missing'):
            self.check()
        target = self.root / 'foreign.c'
        target.write_bytes(b'abc')
        path.symlink_to(target)
        with self.assertRaisesRegex(ValueError, 'Symlink'):
            self.check()

    def test_same_selected_inputs_under_a_foreign_head_are_rejected_before_read(self):
        self.head = '1' * 40
        with self.assertRaisesRegex(ValueError, 'exact clean source'):
            self.check()
        self.assertFalse(any(args[1] == 'show' for args in self.calls))

    def test_imported_owner_change_before_and_during_inspection_is_rejected(self):
        self.status = b' M src/physical_resources/delegation.mbt\n'
        with self.assertRaisesRegex(ValueError, 'exact clean source'):
            self.check()
        self.assertFalse(any(args[1] == 'show' for args in self.calls))
        self.status = b''
        original_blob = self.git_blob

        def changed_after_read(args, *, cwd):
            data = original_blob(args, cwd=cwd)
            if args[1] == 'show':
                self.status = b' M src/physical_resources/delegation.mbt\n'
            return data

        with patch('python_host_bootstrap_source.subprocess.check_output', changed_after_read):
            with self.assertRaisesRegex(ValueError, 'exact clean source'):
                verify_source(self.root, '0' * 40)


if __name__ == '__main__':
    unittest.main()
