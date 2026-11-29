"""Observe installed SQL Result and Run status under explicit Account policy."""
import argparse
from dataclasses import asdict
import json
import os
from pathlib import Path
import runpy
import secrets
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory

scripts = Path(__file__).resolve().parent
sys.path.insert(0, str(scripts))
import python_model_installed_case as model
from python_model_loopback_peer import controlled_model_peer
from python_sqlite_owner_installation import check_unchanged, sha, verify_installation

producer = Path(sys.prefix).parent
fixture_path = model.FIXTURES / 'python-portable-model-source-case.json'
workload_path = model.FIXTURES / 'python-ordinary-operation-cases.json'
workload = json.loads(workload_path.read_bytes())
query = workload['seed']['text']
result_name = workload['resultName']
expected_rows = workload['seed']['expected']
absent_status_definition = 'sha256:' + sha(b'unissued-status-control')
benchmark = runpy.run_path(str(scripts / 'benchmark-ordinary-processes.py'))
storage = runpy.run_path(str(scripts / 'collect-python-sqlite-controls.py'))
replay = runpy.run_path(str(scripts / 'benchmark-python-sqlite-fresh-run.py'))
ops = runpy.run_path(str(scripts / 'benchmark_python_sqlite_status.py'))
delivery_roles = ('client_local_read_evidence', 'delivery_attempt', 'delivery_record_head', 'result_read_grant_usage')


def outcome_chain(error):
    result, seen, pending = [], set(), [error]
    while pending:
        cause = pending.pop()
        if cause is None or id(cause) in seen:
            continue
        seen.add(id(cause))
        result.append(dict(type=type(cause).__name__, operation=getattr(cause, 'operation', None),
                           code=getattr(cause, 'code', None)))
        assert len(result) <= 12
        pending.extend((cause.__context__, cause.__cause__, getattr(cause, 'original_error', None)))
    return result


def read_delivery_counts(connection):
    result = {}
    for role in delivery_roles:
        lo = ops['namespace_prefix'](role)
        hi = lo[:-1] + ';'
        result[role] = connection.execute(
            'SELECT count(*) FROM core_bytes WHERE key >= ? AND key < ?', (lo, hi)).fetchone()[0]
    return result


def child(work, policy, phase):
    from actql import Client, ClientError

    path = work / 'project/state'
    case = json.loads((work / 'case.json').read_bytes())
    if Path.cwd() != work / 'project' or (work / 'program.json').exists():
        raise ValueError('Expected the private source-free Result policy fixture')
    source_opens = []
    source_name = case['source_file']
    def no_work_audit(event, args):
        if event == 'socket.connect':
            raise AssertionError('Source-free SQL unexpectedly connected to a provider')
        if event == 'open' and isinstance(args[0], (str, bytes, os.PathLike)):
            if Path(os.fsdecode(args[0])).name == source_name:
                source_opens.append(event)
    sys.addaudithook(no_work_audit)
    if phase == 'bootstrap':
        with Client.connect(mode='local', model_deployment=work / 'deployment') as client:
            _, connection, database = storage['ordinary_storage'](client, path)
            host = client._client._local_host
            account = (path/'source/account.json').read_bytes()
            assert account == (work/'deployment/account.json').read_bytes()
            roles = ('client_submitted_intents', 'client_runs', *delivery_roles)
            original_rows = benchmark['selected_run_rows'](connection, roles, 1)
            assert not any(original_rows.values())
        storage['require_closed_connection'](connection)
        assert host._core._closed and not host._core._loans and not source_opens
        print(json.dumps(dict(pid=os.getpid(), phase=phase, policy=policy, firstClose=True,
                              accountSha256=sha(account), zeroInitialRunAndDelivery=True, storeSha256=sha(database.read_bytes()))))
        return
    if phase == 'status':
        status_child(work, path, policy, source_opens)
        return
    try:
        with Client.open(state_dir=path) as client:
            if phase == 'warm':
                execution = client.start_source(query, format='sql', read_only=True,
                                                submission_ref=client.new_submission())
                state = execution.wait(until='terminal')
            else:
                previous = json.loads((work / 'run.json').read_bytes())
                execution = client.attach(previous['ref'])
                state = execution.status()
            ref = dict(execution.ref)
            assert state.status == 'succeeded'
            assert state.result_availability[result_name]['state'] == 'available'
            if phase == 'cold':
                assert ref == previous['ref'] and state.revision == previous['revision']
            _, connection, database = storage['ordinary_storage'](client, path)
            host = client._client._local_host
            account_file = work/'deployment/account.json'
            assert (path/'source/account.json').read_bytes() == account_file.read_bytes()
            before = replay['durable_state_digest'](connection)
            before_counts = read_delivery_counts(connection)
            changes = connection.total_changes
            try:
                rows = execution.result(result_name).all()
            except ClientError as error:
                assert policy == 'deny'
                selected = dict(code=error.code, chain=outcome_chain(error),
                                rowsYielded=getattr(error, 'rows_yielded', None))
            else:
                assert policy == 'allow' and rows == expected_rows
                selected = dict(rowsSha256=sha(model.wire(rows)), rows=len(rows))
            after = replay['durable_state_digest'](connection)
            after_counts = read_delivery_counts(connection)
            written = connection.total_changes - changes
            assert not connection.in_transaction
            if policy == 'deny':
                assert after == before and written == 0 and after_counts == before_counts
                assert selected['code'] == 'ClientTransportUnknown' and selected['rowsYielded'] in (None, 0)
                assert {'type': 'LocalCoreError', 'operation': 'produce_submission_lookup', 'code': -32} in selected['chain']
            else:
                assert after != before and written == 10 and all(after_counts[k] == before_counts[k] + 1
                                                               for k in delivery_roles)
            db = sha(database.read_bytes())
        storage['require_closed_connection'](connection)
        assert host._core._closed and not host._core._loans and not source_opens
    except Exception as error:
        print(json.dumps({'phase':phase,'policy':policy,'chain':outcome_chain(error)}), file=sys.stderr)
        raise
    assert sha(database.read_bytes()) == db
    assert not any(Path(str(database) + suffix).exists() for suffix in ('-wal', '-shm', '-journal'))
    payload = storage['select_payload'](path, database, ref, model.wire(expected_rows), 1)
    raw = payload.read_bytes()
    assert sha(database.read_bytes()) == db
    retained = dict(name=result_name, bytes=len(raw), sha256=sha(raw), inode=payload.stat().st_ino)
    if phase == 'warm':
        model.write_fixture(work / 'run.json', model.wire(dict(ref=ref, revision=state.revision)))
    print(json.dumps(dict(pid=os.getpid(), phase=phase, policy=policy, ref=ref, status=state.status,
                          revision=state.revision, delivery=selected, firstClose=True, writes=written,
                          beforeDurableSha256=before, afterDurableSha256=after,
                          beforeCounts=before_counts, afterCounts=after_counts, closedDatabaseSha256=db,
                          sourceOpens=len(source_opens), sealed=retained)))


def status_child(work, path, policy, source_opens):
    from actql import Client, ClientError
    from actql_sdk._async import AsyncExecution
    from actql_sdk._sync import Execution

    with Client.open(state_dir=path) as client:
        _, connection, database = storage['ordinary_storage'](client, path)
        account = (path/'source/account.json').read_bytes()
        assert account == (work/'deployment/account.json').read_bytes()
        scope = dict(client.new_submission())['epoch']['authorityScopeCid']
        candidate = dict(namespaceId='local', authorityScopeCid=scope, runDefinitionCid=absent_status_definition)
        # Use the real status operation with an unissued candidate in this
        # Host's scope. Both branches start with the same absent definition.
        execution = Execution(client, AsyncExecution(client._client, {'ref': candidate}))
        before = replay['durable_state_digest'](connection)
        changes = connection.total_changes
        try:
            execution.status()
        except ClientError as error:
            observed = outcome_chain(error)
            expected_code = -31 if policy == 'allow' else -32
            assert error.code == 'ClientTransportUnknown'
            assert {'type': 'LocalCoreError', 'operation': 'produce_submission_lookup', 'code': expected_code} in observed
            outcome = dict(code=error.code, chain=observed)
        else:
            raise ValueError('Unissued status reference returned a public Run')
        after = replay['durable_state_digest'](connection)
        writes = connection.total_changes - changes
        assert before == after and writes == 0 and not connection.in_transaction
        roles = ('client_submitted_intents', 'client_runs', *delivery_roles)
        assert not any(benchmark['selected_run_rows'](connection, roles, 1).values())
        host = client._client._local_host
    storage['require_closed_connection'](connection)
    assert host._core._closed and not host._core._loans and not source_opens
    assert not any(Path(str(database) + suffix).exists() for suffix in ('-wal', '-shm', '-journal'))
    print(json.dumps(dict(pid=os.getpid(), phase='status', policy=policy, firstClose=True, ref=candidate,
                          outcome=outcome, writes=writes, sourceOpens=len(source_opens), scopedCandidateAbsent=True,
                          accountSha256=sha(account), beforeDurableSha256=before, afterDurableSha256=after,
                          closedDatabaseSha256=sha(database.read_bytes()))))


def select_account_policy(account, operation, policy):
    entries = account['entries']
    if operation == 'warm-status':
        original, = (entry for entry in entries if entry['entry_id'] == 'control')
        assert original['outcome'] == 'allow' and original['resource'] == {'any_of': ['run']}
        assert original['operation'] == {'any_of': ['cancel', 'publish', 'read', 'submit']}
        if policy == 'deny':
            original['operation']['any_of'].remove('read')
            entries.append({**original, 'entry_id': 'deny-original-run-read',
                            'outcome': 'deny', 'operation': {'any_of': ['read']}})
    else:
        original, = (entry for entry in entries if entry['entry_id'] == 'local-result-original-read')
        assert original['outcome'] == 'allow' and original['resource'] == {'any_of': ['result']}
        assert original['operation'] == {'any_of': ['read']}
        if policy == 'deny':
            entries.append({**original, 'entry_id': 'deny-selected-sql-answer',
                            'outcome': 'deny', 'resource': {'any_of': [f'result/{result_name}']}})
    if policy == 'deny':
        entries.sort(key=lambda entry: entry['entry_id'])


def collect(manifest, cohort, workspace, *, operation='warm-result'):
    if operation not in ('warm-result', 'warm-status'):
        raise ValueError('Unknown SQL Account policy control')
    status = operation == 'warm-status'
    fixture = json.loads(fixture_path.read_bytes())
    profile = json.loads(model.PROFILE_ORIGINAL.read_bytes())['cases'][0]['body']
    value = fixture['csv_source']['request_value']
    reply = model.wire(fixture['reply'])
    kind = 'ordinary-python-status-policy-control/1' if status else 'ordinary-python-result-policy-control/1'
    control = {'request': 'run/read', 'candidateDefinitionCid': absent_status_definition} if status else {
        'query': query, 'resultName': result_name}
    output = dict(kind=kind, source=manifest['source_sha'], platform=manifest['platform'],
                  packageVersion=manifest['package_version'], cohortSha256=cohort, interpreter=sys.executable,
                  fixtureSha256=sha(fixture_path.read_bytes()), workloadSha256=sha(workload_path.read_bytes()),
                  **control, policies={}, formalAcceptance=False)
    with TemporaryDirectory(prefix='protected-result-policy-', dir=workspace) as scratch:
        directory = Path(scratch)
        cert, key = directory/'peer.pem', directory/'peer-key.pem'
        subprocess.run(['/usr/bin/openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
             '-subj','/CN=127.0.0.1','-addext','subjectAltName=IP:127.0.0.1','-keyout',key,'-out',cert],
             check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=30)
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert,key)
        key.unlink()
        for policy in ('allow','deny'):
            selected = json.loads(model.wire(fixture))
            account = selected['deployment']['account.json']
            select_account_policy(account, operation, policy)
            work=directory/policy
            secret=secrets.token_urlsafe(24).encode('ascii')
            with controlled_model_peer(context,lambda body:model.checked_request(body,value), b'Bearer '+secret,reply) as (endpoint,observe):
                model.build_protected_case(work,selected,profile,endpoint,manifest['image_sha256'],secret,cert.read_bytes())
                contents = work/'program.json'
                assert sha(contents.read_bytes()) == json.loads((work/'case.json').read_bytes())['program_sha256']
                contents.unlink()
                before_peer = observe()
                bootstrap = run_child(work, policy, 'bootstrap')
                assert observe()==before_peer and bootstrap['firstClose'] and bootstrap['zeroInitialRunAndDelivery']
                stored_account = sha((work/'deployment/account.json').read_bytes())
                assert bootstrap['accountSha256'] == stored_account
                if status:
                    refused = run_child(work, policy, 'status')
                    assert refused['pid'] != bootstrap['pid'] and refused['accountSha256'] == stored_account
                    assert observe() == before_peer
                    output['policies'][policy] = dict(bootstrap=bootstrap, status=refused, peer=asdict(observe()),
                                                     accountSha256=stored_account)
                    continue
                warm = run_child(work, policy, 'warm')
                peer=observe()
                assert peer==before_peer and (peer.posts,peer.tls,peer.tcp,peer.rejected)==(0,0,0,())
                cold = run_child(work, policy, 'cold')
                assert len({bootstrap['pid'],warm['pid'],cold['pid']})==3 and warm['ref']==cold['ref'] and observe()==peer
                assert warm['sealed']==cold['sealed']
                output['policies'][policy]=dict(bootstrap=bootstrap,warm=warm,cold=cold,peer=asdict(peer),coldPeerUnchanged=True,
                    accountSha256=bootstrap['accountSha256'])
    return output


def run_child(work, policy, phase):
    command = [sys.executable, '-I', '-B', __file__, '--child', str(work), policy, phase]
    with subprocess.Popen(command, cwd=work / 'project', stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True) as process:
        try:
            stdout, stderr = process.communicate(timeout=50)
        except subprocess.TimeoutExpired:
            process.kill()
            process.communicate()
            raise
        if process.returncode:
            print(stderr, file=sys.stderr, end='')
            raise subprocess.CalledProcessError(process.returncode, command)
        observed = json.loads(stdout)
        if (observed['pid'], observed['phase'], observed['policy'], observed['firstClose']) != (
                process.pid, phase, policy, True):
            raise ValueError('Foreign or unclosed Result policy child')
        return {**observed, 'wait': {'pid': process.pid, 'code': 0}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--staging', type=Path, required=True)
    parser.add_argument('--operation', choices=('warm-result', 'warm-status'), default='warm-result')
    args = parser.parse_args()
    paths, pins, verified, _ = verify_installation(args.staging)
    manifest, cohort, _ = verified
    if manifest['package_version'] != '0.0.3':
        raise ValueError('Result policy control requires the exact v0.0.3 installation')
    output = args.staging.parent / 'sqlite-controls' / args.operation / 'policy.json'
    if output.exists() or output.is_symlink():
        raise ValueError('Result policy receipt destination already exists')
    try:
        observed = collect(manifest, cohort, args.staging.parent, operation=args.operation)
    except Exception as primary:
        try:
            check_unchanged(paths, pins, verified)
        except Exception as secondary:
            primary.add_note(f'Installed evidence also changed: {secondary}')
        raise
    check_unchanged(paths, pins, verified)
    with output.open('x', encoding='utf-8') as stream:
        json.dump(observed, stream, indent=2)
        stream.write('\n')


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--child':
        work, policy, phase = sys.argv[2:]
        if policy not in ('allow', 'deny') or phase not in ('bootstrap', 'warm', 'cold', 'status'):
            raise ValueError('Invalid Result policy child selection')
        child(Path(work), policy, phase)
    else:
        main()
