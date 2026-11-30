"""Shared physical and nominal test fixtures for SDK delivery."""
import unittest

from actql_sdk._local_core import _Input
import test_local_sdk_read_original as original_fixture
from local_abi_declaration_fixture import original_byte_fixture_port


class SDKReadStoreProjectionTests(unittest.TestCase):
    def bridge(self, kind):
        core, parent, request, projection, calls, state, identity, body = (
            original_fixture.SDKReadOriginalProjectionTests.bridge(self))
        previous = core._call
        if kind == 'delivery_storage':
            def capture(holder, name, *args):
                core._check(name, core._call('publication_commit_export', name, holder.handle, *args))
                return body
            core._capture_delivery_mutations = capture
        def call(family, name, *args):
            if family == 'publication_commit_export' and name == 'prepare_sdk_read_delivery_storage':
                calls.append((family, name, args))
                self.assertEqual(args[1:4], (29, 37, 31))
                self.assertEqual(args[0], projection.pending_outputs[0].handle)
                self.assertEqual(projection.pending_outputs[0].limit, 1)
                return state['produce']
            return previous(family, name, *args)
        core._call = original_byte_fixture_port(call)
        return core, parent, request, projection, calls, state, identity, body

class SDKReadStoreReconciliationTests(unittest.TestCase):
    """Actual File/SQLite facts with stubbed Core, not Store ACK/grant acceptance."""
    def bridge(self, root, reader, store):
        import test_local_store_reconciliation as reconciliation_fixture
        helper = reconciliation_fixture.StoreReconciliationTests()
        core, record, projection, facts, transfers, caller, calls, state, _ = helper.bridge(root, reader, store)
        caller.prepare()
        request = _Input(core._identity, 99, 909, 127)
        core._loans[99] = request
        return core, record, projection, facts, transfers, caller, calls, state, request
