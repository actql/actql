"""Original schema custody through the bounded publication transfer."""
import unittest

from actql_sdk._local_core import LocalCoreError
from test_local_commit_store_caller import OriginalCommitStoreCallerTests as window_fixture


class CommitSchemaTests(unittest.TestCase):
    def test_schema_occurrences_keep_original_wire_in_distinct_windows(self):
        core, parent, _, projection, _, state, _, _, _ = window_fixture.bridge(self)
        state['results'] = 2
        received = []
        for ordinal in (14, 15):
            projection.project_storage_window(ordinal, lambda rows: received.extend(rows))
        self.assertEqual(len(received), 2)
        self.assertEqual(received[0], received[1])
        self.assertEqual(received[0].key, 'namespace:13:result_schema:' + state['schema_identity'].decode())
        self.assertEqual(received[0].payload, state['schema_wire'])
        self.assertIs(core._loans[parent.ticket], parent)

    def test_bad_utf8_key_or_incomplete_extent_cannot_reach_the_store(self):
        for value in (b'sha256:' + b'\xff' * 64, b'sha256:' + b'g' * 64):
            with self.subTest(value=value):
                _, _, _, projection, _, state, _, _, _ = window_fixture.bridge(self)
                state['schema_identity'] = value
                with self.assertRaises(LocalCoreError):
                    projection.project_storage_window(14, lambda rows: self.fail('Invalid schema reached Store'))
                self.assertEqual(len(projection.pending_outputs), 1)
                self.assertTrue(projection.close())

    def test_refused_schema_measurement_has_no_output_to_clean(self):
        _, _, _, projection, _, state, _, _, _ = window_fixture.bridge(self)
        state['measure'] = -32
        with self.assertRaises(LocalCoreError) as issue:
            projection.project_storage_window(14, lambda rows: self.fail('Refused schema reached Store'))
        self.assertEqual(issue.exception.code, -32)
        self.assertEqual(projection.pending_outputs, ())
        self.assertTrue(projection.close())


if __name__ == '__main__':
    unittest.main()
