"""Observe explicit Account policy through the installed Status and named Result operations."""
import argparse
from dataclasses import asdict
from hashlib import sha256
import json
import os
from pathlib import Path
import runpy
import secrets
import sqlite3
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory

scripts = Path(__file__).resolve().parent
sys.path.insert(0, str(scripts))
import python_model_installed_case as model
from python_model_loopback_peer import controlled_model_peer

fixture_path = model.FIXTURES / 'python-portable-model-source-case.json'
workload_path = model.FIXTURES / 'python-ordinary-operation-cases.json'
workload = json.loads(workload_path.read_bytes())
query = workload['seed']['text']
result_name = workload['resultName']
expected_rows = workload['seed']['expected']
absent_status_definition = 'sha256:' + sha256(b'unissued-status-control').hexdigest()
benchmark = runpy.run_path(str(scripts / 'benchmark-ordinary-processes.py'))
sha = benchmark['digest']
delivery_roles = ('client_local_read_evidence','delivery_attempt','delivery_record_head','result_read_grant_usage')
run_roles = benchmark['COLD_JOURNAL_RUN_ROLES']


def policy_state(connections):
    hashes = {}
    counts = {}
    for role, connection in zip(('journal','publication'),connections,strict=True):
        rows = connection.execute(
            'SELECT namespace,record_key,revision,length(body),'
            'CASE WHEN length(body) <= 131072 THEN body END FROM main.actql_records '
            'ORDER BY namespace,record_key LIMIT 513').fetchall()
        if len(rows) > 512 or any(size is None or type(body) is not bytes for _,_,_,size,body in rows):
            raise ValueError('Policy fixture SQLite inventory exceeds its bounded scope')
        hashes[role] = sha(model.wire([(ns,key,rev,size,sha(body)) for ns,key,rev,size,body in rows]))
        owned = run_roles if role == 'journal' else delivery_roles
        foreign = delivery_roles if role == 'journal' else run_roles
        if any(ns in foreign for ns,_,_,_,_ in rows):
            raise ValueError('Policy fixture observed original rows in the wrong physical Store')
        counts[role] = {name:sum(ns == name for ns,_,_,_,_ in rows) for name in owned}
    return dict(hashes=hashes, counts=counts)


def pair_paths(root):
    physical = benchmark['current_sqlite_format']()
    return (root / physical['STATE_DIRECTORY'] / physical['JOURNAL_DATABASE_FILE'],
            root / physical['PUBLICATION_RESULTS_DIRECTORY'] / physical['PUBLICATION_DATABASE_FILE'])


def held_pair(client, root):
    host = client._client._local_host
    installation = host._installation
    stores = (installation._store, installation._publication_store)
    connections = tuple(store._connection for store in stores)
    paths = pair_paths(root)
    for store, connection, path in zip(stores,connections,paths,strict=True):
        actual = [Path(value) for _,schema,value in connection.execute('PRAGMA database_list') if schema == 'main']
        metadata = path.lstat()
        if actual != [path] or store._observe_generation() != (metadata.st_dev,metadata.st_ino):
            raise ValueError('Policy selected a foreign live SQLite file')
    return host, connections


def closed_pair(root, host, connections, expected, ref=None):
    assert host._core._closed and not host._core._loans
    for connection in connections:
        try:
            connection.execute('SELECT 1')
        except sqlite3.ProgrammingError:
            pass
        else:
            raise ValueError('Policy first close left an original SQLite connection open')
    with benchmark['closed_canonical_store_pair'](root) as pair:
        identities, databases = zip(*pair,strict=True)
        assert policy_state(databases) == expected
        stores = [dict(**identity, fileSha256=sha(path.read_bytes()), durableSha256=expected['hashes'][role])
            for role,identity,path in zip(('journal','publication'),identities,pair_paths(root),strict=True)]
        result = {'journal':stores[0], 'publication':stores[1]}
        sealed = None
        if ref is not None:
            journal = benchmark['ClosedRunRows'](databases[0],require_current=True)
            publication = benchmark['ClosedRunRows'](databases[1],require_current=True,publication=True)
            rows = benchmark['selected_run_rows'](journal,run_roles,1)
            _,bindings = benchmark['cold_run_inventory_lineage'](rows,benchmark['checked_run_references']([ref]))
            sealed,_,_,_ = benchmark['retained_paired_result'](
                root,publication,identities[1],ref,bindings[ref['runDefinitionCid']][0],expected_rows,result_name)
        return result,sealed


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


def child(work, policy, phase):
    from actql import Client, ClientError
    from actql_sdk._async import AsyncExecution
    from actql_sdk._sync import Execution

    root = (work / 'project/state').resolve()
    case = json.loads((work / 'case.json').read_bytes())
    if Path.cwd() != work / 'project' or (work / 'program.json').exists():
        raise ValueError('Expected the private source-free SQL policy fixture')
    source_opens = []
    def no_work(event, args):
        if event == 'socket.connect':
            raise AssertionError('Source-free SQL unexpectedly connected to a provider')
        if event == 'open' and isinstance(args[0],(str,bytes,os.PathLike)):
            if Path(os.fsdecode(args[0])).name == case['source_file']:
                source_opens.append(event)
    sys.addaudithook(no_work)
    ref = None
    report = {}
    written = [0,0]
    connection = (Client.connect(mode='local',installation=root,model_deployment=work/'deployment')
                  if phase == 'bootstrap' else Client.open(state_dir=root))
    with connection as client:
        host, connections = held_pair(client,root)
        account = (root/'source/account.json').read_bytes()
        assert account == (work/'deployment/account.json').read_bytes()
        if phase == 'bootstrap':
            before = after = policy_state(connections)
            assert not any(value for group in after['counts'].values() for value in group.values())
            report['zeroInitialRunAndDelivery'] = True
        elif phase == 'status':
            scope = dict(client.new_submission())['epoch']['authorityScopeCid']
            candidate = dict(namespaceId='local',authorityScopeCid=scope,runDefinitionCid=absent_status_definition)
            execution = Execution(client,AsyncExecution(client._client,{'ref':candidate}))
            before = policy_state(connections)
            changes = tuple(db.total_changes for db in connections)
            try:
                execution.status()
            except ClientError as error:
                expected_code = -31 if policy == 'allow' else -32
                chain = outcome_chain(error)
                assert error.code == 'ClientTransportUnknown'
                assert {'type':'LocalCoreError','operation':'produce_submission_lookup','code':expected_code} in chain
                report.update(ref=candidate,outcome=dict(code=error.code,chain=chain),scopedCandidateAbsent=True)
            else:
                raise ValueError('Unissued status reference returned a public Run')
            after = policy_state(connections)
            assert before == after and changes == tuple(db.total_changes for db in connections)
            assert not any(value for group in after['counts'].values() for value in group.values())
            report['writes'] = 0
        else:
            if phase == 'warm':
                execution = client.start_source(query,format='sql',read_only=True,submission_ref=client.new_submission())
                state = execution.wait(until='terminal')
            else:
                previous = json.loads((work/'run.json').read_bytes())
                execution = client.attach(previous['ref'])
                state = execution.status()
                assert dict(execution.ref) == previous['ref'] and state.revision == previous['revision']
            ref = dict(execution.ref)
            assert state.status == 'succeeded' and state.result_availability[result_name]['state'] == 'available'
            before = policy_state(connections)
            changes = tuple(db.total_changes for db in connections)
            try:
                rows = execution.result(result_name).all()
            except ClientError as error:
                selected = dict(code=error.code,chain=outcome_chain(error),rowsYielded=getattr(error,'rows_yielded',None))
                assert policy == 'deny' and selected['code'] == 'ClientTransportUnknown' and selected['rowsYielded'] in (None,0)
                assert {'type':'LocalCoreError','operation':'begin_saved_result','code':-32} in selected['chain']
            else:
                assert policy == 'allow' and rows == expected_rows
                selected = dict(rowsSha256=sha(model.wire(rows)),rows=len(rows))
            after = policy_state(connections)
            written = [db.total_changes - count for db,count in zip(connections,changes,strict=True)]
            previous_count = 1 if policy == 'allow' and phase == 'cold' else 0
            next_count = previous_count + (1 if policy == 'allow' else 0)
            assert before['counts']['publication'] == dict.fromkeys(delivery_roles,previous_count)
            assert after['counts']['publication'] == dict.fromkeys(delivery_roles,next_count)
            assert (written == [0,0] and before == after) if policy == 'deny' else (sum(written) == 10 and before != after)
            report.update(ref=ref,status=state.status,revision=state.revision,delivery=selected,writes=sum(written),
                          beforeCounts=before['counts']['publication'],afterCounts=after['counts']['publication'])
            if phase == 'warm':
                model.write_fixture(work/'run.json',model.wire(dict(ref=ref,revision=state.revision)))
        assert not any(db.in_transaction for db in connections)
    assert not source_opens
    stores,sealed = closed_pair(root,host,connections,after,ref)
    if sealed is not None:
        report['sealed'] = sealed
    report.update(pid=os.getpid(),phase=phase,policy=policy,firstClose=True,sourceOpens=len(source_opens),
                  accountSha256=sha(account),closedStores=stores,beforeStoreDurableSha256=before['hashes'],
                  writesByStore=dict(zip(('journal','publication'),written,strict=True)),
                  beforeDurableSha256=sha(model.wire(before['hashes'])),afterDurableSha256=sha(model.wire(after['hashes'])))
    if phase == 'bootstrap':
        report['storeSha256'] = sha(model.wire(stores))
    else:
        report['closedDatabaseSha256'] = sha(model.wire(stores))
    print(json.dumps(report))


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
    kind = 'ordinary-python-status-policy-control/2' if status else 'ordinary-python-result-policy-control/2'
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
    parser.add_argument('--manifest',required=True,type=Path)
    parser.add_argument('--consumer',required=True,type=Path)
    parser.add_argument('--source',required=True)
    parser.add_argument('--cohort-sha256',required=True)
    parser.add_argument('--operation',choices=('warm-status','warm-result'),required=True)
    parser.add_argument('--output',required=True,type=Path)
    args = parser.parse_args()
    verified = benchmark['verify_packages']('python',args.manifest,args.consumer,args.source)
    manifest,cohort,_ = verified
    if manifest['package_version'] != '0.0.3' or cohort != args.cohort_sha256:
        raise ValueError('Policy control requires the original v0.0.3 ordinary install')
    benchmark['python_measurement_runtime'](manifest,verified[2],args.consumer)
    if os.path.lexists(args.output):
        raise ValueError('Policy receipt destination already exists')
    workspace = args.output.parent.parent
    def unchanged():
        if benchmark['verify_packages']('python',args.manifest,args.consumer,args.source) != verified:
            raise ValueError('Installed policy control files changed')

    try:
        observed = collect(manifest,cohort,workspace,operation=args.operation)
    except Exception as primary:
        try:
            unchanged()
        except Exception as secondary:
            primary.add_note(str(secondary))
        raise
    unchanged()
    args.output.parent.mkdir(mode=0o700,exist_ok=True)
    with args.output.open('x',encoding='utf-8') as stream:
        json.dump(observed,stream,indent=2)
        stream.write('\n')


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--child':
        work,policy,phase = sys.argv[2:]
        if policy not in ('allow','deny') or phase not in ('bootstrap','warm','cold','status'):
            raise ValueError('Invalid policy child selection')
        child(Path(work),policy,phase)
    else:
        main()
