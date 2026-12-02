"""Private physical transport, not public admission or publisher authority."""
import copy
from threading import RLock
import unittest

from actql_sdk._local_core import LocalCore, LocalCoreError, _Input, _Output


class PublisherTransportTests(unittest.TestCase):
    def bridge(self, current=lambda: True):
        core = LocalCore.__new__(LocalCore)
        core._identity = object()
        core._lock = RLock()
        core._closing = False
        core._inputs = {}
        core._released = set()
        core._next_ticket = 8
        preflight = _Output(core._identity, 6, 21, 1048576, 'publication_preflight')
        request = _Input(core._identity, 7, 23, 89)
        core._loans = {6: preflight, 7: request}
        state = {'reserve': 29, 'install': 0, 'authorize': 0, 'close': -9, 'ready': False}
        calls = []

        def call(family, name, *args):
            calls.append((family, name, args))
            self.assertEqual(family, 'publisher')
            if name == 'reserve':
                self.assertEqual(args[:3], (21, 23, state.get('expected_ticket', 8)))
                self.assertGreaterEqual(args[3], core._output_copy_bytes(1))
            if name == 'close' and state['close'] == 0:
                return 0 if core._cleanup(8) == 0 else -9
            return state[name]

        core._call = call
        port = core.reserve_publisher(preflight, request, current=current,
                                      cleanup=lambda: state['ready'])
        return core, port, preflight, request, calls, state

    def test_current_is_not_a_cached_grant_and_unknown_is_not_denial(self):
        state = {'value': True}
        core, _, _, _, _, _ = self.bridge(current=lambda: state['value'])
        for value, code in ((True, 0), (False, -1), (1, -2), (None, -2)):
            state['value'] = value
            self.assertEqual(core._publisher_current(8), code)
        self.assertEqual(core._publisher_current(999), -2)

    def test_current_exception_retains_original_custody(self):
        def raises():
            raise RuntimeError('current authority unknown')
        core, port, preflight, request, _, _ = self.bridge(current=raises)
        self.assertEqual(core._publisher_current(8), -2)
        self.assertIs(core._loans[8], port)
        self.assertIs(core._loans[6], preflight)
        self.assertIs(core._loans[7], request)

    def test_authorize_control_rejects_copies_foreign_inputs_and_missing_index_before_io(self):
        core, port, preflight, request, calls, _ = self.bridge()
        before = len(calls)
        for action in (lambda: core.install_publisher(copy.copy(port), 31),
                       lambda: core.install_publisher(port, True),
                       lambda: core.authorize_publisher(port, 31, stage='commit'),
                       lambda: core.authorize_publisher(port, 31, stage='request', publication=preflight),
                       lambda: core.reserve_publisher(copy.copy(preflight), request,
                           current=lambda: True, cleanup=lambda: True),
                       lambda: core.reserve_publisher(preflight, copy.copy(request),
                           current=lambda: True, cleanup=lambda: True)):
            with self.assertRaises(ValueError):
                action()
        self.assertEqual(len(calls), before)

    def test_request_and_original_index_handle_only_use_owner_authorization(self):
        core, port, _, _, calls, _ = self.bridge()
        publication = _Output(core._identity, 9, 41, 1048576, 'publication')
        core._loans[9] = publication
        core.install_publisher(port, 31)
        core.authorize_publisher(port, 37, stage='request')
        core.authorize_publisher(port, 43, stage='commit', publication=publication)
        core.authorize_publisher(port, 47, stage='return_committed', publication=publication)
        self.assertEqual(calls[1:], [('publisher', 'install', (29, 31)),
            ('publisher', 'authorize', (29, 37, 0, 0)), ('publisher', 'authorize', (29, 43, 1, 41)),
            ('publisher', 'authorize', (29, 47, 2, 41))])
        self.assertFalse(any(family in ('run', 'source', 'task', 'publication') for family, _, _ in calls))

    def test_owner_unknown_and_denied_keep_the_same_handle_without_retry(self):
        core, port, _, _, calls, state = self.bridge()
        for code in (-36, -35, -32):
            state['authorize'] = code
            count = len(calls)
            with self.assertRaises(LocalCoreError) as caught:
                core.authorize_publisher(port, 31, stage='request')
            self.assertEqual(caught.exception.code, code)
            self.assertEqual(len(calls), count + 1)
            self.assertIs(core._loans[8], port)

    def test_cleanup_pending_and_failed_then_retry_retains_original_borrow_and_parents(self):
        core, port, preflight, request, _, state = self.bridge()
        core._closing = True
        self.assertFalse(core.close_publisher(port))
        state['close'] = 0
        self.assertFalse(core.close_publisher(port))
        self.assertIs(core._loans[8], port)
        self.assertIs(core._loans[6], preflight)
        self.assertIs(core._loans[7], request)
        state['ready'] = True
        self.assertTrue(core.close_publisher(port))
        self.assertEqual(core._publisher_current(8), -2)
        with self.assertRaises(ValueError):
            core.close_publisher(port)

    def test_capacity_refusal_retires_only_unadmitted_transport_ticket(self):
        core, _, preflight, request, calls, state = self.bridge()
        state['reserve'] = -4
        state['expected_ticket'] = 9
        with self.assertRaises(LocalCoreError):
            core.reserve_publisher(preflight, request, current=lambda: True,
                cleanup=lambda: True)
        self.assertNotIn(9, core._inputs)
        self.assertIs(core._loans[6], preflight)
        self.assertIs(core._loans[7], request)
        self.assertEqual(calls[-1][0:2], ('publisher', 'reserve'))

    def test_closing_never_installs_or_authorizes_new_transport(self):
        core, port, preflight, request, calls, _ = self.bridge()
        core._closing = True
        before = len(calls)
        for action in (lambda: core.install_publisher(port, 31),
                       lambda: core.authorize_publisher(port, 31, stage='request'),
                       lambda: core.reserve_publisher(preflight, request, current=lambda: True,
                           cleanup=lambda: True)):
            with self.assertRaises(RuntimeError):
                action()
        self.assertEqual(len(calls), before)


if __name__ == '__main__':
    unittest.main()
