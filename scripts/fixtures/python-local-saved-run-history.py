"""Measure the same public Result against completed, unrelated Run history."""
from collections import Counter
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import sys

import actql
import actql_sdk
from actql_sdk._local_distribution import installed_local_components
from actql_sdk._local_storage_physical import _SQLiteByteDatabase, _TrackedSQLiteConnection, _record_address


RUN_NAMESPACE = 'client_runs'
LEVELS = (1, 10, 100, 1000)
TARGET_QUERY = 'SELECT 1 AS id'
RESULT_NAME = 'answer'
READ_CODE = _SQLiteByteDatabase.read_row.__code__
SCAN_CODE = _SQLiteByteDatabase.scan_range.__code__
DEFINITION_CODE = _SQLiteByteDatabase.read_run_definition_owner.__code__
BATCH_CODE = _SQLiteByteDatabase.read_body_batch.__code__
BODY_CODES = (READ_CODE, SCAN_CODE, DEFINITION_CODE, BATCH_CODE)
EXECUTE_CODE = _TrackedSQLiteConnection.execute.__code__


def report(**value):
    print(json.dumps(value, separators=(',', ':')), flush=True)


def original_rows(connection, limit):
    keys = connection.execute(
        'SELECT record_key FROM main.actql_records WHERE namespace = ? ORDER BY record_key LIMIT ?',
        (RUN_NAMESPACE, limit + 1)).fetchall()
    assert len(keys) == limit and all(type(key) is str and key for key, in keys)
    return {key for key, in keys}


def target_snapshot(connection, target):
    generation, payload = connection.execute(
        'SELECT revision, CASE WHEN length(body) <= 1048576 THEN body END '
        'FROM main.actql_records WHERE namespace = ? AND record_key = ?',
        (RUN_NAMESPACE, target)).fetchone()
    assert type(generation) is int and type(payload) is bytes
    return dict(generation=str(generation), sha256=hashlib.sha256(payload).hexdigest()), json.loads(payload)


class PhysicalResultObservation:
    """Profile SQLite reads separately. Profiling excludes closed reconciliation."""
    def __init__(self, database, connection, target):
        assert type(database) is _SQLiteByteDatabase and type(connection) is _TrackedSQLiteConnection
        self.database, self.connection, self.target = database, connection, target
        self.namespace_reads = Counter()
        self.reads = self.body_selects = self.body_read_ports = self.target_rows = self.unrelated_rows = 0

    def observe_body(self, address, payload):
        if type(address) is not str or type(payload) is not bytes:
            return
        namespace, key = _record_address(address)
        if not namespace:
            namespace = 'bare'
        assert re.fullmatch(r'[a-z_]{1,64}', namespace)
        self.namespace_reads[namespace] += 1
        if namespace == RUN_NAMESPACE:
            if key == self.target:
                self.target_rows += 1
            else:
                self.unrelated_rows += 1

    def profile(self, frame, event, value):
        if event != 'return':
            return
        code = frame.f_code
        local = frame.f_locals
        if code is EXECUTE_CODE and local['self'] is self.connection:
            leading = local['sql'].lstrip().split(None, 1)[0].upper()
            if leading in ('SELECT', 'WITH') and isinstance(value, sqlite3.Cursor):
                self.reads += 1
                caller = frame.f_back
                if caller is not None and caller.f_code in BODY_CODES:
                    assert caller.f_locals['self'] is self.database
                    self.body_selects += 1
        if code not in BODY_CODES or local.get('self') is not self.database:
            return
        self.body_read_ports += 1
        if value is None:
            return
        if code is READ_CODE:
            self.observe_body(local['key'], value[1])
        elif code in (SCAN_CODE, DEFINITION_CODE):
            self.observe_body(value[0], value[2])
        else:
            for ordinal, status, _, _, _, body in value:
                assert type(ordinal) is int and 0 <= ordinal < len(local['targets'])
                if status == 1:
                    self.observe_body(local['targets'][ordinal][0], body)

    @contextmanager
    def observe(self):
        assert sys.getprofile() is None and sys.gettrace() is None
        sys.setprofile(self.profile)
        try:
            yield
        finally:
            sys.setprofile(None)


def measure(state, expected_source, levels):
    identity = installed_local_components()
    assert identity.source_sha == expected_source
    prefix = Path(sys.prefix).resolve()
    assert all(Path(module.__file__).resolve().is_relative_to(prefix) for module in (actql, actql_sdk))
    report(phase='installed', source=identity.source_sha, module=identity.module_sha256,
           image=identity.image_sha256, pid=os.getpid(), levels=levels, query=TARGET_QUERY, resultName=RESULT_NAME)
    assert not state.exists()
    with actql.open(state_dir=state) as client:
        host = client._client._local_host
        store = host._installation._store
        connection = store._connection
        query = client.sql(TARGET_QUERY, result=RESULT_NAME)
        assert query.all() == [{'id': 1}]
        execution = query.execution
        reference = dict(execution.ref)
        target, = original_rows(connection, 1)
        before, body = target_snapshot(connection, target)
        assert json.loads(body['run_definition'])['run_definition_cid'] == reference['runDefinitionCid']
        used = {reference['runDefinitionCid']}
        completed = 0
        for size in levels:
            report(phase='populate', size=size, completed=completed)
            for ordinal in range(completed, size):
                other = client.start_source('SELECT 2 AS id', format='sql', submission_ref=client.new_submission())
                assert other.wait().status == 'succeeded'
                run = other.ref['runDefinitionCid']
                assert run not in used
                used.add(run)
                report(phase='populated', size=size, completed=ordinal + 1)
            completed = size
            assert target in original_rows(connection, size + 1) and len(used) == size + 1
            report(phase='read', size=size)
            observer = PhysicalResultObservation(store._physical, connection, target)
            with observer.observe():
                rows = execution.result(RESULT_NAME).all()
            assert rows == [{'id': 1}] and dict(execution.ref) == reference
            after, _ = target_snapshot(connection, target)
            assert before == after and target in original_rows(connection, size + 1)
            assert 0 < observer.body_read_ports == observer.body_selects <= observer.reads
            assert observer.target_rows > 0 and sum(observer.namespace_reads.values()) <= observer.body_read_ports
            report(phase='observed', size=size, targetRun=reference['runDefinitionCid'],
                   targetRow=after, retainedRuns=len(used), rows=rows,
                   executedSelects=observer.reads, boundedBodySelects=observer.body_selects, bodyReadPorts=observer.body_read_ports,
                   targetRunBodyReads=observer.target_rows, unrelatedRunBodyReads=observer.unrelated_rows,
                   physicalNamespaces=observer.namespace_reads)
    assert client._closed
    report(phase='closed', firstClose=client._closed)


if __name__ == '__main__':
    levels = tuple(int(value) for value in sys.argv[3:]) or LEVELS
    assert levels == LEVELS[:len(levels)]
    measure(Path(sys.argv[1]).resolve(), sys.argv[2], levels)
