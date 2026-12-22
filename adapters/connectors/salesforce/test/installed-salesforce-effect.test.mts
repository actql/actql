import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import './effect-target-read-inventory.test.mjs';
import '../../../host-node/installed-row-json.test.mjs';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {accountConfiguration, effectProgram, installedEffect, installedSalesforceValues, recordEntry,
  updateProgram} from './installed-salesforce-provider.fixture.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type Org = Installation['org'];
type Mappings = Awaited<ReturnType<Installation['load']>>['mappings'];
type Preview = {effects: [{changes: {before: unknown}[]}]};
const writesOf = (org: Org) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const recordReads = (org: Org) => org.seen.filter(item => item.method === 'GET' &&
  /\/sobjects\/[A-Za-z_]+\/[^/]+$/u.test(item.path!) &&
  !item.path!.endsWith('/describe'));
const ids = ['a00000000000001', 'a00000000000002'];

const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

test('an installed update Effect reads its targets, writes each row once and publishes',
  async t => {
    const installation = await installedSalesforceValues(t, {writes: [update]});
    const host = await openSalesforceValuesHost(installation);
    installation.org.setTargetName('observed-before');
    const run = await host.start(updateProgram(host.installed.mappings), 'update-once');
    assert.equal((await run.wait({signal: AbortSignal.timeout(12_000)})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
    const writes = writesOf(installation.org);
    assert.deepEqual(writes.map(item => [item.method,
      item.path!.split('/').slice(-2).join('/'), JSON.parse(item.body!)]),
    ids.map(id => ['PATCH', `Test_Record__c/${id}`, {Name: id}]));
    // Each target was read under a check-read decision before any write,
    // and again for the whole-set refresh after the commit decision.
    const firstWrite = installation.org.seen.indexOf(writes[0]!);
    assert.equal(recordReads(installation.org).filter(item =>
      installation.org.seen.indexOf(item) < firstWrite).length, 4);
    // The Preview carries the observed before-values.
    assert.equal(host.captured.length, 1);
    const [preview] = host.captured as [Preview];
    assert.deepEqual(preview.effects[0].changes.map(change => change.before),
      ids.map(id => ({state: 'present', value: {Name: 'observed-before'}})));
    assert.equal(JSON.stringify(preview).includes(installation.org.orgId),
      false);
  });

test('an installed create and upsert Effect write through their own Mappings',
  async t => {
    for (const [write, method] of [
      [{resource: 'Test_Record__c', kind: 'createFromResult', sources: [
        {target: 'External_Key__c', field: 'id', nullBehavior: 'reject'},
        {target: 'Name', field: 'id', nullBehavior: 'reject'}]}, 'POST'],
      [{resource: 'Test_Record__c', kind: 'upsert', key: 'External_Key__c',
        fields: ['Name']}, 'PATCH'],
    ] as const) {
      const installation = await installedSalesforceValues(t, {writes: [write],
        writeOperation: write.kind === 'upsert' ? 'upsert' : 'create'});
      const host = await openSalesforceValuesHost(installation);
      const [mapping] = host.installed.mappings as [Mappings[number]];
      // A Result-backed create writes what its Mapping names from the Result.
      const program = write.kind === 'createFromResult'
        ? effectProgram({save: {create: {target: mapping.target,
          mapping: mapping.mappingRef, from: {result: 'rows'}}}},
        ids.map(id => ({id})))
        : effectProgram({save: {upsert: {target: mapping.target,
          mapping: mapping.mappingRef, from: {result: 'rows'}, key: 'id',
          set: {Name: {field: 'id'}}}}}, ids.map(id => ({id})));
      const run = await host.start(program, `${write.kind}-once`);
      assert.equal((await run.wait({signal: AbortSignal.timeout(12_000)})).status, 'succeeded', write.kind);
      assert.deepEqual(await run.result('answer').all(), ids.map(id => ({id})));
      assert.deepEqual(writesOf(installation.org).map(item => item.method),
        [method, method]);
      if (write.kind === 'upsert') {
        assert.deepEqual(writesOf(installation.org).map(item =>
          item.path!.split('/').slice(-3).join('/')).sort(),
        ids.map(id => `Test_Record__c/External_Key__c/${id}`));
      }
      await host.close();
    }
  });

test('combined Salesforce upserts retain the exact target response before projection', async t => {
  const targets = [['.', '.'], ['..', '..'], ['a.b', 'a.b'], ['%2E', '%252E'],
    ['a/b', 'a%2Fb'], ['100%', '100%25'], ['é', '%C3%A9'], ['a?b#c', 'a%3Fb%23c']] as const;
  const sha256 = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest('hex');
  for (const [id, suffix] of targets) {
    await t.test(id, async child => {
      const installation = await installedSalesforceValues(child, {writes: [{resource: 'Test_Record__c',
        kind: 'upsert', key: 'External_Key__c', fields: ['Name']}], writeOperation: 'upsert',
      org: {statefulRecords: true, storedRecords: [{Id: 'a00000000000001', External_Key__c: id, Name: 'original value'}]}});
      const path = '/services/data/v62.0/sobjects/Test_Record__c/External_Key__c/' + suffix;
      const body = '{"Name":"new value"}';
      const original = JSON.stringify({body, method: 'PATCH', path, resource_origin: installation.org.origin,
        version: 'actql-salesforce-rest-request/0.1'});
      const originalCid = 'sha256:' + sha256(original);
      let projections = 0;
      const host = await openSalesforceValuesHost(installation, undefined, {beforeProjection(requestCid, physical) {
        assert.equal(requestCid, originalCid, 'the claim names the independently derived request CID');
        assert.equal(projections++, 0, 'the original reply is projected once');
        const {observation} = physical;
        assert.ok(observation?.body instanceof Uint8Array);
        assert.equal(observation.statusCode, 200);
        assert.ok(typeof observation.useCid === 'string');
        const db = new DatabaseSync(join(installation.root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
        try {
          const dispatch = db.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records
            WHERE namespace = 'client_effect_ledger_entries'
              AND json_extract(CAST(body AS TEXT), '$.state') = 'dispatching'
              AND json_extract(CAST(body AS TEXT), '$.canonical_request_cid') = ?`).get(requestCid);
          assert.ok(typeof dispatch?.wire === 'string');
          const {self_cid, logical_request_scope_cid} = JSON.parse(dispatch.wire);
          const row = db.prepare('SELECT body FROM actql_records WHERE namespace = ? AND record_key = ?');
          const metadata = row.get('client_effect_response_meta', self_cid);
          const digest = sha256(observation.body);
          assert.equal(metadata && Buffer.from(metadata.body as Uint8Array).toString('utf8'),
            [observation.useCid, '200', digest].join('\n'));
          const stored = row.get('client_effect_response_bytes', `${logical_request_scope_cid}/${digest}`);
          assert.deepEqual(stored && Buffer.from(stored.body as Uint8Array), Buffer.from(observation.body));
          assert.equal(db.prepare(`SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_effect_row_receipt'
            AND json_extract(CAST(body AS TEXT), '$.dispatch_entry_cid') = ?`).get(self_cid)?.count, 0);
        } finally {db.close();}
      }});
      const [mapping] = host.installed.mappings as [Mappings[number]];
      const program = effectProgram({save: {upsert: {target: mapping.target, mapping: mapping.mappingRef,
        from: {result: 'rows'}, key: 'id', set: {Name: {field: 'name'}}}}}, [{id, name: 'new value'}],
      {id: {type: 'string', nullable: false}, name: {type: 'string', nullable: false}});
      const run = await host.start(program, 'salesforce-exact-upsert-target');
      const result = await run.wait({signal: AbortSignal.timeout(12_000)}).catch(error => {
        child.diagnostic(JSON.stringify({projections,
          requests: installation.org.seen.slice(-3).map(({method, path}) => ({method, path})),
          errors: [...host.captureFailures, ...host.dispatchFailures].map(issue => {
            const diagnostic = issue as {code?: string; message?: string; cause?: unknown};
            return {code: diagnostic?.code, message: diagnostic?.message,
              cause: JSON.stringify(diagnostic?.cause)?.slice(0, 300)};
          })}));
        throw error;
      });
      assert.equal(result.status, 'succeeded', JSON.stringify(result));
      assert.equal(projections, 1);
      assert.deepEqual(writesOf(installation.org).map(({method, path, body}) => [method, path, body]), [['PATCH', path, body]]);
      assert.equal(recordedSalesforceOutcomes(installation).length, 1);
      await host.close();
      const reopened = await openSalesforceValuesHost(installation, host.keys);
      const retained = await reopened.client.attach(run.ref);
      assert.deepEqual(retained.ref, run.ref);
      assert.equal((await retained.status()).status, 'succeeded');
      assert.equal(writesOf(installation.org).length, 1);
    });
  }
});

test('a denied commit or check read writes nothing', async t => {
  for (const denied of ['commit', 'check read'] as const) {
    const installation = await installedSalesforceValues(t, {writes: [update]});
    const {orgId} = installation.org;
    const defaultRead = recordEntry(orgId, 'read');
    const defaultWrite = recordEntry(orgId, 'effect');
    const entries = denied === 'commit'
      ? [defaultRead, recordEntry(orgId, 'effect', 'deny')]
      : [defaultWrite];
    const account = JSON.parse(installation.profile.accountConfigurationWire) as
      {entries: Parameters<typeof accountConfiguration>[0]};
    // Change only the Salesforce grants. The submitter can still read its Run.
    const accountConfigurationWire = accountConfiguration([...entries,
      ...account.entries.filter(entry => entry.entry_id !== defaultRead.entry_id &&
        entry.entry_id !== defaultWrite.entry_id),
    ]);
    const host = await openSalesforceValuesHost({...installation,
      profile: {...installation.profile, accountConfigurationWire},
      load: () => installation.load({accountConfigurationWire}),
    });
    const run = await host.start(updateProgram(host.installed.mappings), `denied-${denied}`);
    const result = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(result.status, 'failed', denied);
    assert.equal(result.result_available, false, denied);
    assert.equal(result.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN', denied);
    assert.equal(writesOf(installation.org).length, 0, denied);
    if (denied === 'check read') {
      assert.equal(recordReads(installation.org).length, 0);
      assert.deepEqual((host.dispatchFailures as {code: string}[]).map(({code}) => code),
        ['ExecutionAuthorizationDenied']);
    }
    await host.close();
  }
});

function recordedSalesforceOutcomes(installation: Installation) {
  const database = new DatabaseSync(join(installation.root, 'host', 'state', 'client.sqlite3'),
    {readOnly: true});
  try {
    return database.prepare('SELECT body FROM actql_records WHERE namespace = ?')
      .all('client_effect_row_receipt').map(row =>
        JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')).typed_outcome);
  } finally {database.close();}
}

// Salesforce documents an upsert 300 as writing nothing, but the credential
// transport refuses every 3xx as a redirect before reading its body. The
// sent row therefore stays unknown and is never resent: the gap is in the
// transport, not in the classification.
test('an upsert 300 stays unknown without another send after reopening', async t => {
  const installation = await installedSalesforceValues(t, {writes: [{
    resource: 'Test_Record__c', kind: 'upsert', key: 'External_Key__c',
    fields: ['Name']}], writeOperation: 'upsert',
  org: {writeReplies: {1: {status: 300, body: [
    '/services/data/v62.0/sobjects/Test_Record__c/a01',
    '/services/data/v62.0/sobjects/Test_Record__c/a02']}}}});
  const host = await openSalesforceValuesHost(installation);
  const [mapping] = host.installed.mappings as [Mappings[number]];
  const program = effectProgram({save: {upsert: {target: mapping.target,
    mapping: mapping.mappingRef, from: {result: 'rows'}, key: 'id',
    set: {Name: {field: 'id'}}}}}, ids.map(id => ({id})));
  const run = await host.start(program, 'upsert-300');
  await assert.rejects(run.wait({signal: AbortSignal.timeout(12_000)}), {code: 'ClientHostFailure'});
  const sent = () => writesOf(installation.org).map(item => item.path!.split('/').at(-1));
  assert.deepEqual(sent(), [ids[0]]);
  await host.close();
  assert.deepEqual(recordedSalesforceOutcomes(installation), []);

  const second = await openSalesforceValuesHost(installation, host.keys);
  const resumed = await second.client.attach(run.ref);
  assert.deepEqual(resumed.ref, run.ref);
  assert.equal((await resumed.status()).status, 'needs_reconciliation');
  assert.deepEqual(sent(), [ids[0]]);
  await second.close();
});

// The common owner compares data values by their exact text, never by a
// configuration normalization: a request whose value or target differs from
// the Program only by Unicode normalization is refused before any send, and a
// provider outcome is stored with its exact text. Each scenario wraps the
// real driver in its own process (see row-effect-value-identity.child.mjs).
for (const scenario of ['value', 'target', 'outcome', 'outcome-keys',
  'outcome-single-key']) {
  test(`installed row Effect keeps exact data values: ${scenario}`,
    async () => {
      const child = fileURLToPath(new URL(
        './row-effect-value-identity.child.mjs', import.meta.url));
      // The child is its own test run, not a subtest of this one.
      const {NODE_TEST_CONTEXT: _parent, ...env} = process.env;
      const {code, stdout} = await new Promise<{code: number | string; stdout: string}>(resolve => execFile(
        process.execPath, ['--experimental-test-module-mocks', '--test',
          '--test-reporter=tap', child], {env: {...env, ACTQL_ROW_VALUE_SCENARIO: scenario},
          timeout: 300_000},
        (error, out) => resolve({code: error?.code ?? 0, stdout: out})));
      assert.equal(code, 0, stdout);
      assert.match(stdout, /^# pass 1$/mu, stdout);
    });
}
