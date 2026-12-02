"""Exercise File and signed Mock against one already accepted, unchanged wheel installation."""
import argparse
import base64
from hashlib import file_digest
import json
import os
from pathlib import Path
from platform import machine
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
PHASES = {'file': ROOT/'file/file_phase.py', 'mock': ROOT/'signed-mock/ordinary_phase.py'}
SIGNER = ROOT/'fixture_signer.py'
FACADES = ('sync', 'async')
DISTRIBUTIONS = {'actql', 'actql-sdk', 'actql-local-runtime'}
TARGETS = {('linux', 'x86_64'): 'linux-x64', ('darwin', 'arm64'): 'darwin-arm64'}
IDENTITY_FIELDS = ('source_sha', 'module_sha256', 'image_sha256', 'artifact_sha256', 'package_version')


def digest(path):
    with path.open('rb') as stream:
        return file_digest(stream, 'sha256').hexdigest()


def read(path):
    return json.loads(path.read_bytes())


def write(path, data):
    with path.open('x') as stream:
        json.dump(data, stream, indent=2)
        stream.write('\n')


def outside(first, second):
    return not first.is_relative_to(second) and not second.is_relative_to(first)


def select_destinations(receipts, private_state, producer):
    # Closed Stores remain available for readback without publishing fixture keys.
    roots = tuple(path.resolve() for path in (receipts, private_state))
    if not outside(*roots):
        raise ValueError('Select disjoint receipt and private state directories')
    for requested, path in zip((receipts, private_state), roots):
        if requested.is_symlink() or path.exists():
            raise ValueError('Select fresh receipt and private state directories')
        if not outside(path, producer) or not outside(path, ROOT):
            raise ValueError('Receipt and private state directories must be independent of originals')
    return roots


def accepted_installation(producer, source, expected_platform):
    native_platform = TARGETS.get((sys.platform, machine()))
    if expected_platform != native_platform:
        raise ValueError('The normal wheel must be exercised on its original platform')
    paths = {'acceptance': producer/'acceptance.json', 'cohort': producer/'cohort/cohort.json',
             'pipReport': producer/'pip-report.json', 'venv': producer/'consumer/pyvenv.cfg'}
    accepted, cohort, pip = (read(paths[key]) for key in ('acceptance', 'cohort', 'pipReport'))
    assert re.fullmatch(r'[a-f0-9]{40}', source)
    assert accepted['source_sha'] == cohort['source_sha'] == source
    assert accepted['platform'] == cohort['platform'] == expected_platform
    assert accepted['package_version'] == cohort['package_version']
    assert accepted['cohort_sha256'] == digest(paths['cohort'])
    assert accepted['normal_wheel_install'] is True and accepted['public_local_accepted'] is True
    assert paths['venv'].is_file()
    interpreter = producer/'consumer/bin/python'
    assert interpreter.is_file()
    selected = {item['metadata']['name'].lower().replace('_', '-'): item for item in pip['install']}
    assert len(cohort['wheels']) == 3 and {w['distribution'] for w in cohort['wheels']} == DISTRIBUTIONS
    for wheel in cohort['wheels']:
        name, filename = wheel['distribution'], wheel['file']
        assert filename == Path(filename).name and filename.endswith('.whl')
        path = producer/'cohort/wheels'/filename
        paths[name] = path
        assert path.is_file() and not path.is_symlink()
        assert path.stat().st_size == wheel['bytes'] and digest(path) == wheel['sha256']
        resolved = selected[name]
        assert resolved['is_direct'] is True
        assert resolved['metadata']['version'] == cohort['package_version']
        assert resolved['download_info']['url'] == path.resolve(strict=True).as_uri()
        assert resolved['download_info']['archive_info']['hashes']['sha256'] == wheel['sha256']
    proof = {'source':source,'platform':expected_platform,'packageVersion':cohort['package_version'],
             'coreAbi':cohort['core_abi'],'originalProducer':str(producer),
             'installedInterpreter':str(interpreter),
             'originalInputsSha256':{name:digest(path) for name,path in paths.items()}}
    return proof, {name:cohort[name] for name in IDENTITY_FIELDS}


def verify_fixtures():
    file_fixture = ROOT/'file/fixture'
    mock_fixture = ROOT/'signed-mock'
    file_index = read(file_fixture/'fixture-index.json')
    mock_index = read(mock_fixture/'fixture-index.json')
    file_inputs = set(file_index['retainedProjectFiles']) | {'two-results.aql'}
    mock_inputs = {Path(item['path']).relative_to('project').as_posix()
                   for item in (*mock_index['retainedProjectFiles'],mock_index['program'])}
    for fixture, selected in ((file_fixture,file_inputs),(mock_fixture,mock_inputs)):
        project = fixture/'project'
        assert not project.is_symlink()
        paths = list(project.rglob('*'))
        assert not any(path.is_symlink() for path in paths)
        assert len(selected)==6
        assert {path.relative_to(project).as_posix() for path in paths if path.is_file()}==selected
    return {name:json.loads(subprocess.check_output(
        [sys.executable,'-I','-B',path,'--verify-fixture'], timeout=20))
        for name,path in PHASES.items()}


def command(openssl, expected, args, env):
    if digest(openssl) != expected:
        raise ValueError('The selected OpenSSL tool changed')
    return subprocess.check_output([openssl,*args],env=env,stdin=subprocess.DEVNULL,timeout=10)


def prepare_mock(project, reviewer_keys, openssl, expected_openssl, env):
    shutil.copytree(ROOT/'signed-mock/project', project)
    install = project/'.actql'
    source, state = install/'source', install/'state'
    source.mkdir(parents=True,mode=0o700)
    state.mkdir(mode=0o700)
    key = state/'effect-host.key'
    command(openssl,expected_openssl,['genpkey','-algorithm','ED25519','-out',key],env)
    assert key.stat().st_mode & 0o777 == 0o600
    public = command(openssl,expected_openssl,['pkey','-in',key,'-pubout'],env).decode('ascii')
    assert public.startswith('-----BEGIN PUBLIC KEY-----\n') and public.endswith('-----END PUBLIC KEY-----\n')
    reviewer = reviewer_keys['admitted']
    reviewer_raw = base64.b64decode(reviewer['publicKey'],validate=True)
    assert len(reviewer_raw)==32
    spki = base64.b64encode(bytes.fromhex('302a300506032b6570032100')+reviewer_raw).decode('ascii')
    reviewer_pem = f'-----BEGIN PUBLIC KEY-----\n{spki}\n-----END PUBLIC KEY-----\n'
    def role(name, **fields):
        return {'version':'actql-config/0.1','native':{name:{
            'enabled':True,'principal':'local-cli','connection':'local',**fields}}}
    configs = {
        'host.json':{'version':'actql-host/0.1'},
        'effect-reviewer.json':role('effect_reviewer',key_id=reviewer['keyId'],
                                    reviewer_id=reviewer['reviewerId'],public_key_pem=reviewer_pem),
        'effect-host-attestation.json':role('signing_key',purpose='host_attestation',
            resource='key/initial-host-attestation',key_id='python-local-fixture-host',
            public_key_pem=public,private_key_file='effect-host.key',checkpoint_kinds=['effect_set']),
    }
    for name,data in configs.items():
        with (source/name).open('x') as stream:
            json.dump(data,stream,sort_keys=True,separators=(',',':'),allow_nan=False)
    return {name:digest(source/name) for name in configs}


def run_phase(kind, phase, facade, branch, project, work, prior, installation, signer, env, pids):
    producer = Path(installation['originalProducer'])
    work.mkdir(mode=0o700)
    receipt = work/'receipt.json'
    args = [installation['installedInterpreter'],'-I','-B',PHASES[kind],
            '--project',project,'--cohort',producer/'cohort','--pip-report',producer/'pip-report.json',
            '--source',installation['source'],'--receipt',receipt,
            '--facade',facade,'--phase',phase]
    if prior is not None:
        args.extend(('--prior',prior))
    if branch is not None:
        args.extend(('--branch',branch))
    if kind == 'mock' and phase == 'decide':
        args.extend(('--reviewer',signer))
    with (work/'stdout.log').open('xb') as out, (work/'stderr.log').open('xb') as err:
        with subprocess.Popen(args,cwd=project.parent,env=env,stdin=subprocess.DEVNULL,stdout=out,stderr=err) as process:
            timed_out = False
            try:
                process.wait(timeout=180)
            except subprocess.TimeoutExpired:
                timed_out = True
                process.kill()
                process.wait(timeout=10)
        write(work/'process.json',{'pid':process.pid,'exitCode':process.returncode,'timedOut':timed_out})
        if process.returncode != 0 or timed_out:
            raise RuntimeError(f'{kind} {facade} {branch or ""} {phase} failed. See {work}')
    observed = read(receipt)
    assert observed['success'] is True and observed['firstClose'] is True
    assert observed['pid'] == process.pid and observed['pid'] not in pids
    assert observed['facade'] == facade and observed['phase'] == phase and observed.get('branch') == branch
    assert observed['physical']['networkAttempts'] == []
    pids.add(process.pid)
    return receipt,observed


def verify_pair(initial,saved,names):
    assert initial['run']==saved['run'] and initial['status']['run_id']==saved['status']['run_id']
    assert initial['status']['status']==saved['status']['status']=='succeeded'
    assert list(initial['results'])==list(saved['results'])==list(names)
    assert initial['publication']==saved['publication']
    results = {}
    for name in names:
        before, after = initial['results'][name], saved['results'][name]
        assert before['rows']==after['rows']
        publication = initial['publication']['results'][name]
        terminals = (before['delivery'], after['delivery'])
        attempts = [item['attempt']['attempt_id'] for item in terminals]
        assert len(set(attempts))==2
        deliveries = []
        for item in terminals:
            released = item['hostReleaseReceipt']
            assert item['record']['state']=='succeeded' and item['kind']=='found'
            assert released['result_name']==name
            assert released['run_definition_cid']==initial['run']['runDefinitionCid']
            assert released['result_artifact_cid']==publication['artifactCid']
            deliveries.append((released['delivered_byte_count'],released['delivered_sha256']))
        assert deliveries[0]==deliveries[1]
        size, sha = deliveries[0]
        results[name] = {'artifactCid':publication['artifactCid'],'schemaCid':publication['schemaCid'],
                         'columns':publication['columns'],'deliveryBytes':size,'deliverySha256':sha,
                         'attempts':attempts}
    assert len({row['artifactCid'] for row in results.values()})==len(names)
    return results


def run_matrix(installation, identity, destination, private_state, openssl, expected_openssl):
    os.umask(0o077)
    destination.mkdir(mode=0o700)
    private_state.mkdir(mode=0o700)
    home, tmp = private_state/'home', private_state/'tmp'
    home.mkdir(mode=0o700)
    tmp.mkdir(mode=0o700)
    env = {'PATH':str(Path(installation['installedInterpreter']).parent),'HOME':str(home),
           'TMPDIR':str(tmp),'LANG':'C.UTF-8','PYTHONNOUSERSITE':'1','PIP_CONFIG_FILE':os.devnull}
    selected_signer = json.loads(subprocess.check_output(
        [sys.executable,'-I','-B',SIGNER,private_state/'reviewer',openssl,expected_openssl],
        env=env,stdin=subprocess.DEVNULL,timeout=30))
    signer,keys = (Path(selected_signer[key]) for key in ('supplier','reviewKeys'))
    assert signer.parent==keys.parent==private_state/'reviewer' and digest(SIGNER)==digest(signer)
    assert digest(keys)==selected_signer['reviewKeysSha256']
    review_keys = read(keys)
    assert set(review_keys)=={'admitted','unregistered'}
    assert review_keys['admitted']['keyId'] != review_keys['unregistered']['keyId']
    assert review_keys['admitted']['reviewerId'] == review_keys['unregistered']['reviewerId']
    assert review_keys['admitted']['publicKey'] != review_keys['unregistered']['publicKey']

    def phases_for(kind, facade, branch, phases, case, pids):
        project = private_state/case.relative_to(destination)/'project'
        project.parent.mkdir(parents=True,mode=0o700)
        case.mkdir(parents=True,mode=0o700)
        inputs = None if kind == 'file' else prepare_mock(project,review_keys,openssl,expected_openssl,env)
        relatives, observed = {}, {}
        prior = None
        for phase in phases:
            receipt,current = run_phase(kind,phase,facade,branch,project,case/phase,prior,
                                        installation,signer,env,pids)
            prior = receipt
            relatives[phase] = {'pid':current['pid'],'receipt':receipt.relative_to(destination).as_posix(),
                                'sha256':digest(receipt)}
            observed[phase] = current
        return relatives,observed,inputs

    pids, file_cases, mock_cases, original_runs = set(), {}, {}, set()
    for facade in FACADES:
        phase_records, file, _ = phases_for(
            'file',facade,None,('initial','saved'),destination/'file'/facade,pids)
        initial,saved = (file[k] for k in ('initial','saved'))
        assert all(x['installed']==identity and x['descriptorsAfterFirstClose']==[] for x in file.values())
        assert [initial['submissions'],saved['submissions']]==[1,0]
        assert [len(initial['physical']['sourceOpenAttempts']),len(saved['physical']['sourceOpenAttempts'])]==[1,0]
        assert all(x['physical']['sourceWriteAttempts']==x['physical']['replacementPredecessors']==[] for x in file.values())
        assert initial['run']==saved['run'] and initial['submission']==saved['submission']
        assert initial['closed']==saved['closed'] and initial['after']==saved['after']
        delivered = verify_pair(initial['named'],saved['named'],('original','selected'))
        original_runs.add(initial['run']['runDefinitionCid'])
        file_cases[facade] = {'run':initial['run'],'phases':phase_records,'results':delivered}

        for branch in ('approve','reject','foreign'):
            case = facade+'-'+branch
            selected = ('capture','decide') if branch=='foreign' else ('capture','decide','saved')
            phase_records, mock, configs = phases_for(
                'mock',facade,branch,selected,destination/'mock'/case,pids)
            capture,decision = mock['capture'],mock['decide']
            assert all({k:x['cohort'][k] for k in identity}==identity for x in mock.values())
            assert all(x['capture']==capture['capture'] and x['remainingProjectDescriptors']==[] for x in mock.values())
            assert decision['priorReceiptSha256']==phase_records['capture']['sha256']
            assert len(capture['physical']['sourceOpenAttempts'])==1
            assert capture['physical']['hostKeyOpenAttempts']==capture['physical']['replacementPredecessors']==[]
            result, = decision['decision']['results']
            assert result['checkpointCid']==capture['capture']['checkpoint']['checkpointCid']
            expected_writes = 3 if branch=='approve' else 0
            assert len(decision['physical']['replacementPredecessors'])==expected_writes
            assert decision['closedEffectRun']['applied']==expected_writes
            delivered = {}
            if branch=='foreign':
                assert result['status']=='invalid' and result['reason']=='AnswerPrincipalMismatch'
                assert capture['closedEffectRun']==decision['closedEffectRun']
                assert decision['physical']['sourceOpenAttempts']==decision['physical']['hostKeyOpenAttempts']==[]
            else:
                assert result['status']=='committed'
                assert result['decision']=={'approve':'approved','reject':'rejected'}[branch]
                cold = mock['saved']
                assert cold['priorReceiptSha256']==phase_records['decide']['sha256']
                assert decision['closedEffectRun']==cold['closedEffectRun'] and decision['after']==cold['after']
                assert cold['physical']['sourceOpenAttempts']==cold['physical']['hostKeyOpenAttempts']==[]
                assert cold['physical']['replacementPredecessors']==[]
                if branch=='approve':
                    delivered = verify_pair(decision['named'],cold['named'],('updates','verification'))
                else:
                    assert 'named' not in decision and 'named' not in cold
            original = capture['capture']['run']
            original_runs.add(original['runDefinitionCid'])
            mock_cases[case] = {'run':original,'checkpointCid':result['checkpointCid'],
                                'applied':expected_writes,'configurationSha256':configs,'phases':phase_records,
                                'results':delivered}
    assert len(pids)==20 and len(original_runs)==8
    return {'file':file_cases,'signedMock':mock_cases,'firstCloses':len(pids),
            'testReviewerPublicManifestSha256':digest(keys)}


def main():
    if not __debug__:
        raise ValueError('The ordinary acceptance verifier requires enabled assertions')
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--verify-fixtures',action='store_true')
    mode.add_argument('--preflight',action='store_true')
    parser.add_argument('--producer',type=Path)
    parser.add_argument('--source')
    parser.add_argument('--platform',choices=tuple(TARGETS.values()))
    parser.add_argument('--destination',type=Path,help='Fresh receipt directory')
    parser.add_argument('--private-state',type=Path,help='Separate private directory for fixture keys and exact closed Stores')
    parser.add_argument('--openssl',type=Path)
    parser.add_argument('--openssl-sha256')
    args = parser.parse_args()
    if args.verify_fixtures:
        print(json.dumps(verify_fixtures(),indent=2))
        return
    if not all((args.producer,args.source,args.platform)):
        parser.error('Select the original producer, source and platform')
    producer = args.producer.resolve(strict=True)
    installation,identity = accepted_installation(producer,args.source,args.platform)
    if args.preflight:
        print(json.dumps({'installation':installation,'fixtures':verify_fixtures()},indent=2))
        return
    if not all((args.destination,args.private_state,args.openssl,args.openssl_sha256)):
        parser.error('Select a fresh receipt directory, separate private state and the pinned test signing tool')
    destination, private_state = select_destinations(args.destination,args.private_state,producer)
    openssl = args.openssl.resolve(strict=True)
    if not openssl.is_file() or digest(openssl)!=args.openssl_sha256:
        raise ValueError('Wrong test signing tool')
    fixtures = verify_fixtures()
    result = run_matrix(installation,identity,destination,private_state,openssl,args.openssl_sha256)
    final,_ = accepted_installation(producer,args.source,args.platform)
    assert final==installation
    write(destination/'readback.json',{'installation':installation,'fixtureOriginals':fixtures,
                                       'opensslSha256':args.openssl_sha256,**result})


if __name__ == '__main__':
    main()
