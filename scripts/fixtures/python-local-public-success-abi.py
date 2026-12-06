"""Observe commit reply loss with the installed original Python Local wheel."""
import argparse
import asyncio
from contextlib import ExitStack
from dataclasses import dataclass
import json
import os
import re
import sqlite3
from pathlib import Path
import sys
from tempfile import mkdtemp
from unittest.mock import patch

def fixture_arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source')
    parser.add_argument('scratch', type=Path)
    parser.add_argument('mode', choices=('installed-commit-unknown',))
    args = parser.parse_args()
    if re.fullmatch(r'[0-9a-f]{40}', args.source) is None:
        parser.error('The installed fixture requires the original source SHA')
    return args


ARGS = fixture_arguments()
from actql_sdk import AsyncClient, ClientError
from actql_sdk._local_commit_projection import OriginalCommitProjection
from actql_sdk._local_core import LocalCoreError
from actql_sdk._local_storage import LocalStorageCommitUnknown


@dataclass(frozen=True)
class Row:
    n: int

    @classmethod
    def model_validate(cls, value, *, strict):
        if strict is not True or type(value) is not dict or set(value) != {'n'} or type(value['n']) is not int:
            raise ValueError('Expected the original integer row contract')
        return cls(value['n'])


def installed_identity(source):
    import actql
    import actql_sdk
    from actql_sdk._local_distribution import installed_local_components

    prefix = Path(sys.prefix).resolve()
    assert sys.prefix != sys.base_prefix, 'The installed fixture requires the selected virtual environment'
    assert all(Path(module.__file__).resolve().is_relative_to(prefix) for module in (actql, actql_sdk))
    assert actql.AsyncClient is AsyncClient, 'Installed public facade required'
    original = installed_local_components()
    assert original.source_sha == source, 'Foreign installed publication fixture source'
    return dict(source=source, module=original.module_sha256, image=original.image_sha256, pid=os.getpid())


async def main():
    args = ARGS
    identity = installed_identity(args.source)
    args.scratch.mkdir(parents=True, exist_ok=True)
    state = Path(mkdtemp(prefix='succeeded-', dir=args.scratch))
    core = host = client = primary = None
    driver_checks = ExitStack()
    try:
        client = await AsyncClient.open(state_dir=state)
        host = client._local_host
        core = host._core
        assert core._installed_image_sha256 == identity['image'], 'Foreign live publication image'
        store = host._installation._publication_store
        assert store is not None and store is not host._installation._store
        original_store = store.store_publication_projected_inspected
        atomic_observations = []
        publication_writes = []
        publication_loss = []
        reissued = []
        lost_reply = LocalStorageCommitUnknown(store)
        prepare_storage_entries = OriginalCommitProjection._prepare_storage_entries
        prepared_publications = {}

        def observe_storage_entries(projection):
            count, results, project = prepare_storage_entries(projection)
            assert project not in prepared_publications
            prepared_publications[project] = (projection, count)
            return count, results, project

        def observe_original_transaction(*args, before_commit, **kwargs):
            pending = host._pending_publication_write
            selection = prepared_publications.pop(args[1], None)
            original_publication = selection is not None
            if selection is not None:
                projection, count = selection
                assert pending is projection and args[0] == count
                publication_writes.append(projection)
            def fenced_original_commit():
                assert store._connection.in_transaction
                peer = sqlite3.connect(store._physical_path.as_uri() + '?mode=rw',
                    uri=True, timeout=0, isolation_level=None)
                try:
                    try:
                        peer.execute('BEGIN IMMEDIATE')
                    except sqlite3.OperationalError as error:
                        assert error.sqlite_errorcode & 0xff in (sqlite3.SQLITE_BUSY, sqlite3.SQLITE_LOCKED)
                    else:
                        peer.rollback()
                        raise AssertionError('Final publication validation did not exclude another SQLite writer')
                finally:
                    peer.close()
                before_commit()
                assert store._connection.in_transaction
                atomic_observations.append(True)
            result = original_store(*args, before_commit=fenced_original_commit, **kwargs)
            if original_publication:
                assert len(publication_writes) == 1
                assert not store._connection.in_transaction
                publication_loss.append({'sqliteTransactionOpen': store._connection.in_transaction})
                raise lost_reply  # Actual SQLite COMMIT returned; only its reply is lost.
            return result
        driver_checks.enter_context(patch.object(
            OriginalCommitProjection, '_prepare_storage_entries', new=observe_storage_entries))
        with patch.object(store, 'store_publication_projected_inspected', side_effect=observe_original_transaction) as commit_calls:
            execution = await client.start_source(
                'WITH seed AS (SELECT 41 AS n) FROM seed |> SELECT n |> RESULT answer', format='aql')
            assert len(host._physical_work) == 1
            work = host._physical_work[0]
            await work.wait_stopped()
            assert work._future.exception() is lost_reply and work._exit_error is None
            retained = host._pending_publication_write
            assert retained is publication_writes[0] and retained in host._commit_projections
            assert host._pending_publication_publisher is not None and core._compute_loans
            original_call = core._call
            def only_lookup(family, name, *args):
                if family in ('program', 'run', 'compute', 'task'):
                    reissued.append((family, name))
                    raise AssertionError('Uncertain publication lookup reissued execution')
                return original_call(family, name, *args)
            with patch.object(core, '_call', side_effect=only_lookup):
                final = (await execution.wait(until='terminal')).to_dict()
            assert host._pending_publication_write is None
            publication_loss[0].update(retainedOriginal=retained is publication_writes[0],
                sameUnknown=work._future.exception() is lost_reply, outcome=type(lost_reply).__name__)
            assert final['status'] == 'succeeded' and final['result_available']
            live_result = await execution.result('answer').all(schema=Row, max_rows=2)
            assert live_result == [Row(n=41)]
            assert (await execution.status()).to_dict() == final
            reference = dict(execution.ref)
            assert len(publication_writes) == 1
        # Every observed Publication validation must exclude another writer
        # on this same physical database.
        assert atomic_observations and commit_calls.call_count == len(atomic_observations)
        assert not prepared_publications
    except BaseException as error:
        primary = error
        if isinstance(error, ClientError):
            print(json.dumps({'publicFailure': error.code}), file=sys.stderr)
        if host is not None:
            for work in host._physical_work:
                if work._future.done() and not work._future.cancelled():
                    failure = work._future.exception()
                    if isinstance(failure, LocalCoreError):
                        print(json.dumps({'originalWorkerFailure': failure.operation,
                                          'code': failure.code}), file=sys.stderr)
        raise
    finally:
        driver_checks.close()
        try:
            original_close = None if core is None else core.close_task
            def observe_task_close(task):
                before = core.task_cleanup_continuation(task)
                result = original_close(task)
                if not result:
                    print(json.dumps({'pendingTaskRetirement': {
                        'before': before, 'after': core.task_cleanup_continuation(task),
                        'progress': core._call('task', 'progress', task.handle, 4),
                        'issue': core._call('task', 'issue', task.handle)}}), file=sys.stderr)
                return result
            if client is not None:
                with patch.object(core, 'close_task', side_effect=observe_task_close):
                    await client.aclose()
                assert core._closed
            if host is None and core is not None and not core.close():
                raise AssertionError('Original succeeded Core close remains pending')
        except BaseException:
            if host is not None:
                print(json.dumps({'retainedCleanup': {name: len(getattr(host, name)) for name in (
                    '_response_streams', '_commit_projections', '_sdk_deliveries',
                    '_store_observations', '_payloads', '_publications', '_result_exports', '_tasks',
                    '_source_free_invocations', '_source_free_computes', '_run_loans')}}), file=sys.stderr)
            if primary is None:
                raise
            print('Original succeeded-path failure retained; physical cleanup remains pending', file=sys.stderr)
    assert core._closed
    # The old manifested Saved path remains executable-read free. No cancelled
    # state, absent Manifest or replacement invocation substitutes for success.
    reopened = saved_host = saved_client = None
    try:
        saved_client = await AsyncClient.open(state_dir=state)
        saved_host = saved_client._local_host
        reopened = saved_host._core
        assert reopened._installed_image_sha256 == identity['image'], 'Foreign Saved publication image'
        original_call = reopened._call

        def only_saved(family, name, *args):
            if family in ('program', 'run', 'compute', 'task'):
                reissued.append((family, name))
                raise AssertionError('Succeeded Saved read reissued execution')
            return original_call(family, name, *args)

        with patch.object(reopened, '_call', side_effect=only_saved):
            saved = await saved_client.attach(reference)
            saved_reference = dict(saved.ref)
            assert saved_reference == reference
            saved_state = (await saved.status()).to_dict()
            assert saved_state == final
            saved_result = await saved.result('answer').all(schema=Row, max_rows=2)
            assert saved_result == [Row(n=41)]
    finally:
        if saved_client is not None:
            await saved_client.aclose()
            assert reopened._closed
        if saved_host is None and reopened is not None and not reopened.close():
            raise AssertionError('Saved succeeded Core close remains pending')
    assert reopened._closed
    print(json.dumps({**identity, 'boundary': {'protocol': {
        'kind': 'installed-python-publication-reply-loss/1', 'facade': 'AsyncClient', 'resultName': 'answer',
        'fixture': 'WITH seed AS (SELECT 41 AS n) FROM seed |> SELECT n |> RESULT answer'}},
        'publication': publication_loss, 'originalPublicationWrites': len(publication_writes),
        'atomicPrecommitObservations': len(atomic_observations), 'reissued': reissued,
        'originalRun': reference, 'savedRun': saved_reference, 'terminal': final['status'],
        'savedTerminal': saved_state['status'], 'liveResult': [{'n': row.n} for row in live_result],
        'savedResult': [{'n': row.n} for row in saved_result], 'firstClose': core._closed,
        'savedClose': reopened._closed}))


asyncio.run(main())
