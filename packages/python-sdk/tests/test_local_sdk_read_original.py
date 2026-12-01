"""Shared nominal input, output and publication fixtures for SDK delivery tests."""
from threading import RLock
import unittest

from actql_sdk._local_core import LocalCore, _Input, _Output
import test_local_commit_store_caller as original_fixture
from local_abi_declaration_fixture import original_byte_fixture_port


class SDKReadOriginalTests(unittest.TestCase):
    def bridge(self):
        core = LocalCore.__new__(LocalCore)
        core._identity = object()
        core._lock = RLock()
        core._closing = False
        source = _Input(core._identity, 3, 17, 127)
        output = _Output(core._identity, 4, 19, 1048576, 'publication_commit_export')
        core._loans = {3: source, 4: output}
        calls, status = [], [0]
        def call(family, name, *args):
            calls.append((family, name, args))
            return status[0]
        core._call = original_byte_fixture_port(call)
        return core, source, output, calls, status




class SDKReadOriginalProjectionTests(unittest.TestCase):
    def bridge(self):
        core, parent, _, projection, calls, state, _, _, _ = (
            original_fixture.OriginalCommitStoreCallerTests.bridge(self))
        request = _Input(core._identity, 5, 29, 127)
        core._loans[5] = request
        identity, body = b'sha256:' + b'e' * 64, b'opaque-original-body\r\n'
        return core, parent, request, projection, calls, state, identity, body
