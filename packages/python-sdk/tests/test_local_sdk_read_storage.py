"""Original File/SQLite reader and Store fixture for the grouped delivery."""
import unittest

import test_local_store_current_caller as store_fixture
from local_abi_declaration_fixture import original_byte_fixture_port


class SDKReadEvidenceStoreTests(unittest.TestCase):
    def bridge(self, root, reader):
        case = store_fixture.StoreCurrentCallerTests()
        case.addCleanup = self.addCleanup
        store, core, binding, codes, observation, _, _, _, _, _ = case.fixture(root, reader)
        observation.prepare(binding=binding)
        request = core.reserve_input(b'opaque-original-request', cleanup=lambda: True, stopped=lambda _: True)
        previous = core._call

        def call(family, name, *args):
            if family == 'publication_commit_export' and name == 'close':
                return 0 if core._cleanup(args[0] - 200) == 0 else -9
            return previous(family, name, *args)

        core._call = original_byte_fixture_port(call)
        return store, core, binding, observation, request, codes
