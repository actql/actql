"""Original material transport facade; mocks are not actual Core acceptance."""
import copy
from threading import RLock
import unittest

from actql_sdk._local_core import LocalCore, LocalCoreError, _Output
from local_abi_declaration_fixture import original_byte_fixture_port


class CommitMaterialCustodyTests(unittest.TestCase):
    def bridge(self):
        core = LocalCore.__new__(LocalCore)
        core._identity = object()
        core._lock = RLock()
        core._closing = False
        core._inputs = {}
        core._released = set()
        core._next_ticket = 8
        parent = _Output(core._identity, 7, 23, 1048576, 'publication')
        core._loans = {7: parent}
        calls = []
        # Independent raw bytes, not copied from a product contract or decoder.
        wire = '{"e\u0301/~😀":"e\u0301\\r\\n😀","nullable":null,"n":1}'.encode('utf-8')
        state = {'count': 14, 'produce_storage_window': 0, 'close': -9,
                 'cleanup_ready': False}

        def call(family, name, *args):
            calls.append((family, name, args))
            if family == 'buffer':
                self.assertEqual(name, 'byte')
                return wire[args[1]]
            self.assertEqual(family, 'publication_commit_export')
            if name == 'reserve':
                self.assertEqual(args[:2], (23, 8))
                self.assertGreaterEqual(args[2], 2 * 1048576)
                return 29
            if name == 'produce_storage_window':
                self.assertEqual((args[0], args[2]), (23, 31))
                return len(wire) if args[1] == 0 else state['produce_storage_window']
            if name == 'length':
                return len(wire)
            if name == 'close' and state['close'] == 0:
                return 0 if core._cleanup(8) == 0 else -9
            return state[name]

        core._call = original_byte_fixture_port(call)
        return core, parent, calls, state, wire

    def test_bounded_field_retains_same_original_parent_and_actual_copy_reservation(self):
        core, parent, calls, state, _ = self.bridge()
        previous = core._call
        def call(family, name, *args):
            if (family, name) == ('publication_commit_export', 'reserve_bounded'):
                calls.append((family, name, args))
                self.assertEqual(args[:3], (parent.handle, 8, 71))
                self.assertGreaterEqual(args[3], 142)
                self.assertLess(args[3], 4096)
                return 29
            return previous(family, name, *args)
        core._call = original_byte_fixture_port(call)
        output = core.reserve_publication_commit_export(parent, cleanup=lambda: True, maximum=71)
        self.assertEqual(output.limit, 71)
        self.assertIs(core._loans[8], output)
        self.assertIs(core._loans[parent.ticket], parent)
        self.assertFalse(core.close_publication_commit_export(output))
        self.assertIs(core._loans[8], output)
        state['close'], state['cleanup_ready'] = 0, True
        self.assertTrue(core.close_publication_commit_export(output))
        self.assertIs(core._loans[parent.ticket], parent)

    def test_invalid_field_bounds_refuse_before_ticket_or_physical_callback(self):
        core, parent, calls, _, _ = self.bridge()
        for maximum in (True, 0, -1, 1048577, 1.5):
            with self.assertRaises(ValueError):
                core.reserve_publication_commit_export(parent, cleanup=lambda: True, maximum=maximum)
        self.assertEqual(calls, [])
        self.assertEqual(core._next_ticket, 8)
        self.assertEqual(core._inputs, {})

    def test_count_uses_original_parent_and_current_configuration_without_execution(self):
        core, parent, calls, _, _ = self.bridge()
        self.assertEqual(core.publication_commit_material_count(parent, 31), 14)
        self.assertEqual(calls, [('publication_commit_export', 'count', (23, 31))])
        self.assertIs(core._loans[7], parent)

    def test_unknown_refused_and_malformed_count_never_become_empty_success(self):
        core, parent, _, state, _ = self.bridge()
        for count in (-2, -5, -32, 0, 7, True, 2**31):
            state['count'] = count
            with self.assertRaises(LocalCoreError) as issue:
                core.publication_commit_material_count(parent, 31)
            self.assertEqual(issue.exception.code,
                             count if type(count) is int and count < 0 else -33)
            self.assertIs(core._loans[7], parent)

    def test_window_measurement_and_production_use_the_same_original_and_ordinal(self):
        core, parent, calls, _, wire = self.bridge()
        self.assertEqual(core.measure_publication_commit_storage_window(parent, 31, 13), len(wire))
        self.assertEqual(calls[-1], ('publication_commit_export', 'produce_storage_window', (23, 0, 31, 13)))
        child = core.reserve_publication_commit_export(parent, cleanup=lambda: True)
        core.produce_publication_commit_storage_window(parent, child, 31, 13)
        self.assertEqual(calls[-1], ('publication_commit_export', 'produce_storage_window', (23, 29, 31, 13)))
        self.assertEqual(core.read_publication_commit_material(child), wire)
        self.assertIn('é/~😀'.encode(), wire)
        self.assertNotIn(b'"absent"', wire)

    def test_foreign_original_invalid_ordinal_or_wrong_family_refuses_before_io(self):
        core, parent, calls, _, _ = self.bridge()
        child = core.reserve_publication_commit_export(parent, cleanup=lambda: True)
        before = list(calls)
        actions = (
            lambda: core.measure_publication_commit_storage_window(copy.copy(parent), 31, 1),
            lambda: core.measure_publication_commit_storage_window(parent, 31, True),
            lambda: core.produce_publication_commit_storage_window(parent, copy.copy(child), 31, 1),
            lambda: core.produce_publication_commit_storage_window(parent, parent, 31, 1),
            lambda: core.produce_publication_commit_storage_window(parent, child, 31, -1),
        )
        for action in actions:
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(calls, before)

    def test_production_refusal_and_cleanup_failure_retain_the_original_child(self):
        core, parent, calls, state, _ = self.bridge()
        child = core.reserve_publication_commit_export(parent, cleanup=lambda: state['cleanup_ready'])
        state['produce_storage_window'] = -32
        with self.assertRaises(LocalCoreError) as refused:
            core.produce_publication_commit_storage_window(parent, child, 31, 13)
        self.assertEqual(refused.exception.code, -32)
        self.assertIs(core._loans[child.ticket], child)
        self.assertFalse(core.close_publication_commit_export(child))
        self.assertIs(core._loans[child.ticket], child)
        state['close'], state['cleanup_ready'] = 0, True
        self.assertTrue(core.close_publication_commit_export(child))
        self.assertEqual(sum(n == 'produce_storage_window' for _, n, _ in calls), 1)
        self.assertIs(core._loans[parent.ticket], parent)


if __name__ == '__main__':
    unittest.main()
