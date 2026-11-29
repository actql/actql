"""Verify the original installed File and signed Mock receipts and replay the retained evidence."""

import argparse
from hashlib import file_digest, sha256
import json
from pathlib import Path, PurePosixPath
import re
from stat import S_IFLNK, S_IFMT, S_ISDIR, S_ISREG
from urllib.parse import unquote, urlsplit
from zipfile import ZipFile


FIXTURES = Path(__file__).resolve().parent / 'fixtures/python-file-mock-acceptance'
ABI = json.loads((FIXTURES.parents[2] / 'spec/contracts/core-wasm-abi.generated.json').read_bytes())['abi_version']
FILE_INDEX = '818d003cc33e6514cb63f1e670f367fbeaa3aca4836c1b0a911d580fca0957e3'
FACADES = ('sync', 'async')
DECISIONS = {'approve': 'approved', 'reject': 'rejected', 'foreign': None}
DISTRIBUTIONS = {'actql', 'actql-sdk', 'actql-local-runtime'}
IDENTITY = ('source_sha', 'module_sha256', 'image_sha256', 'artifact_sha256', 'package_version')
EFFECT_ROWS = ('client_effect_response_meta', 'client_effect_response_bytes', 'client_effect_row_receipt')
DATA = 'mock/data.json'


def digest(raw):
    return sha256(raw).hexdigest()


def digest_file(path):
    with path.open('rb') as stream:
        return file_digest(stream, 'sha256').hexdigest()


def oracle(name, expected):
    body = (FIXTURES / name).read_bytes()
    assert digest(body) == expected
    return json.loads(body)


FILE = oracle('file/fixture/oracle.json', '2ac1e3981e0da106a98218cac62b12d846e09faf81a57c49b5ddc5ccbc2ebeea')
MOCK = oracle('signed-mock/oracle.json', '56d37d08924ec7f3a265e3021c8b6cc445738d64f57b7e6b8fc6850a82945c4e')
DELIVERY = oracle('signed-mock/original-two-effect-results-ordered-jsonl-oracle.json',
                  '9659c6b56e39583663beef93554b81c6b29eb09f8cede9b00188892c54662b18')
MOCK_PHYSICAL = oracle('signed-mock/physical-writes-oracle.json',
                       'd932a7ac464cfc0acf7772224970d8ac61665624a18536f0a0ba5b37c71cde89')


def read_bytes(zipped, name, limit=2 * 1024 * 1024):
    member = zipped.getinfo(name)
    assert 0 < member.file_size <= limit, name
    return zipped.read(member)


def inspect_original(read, wheel_digest, source, platform, version, attachment):
    roles = {'acceptance': 'acceptance.json', 'cohort': 'cohort/cohort.json', 'pipReport': 'pip-report.json'}
    originals = {name: read(path) for name, path in roles.items()}
    acceptance, cohort, pip = (json.loads(originals[k]) for k in roles)
    assert acceptance['source_sha'] == cohort['source_sha'] == attachment['source'] == source
    assert acceptance['platform'] == cohort['platform'] == attachment['platform'] == platform
    assert acceptance['normal_wheel_install'] is True and acceptance['public_local_accepted'] is True
    assert acceptance['cohort_sha256'] == digest(originals['cohort'])
    assert cohort['core_abi'] == attachment['coreAbi'] == ABI
    assert acceptance['package_version'] == cohort['package_version'] == attachment['packageVersion'] == version
    producer = PurePosixPath(attachment['originalProducer'])
    assert producer.is_absolute() and '..' not in producer.parts
    assert PurePosixPath(attachment['installedInterpreter']) == producer / 'consumer/bin/python'
    binding = attachment['originalInputsSha256']
    assert set(binding) == set(roles) | DISTRIBUTIONS | {'venv'}
    assert all(re.fullmatch(r'[a-f0-9]{64}', value) for value in binding.values())
    assert all(binding[name] == digest(raw) for name, raw in originals.items())
    selected = {item['metadata']['name'].lower().replace('_', '-'): item for item in pip['install']}
    assert len(selected) == len(pip['install'])
    assert len(cohort['wheels']) == 3 and {w['distribution'] for w in cohort['wheels']} == DISTRIBUTIONS
    for wheel in cohort['wheels']:
        name, filename = wheel['distribution'], wheel['file']
        assert PurePosixPath(filename).name == filename and filename.endswith('.whl')
        assert 0 < wheel['bytes'] <= 128 * 1024 * 1024
        if wheel_digest is not None:
            assert wheel_digest(filename, wheel['bytes']) == wheel['sha256']
        direct = selected[name]
        assert direct['is_direct'] is True
        assert direct['metadata']['version'] == cohort['package_version']
        url = urlsplit(direct['download_info']['url'])
        assert url.scheme == 'file' and not (url.netloc or url.query or url.fragment)
        assert PurePosixPath(unquote(url.path, errors='strict')) == producer / 'cohort/wheels' / filename
        assert wheel['sha256'] == binding[name] == direct['download_info']['archive_info']['hashes']['sha256']
    return cohort


def result_pair(warm, saved, run, oracle_rows, warm_pid, saved_pid):
    assert warm['processId'] == warm_pid and saved['processId'] == saved_pid and warm_pid != saved_pid
    assert warm['run'] == saved['run'] == run and warm['publication'] == saved['publication']
    assert warm['status']['status'] == saved['status']['status'] == 'succeeded'
    assert warm['status']['run_id'] == saved['status']['run_id']
    names = list(oracle_rows)
    publication = warm['publication']['results']
    assert list(warm['results']) == list(saved['results']) == list(publication) == names
    receipts, attempts = {}, set()
    for name, expected in oracle_rows.items():
        binding = publication[name]
        assert binding['columns'] == expected['columns']
        if 'schemaCid' in expected:
            assert binding['schemaCid'] == expected['schemaCid']
        result_attempts = []
        for result in (warm['results'][name], saved['results'][name]):
            assert result['rows'] == expected['rows']
            assert result['delivery']['kind'] == 'found'
            attempt = result['delivery']['attempt']
            release = result['delivery']['hostReleaseReceipt']
            closed = result['delivery']['record']
            assert closed['state'] == 'succeeded' and closed['exposure'] == 'exact'
            assert closed['cleanup_owner_cids'] == []
            assert closed['delivery_attempt_cid'] == attempt['delivery_attempt_cid']
            assert closed['result_delivery_receipt_cid'] == release['result_delivery_receipt_cid']
            assert (closed['confirmed_byte_count'], closed['delivered_sha256']) == expected['delivery']
            assert attempt['attempt_id'] not in attempts
            attempts.add(attempt['attempt_id'])
            result_attempts.append(attempt['attempt_id'])
            for row in (attempt, release):
                assert row['result_name'] == name
                assert row['result_artifact_cid'] == binding['artifactCid']
                assert row['run_definition_cid'] == run['runDefinitionCid']
            for key in ('result_manifest_cid', 'serialization_contract_cid'):
                assert attempt[key] == release[key]
            assert (release['delivered_byte_count'], release['delivered_sha256']) == expected['delivery']
        byte_count, sha = expected['delivery']
        receipts[name] = {'artifactCid': binding['artifactCid'], 'schemaCid': binding['schemaCid'],
                          'columns': binding['columns'], 'deliveryBytes': byte_count,
                          'deliverySha256': sha, 'attempts': result_attempts}
    assert len({r['artifactCid'] for r in receipts.values()}) == 2
    return receipts


def file_case(phases):
    initial, saved = (phases[phase] for phase in ('initial', 'saved'))
    assert initial['run'] == saved['run'] and initial['submission'] == saved['submission']
    assert initial['closed'] == saved['closed'] and initial['after'] == saved['after']
    assert [initial['submissions'], saved['submissions']] == [1, 0]
    assert initial['physical']['sourceOpenAttempts'] in (['start_source'], ['wait'])
    assert saved['physical']['sourceOpenAttempts'] == []
    for state in phases.values():
        assert state['descriptorsAfterFirstClose'] == []
        assert state['physical']['sourceWriteAttempts'] == state['physical']['hostKeyOpenAttempts'] == []
        assert state['physical']['replacementPredecessors'] == []
    rows = {}
    for name, expected in FILE['results'].items():
        delivery = (b''.join((json.dumps(row, ensure_ascii=False, separators=(',', ':')) + '\n').encode()
                             for row in expected['rows']))
        rows[name] = {'columns': expected['columns'], 'rows': expected['rows'],
                      'delivery': (len(delivery), digest(delivery))}
    return result_pair(initial['named'], saved['named'], initial['run'], rows, initial['pid'], saved['pid'])


def mock_case(branch, phases):
    capture, decided = (phases[phase] for phase in ('capture', 'decide'))
    original = capture['capture']
    assert original['status']['status'] == 'waiting_checkpoint'
    assert original['processId'] == capture['pid']
    assert capture['physical']['sourceOpenAttempts'] in (['start_source'], ['wait'])
    assert capture['physical']['hostKeyOpenAttempts'] == capture['physical']['replacementPredecessors'] == []
    assert capture['closedEffectRun']['applied'] == 0 and capture['closedEffectRun']['resolutionCid'] is None
    checkpoint = original['checkpoint']
    assert checkpoint['subject']['runDefinitionCid'] == original['run']['runDefinitionCid']
    for phase, state in phases.items():
        terminal = 'beforeDecision' if phase == 'capture' or branch == 'foreign' else (
            'approval' if branch == 'approve' else 'rejection')
        expected_run = {'runId': original['status']['run_id'], 'status': MOCK['terminal'][terminal]}
        assert state['observedRun'] == expected_run
        assert {key: state['closedEffectRun'][key] for key in expected_run} == expected_run
        if 'named' in state:
            named_state = state['named']['status']
            assert {'runId': named_state['run_id'], 'status': named_state['status']} == expected_run
        assert state['capture'] == original and state['remainingProjectDescriptors'] == []
        assert all(state['before'][name] == state['after'][name] for name in state['before'] if name != DATA)
    result, = decided['decision']['results']
    assert result['checkpointCid'] == checkpoint['checkpointCid']
    assert decided['before'] == capture['after']
    count = 3 if branch == 'approve' else 0
    assert decided['closedEffectRun']['applied'] == count
    writes = decided['physical']['replacementPredecessors']
    assert len(writes) == count
    if branch == 'foreign':
        assert result['status'] == 'invalid' and result['reason'] == 'AnswerPrincipalMismatch'
        assert decided['closedEffectRun'] == capture['closedEffectRun']
        assert decided['physical']['sourceOpenAttempts'] == decided['physical']['hostKeyOpenAttempts'] == []
    else:
        assert result['status'] == 'committed' and result['decision'] == DECISIONS[branch]
        assert decided['closedEffectRun']['resolutionCid'] == result['resolutionCid']
        assert decided['physical']['hostKeyOpenAttempts'] == ['resolve']
        saved = phases['saved']
        assert decided['closedEffectRun'] == saved['closedEffectRun']
        assert decided['after'] == saved['before'] == saved['after']
        assert saved['physical']['sourceOpenAttempts'] == saved['physical']['hostKeyOpenAttempts'] == []
        assert saved['physical']['replacementPredecessors'] == [] and 'resolve' not in saved['publicCalls']
    assert decided['closedCounts'] == {'client_submitted_intents': 1, 'client_runs': 1,
                                       'public_index': int(count > 0), **dict.fromkeys(EFFECT_ROWS, count)}
    before, after = decided['before'][DATA], decided['after'][DATA]
    assert before[-2:] == [MOCK_PHYSICAL['initial']['byteLength'], MOCK_PHYSICAL['initial']['sha256']]
    if not count:
        assert before == after and 'named' not in decided
        assert decided['physical']['sourceOpenAttempts'] == []
        if 'saved' in phases:
            assert 'named' not in phases['saved']
        return {}
    steps = MOCK_PHYSICAL['steps']
    assert [step['effectId'] for step in steps] == ['a_first', 'b_middle', 'c_last']
    assert [step['rowIdentity'] for step in steps] == ['a1', 'c1', 'a2']
    assert after[-2:] == [steps[-1]['after']['byteLength'], steps[-1]['after']['sha256']]
    assert writes[0] == ['resolve', *before[:2]]
    assert all(step[0] == 'resolve' and step[1] == before[0] for step in writes)
    assert len({step[2] for step in writes}) == 3 and after[1] not in {step[2] for step in writes}
    assert decided['physical']['sourceOpenAttempts'] == ['resolve'] * 4
    assert saved['savedDeliveryAttemptsVerified'] is True
    rows = {}
    for row in DELIVERY['results']:
        name = row['name']
        expectation = MOCK['results'][name]
        bounds = {'account_next': 5, 'contact_next': 5, 'second_account_id': 2, 'second_account_next': 6}
        columns = [column if column['name'] not in bounds else
                   {**column, 'contract': {**column['contract'], 'max_utf8_bytes': bounds[column['name']]}}
                   for column in expectation['columns']]
        rows[name] = {'columns': columns, 'rows': expectation['rows'], 'schemaCid': row['resultSchemaCid'],
                      'delivery': (row['deliveredJsonlBytes'], row['deliveredJsonlSha256'])}
    return result_pair(decided['named'], saved['named'], original['run'], rows, decided['pid'], saved['pid'])


def verify(read_original, names, installed_runtime, source, platform, version, expected_sha, wheel_digest=None):
    assert re.fullmatch(r'[a-f0-9]{40}', source)
    assert re.fullmatch(r'[a-f0-9]{64}', expected_sha)
    assert len(names) <= 41 and len(names) == len(set(names))
    members = {name: read_original(name) for name in names}

    def read(name):
        return members[name] if name.startswith('file-mock/') else read_original(name)

    claimed = 'file-mock/readback.json'
    if claimed not in names:
        raise ValueError('The wheel archive has no completed File and signed Mock receipt')
    report = json.loads(read(claimed))
    assert report['fixtureOriginals']['file']['fixtureIndexSha256'] == FILE_INDEX
    assert report['fixtureOriginals']['mock']['fixtureSha256'] == MOCK_PHYSICAL['fixtureIndexSha256']
    assert re.fullmatch(r'[a-f0-9]{64}', report['testReviewerPublicManifestSha256'])
    assert re.fullmatch(r'[a-f0-9]{64}', report['opensslSha256'])
    cohort = inspect_original(read, wheel_digest, source, platform, version, report['installation'])
    identity = {name: cohort[name] for name in IDENTITY}
    runtime = json.loads(installed_runtime)
    assert digest(installed_runtime) == cohort['artifact_sha256']
    assert (runtime['source_sha'], runtime['platform'], runtime['package_version'], runtime['core_abi']) == (
        source, platform, version, ABI)
    crypto = runtime['model_crypto']['library']['sha256']
    assert re.fullmatch(r'[a-f0-9]{64}', crypto)
    mock_identity = {**identity, 'portable_crypto_sha256': crypto}
    known_members = {claimed}
    pids, whose = set(), {}

    def receipts(family, facade, case, branch, phases, entries):
        records, previous = {}, None
        assert list(entries) == list(phases)
        for phase in phases:
            prefix = f'{family}/{case}/{phase}'
            rel = prefix + '/receipt.json'
            receipt, process = f'file-mock/{rel}', f'file-mock/{prefix}/process.json'
            known_members.update((receipt, process))
            raw = read(receipt)
            state = records[phase] = json.loads(raw)
            pid = state['pid']
            assert int(pid) == pid and pid > 0 and pid not in pids
            pids.add(pid)
            assert entries[phase] == {'pid': pid, 'receipt': rel, 'sha256': digest(raw)}
            assert json.loads(read(process)) == {'pid': pid, 'exitCode': 0, 'timedOut': False}
            assert state['facade'] == facade and state['phase'] == phase and state.get('branch') == branch
            assert state['success'] is state['firstClose'] is True
            assert state['physical']['networkAttempts'] == []
            if family == 'file':
                assert state['installed'] == identity and state['cohortSha256'] == report['installation']['originalInputsSha256']['cohort']
                assert state['fixtureIndexSha256'] == report['fixtureOriginals']['file']['fixtureIndexSha256']
            else:
                assert state['cohort'] == mock_identity and state['priorReceiptSha256'] == previous
                assert state['fixtureSha256'] == MOCK_PHYSICAL['fixtureIndexSha256']
            previous = digest(raw)
        return records

    assert set(report['file']) == set(FACADES)
    assert set(report['signedMock']) == {f'{facade}-{b}' for facade in FACADES for b in DECISIONS}
    for facade in FACADES:
        row = report['file'][facade]
        states = receipts('file', facade, facade, None, ('initial', 'saved'), row['phases'])
        assert row['run'] == states['initial']['run']
        results = file_case(states)
        assert row['results'] == results
        whose[f'file/{facade}'] = {'run': row['run'], 'results': results}
        for branch in DECISIONS:
            case = f'{facade}-{branch}'
            row = report['signedMock'][case]
            phases = ('capture', 'decide') if branch == 'foreign' else ('capture', 'decide', 'saved')
            states = receipts('mock', facade, case, branch, phases, row['phases'])
            original = states['capture']['capture']
            assert row['run'] == original['run'] and row['checkpointCid'] == original['checkpoint']['checkpointCid']
            assert row['applied'] == (3 if branch == 'approve' else 0)
            results = mock_case(branch, states)
            assert row['results'] == results
            whose[f'mock/{case}'] = {'run': row['run'], 'checkpoint': row['checkpointCid'],
                                    'actualReplacements': row['applied'], 'results': results}
    assert set(members) == known_members
    assert len(pids) == report['firstCloses'] == 20
    assert len({row['run']['runDefinitionCid'] for row in whose.values()}) == len(whose) == 8
    return {'source': source, 'platform': platform, 'archiveSha256': expected_sha,
            'originalCohortSha256': report['installation']['originalInputsSha256']['cohort'],
            'firstCloses': len(pids), 'cases': whose,
            'members': {name: digest(raw) for name, raw in sorted(members.items())}}



def read_retained(path, maximum=2 * 1024 * 1024):
    info = path.lstat()
    assert S_ISREG(info.st_mode) and 0 < info.st_size <= maximum, path
    return path.read_bytes()


def retain(archive, root, expected_sha, source, platform, version):
    assert archive.stat().st_size <= 256 * 1024 * 1024 and digest_file(archive) == expected_sha
    with ZipFile(archive) as zipped:
        names = zipped.namelist()
        assert len(names) == len(set(names))
        for member in zipped.infolist():
            rel = PurePosixPath(member.filename)
            assert not rel.is_absolute() and '..' not in rel.parts and '\\' not in member.filename
            assert S_IFMT(member.external_attr >> 16) != S_IFLNK
        receipts = [name for name in names if name.startswith('file-mock/') and not name.endswith('/')]
        assert len(receipts) <= 41

        def wheel_digest(filename, size):
            member = zipped.getinfo(f'cohort/wheels/{filename}')
            assert member.file_size == size
            with zipped.open(member) as stream:
                return file_digest(stream, 'sha256').hexdigest()

        if 'file-mock/readback.json' not in receipts:
            raise ValueError('The wheel archive has no completed File and signed Mock receipt')
        installed = read_retained(root / 'packages/artifact/installed-runtime.json', 65536)
        result = verify(lambda name: read_bytes(zipped, name), receipts, installed,
                        source, platform, version, expected_sha, wheel_digest)
        (root / 'packages/file-mock').mkdir()
        for name, expected in result['members'].items():
            target = root / 'packages' / name
            target.parent.mkdir(parents=True, exist_ok=True)
            raw = read_bytes(zipped, name)
            assert digest(raw) == expected
            with target.open('xb') as stream:
                stream.write(raw)
    with (root / 'file-mock-original.json').open('x') as stream:
        json.dump(result, stream, indent=2, ensure_ascii=False)
        stream.write('\n')
    return result


def replay(root, expected_sha, source, platform, version):
    packages = root / 'packages'
    for directory in (root, packages, packages / 'file-mock', packages / 'cohort', packages / 'artifact'):
        assert S_ISDIR(directory.lstat().st_mode), directory
    receipts, pending = [], [packages / 'file-mock']
    while pending:
        for path in pending.pop().iterdir():
            mode = path.lstat().st_mode
            if S_ISDIR(mode):
                pending.append(path)
            else:
                assert S_ISREG(mode), path
                receipts.append(path.relative_to(packages).as_posix())
                assert len(receipts) <= 41

    retained = json.loads(read_retained(root / 'file-mock-original.json'))
    installed = read_retained(packages / 'artifact/installed-runtime.json', 65536)
    result = verify(lambda name: read_retained(packages / name), receipts, installed,
                    source, platform, version, expected_sha)
    assert result == retained, 'Original File and signed Mock receipt bytes or provenance changed'
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('retain', 'replay'))
    parser.add_argument('--archive', type=Path)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--sha256', required=True)
    parser.add_argument('--source', required=True)
    parser.add_argument('--platform', choices=('linux-x64', 'darwin-arm64'), required=True)
    parser.add_argument('--version', required=True)
    args = parser.parse_args()
    if not __debug__:
        raise ValueError('The evidence verifier requires assertions')
    if args.mode == 'retain' and args.archive is not None:
        result = retain(args.archive, args.root, args.sha256, args.source, args.platform, args.version)
    elif args.mode == 'replay' and args.archive is None:
        result = replay(args.root, args.sha256, args.source, args.platform, args.version)
    else:
        parser.error('Only retain mode takes an original --archive')
    print(json.dumps(result, ensure_ascii=False))
