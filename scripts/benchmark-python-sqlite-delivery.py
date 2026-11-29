"""Measure the observed SQLite write groups and materialization of one retained Result."""

import argparse
from contextlib import closing, contextmanager
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import resource
from runpy import run_path
import shutil
import sqlite3
import stat
import statistics
import sys
import tempfile
import time
import uuid

import benchmark_python_sqlite_status as status_control
from benchmark_python_fresh_payload import (
    DELIVERED as OUTPUT, STORED, materialize_original_result, observe_payload_io,
    require_saved_payload_reads, saved_delivery_operations,
)
from benchmark_python_sqlite_status import (
    READ, bind_public_observation, digest, open_under_observed_settings, read_completed_result_originals, select_originals,
)


SCHEMA = {'id': {'nullable': False, 'type': 'number'}}
STORED_SHA256 = hashlib.sha256(STORED).digest()
DELIVERY_WRITE_COUNTS = [sum(group.values()) for group in status_control.SQLITE_DURABLE_WORK['delivery']]
INSERT = 'INSERT INTO core_bytes (key,generation,payload) VALUES (?,0,?)'
ADVANCE = 'UPDATE core_bytes SET generation=generation+1,payload=? WHERE key=? AND generation=0 AND payload=?'


def indexed_original(connection, namespace, suffix):
    key = f'namespace:{len(namespace)}:{namespace}:{suffix}'
    row = connection.execute(READ, (key,)).fetchone()
    if row is None:
        raise ValueError('Missing original ' + namespace)
    return key, row[0], row[1]


def original_shapes(connection, reference, payload, observation):
    """Pin key width and body size to the observed warm delivery."""
    run_cid = reference['runDefinitionCid']
    attempt_key = observation['lookupKey']
    clock_key = observation['clockKey']
    if (not re.fullmatch(r'namespace:16:delivery_attempt:[0-9a-f]{64}', attempt_key)
            or not re.fullmatch(r'namespace:26:client_local_read_evidence:sha256:[0-9a-f]{64}', clock_key)):
        raise ValueError('Expected the original warm delivery lookup and clock keys')
    attempt_row = connection.execute(READ, (attempt_key,)).fetchone()
    clock_row = connection.execute(READ, (clock_key,)).fetchone()
    if attempt_row is None or clock_row is None or attempt_row[0] != 0 or clock_row[0] != 0:
        raise ValueError('Missing original warm delivery and its clock')
    attempt_value, clock = attempt_row[1], clock_row[1]
    attempt_cid = attempt_value.decode('ascii')
    contract = 'publication_contract'
    attempt_contract_key, _, attempt_wire = indexed_original(connection, contract, attempt_cid)
    attempt = json.loads(attempt_wire)
    head_key, generation, terminal = indexed_original(connection, 'delivery_record_head', attempt_cid)
    stopped = json.loads(terminal)
    if (attempt['run_definition_cid'] != run_cid or attempt['result_name'] != 'answer'
            or stopped['delivery_attempt_cid'] != attempt_cid or stopped['state'] != 'succeeded'
            or generation != 1 or stopped['sequence'] != 1):
        raise ValueError('Original delivery head differs from the selected Result')
    streaming_key, _, streaming = indexed_original(connection, contract, stopped['prior_record_cid'])
    receipt_key, _, receipt = indexed_original(connection, contract, stopped['result_delivery_receipt_cid'])
    grant_cid = attempt['result_read_grant_cid']
    grant_key, _, grant = indexed_original(connection, contract, grant_cid)
    usage_key, _, usage = indexed_original(connection, 'result_read_grant_usage', grant_cid)
    head_contract_key, _, terminal_contract = indexed_original(connection, contract, stopped['delivery_record_cid'])
    original_receipt = json.loads(receipt)
    prior = json.loads(streaming)
    admission = json.loads(json.loads(clock)['egress_admission'])
    grant_facts = json.loads(grant)
    if (admission['run_definition_cid'] != run_cid or admission['result_name'] != 'answer'
            or admission['authority_scope_cid'] != reference['authorityScopeCid']
            or admission['attempt_id'] != attempt['attempt_id']
            or admission['authorization_context_cid'] != grant_facts['authorization_context_cid']
            or json.loads(usage)['delivery_attempt_cids'] != [attempt_cid]
            or prior['delivery_attempt_cid'] != attempt_cid or prior['sequence'] != 0
            or prior['state'] != 'streaming' or terminal != terminal_contract
            or stopped['confirmed_byte_count'] != observation['deliveredBytes']
            or stopped['delivered_sha256'] != observation['deliveredSha256']
            or original_receipt['run_definition_cid'] != run_cid or original_receipt['result_name'] != 'answer'
            or original_receipt['delivered_byte_count'] != len(OUTPUT)
            or original_receipt['delivered_sha256'] != hashlib.sha256(OUTPUT).hexdigest()):
        raise ValueError('Original grants, delivery or delivered bytes differ')
    records = connection.execute(
        "SELECT key,payload FROM core_bytes WHERE key GLOB 'namespace:13:result_schema:*'"
    ).fetchall()
    if len(records) != 1 or json.loads(records[0][1]) != SCHEMA or payload != STORED:
        raise ValueError('Original stored Result or schema differs')
    originals = dict(clock=(clock_key, clock), grant=(grant_key, grant),
                     attempt=(attempt_contract_key, attempt_wire), streaming=(streaming_key, streaming),
                     lookup=(attempt_key, attempt_value), usage=(usage_key, usage),
                     head=(head_key, streaming), receipt=(receipt_key, receipt),
                     terminal=(head_contract_key, terminal))
    return {role: (key[:-64], len(body)) for role, (key, body) in originals.items()}, records[0][0]


def original_delivery_population(donor, baseline, state, payload, reference, observation):
    # Reuse the public collector's byte-level checks for both closed images.
    validate = run_path(str(Path(__file__).with_name('benchmark-ordinary-processes.py')))['retained_delivery_snapshot']
    before = validate(state, baseline, reference, 1)
    after = validate(state, donor, reference, 2)
    seed, = before['attempts']
    selected_row = donor.execute(READ, (observation['lookupKey'],)).fetchone()
    if selected_row is None:
        raise ValueError('Missing the selected original Saved delivery locator')
    completed = selected_row[1].decode('ascii')
    if (completed != observation['deliveryAttemptCid'] or before['carrier'] != after['carrier']
            or seed not in after['attempts']
            or {attempt['attemptCid'] for attempt in after['attempts']} != {seed['attemptCid'], completed}
            or completed == seed['attemptCid']):
        raise ValueError('Saved Result replaced its original seed delivery or carrier')
    carrier = after['carrier']
    metadata = payload.lstat()
    if (not stat.S_ISREG(metadata.st_mode) or carrier['physicalBytes'] != metadata.st_size
            or (carrier['device'], carrier['inode']) != (str(metadata.st_dev), str(metadata.st_ino))
            or carrier['physicalSha256'] != digest(payload)):
        raise ValueError('SQLite control payload is not the original sealed carrier')
    return dict(before=before, after=after, completedAttemptCid=completed)


def atomic(connection, action):
    connection.execute('BEGIN IMMEDIATE')
    try:
        action()
        connection.execute('COMMIT')
    except BaseException:
        if connection.in_transaction:
            connection.execute('ROLLBACK')
        raise


def fresh_body(role, identity, size):
    body = json.dumps({'control': role, 'identity': identity, 'sized': ''}, separators=(',', ':')).encode()
    if len(body) > size:
        raise ValueError('Original body too small for the control envelope')
    return body[:-2] + b'x' * (size - len(body)) + body[-2:]


@contextmanager
def saved_payload_read(payload_path):
    descriptor = os.open(payload_path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        yield os.pread(descriptor, len(STORED), 0)
    finally:
        os.close(descriptor)


def sqlite_delivery(connection, selected, reference, shapes, schema_key, payload_path, current):
    read_completed_result_originals(connection, selected, reference, current=current)
    identity = uuid.uuid4().hex
    ids = {role: hashlib.sha256((identity + role).encode('ascii')).hexdigest() for role in shapes}
    ids['head'] = ids['attempt']
    ids['usage'] = ids['grant']
    keys = {role: prefix + ids[role] for role, (prefix, _) in shapes.items()}
    values = {role: fresh_body(role, identity, shapes[role][1])
              for role in ('clock', 'grant', 'attempt', 'streaming', 'usage')}
    values['lookup'] = ('sha256:' + ids['attempt']).encode('ascii')
    values['head'] = values['streaming']

    def insert(role):
        connection.execute(INSERT, (keys[role], values[role]))

    def start():
        if connection.execute(READ, (keys['lookup'],)).fetchone() is not None:
            raise ValueError('Reused delivery attempt')
        for role in ('grant', 'attempt', 'streaming', 'lookup', 'usage', 'head'):
            insert(role)

    def finish():
        insert('receipt')
        insert('terminal')
        if connection.execute(ADVANCE, (values['terminal'], keys['head'], values['streaming'])).rowcount != 1:
            raise ValueError('Could not advance the original streaming head')

    with saved_payload_read(payload_path) as verified:
        if hashlib.sha256(verified).digest() != STORED_SHA256:
            raise ValueError('Stored Result integrity changed')
        atomic(connection, lambda: insert('clock'))
        atomic(connection, start)
        schema = connection.execute(READ, (schema_key,)).fetchone()
        if schema is None or json.loads(schema[1]) != SCHEMA:
            raise ValueError('Stored Result schema changed')
        with saved_payload_read(payload_path) as stored:
            if stored != STORED:
                raise ValueError('Stored Result bytes changed')
            delivered_sha256 = materialize_original_result(stored, OUTPUT)
            values['receipt'] = fresh_body('receipt', delivered_sha256, shapes['receipt'][1])
            values['terminal'] = fresh_body('terminal', identity, shapes['terminal'][1])
            atomic(connection, finish)
    if (connection.execute(READ, (keys['head'],)).fetchone() != (1, values['terminal'])
            or connection.execute(READ, (keys['receipt'],)).fetchone() != (0, values['receipt'])):
        raise ValueError('Missing committed terminal head or its receipt')
    return delivered_sha256


def probe_delivery(connection, selected, reference, shapes, schema_key, payload_path, current, selectors):
    timeline = []
    boundaries = []
    snapshot = False
    committed, current_reads = 0, 0
    invalid = False

    def trace(statement):
        nonlocal snapshot, committed, current_reads, invalid
        phase = {'BEGIN IMMEDIATE': 'begin', 'COMMIT': 'commit'}.get(statement)
        if phase is not None:
            timeline.append(('sqlite', True, [phase]))
        if statement in ('BEGIN', 'BEGIN IMMEDIATE', 'COMMIT', 'ROLLBACK'):
            boundaries.append(statement)
        if statement == 'BEGIN':
            snapshot = True
        elif statement in ('COMMIT', 'ROLLBACK'):
            snapshot = False
            committed += statement == 'COMMIT'
        if status_control.traced_current_lookup(' '.join(statement.split()), selectors) is not None:
            current_reads += 1
            invalid |= not snapshot or committed != 0

    connection.set_trace_callback(trace)
    try:
        with observe_payload_io(timeline):
            sqlite_delivery(connection, selected, reference, shapes, schema_key, payload_path, current)
    finally:
        connection.set_trace_callback(None)
    expected = ['BEGIN', 'ROLLBACK'] + ['BEGIN IMMEDIATE', 'COMMIT'] * len(DELIVERY_WRITE_COUNTS)
    if (connection.total_changes != 10 or connection.in_transaction or invalid or current_reads != len(current)
            or boundaries != expected):
        raise ValueError('The observed control did not finish its original delivery writes')
    return saved_delivery_operations(timeline, payload_path), current_reads, boundaries


def measure(source, manifest_path, reference_path, original, initial, payload, output, observation_path):
    if sys.getprofile() is not None or sys.gettrace() is not None:
        raise ValueError('SQLite timing requires an uninstrumented process')
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    target = {('linux', 'x86_64'): 'linux-x64', ('darwin', 'arm64'): 'darwin-arm64'}.get(
        (sys.platform, platform.machine()))
    if not re.fullmatch(r'[0-9a-f]{40}', source) or target is None or (
            manifest['source_sha'], manifest['platform']) != (source, target):
        raise ValueError('Select the matching source and wheel platform')
    reference_bytes = reference_path.read_bytes()
    reference = json.loads(reference_bytes)['run']
    if (set(reference) != {'namespaceId', 'authorityScopeCid', 'runDefinitionCid'}
            or any(type(value) is not str or not value or '\0' in value for value in reference.values())
            or not re.fullmatch(r'sha256:[0-9a-f]{64}', reference['runDefinitionCid'])):
        raise ValueError('Select one exact public Run reference')
    if (any(path.is_symlink() or not path.is_file() for path in (original, initial, payload))
            or any(Path(str(path) + suffix).exists() for path in (original, initial)
                   for suffix in ('-wal', '-journal', '-shm'))):
        raise ValueError('Select a closed DELETE-journal original and regular payload')
    cohort_digest = hashlib.sha256(manifest_bytes).hexdigest()
    observation, observation_digest = bind_public_observation(
        observation_path, source=source, target=target, cohort=cohort_digest,
        reference=reference_path, database=original)
    output_digest = hashlib.sha256(OUTPUT).hexdigest()
    if observation.get('retainedOperation') != 'warm-result' or 'status' in observation:
        raise ValueError('Expected an independent retained Result observation')
    delivery = observation['result']
    expected_delivery = {'commitWriteGroups': DELIVERY_WRITE_COUNTS, 'durableWrites': sum(DELIVERY_WRITE_COUNTS),
                         'deliveredSha256': output_digest, 'deliveredBytes': len(OUTPUT), 'resultName': 'answer'}
    if (any(delivery.get(key) != value for key, value in expected_delivery.items())
            or observation['payloadSha256'] != digest(payload)):
        raise ValueError('Observed Result delivery differs from the required transition and payload control')
    require_saved_payload_reads(delivery['payloadOperations'])
    hashes = {path: digest(path) for path in (original, initial, payload)}
    if (hashes[original] != observation['databaseSha256'] or hashes[initial] != delivery['initialDatabaseSha256']
            or hashes[original] == hashes[initial]):
        raise ValueError('Original warm Result before and after SQLite states differ from their observation')

    # The completed public delivery supplies the checked shape. The timed
    # replay starts from the public population before that separate delivery.
    donor, _ = open_under_observed_settings(original, observation, readonly=True)
    with closing(donor):
        baseline, _ = open_under_observed_settings(initial, observation, readonly=True)
        with closing(baseline):
            original_custody = original_delivery_population(
                donor, baseline, original.parent.parent, payload, reference, delivery)
        selected = select_originals(donor, reference)
        target_originals = read_completed_result_originals(donor, selected, reference)
        after = status_control.delivery_population(donor)
        with payload.open('rb') as file:
            shapes, schema_key = original_shapes(donor, reference, file.read(len(STORED) + 1), delivery)

    output.mkdir(mode=0o700)
    copy, copied_payload = output / 'delivery.sqlite3', output / 'payload'
    for src, dst in ((initial, copy), (payload, copied_payload)):
        shutil.copyfile(src, dst)
        if digest(dst) != hashes[src]:
            raise ValueError('Original changed during copy')

    connection, settings = open_under_observed_settings(copy, observation, readonly=False)
    samples = []
    try:
        current = status_control.current_read_arguments(connection, delivery['current'])
        selectors = status_control.current_selectors(delivery['current']['fences'])
        before = status_control.delivery_population(connection)
        if (read_completed_result_originals(connection, selected, reference) != target_originals
                or set(before.values()) != {1} or set(after.values()) != {2}
                or delivery['population'] != dict(before=before, after=after)):
            raise ValueError('The replay did not start with the same original Run and seed delivery')
        # Observe the same replay on a separate database before timing.
        with tempfile.TemporaryDirectory(prefix='delivery-witness-', dir=output) as directory:
            probe = Path(directory) / 'delivery.sqlite3'
            shutil.copyfile(initial, probe)
            if digest(probe) != hashes[initial]:
                raise ValueError('Original changed during delivery observation copy')
            probe_connection, _ = open_under_observed_settings(probe, observation, readonly=False)
            with closing(probe_connection):
                replayed_operations, replayed_current_reads, replayed_boundaries = probe_delivery(
                    probe_connection, selected, reference, shapes, schema_key, copied_payload, current, selectors)
        if replayed_operations != delivery['payloadOperations']:
            raise ValueError('Direct payload control differs from the original Saved delivery')
        for index in range(100):
            cpu_before = resource.getrusage(resource.RUSAGE_SELF)
            started = time.perf_counter_ns()
            materialized = sqlite_delivery(connection, selected, reference, shapes, schema_key, copied_payload, current)
            elapsed = time.perf_counter_ns() - started
            cpu_after = resource.getrusage(resource.RUSAGE_SELF)
            samples.append(dict(iteration=index, wallNs=elapsed, deliveredSha256=materialized,
                                cpuUserUs=round((cpu_after.ru_utime - cpu_before.ru_utime) * 1e6),
                                cpuSystemUs=round((cpu_after.ru_stime - cpu_before.ru_stime) * 1e6)))
        final = status_control.delivery_population(connection)
        if (connection.total_changes != 10 * len(samples)
                or final != {role: count + len(samples) for role, count in before.items()}
                or read_completed_result_originals(connection, selected, reference) != target_originals):
            raise ValueError('Warm Result replay changed the original Run or retained a different delivery population')
    finally:
        connection.close()
    if digest(copied_payload) != hashes[payload] or any(digest(path) != expected for path, expected in hashes.items()):
        raise ValueError('Original SQLite or payload bytes changed')

    ordered = sorted(sample['wallNs'] / 1e6 for sample in samples)
    return dict(kind='ordinary-python-sqlite-delivery-control', sourceSha=source, platform=target,
                cohortSha256=cohort_digest, observationSha256=observation_digest,
                environment=observation['environment'], sqliteBinding=observation['sqliteBinding'],
                connectionConditions=observation['connectionConditions'],
                originalReferenceSha256=hashlib.sha256(reference_bytes).hexdigest(),
                originalDatabaseSha256=hashes[original], originalPayloadSha256=hashes[payload],
                initialDatabaseSha256=hashes[initial], replayPopulation=dict(before=before, after=final),
                interpreterSha256=digest(Path(sys.executable)), collectorSha256=digest(Path(__file__)),
                originalReaderSha256=digest(Path(status_control.__file__)),
                python=platform.python_version(), sqliteVersion=sqlite3.sqlite_version,
                settings=settings, preparation='one-shot', profiled=False, closed=True,
                counts=dict(commits=len(DELIVERY_WRITE_COUNTS), durableWritesByGroup=DELIVERY_WRITE_COUNTS,
                            currentLookups=replayed_current_reads),
                observedDelivery=delivery, originalDurablePopulation=original_custody,
                replayedPayloadOperations=replayed_operations, replayedTransactionBoundaries=replayed_boundaries,
                shapes={role: dict(keyBytes=len(prefix) + 64, payloadBytes=size)
                        for role, (prefix, size) in shapes.items()},
                deliveredBytes=len(OUTPUT), deliveredSha256=hashlib.sha256(OUTPUT).hexdigest(),
                cpuScope='actual process, including native threads', samples=samples,
                medianMs=statistics.median(ordered), p95Ms=ordered[94], observedMaximumMs=ordered[-1],
                acceptanceEligible=False,
                missing=['same-candidate Account, policy, original proof and public sink correspondence'],
                qualification='Physical SQLite groups and bounded materialization using opaque, size-matched writes.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    for name in ('manifest', 'reference', 'database', 'initial', 'payload', 'output', 'observation'):
        parser.add_argument('--' + name, required=True, type=Path)
    args = parser.parse_args()
    measurement = measure(args.source, args.manifest, args.reference, args.database, args.initial,
                          args.payload, args.output, args.observation)
    with (args.output / 'receipt.json').open('x') as file:
        json.dump(measurement, file, indent=2)
        file.write('\n')
