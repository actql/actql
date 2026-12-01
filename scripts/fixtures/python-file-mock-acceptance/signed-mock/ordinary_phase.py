"""One ordinary installed Python Mock acceptance phase in a fresh process.

Use separate fresh project directories for approval, rejection and foreign-key
controls. Within each case, pass the preceding phase's receipt without edits.
The caller supplies the approved test reviewer's existing provisioning and
Signer through its fixture module. This script never provisions a reviewer.
"""
import argparse
import asyncio
from collections.abc import Mapping
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
import fcntl
from functools import partial
from hashlib import sha256
import importlib.util
import inspect
import json
import os
from pathlib import Path
import runpy
import sqlite3
import stat
import sys
from uuid import uuid4


HERE = Path(__file__).resolve().parent
SCHEMA = HERE / 'python_csv_publication.py'
FIXTURE_SHA = '6e48ec09ff8b5bfd056fb7ec08e2050c6de3ce032ddfbab8bc7d2e45b2d7b7c0'
DATA = 'mock/data.json'
EFFECT_ROWS = ('client_effect_response_meta', 'client_effect_response_bytes', 'client_effect_row_receipt')


def digest(body):
    return sha256(body).hexdigest()


def pinned(path, expected):
    raw = path.read_bytes()
    assert digest(raw) == expected, path.name
    return raw


def plain(value):
    if isinstance(value, Mapping):
        return {name: plain(item) for name, item in value.items()}
    if isinstance(value, (tuple, list)):
        return [plain(item) for item in value]
    return value


def failure_chain(failure):
    seen, chain = set(), []
    while failure is not None and len(chain) < 8 and id(failure) not in seen:
        seen.add(id(failure))
        chain.append({'type': type(failure).__name__, 'code': getattr(failure, 'code', None)})
        failure = (getattr(failure, 'original_error', None) or failure.__cause__ or failure.__context__)
    return chain


def project_descriptors(project):
    open_paths = []
    with os.scandir('/dev/fd' if sys.platform == 'darwin' else '/proc/self/fd') as entries:
        for entry in entries:
            try:
                if sys.platform == 'darwin':
                    raw = fcntl.fcntl(int(entry.name), 50, b'\0' * 4096)
                    path = os.fsdecode(raw.split(b'\0', 1)[0])
                else:
                    path = os.readlink(entry.path)
            except (OSError, ValueError):
                continue
            if path == str(project) or path.startswith(str(project) + '/'):
                open_paths.append(path)
    return sorted(open_paths)


def read_fixture():
    index = json.loads(pinned(HERE / 'fixture-index.json', FIXTURE_SHA))
    originals = {}
    for entry in (*index['retainedProjectFiles'], index['program']):
        path = Path(entry['path']).relative_to('project')
        assert not path.is_absolute() and '..' not in path.parts
        body = pinned(HERE / 'project' / path, entry['sha256'])
        assert len(body) == entry['bytes']
        originals[path.as_posix()] = body
    item = index['oracle']
    oracle = json.loads(pinned(HERE / item['path'], item['sha256']))
    verify_data(originals[DATA], oracle, 'before')
    assert ('updates', 'verification') == tuple(oracle['publicResultOrder'])
    include_literal_extents(json.loads(originals[oracle['program']]), oracle)
    return originals, oracle


def include_literal_extents(program, oracle):
    """The admitted schema refines original string literals by UTF-8 bytes."""
    stage, = program['stages']
    derive, = (step['derive'] for step in stage['steps'] if 'derive' in step)
    assert set(program['results']) == set(oracle['publicResultOrder'])
    for name, result in oracle['results'].items():
        origin = program['results'][name]['from']
        assert origin['stage'] == stage['id']
        stage_result = stage['results'][origin['result']]
        assert stage_result['from'] == 'updates'
        assert [column['name'] for column in result['columns']] == stage_result['fields']
        for column in result['columns']:
            field = column['name']
            if field in derive:
                literal = derive[field]['literal']
                assert type(literal) is str and column['contract'] == {'type': 'string', 'nullable': False}
                assert all(row[field] == literal for row in result['rows'])
                column['contract']['max_utf8_bytes'] = len(literal.encode('utf-8'))


def verify_data(raw, oracle, phase):
    assert digest(raw) == oracle['completeFile'][phase]
    current = json.loads(raw)
    resources = current['salesforce']
    for name, resource in (('account', 'Account'), ('contact', 'Contact')):
        expected = oracle['controls'][name]
        row, = [item for item in resources[resource]['rows'] if item['id'] == expected['id']]
        assert row == expected
    assert current['control'] == oracle['controls']['document']


def verify_fixture_write_order(raw, oracle):
    physical = json.loads(pinned(
        HERE / 'physical-writes-oracle.json',
        'd932a7ac464cfc0acf7772224970d8ac61665624a18536f0a0ba5b37c71cde89',
    ))
    assert physical['fixtureIndexSha256'] == FIXTURE_SHA and physical['dataPath'] == DATA
    value = json.loads(raw)
    for step, name, change in zip(physical['steps'], oracle['preview']['orderedEffectNames'],
                                  oracle['preview']['changes'], strict=True):
        assert step['effectId'] == name and step['resource'] == change['resource']
        assert step['rowIdentity'] == change['id']
        assert step['before'] == {'byteLength': len(raw), 'sha256': digest(raw)}
        row, = [item for item in value['salesforce'][change['resource']]['rows']
                if item['id'] == change['id']]
        assert row['value'] == change['before']
        row['value'] = change['after']
        raw = (json.dumps(value, indent=2) + '\n').encode()
        assert step['after'] == {'byteLength': len(raw), 'sha256': digest(raw)}
    verify_data(raw, oracle, 'approval')
    return len(physical['steps'])


def identities(project, originals):
    values = {}
    for name in originals:
        path = project / name
        assert path.is_file() and not path.is_symlink()
        st = path.stat()
        raw = path.read_bytes()
        if name != DATA:
            assert raw == originals[name], name
        values[name] = [st.st_dev, st.st_ino, st.st_mtime_ns, st.st_size, digest(raw)]
    return values


def closed_counts(project, open_closed_publication):
    installation = project / '.actql'
    journal = installation / 'state/client.sqlite3'
    publication = installation / 'results/.actql-publication.sqlite3'
    assert journal.is_file() and journal.resolve(strict=True) == journal
    for database in (journal, publication):
        assert all(not os.path.lexists(database.with_name(database.name + suffix))
                   for suffix in ('-journal', '-wal', '-shm'))
    counts = {}
    with closing(sqlite3.connect(journal.as_uri() + '?mode=ro&immutable=1', uri=True)) as store:
        store.execute('BEGIN')
        assert store.execute('PRAGMA application_id').fetchone() == (0x41514C42,)
        for name in ('client_submitted_intents', 'client_runs', *EFFECT_ROWS):
            counts[name], = store.execute(
                'SELECT count(*) FROM actql_records WHERE namespace=?', (name,),
            ).fetchone()
        assert store.execute("SELECT 1 FROM actql_records WHERE namespace='public_index' LIMIT 1").fetchone() is None
    counts['public_index'] = 0
    if os.path.lexists(publication):
        with open_closed_publication(installation) as store:
            counts['public_index'], = store.execute(
                "SELECT count(*) FROM actql_records WHERE namespace='public_index'",
            ).fetchone()
    return counts


def closed_effect_run(file, capture, expected_status, resolution):
    """Read the same Run's bounded closed Checkpoint and attempt chain."""
    assert file.is_file() and not file.is_symlink()
    assert all(not file.with_name(file.name + suffix).exists() for suffix in ('-journal', '-wal', '-shm'))
    with closing(sqlite3.connect(file.as_uri() + '?mode=ro&immutable=1', uri=True)) as store:
        (generation, raw), = store.execute(
            'SELECT revision, CASE WHEN typeof(body) = \'blob\' AND length(body) BETWEEN 1 AND 262144 '
            'THEN body END FROM actql_records WHERE namespace=? LIMIT 2',
            ('client_runs',),
        ).fetchall()
    assert type(raw) is bytes
    saved = json.loads(raw)
    definition = json.loads(saved['run_definition'])
    retained = json.loads(saved['checkpoint'])
    state = json.loads(retained['state'])
    checkpoint = json.loads(retained['checkpoint'])
    assert state['status'] == expected_status and state['run_id'] == capture['status']['run_id']
    assert definition['run_definition_cid'] == checkpoint['run_definition_cid'] == capture['run']['runDefinitionCid']
    assert checkpoint['checkpoint_cid'] == capture['checkpoint']['checkpointCid']
    assert checkpoint['review_projection_cid'] == capture['checkpoint']['reviewProjectionCid']
    assert (retained.get('resolution_cid') or None) == resolution
    assert bool(retained.get('verified_wire')) == (resolution is not None)
    ledger = [json.loads(entry) for entry in retained['effect_ledger']]
    assert [entry['state'] for entry in ledger] == (
        ['prepared', 'dispatching', 'applied'] * 3 if expected_status == 'succeeded' else [])
    keys = [entry['dispatch_key'] for entry in ledger[::3]]
    assert len(set(keys)) == len(keys)
    assert [entry['dispatch_key'] for entry in ledger] == [key for key in keys for _ in range(3)]
    return {'revision': generation, 'rowSha256': digest(raw), 'resolutionCid': resolution, 'applied': len(keys),
            'runId': state['run_id'], 'status': state['status']}


class PhysicalObservation:
    """Observe the selected fixture's physical calls without changing SDK routing."""

    def __init__(self, project):
        self.project = project
        root = (project / 'mock').stat()
        self.mock_root = (root.st_dev, root.st_ino)
        self.stage = None
        self.source_attempts = []
        self.key_attempts = []
        self.replacement_predecessors = []
        self.network_attempts = []

    def observe(self, event, arguments):
        if self.stage is None:
            return
        if event == 'socket.connect':
            self.network_attempts.append(self.stage)
        if event == 'open' and isinstance(arguments[0], (str, bytes)):
            path = os.fsdecode(arguments[0])
            if path in ('data.json', DATA, str(self.project / DATA)):
                self.source_attempts.append(self.stage)
            if path in ('effect-host.key', str(self.project / '.actql/state/effect-host.key')):
                self.key_attempts.append(self.stage)
        if event == 'os.rename':
            _, name, _, target = arguments
            if name != 'data.json' or target < 0:
                return
            root = os.fstat(target)
            if (root.st_dev, root.st_ino) != self.mock_root:
                return
            predecessor = os.stat(name, dir_fd=target, follow_symlinks=False)
            assert stat.S_ISREG(predecessor.st_mode)
            self.replacement_predecessors.append([self.stage, predecessor.st_dev, predecessor.st_ino])

    def verify(self, phase, branch, before, after):
        applying = phase == 'decide' and branch == 'approve'
        signing = phase == 'decide' and branch in ('approve', 'reject')
        if phase == 'capture':
            attempt, = self.source_attempts
            assert attempt in ('start_source', 'wait'), self.source_attempts
        else:
            assert self.source_attempts == ['resolve'] * (4 if applying else 0)
        assert self.key_attempts == ['resolve'] * int(signing)
        assert len(self.replacement_predecessors) == (3 if applying else 0)
        if applying:
            device = before[DATA][0]
            assert all(stage == 'resolve' and selected_device == device
                       for stage, selected_device, _ in self.replacement_predecessors)
            assert self.replacement_predecessors[0][1:] == before[DATA][:2]
            assert after[DATA][0] == device
            chain = [inode for _, _, inode in self.replacement_predecessors] + [after[DATA][1]]
            assert all(left != right for left, right in zip(chain, chain[1:]))


def read_delivery_oracle():
    path = HERE / 'original-two-effect-results-ordered-jsonl-oracle.json'
    raw = pinned(path, '9659c6b56e39583663beef93554b81c6b29eb09f8cede9b00188892c54662b18')
    results = json.loads(raw)['results']
    assert [value['name'] for value in results] == ['updates', 'verification']
    return {value['name']: value for value in results}


def read_helpers():
    pinned(SCHEMA, '188a13139589ff7f8627eeb837af196f1041a8b75cb9e3ca3951c8bcf45ded35')
    verifier = HERE / 'verify_named_results.py'
    pinned(verifier, 'cbda992168e1ee3d76367fefd5022bf83fc695db4855f10dc7e9bc6698178f48')
    sys.modules['file_published_result_schema'] = load_module(SCHEMA, 'file_published_result_schema')
    return load_module(verifier, 'verify_named_results')


def load_module(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


async def invoke_async(method, *arguments, **options):
    value = method(*arguments, **options)
    return await value if inspect.isawaitable(value) else value


async def read_async_rows(reader, append):
    async with reader:
        async for row in reader:
            append(row)


def read_sync_rows(reader, append):
    with reader:
        for row in reader:
            append(row)


async def with_facade(facade, operation):
    from actql import AsyncClient, Client

    if facade == 'async':
        return await operation(AsyncClient, 'aclose', invoke_async, read_async_rows)

    loop = asyncio.get_running_loop()
    with ThreadPoolExecutor(max_workers=1) as worker:
        async def invoke(method, *arguments, **options):
            return await loop.run_in_executor(worker, partial(method, *arguments, **options))

        async def read_rows(reader, append):
            await invoke(read_sync_rows, reader, append)

        return await operation(Client, 'close', invoke, read_rows)


async def exercise(args, api, close_method, invoke, read_rows):
    from actql_sdk._local_distribution import installed_local_components

    assert sys.getprofile() is None
    verify = read_helpers()
    audit_script = HERE / 'ci-python-installed-audit.py'
    pinned(audit_script, '4b68c34600df2c91060feaca2ba7f5af7c5d4fa99abedaeb485e995af7fdee95')
    audit = runpy.run_path(str(audit_script))['audit']

    originals, oracle = read_fixture()
    delivery_oracle = read_delivery_oracle()
    project = args.project.resolve(strict=True)
    database = project / '.actql/state/client.sqlite3'
    assert args.receipt.is_absolute() and project not in args.receipt.parents
    assert not args.receipt.exists()
    cohort = json.loads((args.cohort / 'cohort.json').read_bytes())
    components = installed_local_components()
    measured = {key: getattr(components, key) for key in
                ('source_sha', 'module_sha256', 'image_sha256', 'artifact_sha256', 'package_version')}
    assert all(value == cohort[key] for key, value in measured.items())
    assert measured['source_sha'] == args.source
    before_install = audit(args.cohort, args.pip_report)
    crypto = components.model_crypto
    if crypto is None:
        raise ValueError('Signed Mock acceptance requires the ordinary cohort portable crypto member')
    measured['portable_crypto_sha256'] = crypto.sha256
    before = identities(project, originals)
    previous_raw = args.prior.read_bytes() if args.prior else None
    previous = json.loads(previous_raw) if previous_raw is not None else None
    capture = None
    if args.phase == 'capture':
        assert previous is None and not database.exists()
        verify_data((project / DATA).read_bytes(), oracle, 'before')
    else:
        assert previous['branch'] == args.branch and previous['success'] and previous['firstClose']
        assert previous['facade'] == args.facade
        assert previous['cohort'] == measured and previous['fixtureSha256'] == FIXTURE_SHA
        assert previous['pid'] != os.getpid() and previous['after'] == before
        assert previous['phase'] == ('capture' if args.phase == 'decide' else 'decide')
        capture = previous['capture']
        assert capture['processId'] != os.getpid()

    os.chdir(project)
    physical = PhysicalObservation(project)
    sys.addaudithook(physical.observe)
    receipt = {'phase': args.phase, 'branch': args.branch, 'facade': args.facade, 'cohort': measured,
               'fixtureSha256': FIXTURE_SHA, 'pid': os.getpid(), 'firstClose': None,
               'before': before, 'success': False, 'publicCalls': [],
               'priorReceiptSha256': None if previous_raw is None else digest(previous_raw),
               'scope': 'Public SDK, before/after file identities, closed Store and first close'}

    async def observe(name, method, *positional, **options):
        receipt['lastOperation'] = name
        receipt['publicCalls'].append(name)
        physical.stage = name
        try:
            return await method(*positional, **options)
        finally:
            physical.stage = None

    async def call(name, method, *positional, **options):
        return await observe(name, invoke, method, *positional, **options)

    client = None
    primary = None
    try:
        client = await call('connect', api.connect, mode='local', installation='.actql', profile='mock')
        if args.phase == 'capture':
            checked = await call('check', client.check, json.loads(originals[oracle['program']]),
                                 kind='program', scope='bound_input')
            assert checked.outcome == 'completed' and checked.report.verdict == 'verified'
            assert not physical.source_attempts
            submission = plain(await call('new_submission', client.new_submission))
            execution = await call('start_source', client.start_source, originals[oracle['program']].decode(),
                                   format='json', stop_before='commit', submission_ref=submission)
            waiting = (await call('wait', execution.wait)).to_dict()
            observed_run = waiting
            assert waiting['status'] == oracle['terminal']['beforeDecision']
            capture = await observe('observe_checkpoint', verify.observe_original_checkpoint,
                                    invoke, client, execution, json.loads(originals[DATA]), oracle)
            assert waiting['run_id'] == capture['status']['run_id']
            assert waiting['checkpoint'] == capture['status']['checkpoint']
            capture['submission'] = submission
            receipt['capture'] = capture
        else:
            receipt['capture'] = capture
            lookup = (await call('lookup_submission', client.lookup_submission, capture['submission'])).to_dict()
            assert lookup['kind'] == 'ready' and lookup['admission']['ref'] == capture['run']
            execution = await call('attach', client.attach, capture['run'])
            assert plain(execution.ref) == capture['run']
        if args.phase == 'decide':
            current = await observe('observe_checkpoint', verify.observe_original_checkpoint,
                                    invoke, client, execution, json.loads(originals[DATA]), oracle)
            verify.verify_checkpoint_reopen(capture, current)
            scope = current['run']['authorityScopeCid']
            signer_for = load_module(args.reviewer, 'ordinary_fixture_reviewer').signer
            admitted = signer_for(role='admitted', project=project, authority_scope_cid=scope)
            assert admitted.authority_scope_cid == scope
            signer = (signer_for(role='unregistered', project=project, authority_scope_cid=scope)
                      if args.branch == 'foreign' else admitted)
            decision = 'rejected' if args.branch == 'reject' else 'approved'
            reply = (await call('resolve', client.resolve_checkpoints, [
                {'checkpoint': current['checkpoint'], 'decision': decision},
            ], signer=signer)).to_dict()
            receipt['decision'] = reply
            if args.branch == 'foreign':
                later = await observe('observe_checkpoint_after_refusal', verify.observe_original_checkpoint,
                                      invoke, client, execution, json.loads(originals[DATA]), oracle)
                verify.verify_unregistered_checkpoint_answer(current, later, reply, admitted, signer)
                observed_run = later['status']
            else:
                verify.verify_committed_checkpoint_answer(capture, reply, decision, signer)
        if args.phase != 'capture' and args.branch != 'foreign':
            observation = (await call('wait_terminal', execution.wait) if args.phase == 'decide' else
                           await call('status_saved', execution.status))
            state = observation.to_dict()
            observed_run = state
            assert state['run_id'] == capture['status']['run_id']
            expected = oracle['terminal']['approval' if args.branch == 'approve' else 'rejection']
            assert state['status'] == expected
            if args.branch == 'approve':
                if args.phase == 'saved':
                    await observe('observe_saved_delivery_attempts', verify.observe_saved_delivery_attempts,
                                  invoke, execution, previous['named'], oracle, lambda: str(uuid4()))
                    receipt['savedDeliveryAttemptsVerified'] = True
                receipt['named'] = await observe('read_named_results', verify.observe_named_results,
                                                 invoke, read_rows, execution, state, capture, oracle, delivery_oracle)
            else:
                assert not state['result_available']
    except (Exception, asyncio.CancelledError) as failure:
        primary = failure
        receipt['failure'] = failure_chain(failure)
    finally:
        owner = client if client is not None else getattr(primary, 'cleanup_client', None)
        if owner is not None:
            try:
                await call('close', getattr(owner, close_method))
                receipt['firstClose'] = True
            except Exception as failure:
                receipt['firstClose'] = False
                receipt['closeFailure'] = failure_chain(failure)
        try:
            receipt['after'] = identities(project, originals)
            receipt['remainingProjectDescriptors'] = project_descriptors(project)
            receipt['physical'] = {
                'sourceOpenAttempts': physical.source_attempts, 'hostKeyOpenAttempts': physical.key_attempts,
                'replacementPredecessors': physical.replacement_predecessors,
                'networkAttempts': physical.network_attempts,
            }
            assert audit(args.cohort, args.pip_report) == before_install
            assert not physical.network_attempts
            if receipt['firstClose'] and database.is_file():
                receipt['closedCounts'] = closed_counts(project, verify.open_closed_publication)
            if primary is None:
                assert receipt['firstClose'] and not receipt['remainingProjectDescriptors']
                complete = args.phase == 'decide' and args.branch == 'approve'
                outcome = ('approval' if args.branch == 'approve' and args.phase != 'capture'
                           else 'rejection' if args.branch == 'reject' else 'before')
                verify_data((project / DATA).read_bytes(), oracle, outcome)
                assert all(receipt['after'][name] == value for name, value in before.items()
                           if name != DATA or not complete)
                physical.verify(args.phase, args.branch, before, receipt['after'])
                published = 'named' in receipt
                assert receipt['closedCounts'] == {'client_submitted_intents': 1, 'client_runs': 1,
                                                   'public_index': int(published),
                                                   **dict.fromkeys(EFFECT_ROWS, 3 if published else 0)}
                expected_status, resolution = 'waiting_checkpoint', None
                if args.phase != 'capture' and args.branch != 'foreign':
                    expected_status = 'succeeded' if published else 'cancelled'
                    if args.phase == 'saved':
                        resolution = previous['closedEffectRun']['resolutionCid']
                    else:
                        resolution = receipt['decision']['results'][0]['resolutionCid']
                closed_run = closed_effect_run(database, capture, expected_status, resolution)
                public_run = {'runId': observed_run['run_id'], 'status': observed_run['status']}
                assert public_run == {key: closed_run[key] for key in public_run}
                receipt['observedRun'] = public_run
                receipt['closedEffectRun'] = closed_run
                if args.phase == 'saved' or args.branch == 'foreign' and args.phase == 'decide':
                    assert receipt['closedEffectRun'] == previous['closedEffectRun']
                if published:
                    receipt['named']['publication'] = verify.observe_closed_publication(project, receipt['named'], oracle)
                    if args.phase == 'saved':
                        verify.verify_approval_and_saved(previous['named'], receipt['named'], oracle)
                receipt['success'] = True
        except Exception as failure:
            receipt['verificationFailure'] = failure_chain(failure)
        with args.receipt.open('x') as output:
            json.dump(receipt, output, indent=2)
            output.write('\n')
    return receipt['success']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify-fixture', action='store_true')
    parser.add_argument('--phase', choices=('capture', 'decide', 'saved'))
    parser.add_argument('--branch', choices=('approve', 'reject', 'foreign'))
    parser.add_argument('--facade', choices=('sync', 'async'), default='sync')
    for name in ('project', 'receipt', 'prior', 'reviewer', 'cohort', 'pip-report'):
        parser.add_argument('--' + name, type=lambda path: Path(path).resolve())
    parser.add_argument('--source')
    args = parser.parse_args()
    if args.verify_fixture:
        inputs, oracle = read_fixture()
        delivery = read_delivery_oracle()
        read_helpers()
        assert list(delivery) == oracle['publicResultOrder']
        print(json.dumps({'fixtureSha256': FIXTURE_SHA, 'inputs': len(inputs),
                          'results': oracle['publicResultOrder'],
                          'derivedWriteExpectations': verify_fixture_write_order(inputs[DATA], oracle)}))
        return 0
    condition = (args.project and args.receipt and args.phase and args.branch and args.cohort
                 and args.pip_report and args.source and
                 (args.prior is None) == (args.phase == 'capture') and
                 (args.phase != 'decide' or args.reviewer) and
                 (args.phase != 'saved' or args.branch != 'foreign'))
    if not condition:
        parser.error('Expected complete installed phase inputs, with the prior receipt and fixture reviewer where applicable')
    return 0 if asyncio.run(with_facade(args.facade, partial(exercise, args))) else 1


if __name__ == '__main__':
    sys.exit(main())
