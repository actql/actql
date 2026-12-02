"""Physical authentication fixtures, independent of the real Core consumer."""
from base64 import b64decode, b64encode
import copy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import RLock
import unittest
from unittest.mock import patch

from actql_sdk._local_storage import LocalByteStore, LocalStorageError
from actql_sdk._local_submission import LocalSubmissionAuthority, LocalSubmissionIdentityError

# Owner's published independent identity vectors, not Python product output.
SCOPE = 'sha256:' + 'a' * 64
WIRE = ('{"authority_scope_cid":"' + SCOPE + '","epoch_nonce":"' + 'b' * 64 +
        '","expires_at":1800000001000,"not_before":1800000000000,'
        '"version":"actql-submission-epoch/0.1"}')
EPOCH_CID = 'sha256:864dc9b8f1f801ba4e70683c04a5a0e66146a9ec38e74d93797f8b1bf29d600a'
REQUEST_ID = 'sha256:cdf4c7466562674bab239a1a938f6a8784cc9efc07472edeb5f3efe44d7e3c27'


EPOCH_NAMESPACE = 'client_submission_epoch'
EPOCH_POINT = 'authority'
EPOCH_KEY = LocalByteStore.namespaced_key(EPOCH_NAMESPACE, EPOCH_POINT)
EPOCH_VERSION = 'actql-native-submission-epoch-custody/0.1'
EPOCH_FIXTURE_KEY = bytes([204]) * 32


def epoch_body(key=EPOCH_FIXTURE_KEY, clock=0):
    return json.dumps({'authentication_key': b64encode(key).decode('ascii'),
                       'observed_at': clock, 'version': EPOCH_VERSION}, separators=(',', ':')).encode()


def epoch_transition(body, previous, sample):
    # Independent scalar fixture for physical custody tests.
    value = json.loads(body)
    assert value['version'] == EPOCH_VERSION
    key, clock = b64decode(value['authentication_key'], validate=True), value['observed_at']
    assert len(key) == 32 and body == epoch_body(key, clock)
    if previous is not None and (key != previous[0] or clock < previous[1]):
        raise LocalSubmissionIdentityError('Original Local Submission authentication custody changed')
    if sample is not None and not 0 <= sample <= 9007199168340991:
        raise LocalSubmissionIdentityError('Local Submission clock is invalid')
    if sample is None or sample <= clock:
        return key, clock, None
    return key, sample, epoch_body(key, sample)


def epoch_authority(store, projector, **options):
    return LocalSubmissionAuthority(store, projector, transition=epoch_transition, core_lock=RLock(), **options)


class LocalSubmissionAuthenticationTests(unittest.TestCase):
    def store(self, path):
        return LocalByteStore(path, max_records=8, max_record_bytes=4096, max_payload_bytes=32768)

    def projector(self, kind, payload):
        body = json.loads(payload)
        self.assertEqual(body['authority_scope_cid'], SCOPE)
        self.assertEqual(body['epoch_nonce'], 'b' * 64)
        self.assertEqual(body['not_before'], 1800000000000)
        self.assertEqual(body['expires_at'], 1800000001000)
        result = {'epoch_wire': WIRE, 'epoch_cid': EPOCH_CID}
        if kind == 2:
            self.assertEqual(body['caller_nonce'], 'request-1')
            result |= {'request_id': REQUEST_ID, 'validity': 'admissible'}
        return json.dumps(result).encode()

    def test_original_reference_survives_reopen_without_an_execution(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path) as store, \
                    patch('actql_sdk._local_submission.secrets.token_hex', return_value='b' * 64):
                self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
                authority = epoch_authority(store, self.projector,
                                                     now=lambda: 1800000000000, ttl_ms=1000)
                ref = {'epoch': authority.issue_epoch(SCOPE), 'nonce': 'request-1'}
                original = copy.deepcopy(ref)
                result = authority.identity(ref)
                self.assertEqual(result.request_id, REQUEST_ID)
                self.assertEqual(result.epoch_cid, EPOCH_CID)
            with self.store(path) as store:
                # A backwards wall clock does not rewind the durable observation.
                authority = epoch_authority(store, self.projector, now=lambda: 1)
                self.assertEqual(authority.identity(original), result)
                self.assertEqual(store.read(EPOCH_KEY).generation, 1)
                forged = copy.deepcopy(original)
                forged['epoch']['authenticator'] = '0' * 64
                with self.assertRaisesRegex(LocalSubmissionIdentityError, 'authentication failed'):
                    authority.identity(forged)
                self.assertEqual(original, ref)

    def test_missing_key_on_reopen_or_after_bootstrap_is_not_recreated(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'core.sqlite'
            with self.store(path):
                pass
            with self.store(path) as store:
                with self.assertRaisesRegex(LocalSubmissionIdentityError, 'custody is missing'):
                    epoch_authority(store, self.projector, now=lambda: 0)
                self.assertIsNone(store.read(EPOCH_KEY))
        with TemporaryDirectory() as directory, self.store(Path(directory) / 'core.sqlite') as store:
            self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
            epoch_authority(store, self.projector, now=lambda: 0)
            store._connection.execute('DELETE FROM actql_records WHERE namespace=? AND record_key=?',
                                      (EPOCH_NAMESPACE, EPOCH_POINT))
            with self.assertRaisesRegex(LocalSubmissionIdentityError, 'custody is missing'):
                epoch_authority(store, self.projector, now=lambda: 0)

    def test_lost_cas_acknowledgement_never_retries_or_replaces_custody(self):
        with TemporaryDirectory() as directory, self.store(Path(directory) / 'core.sqlite') as store:
            original = store.compare_exchange
            calls = []
            def lost(*args):
                calls.append(args)
                original(*args)
                raise LocalStorageError('Independent lost commit acknowledgement')
            self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
            retained = store.read(EPOCH_KEY)
            authority = epoch_authority(store, self.projector, now=lambda: 0)
            with patch.object(store, 'compare_exchange', side_effect=lost):
                authority._now = lambda: 10
                with self.assertRaisesRegex(LocalSubmissionIdentityError, 'persistence is unknown'):
                    authority.issue_epoch(SCOPE)
            self.assertEqual(len(calls), 1)
            self.assertEqual(json.loads(store.read(EPOCH_KEY).payload)['authentication_key'],
                             json.loads(retained.payload)['authentication_key'])

    def test_closed_projection_and_wire_reject_before_identity_is_exposed(self):
        with TemporaryDirectory() as directory, self.store(Path(directory) / 'core.sqlite') as store:
            self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
            authority = epoch_authority(store, self.projector, now=lambda: 1800000000000,
                                                 ttl_ms=1000)
            with patch('actql_sdk._local_submission.secrets.token_hex', return_value='b' * 64):
                ref = {'epoch': authority.issue_epoch(SCOPE), 'nonce': 'request-1'}
            for invalid in ({**ref, 'unknown': None}, {'epoch': ref['epoch'], 'nonce': 'e\u0301'},
                            {'epoch': ref['epoch'], 'nonce': None}):
                with self.assertRaises(LocalSubmissionIdentityError):
                    authority.identity(invalid)
            for raw in (b'{"epoch_wire":"x","epoch_wire":"y"}',
                        json.dumps({'epoch_wire': WIRE, 'epoch_cid': EPOCH_CID,
                                    'request_id': REQUEST_ID, 'validity': 'success'}).encode(),
                        json.dumps({'epoch_wire': WIRE.replace('1800000001000', '1800000002000'),
                                    'epoch_cid': EPOCH_CID, 'request_id': REQUEST_ID,
                                    'validity': 'admissible'}).encode()):
                authority._project = lambda kind, payload, raw=raw: raw
                with self.assertRaises(LocalSubmissionIdentityError):
                    authority.identity(ref)

    def test_retained_key_or_clock_replacement_refuses_before_projection(self):
        for change in ('key', 'clock'):
            with self.subTest(change=change), TemporaryDirectory() as directory:
                with self.store(Path(directory) / 'core.sqlite') as store:
                    projected = []
                    self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
                    authority = epoch_authority(store, lambda *args: projected.append(args), now=lambda: 10)
                    authority._clock()
                    row = store.read(EPOCH_KEY)
                    replaced = epoch_body(key=bytes(32), clock=10) if change == 'key' else epoch_body(clock=9)
                    store.compare_exchange(EPOCH_KEY, row.generation, replaced)
                    with self.assertRaisesRegex(LocalSubmissionIdentityError, 'custody changed'):
                        authority.observe_custody()
                    with self.assertRaises(LocalSubmissionIdentityError):
                        authority.issue_epoch(SCOPE)
                    self.assertEqual(projected, [])

    def test_custody_fence_is_read_only_and_follows_explicit_clock_progress(self):
        with TemporaryDirectory() as directory, self.store(Path(directory) / 'core.sqlite') as store:
            projected = []
            self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
            authority = epoch_authority(store, lambda *args: projected.append(args), now=lambda: 10)
            changes = store._connection.total_changes
            first = authority.custody_fence()
            self.assertIsNone(authority.observe_custody())
            self.assertEqual(authority.custody_fence(), first)
            self.assertEqual(store._connection.total_changes, changes)
            self.assertEqual(projected, [])
            authority._clock()
            second = authority.custody_fence()
            self.assertEqual(second.generation, first.generation + 1)
            self.assertEqual(json.loads(second.payload)['observed_at'], 10)
            self.assertEqual(json.loads(first.payload)['observed_at'], 0)

    def test_copied_authentication_custody_cannot_read_or_issue(self):
        with TemporaryDirectory() as directory, self.store(Path(directory) / 'core.sqlite') as store:
            self.assertEqual(store.compare_exchange(EPOCH_KEY, None, epoch_body()), 0)
            authority = epoch_authority(store, self.projector, now=lambda: 0)
            copied = copy.copy(authority)
            with patch.object(store, 'read', side_effect=AssertionError('copied authentication IO')):
                for action in (copied.observe_custody, copied.custody_fence,
                               lambda: copied.issue_epoch(SCOPE)):
                    with self.assertRaises(LocalSubmissionIdentityError):
                        action()
