"""Actual same-TX SQLite CAS with scalar Core, not grant/use/delivery ACK."""
import copy
import json
import sqlite3
import unittest
from unittest.mock import patch

from actql_sdk._local_core import LocalCoreError
from actql_sdk._local_sdk_delivery_storage import (
    OriginalSDKDeliveryStore, SDKDeliveryStorageCleanupPending,
)
from actql_sdk._local_storage import (
    ByteWrite, LocalStorageCommitUnknown, LocalStorageError, StoredBytes,
    _JournalMutationGroup, _PublicationEvidenceReservation,
)
import test_local_reader_facts as file_fixture
import test_local_sdk_read_storage as evidence_fixture
from local_abi_declaration_fixture import original_byte_fixture_port


def reserve_delivery_holder(case, projection, args):
    publication, ticket, limit, copy_bytes = args
    case.assertEqual(publication, projection._publication.handle)
    case.assertEqual(limit, 1)
    case.assertGreaterEqual(copy_bytes, 2 * limit)
    return 200 + ticket


_SCOPE = 'sha256:' + '8' * 64


def mutation_group(store, rows, replay):
    writes = tuple(ByteWrite(store.namespaced_key(row['table'], row['key']),
                            row['revision'], row['body'].encode()) for row in rows)
    plan = (_PublicationEvidenceReservation(_SCOPE, 65536, 1, 65536 * store._max_records,
                                           store._max_records, True) if len(writes) == 7 else None)
    return _JournalMutationGroup(writes, writes[replay].key, plan)


def bind_first_offer(case, core, reader, holder, group):
    original = core._journal_mutation_offer
    case.assertIs(original.reader, reader)
    case.assertEqual(original.holder.handle, holder)
    observe = reader.observe_publication_evidence_usage
    case.assertIsNotNone(observe)
    case.assertEqual(observe(reader, holder, _SCOPE, 64, 65536), (0, 0))
    serial = reader._projected_delivery_write.offer(holder, group)
    original.group = group
    return serial


class SDKDeliveryStorageTests(unittest.TestCase):
    def test_grouped_proposal_file_change_rolls_back_before_commit_and_keeps_original_loans(self):
        from actql_sdk._local_files import LocalFileError
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (path, root, _, final):
            holder, store, core, observation, request, _, _, _, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            sql = []
            inserted = [0]
            def changed(statement):
                sql.append(statement)
                if statement.startswith('INSERT INTO main.actql_records'):
                    inserted[0] += 1
                    if inserted[0] == 3:
                        original = path / 'payload-original'
                        body = original.read_bytes()
                        original.write_bytes(b'X' + body[1:])
            store._connection.set_trace_callback(changed)
            with self.assertRaises(LocalFileError):
                holder.persist(request, 37)
            self.assertNotIn('COMMIT', sql)
            for row in rows:
                self.assertIsNone(store.read(store.namespaced_key(row['table'], row['key'])))
            self.assertIs(core._loans[request.ticket], request)
            self.assertFalse(holder.close())
            self.assertTrue(observation._projection.retire_outputs())
            self.assertTrue(holder.close())

    def test_one_seven_row_proposal_keeps_complete_facts_at_group_and_commit_boundaries(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, _, _, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            sql = []
            store._connection.set_trace_callback(sql.append)
            observed_writes = []
            validate = observation._validate_facts
            def observe_facts():
                observed_writes.append(sum('INSERT INTO main.actql_records' in statement
                                           for statement in sql))
                self.assertNotIn('COMMIT', sql)
                return validate()
            with patch.object(observation, '_validate_facts', side_effect=observe_facts):
                self.assertEqual(holder.persist(request, 37), (0,) * 7)
            self.assertIn(0, observed_writes)
            self.assertIn(7, observed_writes)
            self.assertEqual(sql.count('COMMIT'), 1)
            self.assertIs(holder.original_first_output(request), holder._first_outputs[request.ticket])
            for row in rows:
                self.assertEqual(store.read(store.namespaced_key(row['table'], row['key'])),
                    StoredBytes(0, row['body'].encode()))
            first = holder.original_first_output(request)
            self.assertIs(core._loans[first.ticket], first)
            self.assertIs(core._loans[request.ticket], request)
            self.assertTrue(holder.close())

    def rows(self, revision=None):
        cids = ['sha256:' + c * 64 for c in '123']
        tables = ['publication_contract'] * 3 + ['delivery_attempt', 'result_read_grant_usage', 'delivery_record_head']
        keys = cids + ['4' * 64, cids[0], cids[1]]
        bodies = ['opaque-grant', 'opaque-attempt', 'opaque-streaming', cids[1], 'opaque-usage', 'opaque-streaming']
        evidence = {'table': 'client_local_read_evidence', 'key': 'sha256:' + '7' * 64,
                    'body': json.dumps(dict(authorization_context='auth', data_ceiling='ceiling',
                        egress_admission='egress', request=json.dumps(dict(logical_request_scope_cid=_SCOPE))),
                        separators=(',', ':')), 'revision': None}
        return [evidence, *[
            {'table': table, 'key': key, 'body': body, 'revision': revision if ordinal == 4 else None}
            for ordinal, (table, key, body) in enumerate(zip(tables, keys, bodies))]]

    def bridge(self, root, reader, *, revision=None):
        fixture = evidence_fixture.SDKReadEvidenceStoreTests()
        fixture.addCleanup = self.addCleanup
        store, core, binding, observation, request, codes = fixture.bridge(root, reader)
        previous = core._call
        calls = []
        prepared_reader = None
        staged_serial = None
        core._journal_mutation_offer = None
        core._invoking = False
        state = {'cleanup': True, 'current': True, 'retire': True, 'retired': set(),
                 'first_outcomes': [], 'first_ack_status': 0, 'first_observed_at_ms': 0}
        observation._projection._cleanup = lambda: state['cleanup']
        rows = self.rows(revision)
        group = mutation_group(store, rows, 4)
        if revision is not None:
            key = store.namespaced_key(rows[5]['table'], rows[5]['key'])
            store.compare_exchange(key, None, b'old-usage')
        def call(family, name, *args):
            nonlocal prepared_reader, staged_serial
            if family == 'publication_commit_export' and name == 'observe_sdk_first_commit':
                first = holder._first_outputs[request.ticket]
                self.assertEqual(args[:3], (first.handle, request.handle, 37))
                self.assertIn(first.handle, state['retired'])
                self.assertFalse(store._connection.in_transaction)
                state['first_outcomes'].append(args[3])
                return state['first_ack_status']
            if family == 'publication_commit_export' and name == 'reserve_bounded':
                return reserve_delivery_holder(self, observation._projection, args)
            if family == 'publication_commit_export' and name == 'retire_sdk_delivery_output':
                if not state['retire']:
                    return -9
                loan = next(value for value in core._loans.values() if value.handle == args[0])
                if core._cleanup(loan.ticket) != 0:
                    return -9
                state['retired'].add(args[0])
                return 0
            if family == 'publication_commit_export' and name in (
                    'prepare_sdk_read_delivery_storage',
                    'validate_sdk_read_delivery_storage'):
                frame = core._mutation_receiver(binding, publication=True)[1].reader
                self.assertIs(frame.owner, store)
                if name == 'prepare_sdk_read_delivery_storage':
                    prepared_reader = frame
                else:
                    self.assertIs(frame, prepared_reader)
                calls.append((name, args))
                if not state['current']:
                    return -35
                self.assertEqual(args[1:4], (request.handle, 37, 31))
                if name == 'prepare_sdk_read_delivery_storage':
                    if state.get('first_capacity_refused', False):
                        return -4
                    if state.get('orphan_evidence', False):
                        return -41
                    if state.get('offer_refused', False):
                        return -41
                    self.assertEqual(args[4:], (state['first_observed_at_ms'], store._max_records))
                    staged_serial = bind_first_offer(self, core, frame, args[0], group)
                    return 0
                self.assertEqual(len(observation._projection.pending_outputs), 1)
                observed = []
                frame.read(rows[4]['table'], rows[4]['key'], observed.append)
                self.assertEqual(observed[0][1].payload, rows[4]['body'].encode())
                frame._projected_delivery_write.staged(args[0], staged_serial)
                return 0
            return previous(family, name, *args)
        core._call = original_byte_fixture_port(call)
        holder = OriginalSDKDeliveryStore(observation, cleanup=lambda: state['cleanup'])
        return holder, store, core, observation, request, codes, state, calls, rows

    def test_seven_cas_writes_commit_once_and_keep_core_borrow_through_final_current(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, calls, rows = self.bridge(root, helper.transfer_ready(root, final))
            sql = []
            store._connection.set_trace_callback(sql.append)
            state['first_observed_at_ms'] = 1234
            self.assertEqual(holder.persist(request, 37, observed_at_ms=1234), (0,) * 7)
            self.assertEqual(sql.count('COMMIT'), 1)
            self.assertEqual(state['first_outcomes'], [0])
            for row in rows:
                self.assertEqual(store.read(store.namespaced_key(row['table'], row['key'])), StoredBytes(0, row['body'].encode()))
            self.assertEqual([name for name, _ in calls], [
                'prepare_sdk_read_delivery_storage',
                'validate_sdk_read_delivery_storage'])
            self.assertEqual(calls[0][1], (*calls[1][1], 1234, store._max_records))
            self.assertFalse(observation._projection.pending_outputs)
            self.assertIs(core._loans[request.ticket], request)
            first = holder.original_first_output(request)
            self.assertIs(core._loans[first.ticket], first)
            with self.assertRaisesRegex(RuntimeError, 'cleanup has completed'):
                core.read_publication_commit_material(first)
            self.assertTrue(holder.close_original_first(request))
            self.assertTrue(holder.close_original_first(request))
            with self.assertRaises(ValueError):
                holder.original_first_output(request)
            self.assertTrue(holder.close())

    def test_usage_cas_revision_is_applied_but_conflict_rolls_back_the_group(self):
        helper = file_fixture.ReaderFactsTests()
        for revision in (0, 7):
            with self.subTest(revision=revision), helper.file() as (_, root, _, final):
                holder, store, _, observation, request, _, _, _, rows = self.bridge(root, helper.transfer_ready(root, final), revision=revision)
                if revision == 0:
                    self.assertEqual(holder.persist(request, 37), (0, 0, 0, 0, 0, 1, 0))
                else:
                    with self.assertRaises(LocalStorageError): holder.persist(request, 37)
                    self.assertIsNone(store.read(store.namespaced_key(rows[0]['table'], rows[0]['key'])))
                    self.assertEqual(store.read(store.namespaced_key(rows[5]['table'], rows[5]['key'])), StoredBytes(0, b'old-usage'))
                    self.assertFalse(holder.close())
                    self.assertTrue(observation._projection.retire_outputs())
                self.assertTrue(holder.close())

    def test_actual_commit_lost_reply_keeps_same_attempt_without_replay(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, _, rows = self.bridge(root, helper.transfer_ready(root, final))
            original = store.compare_exchange_projected_inspected
            def lose(*args, **kwargs):
                original(*args, **kwargs)
                raise LocalStorageCommitUnknown(store)
            with patch.object(store, 'compare_exchange_projected_inspected', side_effect=lose) as write:
                with self.assertRaises(LocalStorageCommitUnknown): holder.persist(request, 37)
                self.assertEqual(state['first_outcomes'], [1])
                with self.assertRaises(ValueError): holder.original_first_output(request)
                with self.assertRaises(LocalStorageError): holder.persist(request, 37)
                replacement = OriginalSDKDeliveryStore(observation, cleanup=lambda: True)
                with self.assertRaises(LocalStorageError): replacement.persist(request, 37)
                self.assertEqual(write.call_count, 1)
                self.assertTrue(replacement.close())
            self.assertEqual(store.read(store.namespaced_key(rows[4]['table'], rows[4]['key'])), StoredBytes(0, rows[4]['body'].encode()))
            self.assertIs(core._loans[request.ticket], request)
            self.assertTrue(holder.close())

    def test_publication_commit_retained_after_original_journal_return_reply_loss(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, _, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            journal = observation._binding._store._physical
            publication = store._physical
            physical = type(journal)
            finish = physical.finish_read
            cause = OSError('Original Journal Read return reply lost')
            write = store.compare_exchange_projected_inspected
            def stop(database):
                finish(database)
                if database is journal:
                    self.assertFalse(journal.in_transaction)
                    self.assertFalse(publication.in_transaction)
                    raise cause
            with patch.object(physical, 'finish_read', stop), patch.object(
                    store, 'compare_exchange_projected_inspected', wraps=write) as writes:
                with self.assertRaises(LocalStorageCommitUnknown) as caught:
                    holder.persist(request, 37)
                self.assertTrue(caught.exception.commit_confirmed)
                self.assertIs(caught.exception.cleanup_store, store)
                self.assertIs(caught.exception.cleanup_error, cause)
                self.assertIs(caught.exception.__cause__, cause)
                self.assertEqual(state['first_outcomes'], [1])
                with self.assertRaises(ValueError):
                    holder.original_first_output(request)
                with self.assertRaises(LocalStorageError):
                    holder.persist(request, 37)
                writes.assert_called_once()
            self.assertEqual(store.read(store.namespaced_key(rows[4]['table'], rows[4]['key'])),
                             StoredBytes(0, rows[4]['body'].encode()))
            self.assertIs(core._loans[request.ticket], request)
            self.assertTrue(holder.close())

    def test_actual_commit_with_refused_common_outcome_keeps_original_for_lookup(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, _, request, _, state, _, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            state['first_ack_status'] = -33
            with self.assertRaises(LocalStorageCommitUnknown) as caught:
                holder.persist(request, 37)
            self.assertTrue(caught.exception.commit_confirmed)
            self.assertEqual(caught.exception.cleanup_error.operation, 'observe_sdk_first_commit')
            self.assertEqual(state['first_outcomes'], [0])
            first = holder._first_outputs[request.ticket]
            self.assertIs(core._loans[first.ticket], first)
            self.assertEqual(store.read(store.namespaced_key(rows[4]['table'], rows[4]['key'])),
                             StoredBytes(0, rows[4]['body'].encode()))
            with self.assertRaises(ValueError):
                holder.original_first_output(request)
            with self.assertRaises(LocalStorageError):
                holder.persist(request, 37)
            self.assertEqual(state['first_outcomes'], [0])
            self.assertTrue(holder.close())

    def test_preexisting_evidence_without_attempt_does_not_stage_a_new_delivery(self):
        files = file_fixture.ReaderFactsTests()
        for mode in ('exact', 'different', 'advanced'):
            with self.subTest(mode=mode), files.file() as (_, root, _, final):
                holder, store, _, observation, request, _, state, _, rows = self.bridge(
                    root, files.transfer_ready(root, final))
                evidence = rows[0]
                key = store.namespaced_key(evidence['table'], evidence['key'])
                body = evidence['body'].encode()
                if mode == 'different':
                    body = body.replace(b'"auth"', b'"different"', 1)
                self.assertEqual(store.compare_exchange(key, None, body), 0)
                if mode == 'advanced':
                    with self.assertRaises(sqlite3.OperationalError):
                        store.compare_exchange(key, 0, body)
                changes = store._connection.total_changes
                state['orphan_evidence'] = True
                with self.assertRaises(LocalCoreError) as error:
                    holder.persist(request, 37)
                self.assertEqual(error.exception.code, -41)
                self.assertEqual(store._connection.total_changes, changes)
                if observation._projection.pending_outputs:
                    self.assertTrue(observation._projection.retire_outputs())
                self.assertEqual(store.read(key), StoredBytes(0, body))
                self.assertTrue(holder.close())

    def test_post_write_current_denial_rolls_back_and_cleanup_failure_keeps_workspace(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, _, rows = self.bridge(root, helper.transfer_ready(root, final))
            workspace = holder._workspace
            original = core._call
            def call(family, name, *args):
                if name == 'validate_sdk_read_delivery_storage':
                    state['current'] = False
                return original(family, name, *args)
            core._call = original_byte_fixture_port(call)
            with self.assertRaises(LocalCoreError) as error: holder.persist(request, 37)
            self.assertEqual(error.exception.code, -35)
            self.assertIsNone(store.read(store.namespaced_key(rows[0]['table'], rows[0]['key'])))
            self.assertFalse(holder.close())
            self.assertTrue(observation._projection.retire_outputs())
            state['cleanup'] = False
            self.assertFalse(holder.close())
            self.assertIs(core._loans[workspace.ticket], workspace)
            state['cleanup'] = True
            self.assertTrue(holder.close())
            self.assertTrue(holder.close())

    def test_copy_and_reservation_refusal_are_not_permission_or_transport_success(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, _, _, observation, request, codes, _, calls, _ = self.bridge(root, helper.transfer_ready(root, final))
            with self.assertRaises(ValueError): copy.copy(holder).persist(request, 37)
            with self.assertRaises(ValueError): holder.persist(copy.copy(request), 37)
            self.assertFalse(calls)
            self.assertTrue(holder.close())
            codes['workspace', 'reserve'] = -4
            with self.assertRaises(SDKDeliveryStorageCleanupPending) as pending:
                OriginalSDKDeliveryStore(observation, cleanup=lambda: True)
            self.assertTrue(pending.exception.cleanup_storage.close())
    def test_lost_reader_after_preparation_or_staging_refuses_before_commit(self):
        helper = file_fixture.ReaderFactsTests()
        for phase in ('prepare', 'validate'):
            with self.subTest(phase=phase), helper.file() as (_, root, _, final):
                holder, store, core, observation, request, _, _, calls, rows = self.bridge(
                    root, helper.transfer_ready(root, final))
                binding = observation._binding
                method = phase + '_publication_sdk_read_delivery_storage'
                original = getattr(core, method)
                primary = LocalStorageError('Original physical reader refusal')
                trace = []
                store._connection.set_trace_callback(trace.append)

                def lose_reader(*args, **kwargs):
                    result = original(*args, **kwargs)
                    _, callbacks = core._mutation_receiver(binding, publication=True)
                    if phase == 'prepare':
                        callbacks.reader = None
                    else:
                        callbacks._fail(primary)
                    return result

                with patch.object(core, method, side_effect=lose_reader):
                    with self.assertRaises(LocalStorageError) as issue:
                        holder.persist(request, 37)
                expected = ['prepare_sdk_read_delivery_storage']
                if phase == 'prepare':
                    self.assertIn('Original SDK delivery reader changed', str(issue.exception))
                else:
                    expected += ['validate_sdk_read_delivery_storage']
                    self.assertIs(issue.exception, primary)
                self.assertEqual([name for name, _ in calls], expected)
                self.assertEqual(sum(sql.startswith('INSERT INTO main.actql_records') for sql in trace),
                                 0 if phase == 'prepare' else 7)
                self.assertNotIn('COMMIT', trace)
                self.assertTrue(observation._projection.pending_outputs)
                for row in rows:
                    self.assertIsNone(store.read(store.namespaced_key(row['table'], row['key'])))
                self.assertTrue(observation._projection.retire_outputs())
                self.assertTrue(holder.close())

    def test_offer_refusal_keeps_original_holder_and_stages_no_rows(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, calls, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            state['offer_refused'] = True
            with self.assertRaises(LocalCoreError) as issue:
                holder.persist(request, 37)
            self.assertEqual(issue.exception.code, -41)
            self.assertEqual([name for name, _ in calls], ['prepare_sdk_read_delivery_storage'])
            first, = observation._projection.pending_outputs
            self.assertEqual(first.limit, 1)
            self.assertIs(core._loans[first.ticket], first)
            for row in rows:
                self.assertIsNone(store.read(store.namespaced_key(row['table'], row['key'])))
            state['cleanup'] = True
            self.assertTrue(observation._projection.retire_outputs())
            self.assertTrue(holder.close())

    def test_transport_retirement_failure_keeps_registered_first_without_commit_or_reprojection(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, calls, rows = self.bridge(root, helper.transfer_ready(root, final))
            state['retire'] = False
            with self.assertRaises(LocalCoreError) as issue:
                holder.persist(request, 37)
            self.assertEqual(issue.exception.code, -9)
            with self.assertRaises(ValueError):
                holder.original_first_output(request)
            first = holder._first_outputs[request.ticket]
            self.assertIs(core._loans[first.ticket], first)
            self.assertFalse(observation._projection.pending_outputs)
            self.assertIsNone(store.read(store.namespaced_key(rows[4]['table'], rows[4]['key'])))
            before = len(calls)
            with self.assertRaises(LocalStorageError):
                holder.persist(request, 37)
            self.assertEqual(len(calls), before)
            with self.assertRaises(ValueError):
                holder.original_first_output(copy.copy(request))
            state['cleanup'] = False
            self.assertFalse(holder.close_original_first(request))
            self.assertIs(core._loans[first.ticket], first)
            state['cleanup'] = True
            self.assertTrue(holder.close_original_first(request))
            self.assertTrue(holder.close())

    def test_retained_first_capacity_refusal_precedes_core_preparation(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, state, calls, rows = self.bridge(
                root, helper.transfer_ready(root, final))
            original_workspace = holder._workspace
            state['first_capacity_refused'] = True
            with self.assertRaises(LocalCoreError) as issue:
                holder.persist(request, 37)
            self.assertEqual(issue.exception.code, -4)
            self.assertEqual([name for name, _ in calls], ['prepare_sdk_read_delivery_storage'])
            self.assertFalse(holder._first_outputs)
            pending, = observation._projection.pending_outputs
            self.assertIs(core._loans[pending.ticket], pending)
            self.assertIs(core._loans[original_workspace.ticket], original_workspace)
            self.assertIs(core._loans[request.ticket], request)
            for row in rows:
                self.assertIsNone(store.read(store.namespaced_key(row['table'], row['key'])))
            self.assertTrue(observation._projection.retire_outputs())
            self.assertTrue(holder.close())

    def test_transport_cleanup_reentry_close_refuses_commit_and_keeps_first_custody(self):
        helper = file_fixture.ReaderFactsTests()
        with helper.file() as (_, root, _, final):
            holder, store, core, observation, request, _, _, _, rows = self.bridge(root, helper.transfer_ready(root, final))
            original = core._call
            def call(family, name, *args):
                if family == 'publication_commit_export' and name == 'retire_sdk_delivery_output':
                    self.assertFalse(holder.close())
                return original(family, name, *args)
            core._call = original_byte_fixture_port(call)
            with self.assertRaisesRegex(RuntimeError, 'storage is closing'):
                holder.persist(request, 37)
            self.assertIsNone(store.read(store.namespaced_key(rows[4]['table'], rows[4]['key'])))
            self.assertFalse(observation._projection.pending_outputs)
            first = holder._first_outputs[request.ticket]
            self.assertIs(core._loans[first.ticket], first)
            self.assertIs(core._loans[request.ticket], request)
            with self.assertRaises(ValueError):
                holder.original_first_output(request)
            self.assertTrue(holder.close())
