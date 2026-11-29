"""One ordinary installed phase of the original read-only File Project."""
import argparse
import asyncio
from contextlib import closing
from functools import partial
from hashlib import sha256
import json
import os
from pathlib import Path
import runpy
import sqlite3
import sys
import threading
from uuid import uuid4


ROOT = Path(__file__).resolve().parent
HARNESS = ROOT.parent / 'signed-mock'
PHASE_HELPER_SHA = 'e382eeb952cd8cdb787413c6d595feee2c69b32ccddfe7d0eceb160742c845a1'
INDEX_SHA = '818d003cc33e6514cb63f1e670f367fbeaa3aca4836c1b0a911d580fca0957e3'


def digest(wire):
    return sha256(wire).hexdigest()


def fixture():
    pin = ROOT/'fixture'
    body = (pin/'fixture-index.json').read_bytes()
    assert digest(body) == INDEX_SHA
    index = json.loads(body)
    inputs = {}
    for name, item in {**index['retainedProjectFiles'], 'two-results.aql': index['program']}.items():
        assert not Path(name).is_absolute() and '..' not in Path(name).parts
        wire = (pin/'project'/name).read_bytes()
        assert (len(wire), digest(wire)) == (item['length'], item['sha256'])
        inputs[name] = wire
    oracle = (pin/'oracle.json').read_bytes()
    assert (len(oracle), digest(oracle)) == (index['oracle']['length'], index['oracle']['sha256'])
    oracle = json.loads(oracle)
    oracle['publicResultOrder'] = list(oracle['results'])
    assert oracle['publicResultOrder'] == ['original','selected'] and oracle['program'] == 'two-results.aql'
    delivery = {}
    for name, result in oracle['results'].items():
        fields = [column['name'] for column in result['columns']]
        assert fields == ['id','value']
        assert all(list(row) == fields and all(type(value) is str for value in row.values()) for row in result['rows'])
        chunks = [json.dumps(row, ensure_ascii=False, separators=(',', ':')).encode() + b'\n'
                  for row in result['rows']]
        wire = b''.join(chunks)
        delivery[name] = {'fields': fields, 'deliveredJsonlBytes':len(wire), 'deliveredJsonlSha256':digest(wire)}
    return inputs, oracle, delivery


def read_closed(project, record, oracle, harness, verify):
    db = project/'.actql/state/client.sqlite3'
    assert db.is_file() and not db.is_symlink()
    assert all(not db.with_name(db.name+suffix).exists() for suffix in ('-journal','-wal','-shm'))
    counts = harness['closed_counts'](db)
    assert counts == {'client_submitted_intents':1, 'client_runs':1, 'public_index':1,
                      **dict.fromkeys(harness['EFFECT_ROWS'], 0)}
    with closing(sqlite3.connect(db.as_uri()+'?mode=ro&immutable=1', uri=True)) as store:
        store.execute('BEGIN')
        namespace = 'client_submitted_intents'
        prefix = f'namespace:{len(namespace)}:{namespace}:'
        (revision, raw), = store.execute(
            "SELECT generation, CASE WHEN typeof(payload)='blob' AND length(payload) BETWEEN 1 AND 262144 "
            "THEN payload END FROM core_bytes WHERE key>=? COLLATE BINARY AND key<? COLLATE BINARY LIMIT 2",
            (prefix,prefix[:-1]+';'),
        ).fetchall()
        assert type(raw) is bytes
        saved = json.loads(raw)
        assert revision == 2 and saved['phase'] == 'ready'
        assert json.loads(saved['reference']) == record['submission']
        state = json.loads(json.loads(saved['run_state_original'])['state'])
        assert state['status'] == oracle['terminalRun'] and state['run_id'] == record['named']['status']['run_id']
        assert json.loads(saved['run_admission'])['run_definition_cid'] == record['run']['runDefinitionCid']
    publication = verify.observe_closed_publication(project, record['named'], oracle)
    return {'submissionRevision':revision,'submissionSha256':digest(raw),
            'closedCounts':counts,'publication':publication}


async def exercise(args, inputs, oracle, delivery, harness, api, close_method, invoke, read_rows):
    from actql_sdk._local_distribution import installed_local_components

    assert sys.getprofile() is None and threading.getprofile() is None
    verify = harness['read_helpers']()
    audit = runpy.run_path(str(HARNESS/'ci-python-installed-audit.py'))['audit']
    installed = installed_local_components()
    cohort_wire = (args.cohort/'cohort.json').read_bytes()
    cohort = json.loads(cohort_wire)
    identity = {name:getattr(installed,name) for name in
                ('source_sha','image_sha256','module_sha256','artifact_sha256','package_version')}
    assert identity['source_sha'] == args.source
    assert all(cohort[name] == value for name,value in identity.items())
    before_install = audit(args.cohort,args.pip_report)
    project = args.project
    assert project not in args.receipt.parents and not args.receipt.exists()
    prior = None
    if args.phase == 'initial':
        project.mkdir(mode=0o700)
        for name, content in inputs.items():
            path = project/name
            path.parent.mkdir(mode=0o700, exist_ok=True, parents=True)
            with path.open('xb') as file:
                file.write(content)
    else:
        prior = json.loads(args.prior.read_bytes())
        assert prior['success'] and prior['phase'] == 'initial' and prior['pid'] != os.getpid()
        assert prior['facade'] == args.facade and prior['fixtureIndexSha256'] == INDEX_SHA
        assert prior['installed'] == identity and prior['cohortSha256'] == digest(cohort_wire)
    before = harness['identities'](project,inputs)
    data = harness['DATA']
    assert before[data][-1] == digest(inputs[data])
    if prior is not None:
        assert before == prior['after']

    os.chdir(project)
    physical = harness['PhysicalObservation'](project)
    egress = []
    write_attempts = []
    def observe(event, arguments):
        physical.observe(event,arguments)
        if physical.stage is None:
            return
        if event == 'socket.connect':
            egress.append(physical.stage)
        if event == 'open' and isinstance(arguments[0], (str,bytes)):
            path, _, flags = arguments
            if (os.fsdecode(path) in ('data.json',data,str(project/data))
                    and flags & (os.O_WRONLY|os.O_RDWR|os.O_CREAT|os.O_TRUNC)):
                write_attempts.append(physical.stage)
    sys.addaudithook(observe)

    async def measured(label, operation, *arguments, **options):
        physical.stage = label
        record['lastOperation'] = label
        try:
            return await operation(*arguments,**options)
        finally:
            physical.stage = None

    async def call(label, method, *arguments, **options):
        return await measured(label,invoke,method,*arguments,**options)

    record = {'phase':args.phase,'facade':args.facade,'pid':os.getpid(),'installed':identity,
              'cohortSha256':digest(cohort_wire),'fixtureIndexSha256':INDEX_SHA,
              'submissions':0,'firstClose':False,'success':False}
    client = failure = None
    try:
        client = await call('connect',api.connect,mode='local',installation='.actql',profile='mock')
        if prior is None:
            body = inputs[oracle['program']].decode()
            checked = await call('check',client.check,body,kind='text',scope='bound_input',format=oracle['format'])
            assert checked.outcome == 'completed' and checked.report.verdict == 'verified'
            assert not physical.source_attempts
            submission = harness['plain'](await call('new_submission',client.new_submission))
            record['submissions'] += 1
            run = await call('start_source',client.start_source,body,format=oracle['format'],
                             read_only=True,submission_ref=submission)
            state = (await call('wait',run.wait,until='terminal')).to_dict()
        else:
            submission = prior['submission']
            selected = (await call('lookup_submission',client.lookup_submission,submission)).to_dict()
            assert selected['kind'] == 'ready' and selected['admission']['ref'] == prior['run']
            run = await call('attach',client.attach,prior['run'])
            state = (await call('status',run.status)).to_dict()
            await measured('observe_saved_attempts',verify.observe_saved_delivery_attempts,
                           invoke,run,prior['named'],oracle,lambda:str(uuid4()))
        ref = harness['plain'](run.ref)
        selected = {'run':ref,'status':state} if prior is None else prior['named']
        record.update(run=ref,submission=submission)
        record['named'] = await measured('read_named_results',verify.observe_named_results,
                                         invoke,read_rows,run,state,selected,oracle,delivery)
    except (Exception, asyncio.CancelledError) as primary:
        failure = primary
        record['failure'] = harness['failure_chain'](primary)
    finally:
        owner = client if client is not None else getattr(failure,'cleanup_client',None)
        if owner is not None:
            try:
                await call('close',getattr(owner,close_method))
                record['firstClose'] = True
            except Exception as error:
                record['closeFailure'] = harness['failure_chain'](error)

    record['physical'] = {'sourceOpenAttempts':physical.source_attempts,
                          'sourceWriteAttempts':write_attempts,
                          'replacementPredecessors':physical.replacement_predecessors,
                          'hostKeyOpenAttempts':physical.key_attempts,'networkAttempts':egress}
    try:
        record['after'] = harness['identities'](project,inputs)
        record['descriptorsAfterFirstClose'] = harness['project_descriptors'](project)
        assert before_install == audit(args.cohort,args.pip_report)
        if failure is None:
            assert record['firstClose'] and not record['descriptorsAfterFirstClose']
            assert before == record['after']
            assert not physical.replacement_predecessors and not write_attempts
            assert not physical.key_attempts and not egress
            if prior is None:
                source_attempt, = physical.source_attempts
                assert source_attempt in ('start_source','wait')
            else:
                assert not physical.source_attempts and record['submissions'] == 0
            record['closed'] = read_closed(project,record,oracle,harness,verify)
            record['named']['publication'] = record['closed']['publication']
            if prior is not None:
                assert record['run'] == prior['run'] and record['closed'] == prior['closed']
                verify.verify_approval_and_saved(prior['named'],record['named'],oracle)
            record['success'] = True
    except Exception as error:
        record['verificationFailure'] = harness['failure_chain'](error)
    with args.receipt.open('x') as output:
        json.dump(record,output,indent=2)
        output.write('\n')
    return record['success']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify-fixture',action='store_true')
    parser.add_argument('--facade',choices=('sync','async'))
    parser.add_argument('--phase',choices=('initial','saved'))
    parser.add_argument('--source')
    for name in ('project','receipt','prior','cohort','pip-report'):
        parser.add_argument('--'+name,type=lambda value:Path(value).resolve())
    args = parser.parse_args()
    inputs, oracle, delivery = fixture()
    helper = HARNESS/'ordinary_phase.py'
    assert digest(helper.read_bytes()) == PHASE_HELPER_SHA
    harness = runpy.run_path(str(helper))
    if args.verify_fixture:
        print(json.dumps({'fixtureIndexSha256':INDEX_SHA,'inputs':len(inputs),'delivery':delivery}))
        return 0
    if (not all((args.facade,args.phase,args.source,args.project,args.receipt,args.cohort,args.pip_report))
            or ((args.phase=='saved') != (args.prior is not None))):
        parser.error('Expected one complete ordinary File phase and a prior receipt for Saved')
    prepared = partial(exercise,args,inputs,oracle,delivery,harness)
    return 0 if asyncio.run(harness['with_facade'](args.facade,prepared)) else 1


if __name__ == '__main__':
    sys.exit(main())
