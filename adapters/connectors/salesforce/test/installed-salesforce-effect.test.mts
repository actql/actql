import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import test from 'node:test';
import './effect-target-read-inventory.test.mjs';
import '../../../host-node/installed-row-json.test.mjs';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {accountConfiguration, effectProgram, installedEffect, installedSalesforceValues, recordEntry,
  updateProgram} from './installed-salesforce-provider.fixture.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type Org = Installation['org'];
type Mappings = Awaited<ReturnType<Installation['load']>>['mappings'];
const writesOf = (org: Org) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const recordReads = (org: Org) => org.seen.filter(item => item.method === 'GET' &&
  /\/sobjects\/[A-Za-z_]+\/[^/]+$/u.test(item.path!) &&
  !item.path!.endsWith('/describe'));
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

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

test('a denied check read writes nothing', async t => {
  const installation = await installedSalesforceValues(t, {writes: [update]});
  const {orgId} = installation.org;
  const defaultRead = recordEntry(orgId, 'read');
  const defaultWrite = recordEntry(orgId, 'effect');
  const account = JSON.parse(installation.profile.accountConfigurationWire) as
    {entries: Parameters<typeof accountConfiguration>[0]};
  // Remove only the Salesforce read grant. The submitter can still read its Run.
  const accountConfigurationWire = accountConfiguration([defaultWrite,
    ...account.entries.filter(entry => entry.entry_id !== defaultRead.entry_id &&
      entry.entry_id !== defaultWrite.entry_id),
  ]);
  const host = await openSalesforceValuesHost({...installation,
    profile: {...installation.profile, accountConfigurationWire},
    load: () => installation.load({accountConfigurationWire}),
  });
  const run = await host.start(updateProgram(host.installed.mappings), 'denied-check read');
  const result = await run.wait({signal: AbortSignal.timeout(12_000)});
  assert.equal(result.status, 'failed');
  assert.equal(result.result_available, false);
  assert.equal(result.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
  assert.equal(writesOf(installation.org).length, 0);
  assert.equal(recordReads(installation.org).length, 0);
  assert.deepEqual((host.dispatchFailures as {code: string}[]).map(({code}) => code),
    ['ExecutionAuthorizationDenied']);
  await host.close();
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
