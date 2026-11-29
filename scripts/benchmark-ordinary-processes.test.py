"""Actual process/fixture tests of the collector, not ActQL performance tests."""
import base64
import csv
from contextlib import closing
import hashlib
import io
import os
import json
import runpy
from pathlib import Path
import signal
import sqlite3
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import venv
import zipfile

SCRIPT = Path(__file__).with_name('benchmark-ordinary-processes.py')
SOURCE = 'a' * 40
CLOCK_STEP_NS = 1_000_000
SLOW_RESULT_NS = 175_000_000
SLOW_QUERY_NS = 650_000_000


def sha(body):
    return hashlib.sha256(body).hexdigest()


NATIVE = r'''#!/usr/bin/env python3
import json,os,sys
from pathlib import Path
args=sys.argv[1:];cwd=Path.cwd()
if args[0]=='init':
 (cwd/args[1]).mkdir()
elif args[0]=='run':
 assert (cwd/'query.aql').read_text()=='SELECT 1 AS id;\n'.replace('\\n','\n')
 (cwd/'events').write_text('submit\n')
 (cwd/'answer.jsonl').write_text('{"id":1}\n')
 (cwd/'run.json').write_text('{"synthetic":true}')
 print(json.dumps({'run':{'status':'succeeded','run_id':'synthetic-original'},'delivery_status':'delivered'}))
elif args[0]=='result':
 assert args[1]=='synthetic-original'
 with (cwd/'events').open('a') as f:f.write('result\n')
 if (cwd.parent/'fail-result').exists():
  print('Synthetic Unknown; no resend',file=sys.stderr);sys.exit(1)
 print('{"id":1}')
else:raise AssertionError(args)
'''

NATIVE_OPERATIONS = r'''#!/usr/bin/env python3
import hashlib,json,os,re,sys,time
from pathlib import Path
FAIL_QUERY=None
SLOW_QUERY=None
REUSE_RUN=False
FAIL_RESULT=False
ALTER_RESULT=False
args=sys.argv[1:];cwd=Path.cwd()
def event(kind,value=None):
 with(cwd/'events').open('a')as f:f.write(json.dumps({'kind':kind,'value':value,'pid':os.getpid()})+'\n')
if args[0]=='init':(cwd/args[1]).mkdir()
elif args[0]=='run':
 assert '--format'not in args and '--receipt'not in args
 value=int(re.fullmatch(r'SELECT ([0-9]+) AS id;\n',(cwd/args[1]).read_text())[1])
 event('run',value);run='synthetic-run-'+str(0 if REUSE_RUN else value)
 if value==FAIL_QUERY:
  print(json.dumps({'run':{'run_id':run,'status':'needs_reconciliation'},'delivery_status':'unknown'}));sys.exit(0)
 if value==SLOW_QUERY:time.sleep(1.01)
 file=cwd/args[args.index('--output')+1];file.write_text(json.dumps({'id':value},separators=(',',':'))+'\n')
 values=json.loads((cwd/'values.json').read_text())if(cwd/'values.json').exists()else{}
 values[run]=value;(cwd/'values.json').write_text(json.dumps(values))
 print(json.dumps({'run':{'run_id':run,'status':'succeeded'},'delivery_status':'delivered','deliveries':[{'run_id':run,'status':'delivered','request':{'path':str(file),'format':'jsonl','result':'answer','result_cid':'sha256:'+hashlib.sha256(str(value).encode()).hexdigest()}}]}))
elif args[0]=='result':
 value=json.loads((cwd/'values.json').read_text())[args[1]];event('result',value)
 if FAIL_RESULT:print('Synthetic Unknown; no resend',file=sys.stderr);sys.exit(1)
 if ALTER_RESULT:Path(__file__).write_text(Path(__file__).read_text()+'\n# modified fixture payload\n')
 print(json.dumps({'id':value}))
else:raise AssertionError(args)
'''

PYTHON = '''import json,os
from pathlib import Path
from types import SimpleNamespace
def open(*,state_dir):
 state=Path(state_dir);state.mkdir(exist_ok=True)
 def event(name):
  with (state/'events').open('a') as f:f.write(json.dumps({'event':name,'pid':os.getpid()})+'\\n')
 event('open')
 ref={'namespaceId':'synthetic','authorityScopeCid':'sha256:'+'b'*64,'runDefinitionCid':'sha256:'+'c'*64}
 class Result:
  def all(self):event('result');return [{'id':1}]
 class Execution:
  def __init__(self):self.ref=ref
  def status(self):event('status');return SimpleNamespace(status='succeeded',revision=7)
  def result(self,name):assert name=='answer';return Result()
 class Query:
  def __init__(self):self.execution=Execution()
  def all(self):event('submit');return [{'id':1}]
 class Client:
  def sql(self,text,*,result=None):assert result in (None,'answer') and text=='SELECT 1 AS id';return Query()
  def attach(self,original):assert original==ref;event('attach');return Execution()
  def close(self):
   event('close')
   if (state.parent/'fail-close').exists():raise RuntimeError('Synthetic cleanup pending')
 return Client()
'''

PRIORITY_PYTHON = '''import hashlib,json,os,re,time
from pathlib import Path
def open(*,state_dir):
 state=Path(state_dir);state.mkdir(exist_ok=True)
 def event(name,value=None):
  with (state/'events').open('a') as f:f.write(json.dumps({'event':name,'value':value,'pid':os.getpid()})+'\\n')
 event('open')
 class Result:
  def __init__(self,value):self.value=value
  def all(self):event('result',self.value);return [{'id':self.value}]
 class Execution:
  def __init__(self,value):
   self.value=value
   self.ref={'namespaceId':'synthetic','authorityScopeCid':'sha256:'+'b'*64,'runDefinitionCid':'sha256:'+hashlib.sha256(str(value).encode()).hexdigest()}
  def result(self,name):assert name=='answer';return Result(self.value)
 class Query:
  def __init__(self,value):self.value=value;self.execution=Execution(value)
  def all(self):event('submit',self.value);return [{'id':self.value}]
 class Client:
  def sql(self,text,*,result):
   assert result=='answer'
   match=re.fullmatch(r'SELECT ([0-9]+) AS id',text);assert match,text
   value=int(match[1])
   if value==FAIL_QUERY:event('failed-submit',value);raise RuntimeError('Synthetic Unknown; no resend')
   if value==SLOW_QUERY:time.sleep(5.01)
   return Query(value)
  def close(self):
   event('close')
   if (state.parent/'fail-close').exists():raise RuntimeError('Synthetic cleanup pending')
 return Client()
FAIL_QUERY=None
SLOW_QUERY=None
'''


class CollectorTests(unittest.TestCase):
    @unittest.skipUnless(hasattr(sqlite3, 'LEGACY_TRANSACTION_CONTROL'), 'Requires CPython 3.12 SQLite controls')
    def test_sqlite_control_reopens_with_the_observed_statement_cache(self):
        with patch.object(sys, 'path', [str(SCRIPT.parent), *sys.path]):
            control = runpy.run_path(str(SCRIPT.with_name('benchmark_python_sqlite_status.py')))
        for cache_entries in (64, 0):
            with self.subTest(cache_entries=cache_entries):
                database = self.root / f'cache-{cache_entries}.sqlite3'
                options = dict(autocommit=sqlite3.LEGACY_TRANSACTION_CONTROL, isolation_level=None,
                               cached_statements=cache_entries, check_same_thread=False, timeout=1)
                with closing(sqlite3.connect(database, **options)) as original:
                    original.execute('PRAGMA synchronous = EXTRA')
                    original.execute('CREATE TABLE result (id INTEGER PRIMARY KEY)')
                    conditions = control['original_connection_conditions'](original, (), options)
                    observation = dict(connectionConditions=conditions, settings=control['read_settings'](original))
                self.assertEqual(conditions['statementCacheEntries'], cache_entries)
                connection, settings = control['open_under_observed_settings'](database, observation, readonly=False)
                with closing(connection):
                    self.assertEqual(settings, observation['settings'])
                    connection.execute('BEGIN IMMEDIATE')
                    connection.execute('INSERT INTO result VALUES (?)', (1,))
                    connection.execute('COMMIT')
                connection, settings = control['open_under_observed_settings'](database, observation, readonly=True)
                with closing(connection):
                    self.assertEqual(settings, observation['settings'])
                    self.assertEqual(connection.execute('SELECT id FROM result WHERE id = ?', (1,)).fetchall(), [(1,)])
        for invalid_cache_entries in (-1, 0x8000_0000, False, '64'):
            with self.subTest(invalid_cache_entries=invalid_cache_entries):
                invalid = dict(observation,
                               connectionConditions=dict(conditions, statementCacheEntries=invalid_cache_entries))
                with self.assertRaisesRegex(ValueError, 'Unmatched original Python SQLite connection conditions'):
                    control['open_under_observed_settings'](database, invalid, readonly=True)

    def test_warm_run_inventory_binds_each_locator_and_intent_to_its_run(self):
        observe = runpy.run_path(str(SCRIPT))['warm_run_inventory']
        state = self.root / 'state'
        state.mkdir()
        database = state / 'client.sqlite3'
        records, expected = [], []
        namespace_key = lambda namespace, identity: f'namespace:{len(namespace)}:{namespace}:{identity}'
        for ordinal in range(2):
            cid = lambda prefix: 'sha256:' + sha(f'{prefix}:{ordinal}'.encode())
            definition = cid('definition')
            scope = 'sha256:' + sha(b'matched scope')
            public = dict(namespaceId='local', authorityScopeCid=scope, runDefinitionCid=definition)
            request = json.dumps(dict(authority_scope_cid=scope, logical_request_scope_cid=cid('run'),
                                      caller_request_id=cid('submission')))
            locator = json.dumps(dict(epoch='original-epoch', nonce=f'nonce-{ordinal}'))
            run = dict(version='actql-native-client-run-row/0.1', publication_binding='original',
                       request=request, run_definition=json.dumps(dict(run_definition_cid=definition)))
            intent = dict(phase='ready', reference=locator, run_admission=json.dumps(dict(
                request=request, run_definition_cid=definition)))
            roles = {
                'run': (namespace_key('client_runs', cid('run')), 3, json.dumps(run).encode()),
                'locator': (namespace_key('client_run_reference_index', sha('\0'.join(public.values()).encode())),
                            0, locator.encode()),
                'submission': (namespace_key('client_submitted_intents', cid('submission')), 2,
                               json.dumps(intent).encode()),
            }
            records.extend(roles.values())
            expected.append(dict(reference=public, **{name: dict(key=key, generation=str(generation),
                sha256=sha(body)) for name, (key, generation, body) in roles.items()}))
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.execute('CREATE TABLE core_bytes (key TEXT PRIMARY KEY, generation INTEGER, payload BLOB)')
            connection.executemany('INSERT INTO core_bytes VALUES (?, ?, ?)', records)
        original = sha(database.read_bytes())
        observed = observe(self.root)
        self.assertEqual(observed['status'], 'observed')
        self.assertEqual(observed['lineage'], sorted(expected, key=lambda row: row['run']['key']))
        self.assertEqual(sha(database.read_bytes()), original)

        first, second = records[1], records[4]
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.executemany('UPDATE core_bytes SET payload = ? WHERE key = ?',
                                   [(second[2], first[0]), (first[2], second[0])])
        swapped = observe(self.root)
        self.assertEqual(swapped['status'], 'invalid')
        self.assertIn('Run, locator and submitted intent differ', swapped['reason'])
        with closing(sqlite3.connect(database)) as connection, connection:
            connection.execute('DELETE FROM core_bytes WHERE key = ?', (records[2][0],))
        missing = observe(self.root)
        self.assertEqual(missing['status'], 'invalid')
        self.assertIn('unmatched locators or submitted intents', missing['reason'])

    def test_warm_result_inventory_binds_exact_clock_bytes_to_the_original_grant_and_receipt(self):
        readback = runpy.run_path(str(SCRIPT))
        inventory = readback['warm_delivery_inventory']
        priority = readback['priority_durable_inventory']
        identity = lambda digit: 'sha256:' + digit * 64
        ref = dict(namespaceId='original', authorityScopeCid=identity('a'), runDefinitionCid=identity('b'))
        named = dict(run_definition_cid=ref['runDefinitionCid'], result_name='answer',
                     result_artifact_cid=identity('c'), result_manifest_cid=identity('d'))
        context = identity('e')
        admission = dict(**named, authorization_context_cid=context, authority_scope_cid=ref['authorityScopeCid'],
                         attempt_id='same-attempt')
        raw_clock = json.dumps(admission, separators=(',', ':'))
        egress_cid = 'sha256:' + sha(raw_clock.encode())
        attempt_cid, record_cid, receipt_cid, grant_cid = map(identity, ('1', '2', '3', '4'))
        attempt = dict(**named, delivery_attempt_cid=attempt_cid,
                       attempt_id=admission['attempt_id'], result_read_grant_cid=grant_cid)
        delivered = b'{"id":1}\n'
        payload_digest = sha(delivered)
        terminal = dict(state='succeeded', sequence=1, delivery_attempt_cid=attempt_cid, delivery_record_cid=record_cid,
                        result_delivery_receipt_cid=receipt_cid, confirmed_byte_count=len(delivered),
                        delivered_sha256=payload_digest)
        receipt = dict(**named, result_delivery_receipt_cid=receipt_cid, authorization_context_cid=context,
                       egress_admission_cid=egress_cid, delivered_byte_count=len(delivered), delivered_sha256=payload_digest)
        grant = dict(result_read_grant_cid=grant_cid, run_definition_cid=ref['runDefinitionCid'],
                     authority_scope_cid=ref['authorityScopeCid'], namespace_id=ref['namespaceId'],
                     result_manifest_cid=named['result_manifest_cid'], authorization_context_cid=context,
                     egress_admission_cid=egress_cid,
                     results=[dict(result_name='answer', result_artifact_cid=named['result_artifact_cid'])])
        usage = dict(grant_cid=grant_cid, delivery_attempt_cids=[attempt_cid], use_count=1, max_uses=1)
        artifact = dict(result_artifact_cid=named['result_artifact_cid'], invocation_cid=identity('7'),
                        logical_result_cid=identity('8'), result_definition_cid=identity('9'),
                        result_schema_cid=identity('a'), ordering_evidence_cid=identity('b'),
                        effective_retention_policy_cid=identity('c'))
        manifest = dict(result_manifest_cid=named['result_manifest_cid'], run_definition_cid=ref['runDefinitionCid'],
                        invocation_cid=artifact['invocation_cid'], results={'answer': artifact})
        physical = b'["1"]\n'
        receipt_id, index_id, binding_id, material_id = map(identity, ('8','9','a','b'))
        artifact_fields = {field: value for field, value in artifact.items() if field != 'result_artifact_cid'}
        binding = dict(**artifact_fields, durable_result_binding_cid=binding_id,
                       physical_sha256=sha(physical), byte_count=len(physical), row_count=1,
                       codec_contract_cid=identity('c'), material_generation_cid=material_id,
                       store_authority_cid=identity('d'), run_definition_cid=ref['runDefinitionCid'])
        scope = dict(authority_scope_cid=ref['authorityScopeCid'], namespace_id=ref['namespaceId'],
                     run_definition_cid=ref['runDefinitionCid'])
        index = dict(**scope, public_index_entry_cid=index_id, run_receipt_cid=receipt_id,
                     result_manifest_cid=manifest['result_manifest_cid'], invocation_cid=manifest['invocation_cid'],
                     publication_attempt_cid=identity('e'), durable_result_binding_cids=[binding_id])
        run_receipt = dict(receipt_identity_cid=receipt_id, result_manifest=manifest,
                           invocation_cid=index['invocation_cid'], result_manifest_cid=index['result_manifest_cid'])
        request = dict(publication_attempt_cid=index['publication_attempt_cid'], material_generation_cid=material_id,
                       result_definition_cid=binding['result_definition_cid'], result_schema_cid=binding['result_schema_cid'],
                       durable_codec_cid=binding['codec_contract_cid'], logical_relation_cid=binding['logical_result_cid'],
                       ordering_evidence_cid=binding['ordering_evidence_cid'], store_authority_cid=binding['store_authority_cid'],
                       row_count='1', max_bytes='65536')
        request_raw = json.dumps(request)
        with tempfile.TemporaryDirectory() as directory:
            state = Path(directory)
            (state / 'state').mkdir()
            database = state / 'state' / 'client.sqlite3'
            key = lambda namespace, identity: f'namespace:{len(namespace)}:{namespace}:{identity}'
            request_body = json.dumps(dict(authority_scope_cid=ref['authorityScopeCid'],
                                           logical_request_scope_cid=identity('8'), caller_request_id=identity('9')))
            definition = json.dumps(dict(run_definition_cid=ref['runDefinitionCid']))
            row = dict(version='actql-native-client-run-row/0.1', publication_binding='original',
                       request=request_body, run_definition=definition)
            locator_body = json.dumps(dict(epoch='original-epoch', nonce='original-nonce'))
            run_key = key('client_runs', identity('8'))
            run_locator = key('client_run_reference_index', sha('\0'.join(ref.values()).encode()))
            submitted = key('client_submitted_intents', identity('9'))
            intent = dict(phase='ready', reference=locator_body, run_admission=json.dumps(dict(
                request=request_body, run_definition_cid=ref['runDefinitionCid'])))
            clock_key = key('client_local_read_evidence', identity('5'))
            locator_key = key('delivery_attempt', sha(admission['attempt_id'].encode('utf-8')))
            manifest_key = key('publication_contract', manifest['result_manifest_cid'])
            usage_key = key('result_read_grant_usage', grant_cid)
            stored = lambda value: json.dumps(value).encode()
            index_key = key('public_index', sha(json.dumps(dict(scope, version='actql-public-index-key/0.1'),
                                                           separators=(',', ':')).encode()))
            file = state / 'source' / 'results' / ('payload-' + material_id[7:])
            file.parent.mkdir(parents=True)
            file.write_bytes(physical)
            metadata = file.stat()
            carrier = dict(revision='4', state='sealed', actual_bytes=str(len(physical)), request_json=request_raw,
                           request_cid='sha256:' + sha(request_raw.encode()), physical_digest='sha256:' + sha(physical),
                           device=str(metadata.st_dev), inode=str(metadata.st_ino))
            with closing(sqlite3.connect(database)) as connection, connection:
                connection.execute('CREATE TABLE core_bytes (key TEXT PRIMARY KEY, generation INTEGER, payload BLOB)')
                connection.executemany('INSERT INTO core_bytes VALUES (?, ?, ?)', [
                    (run_key, 3, stored(row)),
                    (run_locator, 0, locator_body.encode()),
                    (submitted, 2, stored(intent)),
                    (clock_key, 0, stored(dict(egress_admission=raw_clock))),
                    (locator_key, 0, attempt_cid.encode()),
                    (key('delivery_record_head', attempt_cid), 1, stored(terminal)),
                    (usage_key, 0, stored(usage)),
                    (manifest_key, 0, stored(manifest)),
                    (key('publication_contract', artifact['result_artifact_cid']), 0, stored(artifact)),
                    (index_key, 0, index_id.encode()),
                    (key('publication_contract', index_id), 0, stored(index)),
                    (key('publication_contract', receipt_id), 0, stored(run_receipt)),
                    (key('publication_contract', binding_id), 0, stored(binding)),
                    (key('payload_record', material_id), 4, stored(carrier)),
                    *[(key('publication_contract', cid), 0, stored(value)) for cid, value in (
                        (attempt_cid, attempt), (record_cid, terminal), (receipt_cid, receipt), (grant_cid, grant))],
                ])
            before = sha(database.read_bytes())
            observed = inventory(state, {'originalRun': ref}, 0)
            self.assertEqual(observed['status'], 'observed')
            self.assertEqual(observed['attempts'][0]['egressAdmissionCid'], egress_cid)
            self.assertEqual(observed['carrier']['physicalBytes'], len(physical))
            self.assertEqual(observed['carrier']['physicalSha256'], sha(physical))
            self.assertNotEqual(len(physical), len(delivered))
            self.assertEqual(sha(database.read_bytes()), before)
            issue = dict(publicOperationId='original-first', runRef=ref,
                         resultRef=dict(run=ref, resultName='answer'), expected=[{'id': 1}])
            wire = readback['wire']
            evidence = dict(firstQuery=dict(publicOperationId='original-first', completed=True, verified=True,
                runRefSha256=sha(wire(ref)), resultRefSha256=sha(wire(issue['resultRef'])),
                expectedSha256=sha(wire(issue['expected'])), actualSha256=sha(wire(issue['expected']))),
                latency=[], issuedOriginals=[issue])
            closed = priority(state, evidence)
            self.assertEqual(closed['status'], 'observed')
            original, = closed['originals']
            self.assertEqual(original['publicOperationIds'], ['original-first'])
            self.assertEqual(original['lineage']['submission']['key'], submitted)
            self.assertEqual(original['attempts'], observed['attempts'])
            self.assertEqual(original['carrier'], observed['carrier'])
            self.assertEqual(sha(database.read_bytes()), before)
            foreign = dict(evidence, issuedOriginals=[dict(issue, publicOperationId='unobserved')])
            self.assertEqual(priority(state, foreign)['status'], 'invalid')
            with closing(sqlite3.connect(database)) as connection, connection:
                connection.execute('UPDATE core_bytes SET payload = ? WHERE key = ?', (b'{}', run_locator))
            mismatched = priority(state, evidence)
            self.assertEqual(mismatched['status'], 'invalid')
            self.assertIn('locator and submitted intent differ', mismatched['reason'])
            with closing(sqlite3.connect(database)) as connection, connection:
                connection.execute('UPDATE core_bytes SET payload = ? WHERE key = ?', (locator_body.encode(), run_locator))
            file.write_bytes(b'X' + physical[1:])
            foreign_carrier = inventory(state, {'originalRun': ref}, 0)
            self.assertEqual(foreign_carrier['status'], 'invalid')
            self.assertIn('sealed carrier file bytes', foreign_carrier['reason'])
            file.write_bytes(physical)
            changes = [
                ('payload', index_key, identity('f').encode(), 'publication_contract'),
                ('key', locator_key, key('delivery_attempt', '6' * 64), 'attempt locator'),
                ('payload', usage_key, stored(dict(usage, delivery_attempt_cids=[identity('6')])), 'grant'),
                ('payload', manifest_key, stored(dict(manifest, results={'answer': dict(result_artifact_cid=identity('6'))})),
                 'named Result artifact'),
                # Equivalent decoded JSON is still not the raw clock selected by grant and receipt.
                ('payload', clock_key, stored(dict(egress_admission=raw_clock + ' ')), 'original clock, grant, receipt or bytes'),
            ]
            for column, original_key, changed_value, reason in changes:
                with self.subTest(reason=reason):
                    with closing(sqlite3.connect(database)) as connection, connection:
                        source = connection.execute(f'SELECT {column} FROM core_bytes WHERE key = ?', (original_key,)).fetchone()[0]
                        connection.execute(f'UPDATE core_bytes SET {column} = ? WHERE key = ?', (changed_value, original_key))
                    foreign = inventory(state, {'originalRun': ref}, 0)
                    self.assertEqual(foreign['status'], 'invalid')
                    self.assertIn(reason, foreign['reason'])
                    changed_key = changed_value if column == 'key' else original_key
                    with closing(sqlite3.connect(database)) as connection, connection:
                        connection.execute(f'UPDATE core_bytes SET {column} = ? WHERE key = ?', (source, changed_key))

            with patch.object(sys, 'path', [str(SCRIPT.parent), *sys.path]):
                compare = runpy.run_path(str(SCRIPT.with_name('benchmark-python-sqlite-delivery.py')))[
                    'original_delivery_population']
            initial = state / 'initial.sqlite3'
            initial.write_bytes(database.read_bytes())
            new_attempt, new_record, new_receipt, new_grant = (
                'sha256:' + sha(role.encode()) for role in ('new attempt', 'new record', 'new receipt', 'new grant'))
            # The fixture writes a second, distinct terminal population in a real SQLite database.
            new_admission = dict(admission, attempt_id='separate-attempt')
            new_clock = json.dumps(new_admission, separators=(',', ':'))
            new_egress = 'sha256:' + sha(new_clock.encode())
            new_lookup = key('delivery_attempt', sha(new_admission['attempt_id'].encode()))
            new_attempt_body = dict(attempt, attempt_id=new_admission['attempt_id'], delivery_attempt_cid=new_attempt,
                                    result_read_grant_cid=new_grant)
            new_terminal = dict(terminal, delivery_attempt_cid=new_attempt, delivery_record_cid=new_record,
                                result_delivery_receipt_cid=new_receipt)
            with closing(sqlite3.connect(database)) as connection, connection:
                connection.executemany('INSERT INTO core_bytes VALUES (?, ?, ?)', [
                    (key('client_local_read_evidence', identity('6')), 0, stored(dict(egress_admission=new_clock))),
                    (new_lookup, 0, new_attempt.encode()),
                    (key('delivery_record_head', new_attempt), 1, stored(new_terminal)),
                    (key('publication_contract', new_attempt), 0, stored(new_attempt_body)),
                    (key('publication_contract', new_record), 0, stored(new_terminal)),
                    (key('publication_contract', new_receipt), 0, stored(dict(receipt,
                        result_delivery_receipt_cid=new_receipt, egress_admission_cid=new_egress))),
                    (key('publication_contract', new_grant), 0, stored(dict(grant,
                        result_read_grant_cid=new_grant, egress_admission_cid=new_egress))),
                    (key('result_read_grant_usage', new_grant), 0, stored(dict(usage, grant_cid=new_grant,
                        delivery_attempt_cids=[new_attempt]))),
                ])
            observation = dict(lookupKey=new_lookup, deliveryAttemptCid=new_attempt)
            pins = [sha(path.read_bytes()) for path in (initial, database, file)]
            with (closing(sqlite3.connect(database.as_uri()+'?mode=ro', uri=True)) as donor,
                  closing(sqlite3.connect(initial.as_uri()+'?mode=ro', uri=True)) as baseline):
                custody = compare(donor, baseline, state, file, ref, observation)
                self.assertEqual(custody['completedAttemptCid'], new_attempt)
                self.assertEqual(custody['before']['attempts'], observed['attempts'])
                self.assertEqual(custody['before']['carrier'], custody['after']['carrier'])
                wrong = dict(lookupKey=locator_key, deliveryAttemptCid=attempt_cid)
                with self.assertRaisesRegex(ValueError, 'replaced its original seed delivery'):
                    compare(donor, baseline, state, file, ref, wrong)
                foreign_payload = state/'foreign-payload'
                foreign_payload.write_bytes(file.read_bytes())
                with self.assertRaisesRegex(ValueError, 'not the original sealed carrier'):
                    compare(donor, baseline, state, foreign_payload, ref, observation)
            self.assertEqual([sha(path.read_bytes()) for path in (initial, database, file)], pins)

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='actql-process-collector-fixture-')
        self.root = Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)

    def test_saved_history_writes_bound_attempt_before_interrupted_child(self):
        collect = runpy.run_path(str(SCRIPT))['collect_python_saved_run_history']
        manifest = {'module_sha256': 'b' * 64, 'image_sha256': 'c' * 64}
        cohort = 'd' * 64
        args = SimpleNamespace(source=SOURCE, history_through=None)

        def stop(_args, _consumer, output, name, fixture, selected):
            self.assertEqual(name, 'saved-run-history')
            self.assertEqual(fixture, 'scripts/fixtures/python-local-saved-run-history.py')
            self.assertEqual(selected, [str(self.root / 'state'), SOURCE, '1', '10', '100', '1000'])
            attempt = json.loads((output / 'history-attempt.json').read_text())
            self.assertEqual(attempt['kind'], 'ordinary-python-saved-history-attempt')
            self.assertEqual(attempt['sourceSha'], SOURCE)
            self.assertEqual(attempt['cohortSha256'], cohort)
            self.assertEqual(attempt['levels'], [1, 10, 100, 1000])
            self.assertEqual(attempt['moduleSha256'], manifest['module_sha256'])
            self.assertEqual(attempt['imageSha256'], manifest['image_sha256'])
            self.assertEqual(attempt['fixture']['expected'], [{'id': 1}])
            return {'code': -15, 'stderr': 'diagnostic stopped'}

        with patch.dict(collect.__globals__, {'run_python_diagnostic': stop}), patch('sys.stderr', io.StringIO()):
            self.assertEqual(collect(args, manifest, cohort, {}, self.root, self.root, self.root), 1)
        self.assertFalse((self.root / 'history-observation.json').exists())

    def native(self, fail_result=False, operations=False, fail_query=None, reuse_run=False, alter_result=False, slow_query=None):
        root = self.root
        consumer = root/'installed-native'
        packages = root/'packages'
        packages.mkdir()
        platform_key = 'darwin-arm64' if sys.platform == 'darwin' else 'linux-x64-gnu'
        manifest = dict(version='actql-native-cli-release/0.1', sourceSha=SOURCE,
                        platforms={platform_key:{}}, packages=[])
        code = NATIVE.replace("if (cwd.parent/'fail-result').exists():", 'if True:') if fail_result else NATIVE
        if operations:
            code=NATIVE_OPERATIONS.replace('FAIL_QUERY=None','FAIL_QUERY='+repr(fail_query)).replace('SLOW_QUERY=None','SLOW_QUERY='+repr(slow_query)).replace('REUSE_RUN=False','REUSE_RUN='+repr(reuse_run)).replace('FAIL_RESULT=False','FAIL_RESULT='+repr(fail_result)).replace('ALTER_RESULT=False','ALTER_RESULT='+repr(alter_result))
        for name, members in [('actql', {'bin/actql.mjs':code.encode()}),
                              ('@actql/cli-'+platform_key, {'bin/actql-native-client':b'synthetic artifact only'})]:
            filename = name.replace('@','').replace('/','-')+'.tgz'
            files = []
            with tarfile.open(packages/filename,'w:gz') as archive:
                for path, body in members.items():
                    mode = 0o755
                    item = tarfile.TarInfo('package/'+path);item.mode=mode;item.size=len(body)
                    archive.addfile(item,io.BytesIO(body))
                    prefix = consumer if name == 'actql' else consumer/'node_modules'/name
                    target=prefix/path;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(body);target.chmod(mode)
                    files.append(dict(path=path,bytes=len(body),mode=mode,sha256=sha(body)))
            raw=(packages/filename).read_bytes()
            manifest['packages'].append(dict(name=name,file=filename,bytes=len(raw),sha256=sha(raw),
                integrity='sha512-'+base64.b64encode(hashlib.sha512(raw).digest()).decode(),files=files))
        path=packages/'release.json';path.write_text(json.dumps(manifest))
        return path, consumer, None

    def python(self, fail_close=False, alter_on_close=False, priority=False, fail_query=None,
               repeat_reference=False, slow_query=None, failure_chain=False, small_queries=False,
               slow_first_result=False, slow_first_query=False, exit_during_result=False, pause_during_result=False,
               wrong_result_type=False, profiled_import=False, fail_result_at=None, package_version='0.0.1'):
        root=self.root
        environment=root/'venv'
        venv.EnvBuilder(with_pip=False, symlinks=True).create(environment)
        paths=json.loads(subprocess.check_output([str(environment/'bin/python'),'-I','-c',
            'import json,sysconfig;print(json.dumps(sysconfig.get_paths()))']))
        consumer=Path(paths['purelib'])
        packages=root/'packages';(packages/'wheels').mkdir(parents=True)
        key='darwin-arm64' if sys.platform=='darwin' else 'linux-x64'
        cohort=dict(source_sha=SOURCE,platform=key,package_version=package_version,wheels=[])
        code = PRIORITY_PYTHON if priority else PYTHON
        if slow_first_result or slow_first_query:
            # This clock is confined to the synthetic SDK child. The actual
            # parent wait and subprocess deadlines keep their real clocks.
            clock = (
                "import time\n"
                "clock_ns = time.perf_counter_ns()\n"
                "def controlled_clock_ns():\n"
                " global clock_ns\n"
                f" clock_ns += {CLOCK_STEP_NS}\n"
                " return clock_ns\n"
                "def delay(ns):\n"
                " global clock_ns\n"
                " clock_ns += ns\n"
                "time.perf_counter_ns = controlled_clock_ns\n"
            )
            code = clock + code
        if slow_first_result or fail_result_at is not None:
            original = " class Result:\n  def all(self):event('result');return [{'id':1}]"
            self.assertEqual(code.count(original), 1)
            code = code.replace(original,
                " result_reads=0\n"
                " class Result:\n"
                "  def all(self):\n"
                "   nonlocal result_reads\n"
                "   result_reads+=1\n"
                "   event('result')\n"
                + (f"   if result_reads==1:delay({SLOW_RESULT_NS})\n" if slow_first_result else '')
                + (f"   if result_reads=={fail_result_at}:raise chain_failure()\n" if fail_result_at is not None else '')
                + "   return [{'id':1}]")
        if slow_first_query:
            original = "  def all(self):event('submit');return [{'id':1}]"
            self.assertEqual(code.count(original), 1)
            code = code.replace(" class Query:\n", " query_reads=0\n class Query:\n", 1).replace(original,
                "  def all(self):\n"
                "   nonlocal query_reads\n"
                "   query_reads+=1\n"
                "   event('submit')\n"
                # The seed uses the first Query.all; the next is sampled.
                f"   if query_reads==2:delay({SLOW_QUERY_NS})\n"
                "   return [{'id':1}]")
        if exit_during_result:
            code = code.replace("  def all(self):event('result');return [{'id':1}]",
                "  def all(self):\n"
                "   marker=state/'first-result-returned'\n"
                "   if marker.exists():os._exit(9)\n"
                "   marker.touch();event('result');return [{'id':1}]")
        if pause_during_result:
            code = 'import time\n' + code.replace(
                "  def all(self):event('result');return [{'id':1}]",
                "  def all(self):\n"
                "   marker=state/'first-result-returned'\n"
                "   if marker.exists():\n"
                "    (state/'second-result-entered').touch()\n"
                "    time.sleep(15)\n"
                "    raise TimeoutError('fixture stop barrier expired')\n"
                "   marker.touch();event('result');return [{'id':1}]")
        if wrong_result_type:
            code = code.replace("event('result');return [{'id':1}]", "event('result');return [{'id':True}]")
        if profiled_import:
            code = 'import sys\nsys.setprofile(lambda *args: None)\n' + code
        if small_queries:
            fixtures = runpy.run_path(str(SCRIPT))['PYTHON_CASES']['queries']
            literal_rows = {'warm-join': [{'id': 1, 'label': 'joined'}], 'warm-decimal-sum': [{'total': '4.00'}],
                            'warm-union': [{'id': 1}, {'id': 2}], 'warm-parameters': [{'id': 7}],
                            'warm-unicode': [{'label': 'é😀'}]}
            answers = {'SELECT 1 AS id': [{'id': 1}], **{fixtures[key]['text']: value for key, value in literal_rows.items()}}
            code = code.replace(" def __init__(self):self.execution=Execution()\n  def all(self):event('submit');return [{'id':1}]",
                                " def __init__(self,value):self.execution=Execution();self.value=value\n  def all(self):event('submit');return self.value")
            code = code.replace("def sql(self,text,*,result=None):assert result in (None,'answer') and text=='SELECT 1 AS id';return Query()",
                                f"def sql(self,text,**options):\n   values={answers!r}\n   expected={{'parameters':{{'id':7}},'parameter_declarations':{{'id':{{'type':'number'}}}}}} if text=='SELECT @id AS id' else {{}}\n   assert options.pop('result')=='answer'\n   assert options==expected\n   assert text in values;event('sql:'+text);return Query(values[text])")
        if fail_query is not None:
            code = code.replace('FAIL_QUERY=None', f'FAIL_QUERY={fail_query}')
        if failure_chain or fail_result_at is not None:
            code += """
def chain_failure():
 error=RuntimeError('Synthetic uncertain read')
 error.code='ClientTransportUnknown'
 error.rows_yielded=0
 error.cleanup_pending=True
 error.attempt_id='synthetic-attempt'
 error.original_error=ValueError('Synthetic retained allocation')
 error.original_error.code='LocalFileError'
 error.cleanup_error=RuntimeError('Synthetic pending transport')
 error.__cause__=LookupError('Synthetic cause')
 error.__context__=ArithmeticError('Synthetic context')
 error.validation_error=ValueError('Synthetic validation')
 return error
"""
            code = code.replace("raise RuntimeError('Synthetic Unknown; no resend')", 'raise chain_failure()')
            if fail_result_at is None:
                code = code.replace("event('result');return", "event('result');raise chain_failure();return")
        if slow_query is not None:
            code = code.replace('SLOW_QUERY=None', f'SLOW_QUERY={slow_query}')
        if repeat_reference:
            code = code.replace('hashlib.sha256(str(value).encode())', "hashlib.sha256(b'0')")
        if fail_close:
            code = code.replace("if (state.parent/'fail-close').exists():", 'if True:')
        if alter_on_close:
            code = code.replace("event('close')", "event('close');Path(__file__).write_text(Path(__file__).read_text()+'\\n# altered on close\\n')")
        for distribution,members in [('actql',{'actql/__init__.py':code.encode()}),
                ('actql-sdk',{'actql_sdk/__init__.py':b'# Explicit synthetic SDK fixture\n'}),
                ('actql-local-runtime',{'actql_local_runtime/__init__.py':b'# No real runtime\n'})]:
            filename=distribution+'.whl';record=distribution.replace('-','_')+'.dist-info/RECORD'
            rows=[]
            with zipfile.ZipFile(packages/'wheels'/filename,'w') as archive:
                for path,body in members.items():
                    entry=zipfile.ZipInfo(path);entry.external_attr=(stat.S_IFREG|0o644)<<16;archive.writestr(entry,body)
                    target=consumer/path;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(body);target.chmod(0o644)
                    rows.append([path,'sha256='+base64.urlsafe_b64encode(hashlib.sha256(body).digest()).decode().rstrip('='),str(len(body))])
                stream=io.StringIO();writer=csv.writer(stream);writer.writerows([*rows,[record,'','']]);archive.writestr(record,stream.getvalue())
            raw=(packages/'wheels'/filename).read_bytes();cohort['wheels'].append(dict(distribution=distribution,file=filename,bytes=len(raw),sha256=sha(raw)))
        path=packages/'cohort.json';path.write_text(json.dumps(cohort))
        return path,consumer,environment

    def collector_args(self, adapter, fixture, operation, output, extra):
        manifest,consumer,environment=fixture
        args=[sys.executable,'-I','-B',str(SCRIPT),'--adapter',adapter,'--manifest',str(manifest),
              '--consumer',str(consumer),'--source',SOURCE,'--output',str(output),'--operation',operation,*extra]
        if environment:args+=['--venv',str(environment)]
        return args

    def collect(self, adapter, fixture, operation, output=None, extra=()):
        output=output or self.root/'measurement'
        result=subprocess.run(self.collector_args(adapter, fixture, operation, output, extra),
                              capture_output=True,text=True)
        path=output/'measurements.json'
        report=json.loads(path.read_text()) if path.exists() else None
        return result,report,output

    def test_native_cold_uses_actual_distinct_children_and_same_original(self):
        result,report,output=self.collect('native',self.native(),'cold-existing')
        self.assertEqual(result.returncode,0,result.stderr)
        rows=report['latency'][0]['samples'];self.assertEqual(len(rows),3)
        self.assertEqual(len({r['pid'] for r in rows}),3)
        self.assertNotIn(report['seed']['pid'],{r['pid'] for r in rows})
        self.assertEqual((output/'existing-state/events').read_text().splitlines(),['submit','result','result','result'])
        self.assertTrue(report['cleanup']['closed']);self.assertFalse(report['fullAcceptance'])
        self.assertIsNone(report['structuralCounters'])
        self.assertTrue(all(r['wallNs']>0 for r in rows))
        self.assertTrue(report['missing'])

    def test_native_initialization_has_distinct_states_and_is_not_warm_host(self):
        fixture=self.native()
        result,report,_=self.collect('native',fixture,'first-init')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(len({r['stateId'] for r in report['latency'][0]['samples']}),3)
        result,_,_=self.collect('native',fixture,'warm-select',self.root/'wrong-warm')
        self.assertNotEqual(result.returncode,0)
        self.assertIn('not retained-Host warm',result.stderr)

    def test_native_failure_keeps_actual_failed_sample_and_never_retries(self):
        result,report,output=self.collect('native',self.native(fail_result=True),'cold-existing')
        self.assertEqual(result.returncode,1,result.stderr)
        rows=report['latency'][0]['samples'];self.assertEqual(len(rows),1)
        self.assertFalse(rows[0]['verified']);self.assertGreater(rows[0]['wallNs'],0)
        self.assertTrue(report['cleanup']['closed'])
        self.assertEqual((output/'existing-state/events').read_text().splitlines(),['submit','result'])
        self.assertEqual(report['failedObservation']['commands'][0]['code'],1)

    def test_modified_installed_payload_refuses_before_execution(self):
        fixture=self.native();launcher=fixture[1]/'bin/actql.mjs';launcher.write_text(launcher.read_text()+'\n# altered\n')
        result,report,_=self.collect('native',fixture,'cold-existing')
        self.assertNotEqual(result.returncode,0);self.assertIsNone(report)

    def test_source_symlink_is_not_an_installed_consumer(self):
        manifest,consumer,environment=self.native()
        link=self.root/'linked-consumer';link.symlink_to(consumer,target_is_directory=True)
        result,report,_=self.collect('native',(manifest,link,environment),'first-init')
        self.assertNotEqual(result.returncode,0);self.assertIsNone(report)
        self.assertIn('source symlink',result.stderr)

    def test_python_warm_keeps_one_real_host_and_returns_cleanup(self):
        result,report,output=self.collect('python',self.python(),'warm-result')
        self.assertEqual(result.returncode,0,result.stderr)
        rows=report['latency'][0]['samples'];self.assertEqual(len(rows),3)
        self.assertEqual(len({r['pid'] for r in rows}),1);self.assertEqual(len({r['hostId'] for r in rows}),1)
        events=[json.loads(x) for x in (output/'existing-state/events').read_text().splitlines()]
        self.assertEqual([x['event'] for x in events],['open','submit','result','result','result','close'])
        self.assertEqual(report['protocol']['resultName'], 'answer')
        phase_rows = [json.loads(line) for line in report['observations'][0]['command']['stdout'].splitlines()]
        self.assertEqual([(row['phase'], row['event']) for row in phase_rows],
                         [('import', 'entered'), ('import', 'returned'),
                          ('open', 'entered'), ('open', 'returned'),
                          ('seed-result', 'entered'), ('seed-result', 'returned'),
                          *[('sample', event) for _ in range(3) for event in ('entered', 'returned')],
                          ('close', 'entered'), ('close', 'returned')])
        self.assertEqual([row['monotonicNs'] for row in phase_rows], sorted(row['monotonicNs'] for row in phase_rows))
        self.assertTrue(all(row['pid'] == rows[0]['pid'] for row in phase_rows))
        process = report['observations'][0]
        self.assertEqual(process['phases'], [{key: row[key] for key in ('phase', 'event', 'monotonicNs')}
                                             for row in phase_rows if row['phase'] != 'sample'])
        self.assertTrue(report['cleanup']['closed']);self.assertIsNone(report['databaseReads'])

    def test_python_join_and_aggregate_keep_the_same_retained_host(self):
        fixture = self.python(small_queries=True)
        for operation in ['warm-join', 'warm-union', 'warm-decimal-sum', 'warm-parameters', 'warm-unicode']:
            with self.subTest(operation=operation):
                result, report, output = self.collect('python', fixture, operation, self.root/operation)
                self.assertEqual(result.returncode, 0, result.stderr)
                rows = report['latency'][0]['samples']
                self.assertEqual(len(rows), 3)
                self.assertEqual(len({row['pid'] for row in rows}), 1)
                self.assertEqual(len({row['hostId'] for row in rows}), 1)
                events = [json.loads(line)['event'] for line in (output/'existing-state/events').read_text().splitlines()]
                self.assertEqual(events.count('open'), 1)
                self.assertEqual(events.count('submit'), 4)
                self.assertEqual(events.count('close'), 1)
                self.assertTrue(report['cleanup']['closed'])
                self.assertTrue(all(row['verified'] for row in rows))
                self.assertTrue(all(row['publicTiming']['kind']=='public-result' and
                    row['publicTiming']['startNs']<=row['publicTiming']['observedNs']<=row['publicTiming']['endNs']
                    and row['peakRssBytes']>0 for row in rows))

    def test_python_cold_retains_reference_without_another_submission(self):
        result,report,output=self.collect('python',self.python(),'cold-existing')
        self.assertEqual(result.returncode,0,result.stderr)
        rows=report['latency'][0]['samples'];self.assertEqual(len({r['pid']for r in rows}),3)
        original = report['seed']['originalRun']
        for row, observation in zip(rows, report['observations'], strict=True):
            actual, = observation['samples']
            self.assertEqual(row['originalRun'], original)
            self.assertEqual(actual['originalRun'], original)
            self.assertEqual(actual['publicTiming']['observedNs'], row['publicTiming']['observedNs'])
            self.assertLessEqual(actual['publicTiming']['endNs'], row['publicTiming']['closeStartNs'])
        events=[json.loads(x) for x in (output/'existing-state/events').read_text().splitlines()]
        self.assertEqual(sum(x['event']=='submit' for x in events),1)
        self.assertEqual(sum(x['event']=='attach' for x in events),3)
        self.assertEqual(sum(x['event']=='result' for x in events),3)
        self.assertEqual(sum(x['event']=='close' for x in events),4)

    def test_python_result_oracle_distinguishes_boolean_from_number(self):
        result, report, _ = self.collect('python', self.python(wrong_result_type=True), 'warm-result')
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        sample, = report['latency'][0]['samples']
        self.assertFalse(sample['verified'])
        self.assertEqual(sample['actualSha256'], sha(b'[{"id":true}]'))
        self.assertIn('materialized-row oracle differs', sample['error']['message'])

    def test_python_profiled_import_produces_no_ordinary_timing_samples(self):
        result, report, _ = self.collect('python', self.python(profiled_import=True), 'warm-result')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(report['latency'][0]['samples'], [])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertIn('latency must be unprofiled', report['failedObservation']['failure']['message'])

    def test_python_initialization_has_no_extra_saved_result_operation(self):
        result,report,output=self.collect('python',self.python(),'first-init')
        self.assertEqual(result.returncode,0,result.stderr)
        rows=report['latency'][0]['samples'];self.assertEqual(len({r['stateId']for r in rows}),3)
        for row, observation in zip(rows, report['observations'], strict=True):
            self.assertEqual(row['originalRun'], observation['originalRun'])
            events=[json.loads(x)['event']for x in (Path(row['stateId'])/'events').read_text().splitlines()]
            self.assertEqual(events,['open','submit','close'])

    def test_python_select_and_status_use_the_public_route_and_real_samples(self):
        fixture=self.python()
        for operation in ['warm-select','warm-status']:
            result,report,output=self.collect('python',fixture,operation,self.root/operation,
                                            extra=['--mode','final'] if operation=='warm-select' else ())
            self.assertEqual(result.returncode,0,result.stderr)
            count=100 if operation=='warm-select'else 3
            self.assertEqual(len(report['latency'][0]['samples']),count)
            events=[json.loads(x)['event']for x in (output/'existing-state/events').read_text().splitlines()]
            self.assertEqual(events.count('submit'),101 if operation=='warm-select'else 1)
            self.assertEqual(events.count('status'),0 if operation=='warm-select'else 4)
            self.assertEqual(events.count('result'),0)
            self.assertEqual(events[-1],'close')
            if operation == 'warm-select':
                self.assertEqual(report['observations'][0]['command']['stdout'], '')
            else:
                observed = report['observations'][0]
                self.assertEqual(observed['seedStatusRevision'], 7)
                raw = [json.loads(line) for line in (output/'0-samples.jsonl').read_text().splitlines()]
                self.assertEqual([row['statusRevision'] for row in observed['samples']], [7] * count)
                self.assertEqual([row['statusRevision'] for row in raw], [7] * count)
                self.assertEqual([row['statusRevision'] for row in report['latency'][0]['samples']], [7] * count)

    def test_final_retains_slow_success_while_diagnostic_stops(self):
        fixture = self.python(slow_first_result=True)
        for mode, count in [('diagnostic', 1), ('final', 100)]:
            with self.subTest(mode=mode):
                result, report, output = self.collect('python', fixture, 'warm-result',
                                                       self.root / mode, extra=['--mode', mode])
                self.assertEqual(result.returncode, 0, result.stderr)
                series = report['latency'][0]
                self.assertEqual(len(series['samples']), count)
                self.assertTrue(series['samples'][0]['verified'])
                self.assertGreaterEqual(series['samples'][0]['wallNs'], 100_000_000)
                self.assertEqual(series['stoppedEarly'], mode == 'diagnostic')
                raw = [json.loads(line) for line in (output/'0-samples.jsonl').read_bytes().splitlines()]
                self.assertEqual(len(raw), count)
                self.assertEqual([row['wallNs'] for row in raw], [row['wallNs'] for row in series['samples']])
                self.assertTrue(all(row['sourceSha'] == SOURCE and row['mode'] == mode for row in raw))
                process = report['observations'][0]
                self.assertEqual([phase['phase'] for phase in process['phases'][::2]],
                                 ['import', 'open', 'seed-result', 'close'])
                self.assertEqual(process['phases'][0]['monotonicNs'], process['publicTiming']['startNs'])
                self.assertEqual(process['phases'][-1]['monotonicNs'], process['publicTiming']['closeEndNs'])
                self.assertTrue(all(row['publicTiming']['startNs'] <= row['publicTiming']['publicReturnNs']
                                    <= row['publicTiming']['observedNs'] for row in raw))
                if mode == 'final':
                    self.assertEqual(process['command']['stdout'], '')
                self.assertTrue(report['cleanup']['closed'])
                self.assertFalse(report['fullAcceptance'])

    def check_slow_success_population(self, operation, fixture, delay_ns, event):
        for mode, count in [('diagnostic', 1), ('final', 100)]:
            with self.subTest(mode=mode):
                result, report, output = self.collect('python', fixture, operation,
                                                       self.root / mode, extra=['--mode', mode])
                self.assertEqual(result.returncode, 0, result.stderr)
                series = report['latency'][0]
                rows = series['samples']
                self.assertEqual([row['iteration'] for row in rows], list(range(count)))
                self.assertEqual([row['wallNs'] for row in rows],
                                 [delay_ns + 2 * CLOCK_STEP_NS, *[2 * CLOCK_STEP_NS] * (count - 1)])
                self.assertTrue(all(row['verified'] and row['completed'] for row in rows))
                self.assertEqual(series['stoppedEarly'], mode == 'diagnostic')
                self.assertTrue(report['cleanup']['closed'])
                self.assertTrue(report['functional']['rows'][0]['completed'])
                self.assertFalse(report['fullAcceptance'])
                child = json.loads((output/'0-child.json').read_bytes())
                self.assertEqual([row['wallNs'] for row in child['samples']], [row['wallNs'] for row in rows])
                events = [json.loads(line)['event'] for line in (output/'existing-state/events').read_text().splitlines()]
                self.assertEqual(events, ['open', 'submit', *[event] * count, 'close'])

    def test_final_retains_slow_result_success_while_diagnostic_stops(self):
        self.check_slow_success_population('warm-result', self.python(slow_first_result=True),
                                           SLOW_RESULT_NS, 'result')

    def test_final_retains_slow_query_success_while_diagnostic_stops(self):
        self.check_slow_success_population('warm-select', self.python(slow_first_query=True),
                                           SLOW_QUERY_NS, 'submit')

    def test_final_cold_keeps_30_distinct_waited_processes_for_same_saved_run(self):
        result, report, _ = self.collect('python', self.python(), 'cold-existing', extra=['--mode', 'final'])
        self.assertEqual(result.returncode, 0, result.stderr)
        series = report['latency'][0]
        rows = series['samples']
        self.assertEqual([row['iteration'] for row in rows], list(range(30)))
        self.assertFalse(series['stoppedEarly'])
        self.assertEqual(len({row['pid'] for row in rows} | {report['seed']['pid']}), 31)
        self.assertTrue(all(row['verified'] for row in rows))
        self.assertEqual([item['originalRun'] for item in report['observations']], [report['seed']['originalRun']] * 30)
        self.assertTrue(all(item['cleanup']['closed'] and item['command']['code'] == 0
                            for item in report['observations']))
        self.assertTrue(all(row['wallNs'] > child['command']['wallNs']
                            for row, child in zip(rows, report['observations'], strict=True)))
        self.assertFalse(report['fullAcceptance'])

    def test_release_cold_time_is_the_actual_child_wait_through_first_close(self):
        result, report, output = self.collect('python', self.python(package_version='0.0.3'), 'first-init',
            extra=['--mode', 'final', '--load', 'isolated'])
        self.assertEqual(result.returncode, 0, result.stderr)
        rows = report['latency'][0]['samples']
        self.assertEqual(len(rows), 30)
        self.assertEqual(len({row['pid'] for row in rows}), 30)
        for row, original in zip(rows, report['observations'], strict=True):
            index = row['iteration']
            wait = json.loads((output/f'{index}.command.json').read_bytes())
            child = json.loads((output/f'{index}-child.json').read_bytes())
            self.assertEqual(wait, original['command'])
            self.assertEqual(row['wallNs'], wait['endedNs'] - wait['startedNs'])
            self.assertEqual(row['pid'], wait['pid'])
            timing = child['publicTiming']
            self.assertEqual(row['publicTiming'], timing)
            self.assertLessEqual(wait['startedNs'], timing['startNs'])
            self.assertLessEqual(timing['closeEndNs'], timing['endNs'])
            self.assertLessEqual(timing['endNs'], wait['endedNs'])
            self.assertTrue(row['verified'] and child['cleanup']['closed'] and wait['code'] == 0)

    def test_final_retains_twelve_successes_and_original_thirteenth_failure(self):
        fixture = self.python(slow_first_result=True, fail_result_at=13)
        result, report, output = self.collect('python', fixture, 'warm-result', extra=['--mode', 'final'])
        self.assertNotEqual(result.returncode, 0)
        series = report['latency'][0]
        rows = series['samples']
        self.assertEqual([row['iteration'] for row in rows], list(range(13)))
        self.assertEqual(rows[0]['wallNs'], SLOW_RESULT_NS + 2 * CLOCK_STEP_NS)
        self.assertTrue(all(row['verified'] and row['completed'] for row in rows[:12]))
        failure = rows[12]
        self.assertEqual((failure['verified'], failure['completed']), (False, False))
        self.assertTrue(series['stoppedEarly'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertFalse(report['fullAcceptance'])
        child = report['failedObservation']
        self.assertEqual(child['command']['code'], 1)
        self.assertEqual(child['samples'][12]['error'], failure['error'])
        self.assertTrue(child['cleanup']['closed'])
        error = failure['error']
        self.assertEqual((error['code'], error['rows_yielded'], error['cleanup_pending']),
                         ('ClientTransportUnknown', 0, True))
        cause = error['errorChain'][error['causes']['original_error']]
        self.assertEqual((cause['code'], cause['message']), ('LocalFileError', 'Synthetic retained allocation'))
        self.assertFalse(error['errorChainTruncated'])
        self.assertEqual(json.loads((output/'0-child.json').read_bytes())['samples'], child['samples'])
        events = [json.loads(line)['event'] for line in (output/'existing-state/events').read_text().splitlines()]
        self.assertEqual(events, ['open', 'submit', *['result'] * 13, 'close'])

    def check_release_preflight_population(self, operation, fixture, delay_ns, event):
        controls = ((['--mode', 'diagnostic', '--load', 'isolated'], 1),
                    (['--mode', 'diagnostic', '--load', 'isolated', '--release-preflight'], 3))
        for flags, expected in controls:
            with self.subTest(mode=flags[-1], operation=operation):
                selected = expected == 3
                result, report, output = self.collect('python', fixture, operation,
                    self.root / ('release-preflight' if selected else 'diagnostic'), extra=flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                series = report['latency'][0]
                rows = series['samples']
                self.assertEqual([row['iteration'] for row in rows], list(range(expected)))
                # The selected collector observes the actual public return
                # before recording the sample end on the same child clock.
                span = 2 * CLOCK_STEP_NS
                self.assertEqual([row['wallNs'] for row in rows], [delay_ns + span, *[span] * (expected - 1)])
                self.assertEqual(series['stoppedEarly'], not selected)
                self.assertEqual(report['protocol'].get('releasePreflight'), True if selected else None)
                self.assertTrue(report['functional']['rows'][0]['completed'])
                self.assertTrue(report['cleanup']['closed'])
                self.assertFalse(report['fullAcceptance'])
                raw = [json.loads(line) for line in (output/'0-samples.jsonl').read_bytes().splitlines()]
                self.assertEqual([row['wallNs'] for row in raw], [row['wallNs'] for row in rows])
                self.assertTrue(all(row['mode'] == 'diagnostic' and row['verified'] for row in raw))
                child = json.loads((output/'0-child.json').read_bytes())
                self.assertTrue(child['cleanup']['closed'])
                events = [json.loads(line)['event'] for line in (output/'existing-state/events').read_text().splitlines()]
                self.assertEqual(events, ['open', 'submit', *[event] * expected, 'close'])

    def test_release_preflight_retains_three_verified_slow_result_samples(self):
        self.check_release_preflight_population('warm-result', self.python(slow_first_result=True),
                                                SLOW_RESULT_NS, 'result')

    def test_release_preflight_retains_three_verified_slow_query_samples(self):
        self.check_release_preflight_population('warm-select', self.python(slow_first_query=True),
                                                SLOW_QUERY_NS, 'submit')

    def test_release_preflight_refuses_other_modes_and_retains_a_failed_original_prefix(self):
        fixture = self.python(exit_during_result=True)
        for flags in (['--mode', 'final', '--load', 'isolated'], ['--mode', 'diagnostic', '--load', 'concurrent']):
            result, report, output = self.collect('python', fixture, 'warm-result',
                self.root / '-'.join(flags[1::2]), extra=[*flags, '--release-preflight'])
            self.assertNotEqual(result.returncode, 0)
            self.assertIsNone(report)
            self.assertFalse(output.exists())
        result, report, output = self.collect('python', fixture, 'warm-result',
            extra=['--mode', 'diagnostic', '--load', 'isolated', '--release-preflight'])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(report['latency'][0]['samples']), 1)
        self.assertEqual(report['failedObservation']['command']['code'], 9)
        self.assertFalse(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])

    def test_release_preflight_replays_original_short_processes_before_formal_wait(self):
        # A synthetic SDK fixture supplies distinct fresh Run refs and real
        # subprocess/receipt files. The collector and RC verifier are unmodified.
        owner = self.python.__func__.__globals__
        fixture = owner['PYTHON']
        query = "  def all(self):event('submit');return [{'id':1}]"
        self.assertEqual(fixture.count(query), 1)
        sequenced = fixture.replace(" class Query:\n", " query_reads=0\n class Query:\n", 1).replace(query,
            "  def all(self):\n"
            "   nonlocal query_reads\n"
            "   query_reads+=1\n"
            "   if query_reads>1:self.execution.ref=dict(ref,runDefinitionCid='sha256:'+format(query_reads,'064x'))\n"
            "   event('submit');return [{'id':1}]")
        with patch.dict(owner, PYTHON=sequenced):
            selected = self.python()
        operations = ('warm-select', 'warm-result', 'cold-existing', 'first-init')
        for operation in operations:
            result, report, _ = self.collect('python', selected, operation, self.root/'public-short'/operation,
                extra=['--mode', 'diagnostic', '--load', 'isolated', '--release-preflight'])
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(len(report['latency'][0]['samples']), 3)
        interpreter = str(selected[2].resolve()/'bin/python')
        selectors = dict(sourceSha=SOURCE, cohortSha256=report['cohortSha256'],
                         interpreter=interpreter, originalRoot=str(self.root.resolve()))
        end = max(json.loads(path.read_bytes())['endedNs']
                  for path in (self.root/'public-short').glob('*/*.command.json'))
        verifier = SCRIPT.with_name('python-release-candidate.mjs').resolve().as_uri()
        program = f'''
          import {{verifyRetainedPythonShortSamples}} from {verifier!r};
          const [root, identity, firstWait] = process.argv.slice(1);
          console.log(JSON.stringify(await verifyRetainedPythonShortSamples(root, JSON.parse(identity), Number(firstWait))));
        '''
        def check(first_wait=end+1, identity=selectors):
            return subprocess.run(['node', '--input-type=module', '-e', program,
                                   str(self.root), json.dumps(identity), str(first_wait)],
                                  capture_output=True, text=True, timeout=10)

        admitted = check()
        self.assertEqual(admitted.returncode, 0, admitted.stderr)
        proof = json.loads(admitted.stdout)
        self.assertEqual([row['operation'] for row in proof], list(operations))
        self.assertEqual([len(row['receipts']) for row in proof], [1, 1, 4, 3])
        self.assertTrue(all('streamSha256' in row for row in proof[:2]))
        wrong = check(identity=dict(selectors, cohortSha256='f' * 64))
        self.assertNotEqual(wrong.returncode, 0)
        self.assertIn('Foreign Python short preflight', wrong.stderr)
        overlap = check(first_wait=end-1)
        self.assertNotEqual(overlap.returncode, 0)
        self.assertIn('did not finish before original public timing', overlap.stderr)

        stream = self.root/'public-short/warm-result/0-samples.jsonl'
        archived = stream.read_bytes()
        try:
            stream.write_bytes(archived.replace(SOURCE.encode(), ('f' * 40).encode(), 1))
            altered = check()
            self.assertNotEqual(altered.returncode, 0)
            self.assertIn('Invalid original short sample stream', altered.stderr)
        finally:
            stream.write_bytes(archived)
        wait = self.root/'public-short/cold-existing/seed.command.json'
        archived = wait.read_bytes()
        try:
            wait.unlink()
            absent = check()
            self.assertNotEqual(absent.returncode, 0)
            self.assertIn('Incomplete short child and wait receipts', absent.stderr)
        finally:
            wait.write_bytes(archived)

    def test_interrupted_python_warm_child_retains_raw_prefix_without_close_or_acceptance(self):
        fixture = self.python(exit_during_result=True)
        result, report, output = self.collect('python', fixture, 'warm-result', extra=['--mode', 'final'])
        self.assertNotEqual(result.returncode, 0)
        series = report['latency'][0]
        self.assertTrue(series['stoppedEarly'])
        self.assertEqual(len(series['samples']), 1)
        self.assertTrue(series['samples'][0]['verified'])
        self.assertFalse(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertFalse(report['fullAcceptance'])
        self.assertEqual(report['failedObservation']['command']['code'], 9)
        self.assertEqual(len((output/'0-samples.jsonl').read_bytes().splitlines()), 1)
        self.assertFalse((output/'0-child.json').exists())

    def test_stopped_collector_preserves_bound_report_and_original_warm_prefix(self):
        fixture = self.python(pause_during_result=True)
        output = self.root / 'measurements/warm-result'
        marker = output / 'existing-state/second-result-entered'
        args = self.collector_args('python', fixture, 'warm-result', output, ('--mode','final','--load','isolated'))
        with subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              text=True, start_new_session=True) as collector:
            deadline = time.monotonic() + 5
            while not marker.exists() and collector.poll() is None and time.monotonic() < deadline:
                time.sleep(0.01)
            entered = marker.is_file()
            if collector.poll() is None:
                os.killpg(collector.pid, signal.SIGTERM)
            stdout, stderr = collector.communicate(timeout=5)
        self.assertTrue(entered, stdout + stderr)
        self.assertEqual(collector.returncode, -signal.SIGTERM)
        self.assertFalse((output / '0-child.json').exists())
        self.assertFalse((output / '0.command.json').exists())
        raw, = map(json.loads, (output / '0-samples.jsonl').read_text().splitlines())
        self.assertEqual(raw['iteration'], 0)
        self.assertTrue(raw['verified'])

        report = json.loads((output/'measurements.json').read_bytes())
        self.assertEqual(report['sourceSha'], SOURCE)
        self.assertFalse(report['cleanup']['closed'])
        self.assertFalse(report['installedPayloadsUnchanged'])
        self.assertEqual(report['latency'][0]['samples'], [])
        stage = self.root / 'stage.json'
        stage.write_text(json.dumps({'sourceSha': SOURCE, 'python': {'manifestSha256': report['cohortSha256']}}))
        platform = json.loads(fixture[0].read_bytes())['platform']
        assessed = subprocess.run(['node', str(SCRIPT.with_name('operation-performance.mjs')), '--python-release', str(stage),
            '--platform', platform, '--measurements', str(output.parent)], capture_output=True, text=True, timeout=10)
        self.assertEqual(assessed.returncode, 1, assessed.stderr)
        verdict = json.loads(assessed.stdout)
        self.assertFalse(verdict['fullPerformanceAccepted'])
        gate = verdict['gates']['warm-result']
        self.assertEqual(gate['status'], 'incomplete')
        self.assertEqual(gate['summary']['count'], 0)
        self.assertEqual(gate['warmSampleStream']['completeRows'], 1)
        self.assertIn('original child receipt for the warm JSONL samples', gate['warmSampleStream']['missing'])

    def test_linux_python_cohort_uses_wheel_platform_not_native_package_role(self):
        manifest, consumer, _ = self.python()
        fixture = json.loads(manifest.read_bytes())
        verify_packages = runpy.run_path(str(SCRIPT))['verify_packages']
        with patch.dict(verify_packages.__globals__, {'platform_key': lambda: 'linux-x64-gnu'}):
            fixture['platform'] = 'linux-x64'
            manifest.write_text(json.dumps(fixture))
            observed, _, inventory = verify_packages('python', manifest, consumer, SOURCE)
            self.assertEqual(observed['platform'], 'linux-x64')
            self.assertIn('actql/__init__.py', inventory)
            fixture['platform'] = 'linux-x64-gnu'
            manifest.write_text(json.dumps(fixture))
            with self.assertRaisesRegex(AssertionError, 'Wrong ordinary Python wheel platform'):
                verify_packages('python', manifest, consumer, SOURCE)

    def test_wrong_source_refuses_before_any_execution(self):
        fixture=self.python();manifest=json.loads(fixture[0].read_text());manifest['source_sha']='b'*40
        fixture[0].write_text(json.dumps(manifest))
        result,report,_=self.collect('python',fixture,'first-init')
        self.assertNotEqual(result.returncode,0);self.assertIsNone(report)

    def test_python_failed_close_cannot_qualify_successful_rows(self):
        result,report,_=self.collect('python',self.python(fail_close=True),'first-init')
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertFalse(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertEqual(len(report['latency'][0]['samples']),1)
        trace = report['failedObservation']['command']['stdout']
        self.assertEqual([(row['phase'], row['event']) for row in map(json.loads, trace.splitlines())][-2:],
                         [('close', 'entered'), ('close', 'failed')])
        self.assertFalse(report['latency'][0]['samples'][0]['verified'])

    def test_payload_changed_during_close_invalidates_functional_completion(self):
        fixture=self.python(alter_on_close=True)
        installed=fixture[1]/'actql/__init__.py';before=installed.read_bytes()
        result,report,_=self.collect('python',fixture,'warm-result')
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertNotEqual(installed.read_bytes(),before)
        self.assertTrue(report['cleanup']['closed'])
        self.assertEqual(len(report['latency'][0]['samples']),3)
        self.assertTrue(all(row['verified'] for row in report['latency'][0]['samples']))
        self.assertIn('Installed payload differs',report['packageFailure'])
        self.assertFalse(report['installedPayloadsUnchanged'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertNotIn('actualSha256',report['functional']['rows'][0])
        self.assertFalse(report['fullAcceptance'])

    def test_existing_assessor_keeps_selected_process_success_incomplete(self):
        result,report,output=self.collect('native',self.native(),'first-init')
        self.assertEqual(result.returncode,0,result.stderr)
        original=(output/'measurements.json').read_bytes()
        # Fixed assessor vectors, not runtime performance observations. The
        # synthetic CLI fixture's real startup can vary under load;
        # that must not make this missing-evidence assertion nondeterministic.
        # Keep the original collector report untouched in either case.
        for wall_ns,expected in [(100_000_000,'incomplete'),(5_001_000_000,'failed')]:
            with self.subTest(wall_ns=wall_ns):
                vector=json.loads(original)
                for series in vector['latency']:
                    for row in series['samples']:
                        row['wallNs']=wall_ns
                        row['publicTiming']=dict(kind='cli-result-exit',startNs=0,
                            exitNs=wall_ns//2,observedNs=3*wall_ns//4,endNs=wall_ns)
                path=output/f'synthetic-assessor-{wall_ns}.json'
                path.write_text(json.dumps(vector))
                assessment=subprocess.run(['node',str(SCRIPT.with_name('operation-performance.mjs')),
                    '--input',str(path)],capture_output=True,text=True)
                self.assertEqual(assessment.returncode,1,assessment.stderr)
                body=json.loads(assessment.stdout)
                self.assertEqual(body['status'],expected)
                for section in ['structure','history','chunks','boundaries']:
                    self.assertIn(section,body['missing'])
        self.assertEqual((output/'measurements.json').read_bytes(),original)

    def test_python_priority_varies_new_runs_and_reads_their_same_originals(self):
        result,report,output=self.collect('python',self.python(priority=True),'warm-select',
            extra=['--selection','priority-transition'])
        self.assertEqual(result.returncode,0,result.stderr)
        new,saved=report['latency'];first=report['firstQuery']
        self.assertEqual([row['operation'] for row in report['latency']],['warm-select','warm-result'])
        self.assertEqual([len(row['samples']) for row in report['latency']],[3,3])
        samples=[first,*new['samples'],*saved['samples']]
        child=json.loads((output/'priority-child.json').read_text())
        self.assertEqual([row['publicOperationId'] for row in child['issuedOriginals']],
                         [row['publicOperationId'] for row in [child['firstQuery'], *child['latency'][0]['samples']]])
        custody=json.loads((output/'priority-durable-originals.json').read_text())
        self.assertEqual(custody, report['durableOriginals'])
        self.assertEqual(custody['childSha256'], sha((output/'priority-child.json').read_bytes()))
        self.assertEqual(custody['status'], 'missing')
        stream=[json.loads(line) for line in (output/'priority-samples.jsonl').read_text().splitlines()]
        self.assertEqual(stream,[dict(operation='first-query',**child['firstQuery']),*(
            dict(operation=series['operation'],**row)
            for series in child['latency'] for row in series['samples'])])
        self.assertEqual(len({row['pid'] for row in samples}),1)
        self.assertEqual(first['pid'],report['command']['pid'])
        self.assertEqual(len({row['hostId'] for row in samples}),1)
        self.assertEqual(len({row['stateId'] for row in samples}),1)
        self.assertEqual(len({row['publicOperationId'] for row in samples}),7)
        self.assertEqual(len({row['runRefSha256'] for row in [first,*new['samples']]}),4)
        self.assertEqual([row['resultRefSha256'] for row in saved['samples']],
                         [row['resultRefSha256'] for row in new['samples']])
        self.assertNotIn(first['resultRefSha256'],{row['resultRefSha256'] for row in saved['samples']})
        events=[json.loads(x) for x in (output/'new-state/events').read_text().splitlines()]
        self.assertEqual([row['value'] for row in events if row['event']=='submit'],[0,1,2,3])
        self.assertEqual([row['value'] for row in events if row['event']=='result'],[1,2,3])
        self.assertEqual(report['publicCallAttempts'],dict(open=1,sql=4,savedResultAll=3,close=1))
        self.assertTrue(all(row['completed'] for row in report['functional']['rows']))
        self.assertEqual([row['fixtureSha256'] for row in report['functional']['rows']],
                         [row['fixtureSha256'] for row in report['latency']])
        self.assertIsNone(report['population']);self.assertIsNone(report['structuralCounters'])
        self.assertNotIn('noCompetingLargeBuild',report['priorityConditions'])
        assessment_input=output/'priority-input.json'
        assessment_input.write_text(json.dumps(dict(sourceSha=SOURCE,platforms=dict(python=[report]))))
        assessed=subprocess.run(['node',str(SCRIPT.with_name('operation-performance.mjs')),
            '--priority-transition',str(assessment_input)],capture_output=True,text=True)
        self.assertEqual(assessed.returncode,1,assessed.stderr)
        body=json.loads(assessed.stdout);self.assertEqual(body['status'],'incomplete')
        for operation in ['warm-select','warm-result']:
            self.assertEqual(body['gates']['python']['checks'][operation+' workload']['status'],'passed')
            self.assertNotIn(f'python: {operation}: functional population binding',body['missing'])
        self.assertIn('python: actual guaranteesUnchanged observation',body['missing'])
        self.assertIn('python: closed original Python priority Run, submission and delivery custody',body['missing'])

    def test_python_priority_final_has_real_100_samples_per_route(self):
        # Fast explicit synthetic processes establish collector coverage only.
        result,report,output=self.collect('python',self.python(priority=True),'warm-select',
            extra=['--selection','priority-transition','--mode','final'])
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual([len(row['samples']) for row in report['latency']],[100,100])
        new,saved=report['latency']
        self.assertEqual(len({row['querySha256'] for row in new['samples']}),100)
        self.assertEqual(len({row['runRefSha256'] for row in new['samples']}),100)
        self.assertEqual(len({row['resultRefSha256'] for row in saved['samples']}),3)
        self.assertEqual(report['publicCallAttempts'],dict(open=1,sql=101,savedResultAll=100,close=1))
        events=[json.loads(x) for x in (output/'new-state/events').read_text().splitlines()]
        self.assertEqual(sum(row['event']=='submit' for row in events),101)
        self.assertEqual(sum(row['event']=='result' for row in events),100)
        self.assertFalse(report['fullAcceptance'])

    def test_python_priority_unknown_stops_without_inheriting_prior_identity(self):
        result,report,output=self.collect('python',self.python(priority=True,fail_query=2),'warm-select',
            extra=['--selection','priority-transition'])
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertEqual(len(report['latency']),1)
        rows=report['latency'][0]['samples'];self.assertEqual(len(rows),2)
        self.assertTrue(rows[0]['verified']);self.assertFalse(rows[1]['verified'])
        tail=json.loads((output/'priority-samples.jsonl').read_text().splitlines()[-1])
        self.assertEqual(tail['publicOperationId'],rows[1]['publicOperationId'])
        self.assertEqual(tail['error'],rows[1]['error'])
        self.assertFalse(tail['verified'])
        for key in ['runRefSha256','resultRefSha256','actualSha256']:
            self.assertNotIn(key,rows[1])
        self.assertIn('Unknown',report['firstFailure']['message'])
        self.assertEqual(report['publicCallAttempts'],dict(open=1,sql=3,savedResultAll=0,close=1))
        self.assertTrue(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        events=[json.loads(x) for x in (output/'new-state/events').read_text().splitlines()]
        self.assertEqual([row['value'] for row in events if row['event']=='failed-submit'],[2])
        self.assertEqual([row['value'] for row in events if row['event']=='submit'],[0,1])

    def test_python_failure_chain_is_bounded_and_does_not_call_properties(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location('collector_failure',SCRIPT)
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
        class StoredFailure(Exception):
            @property
            def cleanup_error(self):raise AssertionError('Must not invoke an SDK property')
            def __str__(self):raise AssertionError('Must not invoke an exception formatter')
        original=StoredFailure('x'*4096)
        current=original
        for index in range(10):
            current.original_error=ValueError(str(index));current=current.original_error
        original.validation_error=original
        report=module.python_failure(original)
        self.assertEqual(len(report['errorChain']),8)
        self.assertTrue(report['errorChainTruncated'])
        self.assertEqual(len(report['message']),2048)
        self.assertEqual(report['causes']['validation_error'],0)
        self.assertNotIn('cleanup_error',report['causes'])
        self.assertIsNone(report['code'])
        json.dumps(report)

    def test_python_failure_causes_survive_both_process_collectors(self):
        for priority in (False, True):
            with self.subTest(priority=priority), tempfile.TemporaryDirectory() as directory:
                original_root=self.root;self.root=Path(directory)
                try:
                    fixture=self.python(priority=priority, fail_query=2 if priority else None,
                                        failure_chain=True, fail_close=True)
                    result,report,output=self.collect('python',fixture,
                        'warm-select' if priority else 'warm-result',
                        extra=['--selection','priority-transition'] if priority else [])
                finally:self.root=original_root
                self.assertEqual(result.returncode,1,result.stderr)
                failure=report['latency'][0]['samples'][-1]['error']
                self.assertEqual(failure['code'],'ClientTransportUnknown')
                self.assertEqual(failure['rows_yielded'],0)
                self.assertTrue(failure['cleanup_pending'])
                self.assertEqual(failure['attempt_id'],'synthetic-attempt')
                chain=failure['errorChain'];links=chain[0]['causes']
                self.assertEqual(chain[links['original_error']]['code'],'LocalFileError')
                self.assertEqual(chain[links['cleanup_error']]['message'],'Synthetic pending transport')
                self.assertEqual(chain[links['__cause__']]['name'],'LookupError')
                self.assertEqual(chain[links['__context__']]['name'],'ArithmeticError')
                self.assertEqual(chain[links['validation_error']]['message'],'Synthetic validation')
                self.assertFalse(report['cleanup']['closed'])
                cleanup=report['cleanup'] if priority else report['failedObservation']['cleanup']
                self.assertEqual(cleanup['failure']['message'],'Synthetic cleanup pending')
                self.assertTrue(all(not row['completed'] for row in report['functional']['rows']))
                state=output/('new-state' if priority else 'existing-state')
                events=[json.loads(line) for line in (state/'events').read_text().splitlines()]
                self.assertEqual(sum(row['event']=='close' for row in events),1)
                self.assertEqual(sum(row['event']=='submit' for row in events),2 if priority else 1)

    def test_python_priority_reused_run_refuses_instead_of_counting_a_new_run(self):
        result,report,_=self.collect('python',self.python(priority=True,repeat_reference=True),'warm-select',
            extra=['--selection','priority-transition'])
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertIn('reused',report['firstFailure']['message'])
        self.assertEqual(len(report['latency'][0]['samples']),1)
        self.assertFalse(report['latency'][0]['samples'][0]['verified'])
        self.assertEqual(report['publicCallAttempts']['savedResultAll'],0)

    def test_python_priority_package_and_cleanup_failures_invalidate_both_routes(self):
        for name,options in [('package',dict(alter_on_close=True)),('cleanup',dict(fail_close=True))]:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as directory:
                original_root=self.root;self.root=Path(directory)
                try:
                    result,report,output=self.collect('python',self.python(priority=True,**options),'warm-select',
                        extra=['--selection','priority-transition'])
                finally:self.root=original_root
                self.assertEqual(result.returncode,1,result.stderr)
                self.assertEqual(len(report['functional']['rows']),2)
                self.assertTrue(all(not row['completed'] and 'actualSha256' not in row
                                    for row in report['functional']['rows']))
                if name=='package':
                    self.assertTrue(report['cleanup']['closed']);self.assertTrue(report['packageFailure'])
                else:
                    self.assertFalse(report['cleanup']['closed'])
                    self.assertNotIn('durableOriginals', report)
                    self.assertFalse((output/'priority-durable-originals.json').exists())

    def test_python_priority_obvious_slow_sample_stops_before_more_work(self):
        result,report,_=self.collect('python',self.python(priority=True,slow_query=1),'warm-select',
            extra=['--selection','priority-transition'])
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(len(report['latency']),1)
        series=report['latency'][0];self.assertEqual(len(series['samples']),1)
        self.assertGreaterEqual(series['samples'][0]['wallNs'],5_000_000_000)
        self.assertTrue(series['stoppedEarly']);self.assertTrue(report['cleanup']['closed'])
        self.assertEqual(report['publicCallAttempts']['savedResultAll'],0)

    def test_priority_cli_omits_operation_and_refuses_native(self):
        fixture=self.python(priority=True)
        manifest,consumer,environment=fixture;output=self.root/'without-operation'
        result=subprocess.run([sys.executable,'-I','-B',str(SCRIPT),'--adapter','python',
            '--manifest',str(manifest),'--consumer',str(consumer),'--venv',str(environment),
            '--source',SOURCE,'--output',str(output),'--selection','priority-transition'],
            capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(len(json.loads((output/'measurements.json').read_text())['latency']),2)
        # Reject a CLI process as a retained Python Host before any product call.
        with tempfile.TemporaryDirectory() as directory:
            original_root=self.root;self.root=Path(directory)
            try:
                result,report,_=self.collect('native',self.native(),'warm-select',
                    extra=['--selection','priority-transition'])
            finally:self.root=original_root
        self.assertNotEqual(result.returncode,0);self.assertIsNone(report)


    def test_native_operations_variation_originals_and_actual_children(self):
        result,report,output=self.collect('native',self.native(operations=True),'cold-existing',
            extra=['--selection','native-operations'])
        # Ordinary operation is deliberately incompatible; no command ran.
        self.assertNotEqual(result.returncode,0);self.assertIsNone(report)
        fixture=self.native_operations_fixture_in_subdirectory()
        result,report,output=self.collect_native_operations(fixture,self.root/'native-measured')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual([r['operation']for r in report['latency']],['cold-new-run','cold-result'])
        events=[json.loads(x)for x in(output/'new-state/events').read_text().splitlines()]
        self.assertEqual([(r['kind'],r['value'])for r in events],[('run',0),('run',1),('run',2),('run',3),('result',1),('result',2),('result',3)])
        self.assertEqual(len({r['pid']for r in events}),7)
        rows=[r for series in report['latency']for r in series['samples']]
        self.assertEqual(len({r['publicOperationId']for r in rows}),6)
        self.assertEqual(len({r['runRefSha256']for r in rows[:3]}),3)
        self.assertEqual([r['runRefSha256']for r in rows[:3]],[r['runRefSha256']for r in rows[3:]])
        self.assertTrue(all(r['wallNs']>=r['childWallNs']>0 for r in rows))
        first=report['firstQuery'];self.assertEqual(first['publicRunId'],first['publicResponse']['run']['run_id'])
        for index,row in enumerate([first]+rows[:3]):
            name='first'if index==0 else f'new-{index-1}'
            query=(output/'new-state'/(name+'.aql')).resolve()
            self.assertEqual(row['command']['cwd'],row['stateId'])
            self.assertEqual(row['command']['args'],['run',name+'.aql','--output',name+'.jsonl','--json'])
            self.assertEqual(row['queryPath'],str(query))
            self.assertEqual(row['queryFileSha256'],sha(query.read_bytes()))
            self.assertEqual(row['outputPath'],row['publicResponse']['deliveries'][0]['request']['path'])
            self.assertEqual(json.loads(row['command']['stdout']),row['publicResponse'])
        self.assertTrue(report['cleanup']['closed']);self.assertTrue(report['installedPayloadsUnchanged'])
        self.assertTrue(all(r['completed']for r in report['functional']['rows']))
        self.assertIsNone(report['structuralCounters']);self.assertIsNone(report['population'])
        self.assertFalse(report['fullPerformanceAccepted'])
        assessor=Path(__file__).with_name('operation-performance.mjs')
        assessed=subprocess.run(['node',str(assessor),'--native-operations',str(output/'measurements.json')],capture_output=True,text=True)
        self.assertEqual(assessed.returncode,1,assessed.stderr)
        verdict=json.loads(assessed.stdout)
        latency_failures = []
        for series in report['latency']:
            operation = series['operation']
            maximum = max(row['wallNs'] for row in series['samples'])
            summary = verdict['checks'][operation]['summary']
            self.assertEqual(summary['maxMs'], maximum / 1_000_000)
            self.assertIsNone(summary['p95Ms'])
            if maximum > 200_000_000:
                latency_failures.extend([f'{operation}: public E2E observed max exceeds 200ms',
                                         f'{operation}: maximum latency exceeds target'])
        self.assertCountEqual(verdict['failures'], latency_failures)
        self.assertEqual(verdict['status'], 'failed' if latency_failures else 'incomplete')
        self.assertFalse(verdict['fullPerformanceAccepted'])

    def native_operations_fixture_in_subdirectory(self,**options):
        original=self.root;self.root=original/'native-fixture';self.root.mkdir()
        try:return self.native(operations=True,**options)
        finally:self.root=original

    def collect_native_operations(self,fixture,output=None):
        manifest,consumer,_=fixture;output=output or self.root/'native-output'
        result=subprocess.run([sys.executable,'-I','-B',str(SCRIPT),'--adapter','native',
            '--manifest',str(manifest),'--consumer',str(consumer),'--source',SOURCE,
            '--output',str(output),'--selection','native-operations'],capture_output=True,text=True)
        path=output/'measurements.json'
        return result,json.loads(path.read_text())if path.exists()else None,output

    def test_native_operations_unknown_retains_original_response_and_stops(self):
        result,report,output=self.collect_native_operations(self.native(operations=True,fail_query=2))
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertEqual(report['publicCallAttempts'],{'init':1,'run':3,'result':0})
        rows=report['latency'][0]['samples'];self.assertEqual(len(rows),2)
        self.assertFalse(rows[-1]['verified']);self.assertEqual(rows[-1]['publicRunId'],'synthetic-run-2')
        self.assertEqual(rows[-1]['publicResponse']['run']['status'],'needs_reconciliation')
        self.assertGreater(rows[-1]['wallNs'],0);self.assertTrue(report['cleanup']['closed'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        events=[json.loads(x)for x in(output/'new-state/events').read_text().splitlines()]
        self.assertEqual([r['value']for r in events],[0,1,2])

    def test_native_operations_saved_failure_never_submits_again(self):
        result,report,_=self.collect_native_operations(self.native(operations=True,fail_result=True))
        self.assertEqual(result.returncode,1,result.stderr)
        self.assertEqual(report['publicCallAttempts'],{'init':1,'run':4,'result':1})
        self.assertFalse(report['latency'][1]['samples'][0]['verified'])
        self.assertEqual(len(report['latency'][1]['samples']),1)
        self.assertTrue(report['cleanup']['closed'])

    def test_native_operations_reused_run_or_changed_package_cannot_qualify(self):
        for name,options in [('run',{'reuse_run':True}),('package',{'alter_result':True})]:
            with self.subTest(name=name),tempfile.TemporaryDirectory()as directory:
                original=self.root;self.root=Path(directory)
                try:result,report,_=self.collect_native_operations(self.native(operations=True,**options))
                finally:self.root=original
                self.assertEqual(result.returncode,1,result.stderr)
                self.assertTrue(all(not row['completed']and 'actualSha256'not in row for row in report['functional']['rows']))
                if name=='package':self.assertTrue(report['packageFailure'])
                else:self.assertIn('reused',report['firstFailure']['message'])

    def test_native_operations_slow_prefix_has_no_complete_population(self):
        result,report,_=self.collect_native_operations(self.native(operations=True,slow_query=1))
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(report['publicCallAttempts'],{'init':1,'run':2,'result':0})
        self.assertEqual(len(report['latency'][0]['samples']),1)
        self.assertTrue(report['latency'][0]['stoppedEarly'])
        self.assertFalse(report['functional']['rows'][0]['completed'])
        self.assertNotIn('actualSha256',report['functional']['rows'][0])


if __name__=='__main__':
    unittest.main()
