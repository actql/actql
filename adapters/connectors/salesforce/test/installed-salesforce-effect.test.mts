import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test, {type TestContext} from 'node:test';
import './effect-target-read-inventory.test.mjs';
import '../../../host-node/installed-row-json.test.mjs';
import {accountConfiguration, effectProgram, installedEffect, installedSalesforceValues,
  moon, openSalesforceValuesHost, recordEntry, salesforceMoon} from './installed-salesforce-effect.fixture.mjs';
import {closeFailingJournal} from './salesforce-effect-site.fixture.mjs';
import {checkInstalledSalesforceEffectProfile} from
  '../host/installed-salesforce-effect.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type InputOptions = Parameters<typeof installedEffect>[1];
type Org = Installation['org'];
type Mappings = Awaited<ReturnType<Installation['load']>>['mappings'];
type ErrorCode = Error & {code?: string};
type Preview = {effects: [{changes: {before: unknown; after: {state: string; value: {
  Due_Date__c: string; Amount__c: unknown; Choices__c: unknown}}}[]}]};
type InitializationFailure = ErrorCode & {primaryFailure?: ErrorCode; cleanupPending: boolean;
  cleanupHandle: {status(): {pending: boolean}}; cleanupErrors: readonly {owner: string; error: ErrorCode}[]};

const writesOf = (org: Org) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const recordReads = (org: Org) => org.seen.filter(item => item.method === 'GET' &&
  /\/sobjects\/[A-Za-z_]+\/[^/]+$/u.test(item.path!) &&
  !item.path!.endsWith('/describe'));
const ids = ['a00000000000001', 'a00000000000002'];

// The real installation parent retains the original refusal and its cleanup
// owner. A generic Host failure alone cannot satisfy a provider refusal.
const initializedFailure = (code: string) => (observed: unknown) => {
  const error = observed as InitializationFailure;
  assert.equal(error.code, 'InstalledHostInitializationFailed');
  assert.equal(error.primaryFailure?.code, code);
  assert.strictEqual(error.cause, error.primaryFailure);
  assert.equal(error.cleanupPending, false);
  assert.equal(error.cleanupHandle.status().pending, false);
  assert.deepEqual(error.cleanupErrors, []);
  return true;
};
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

// A Program of one update Effect per installed Mapping, over `rows`.
function updateProgram(mappings: Mappings, rows = ids.map(id => ({id}))) {
  return effectProgram(Object.fromEntries(mappings.map((mapping, index) =>
    [index === 0 ? 'save' : `save_${index}`, {update: {
      target: mapping.target, mapping: mapping.mappingRef,
      from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}])),
  rows);
}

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

test('a published generation is restored only as it was published',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Another write set is another generation.
    await assert.rejects(installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]}),
    initializedFailure('SalesforceEffectPublicationMismatch'));
    // A tampered Mapping list is not this generation.
    const path = installation.profile.publicationPath;
    const text = await readFile(path, 'utf8');
    const record = JSON.parse(text);
    record.mappings[0]!.mapping_cid = `sha256:${'9'.repeat(64)}`;
    await writeFile(path, JSON.stringify(record));
    await assert.rejects(installation.load(),
      initializedFailure('SalesforceEffectPublicationMismatch'));
    await writeFile(path, text);
    // Another Site generation must publish again first.
    await installation.writeSite({...installation.siteDocument,
      siteGeneration: 2});
    await assert.rejects(installation.load(),
      initializedFailure('ForeignSalesforceDeclaration'));
    // Nothing was read to restore any of them.
    assert.equal(writesOf(installation.org).length, 0);
    // An unknown profile is refused before anything is installed; a checked
    // profile keeps its shape and checks again.
    await assert.rejects(installation.load({version: 'unknown/0.1'}),
      {code: 'InvalidInstalledEffectProfile'});
    const checkedProfile = checkInstalledSalesforceEffectProfile(
      installation.profile);
    assert.deepEqual(checkInstalledSalesforceEffectProfile(checkedProfile),
      checkedProfile);
    for (const write of [{resource: 'Test_Record__c', kind: 'create',
      fields: ['Name']}, {...update, extra: true},
    {resource: 'Test_Record__c', kind: 'upsert', fields: ['Name']}]) {
      assert.throws(() => checkInstalledSalesforceEffectProfile({
        ...installation.profile, writes: [write]}),
      {code: 'InvalidInstalledEffectProfile'});
    }
  });

const other = {resource: 'Other_Record__c', kind: 'update', fields: ['Name']};
const twoTargets = (org: string) => [
  recordEntry(org, 'read'), recordEntry(org, 'effect'),
  recordEntry(org, 'read', 'allow', 'Other_Record__c'),
  recordEntry(org, 'effect', 'allow', 'Other_Record__c')];

test('a republished wider Mapping refuses the original two-member Program at static closure',
  async t => {
    const installation = await installedEffect(t, {writes: [update, other],
      org: {writableObjects: ['Other_Record__c']},
      entries: twoTargets('00D000000000001EAA')});
    const original = await installation.load();
    const document = JSON.stringify(updateProgram(original.mappings));
    const writes = [update, {...other, fields: ['Name', 'External_Key__c']}];
    await installation.publish({writes});
    const current = await installation.load({writes});
    assert.equal(current.mappings.length, 2);
    assert.equal(current.mappings[0]!.mappingRef, original.mappings[0]!.mappingRef);
    assert.notEqual(current.mappings[1].mappingRef, original.mappings[1].mappingRef);
    assert.equal(current.mappings.some(mapping =>
      mapping.mappingRef === original.mappings[1].mappingRef), false);
    const environment = moon.clientProgramCheckEnvironment(current.environmentWire,
      JSON.parse(current.environmentWire).evidence_bundle_cid,
      false, false, true, false, false, false, false);
    assert.ok(environment);
    const seen = installation.org.seen.length;
    // The original Program still names the old Mapping. The existing typed
    // static closure refuses it before recovery, rather than resolving it to
    // the replacement merely because the resource and operation match.
    const outcome = moon.clientProgramPrepareEffectComputationWithParameters(
      document, 'json', environment, undefined, []);
    assert.equal(moon.clientProgramEffectPreparationReady(outcome), undefined);
    assert.equal(moon.clientProgramEffectPreparationIssueCode(outcome),
      'effect_static_rejected');
    assert.equal(installation.org.seen.length, seen);
    assert.equal(writesOf(installation.org).length, 0);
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

test('a rejected row fails, halts its member and is never retried', async t => {
  const installation = await installedSalesforceValues(t, {writes: [update],
    org: {rejectWrites: [2]}});
  const host = await openSalesforceValuesHost(installation);
  const run = await host.start(updateProgram(host.installed.mappings,
    [...ids, 'a00000000000003'].map(id => ({id}))), 'partial-set');
  // The provider applied the first row and rejected the second before saving
  // it. The third row must never be sent under the same halt policy.
  assert.equal((await run.wait({signal: AbortSignal.timeout(12_000)})).status, 'failed');
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), ids);
  await host.close();

  // Read the durable typed receipt produced by the same public Run.
  assert.deepEqual(recordedSalesforceOutcomes(installation).filter(outcome => outcome.state === 'failed'),
    [{state: 'failed', error: {code: 'SalesforceWriteRejected',
      message: 'Salesforce rejected the write before saving it',
      details: {http_status: 400,
        errors: [{error_code: 'INVALID_FIELD', fields: ['Name']}]}}}]);

  const second = await openSalesforceValuesHost(installation, host.keys);
  const resumed = await second.client.attach(run.ref);
  assert.deepEqual(resumed.ref, run.ref);
  assert.equal((await resumed.status()).status, 'failed');
  assert.deepEqual(writesOf(installation.org).map(item => item.path!.split('/').at(-1)), ids);
  await second.close();
});

// A loader that fails after acquiring its Site: the load's own failure stays
// the error, and an incomplete Site release travels with it as the caller's
// retry responsibility (the Host's initialization cleanup contract).
test('a failed Salesforce loader keeps its cause and hands over the Site release',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Effect load: the published generation no longer matches the writes.
    const effectJournal = closeFailingJournal(1);
    const effectFailure = await installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]},
    {openCredentialJournal: effectJournal.open}).then(() => undefined,
      error => error);
    assert.equal(effectFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(effectFailure.primaryFailure.code, 'SalesforceEffectPublicationMismatch');
    assert.strictEqual(effectFailure.cause, effectFailure.primaryFailure);
    assert.equal(effectFailure.cleanupPending, true);
    assert.deepEqual((effectFailure as InitializationFailure).cleanupErrors.map(({owner, error}) => [owner, error.code]),
      [['source-profile', 'InjectedJournalCloseFailure']]);
    assert.equal((await effectFailure.cleanupHandle.retry()).pending, false);
    assert.equal(effectJournal.calls.close, 2);
    // Source load: its publication is missing.
    const sourceJournal = closeFailingJournal(1);
    const sourceFailure = await installation.loadSource({
      version: 'actql-installed-salesforce-source/0.1',
      siteProfilePath: installation.profile.siteProfilePath,
      publicationPath: join(installation.root, 'missing-source.json'),
      connectorId: 'salesforce', resources: ['Test_Record__c'],
      accountConfigurationWire: installation.profile.accountConfigurationWire,
    }, {openCredentialJournal: sourceJournal.open})
      .then(() => undefined, error => error);
    assert.equal(sourceFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(sourceFailure.primaryFailure.code, 'SalesforcePublicationMissing');
    assert.strictEqual(sourceFailure.cause, sourceFailure.primaryFailure);
    assert.equal(sourceFailure.cleanupPending, true);
    assert.equal((await sourceFailure.cleanupHandle.retry()).pending, false);
    assert.equal(sourceJournal.calls.close, 2);
    // A publication whose describe cannot run (the Resource is not
    // declared) keeps that failure, not the release failure.
    const failedPublish = closeFailingJournal(1);
    const publishFailure = await installation.publish({writes: [{
      resource: 'Not_Declared__c', kind: 'update', fields: ['Name']}]},
    {openCredentialJournal: failedPublish.open}).then(() => undefined,
      error => error);
    assert.equal(publishFailure.code, 'SalesforceCatalogDescribeNotAuthorized');
    assert.equal(publishFailure.cleanupPending, true);
    assert.equal((await publishFailure.cleanupHandle.retry()).pending, false);
    // A successful publication whose release fails reports that release
    // failure with its retry; the generation it wrote stays published.
    const publishedJournal = closeFailingJournal(1);
    const releaseFailure = await installation.publish({},
      {openCredentialJournal: publishedJournal.open}).then(() => undefined,
      error => error);
    assert.equal(releaseFailure.code, 'InjectedJournalCloseFailure');
    assert.equal(releaseFailure.cleanupPending, true);
    assert.equal(publishedJournal.calls.close, 1);
    assert.equal((await releaseFailure.cleanupHandle.retry()).pending, false);
    assert.equal(publishedJournal.calls.close, 2);
    assert.ok(await installation.load());
  });

// Non-success replies to the first write of a two-row halted member. A
// documented rejection is a definite failure recorded in the Ledger; every
// other reply keeps the row unknown. Either way the Run never resends it,
// even after a restart.
test('non-success Salesforce write replies settle only on documented rejections',
  async t => {
    const error = (errorCode: string, fields?: string[]) => [{message: 'provider detail 42',
      errorCode, ...(fields === undefined ? {} : {fields})}];
    type Reply = NonNullable<NonNullable<NonNullable<InputOptions>['org']>['writeReplies']>[number];
    const cases: [string, Reply, 'failed' | 'needs_reconciliation', unknown?][] = [
      ['403 request limit', {status: 403,
        body: error('REQUEST_LIMIT_EXCEEDED')}, 'failed',
      {code: 'SalesforceWriteRejected', http_status: 403,
        errors: [{error_code: 'REQUEST_LIMIT_EXCEEDED', fields: []}]}],
      ['400 with an undeclared field', {status: 400,
        body: error('INVALID_FIELD', ['Name', 'Secret__c'])}, 'failed',
      {code: 'SalesforceWriteRejected', http_status: 400,
        errors: [{error_code: 'INVALID_FIELD', fields: ['Name']}]}],
      ['404 record not found', {status: 404, body: error('NOT_FOUND')},
        'failed', {code: 'SalesforceWriteRejected', http_status: 404,
          errors: [{error_code: 'NOT_FOUND', fields: []}]}],
      ['500 provider error', {status: 500, body: error('UNKNOWN_EXCEPTION')},
        'needs_reconciliation'],
      ['503 unavailable', {status: 503, body: error('SERVER_UNAVAILABLE')},
        'needs_reconciliation'],
      ['400 proxy page', {status: 400, raw: '<html>Bad Request</html>'},
        'needs_reconciliation'],
      ['400 uncertainty code', {status: 400,
        body: error('SERVER_UNAVAILABLE')}, 'needs_reconciliation'],
    ];
    for (const [label, reply, expected, failure] of cases) {
      const installation = await installedSalesforceValues(t, {writes: [update],
        org: {writeReplies: {1: reply}}});
      const host = await openSalesforceValuesHost(installation);
      const run = await host.start(updateProgram(host.installed.mappings),
        `reply-${label.replaceAll(' ', '-')}`);
      assert.equal((await run.wait({signal: AbortSignal.timeout(12_000)})).status, expected, label);
      // The first row was sent once; under halt the second never was.
      const sent = () => writesOf(installation.org).map(item => item.path!.split('/').at(-1));
      assert.deepEqual(sent(), [ids[0]], label);
      await host.close();
      const outcomes = recordedSalesforceOutcomes(installation);
      if (failure === undefined) {
        assert.deepEqual(outcomes, [], label);
      } else {
        assert.equal(outcomes.length, 1, label);
        const [typed] = outcomes;
        assert.equal(typed.state, 'failed', label);
        assert.deepEqual({code: typed.error.code, ...typed.error.details}, failure, label);
        assert.equal(JSON.stringify(typed).includes('provider detail'), false);
      }
      const second = await openSalesforceValuesHost(installation, host.keys);
      const resumed = await second.client.attach(run.ref);
      assert.deepEqual(resumed.ref, run.ref);
      assert.equal((await resumed.status()).status, expected, label);
      assert.deepEqual(sent(), [ids[0]], `${label} restart`);
      await second.close();
    }
  });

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

// An update of the `date` Due_Date__c and the `datetime` Due_At__c from a
// Result of ActQL dates and timestamps.
const temporalUpdate = {resource: 'Test_Record__c', kind: 'update',
  fields: ['Due_At__c', 'Due_Date__c']};
const temporalRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id',
  set: {Due_Date__c: {field: 'due'}, Due_At__c: {field: 'at'}}}}}, rows,
{id: {type: 'string', nullable: false}, due: {type: 'date', nullable: false},
  at: {type: 'timestamp', nullable: false}});
const temporalEffect = (t: TestContext) => installedSalesforceValues(t, {writes: [temporalUpdate],
  org: {temporalFields: true, patchFields: ['Due_At__c', 'Due_Date__c']}});

test('an approved date and whole-second timestamp are previewed and sent as they are',
  async t => {
    const installation = await temporalEffect(t);
    const host = await openSalesforceValuesHost(installation);
    const rows = [
      {id: ids[0], due: '2024-06-01', at: '2024-06-01T09:30:00.000Z'},
      {id: ids[1], due: '4000-12-31', at: '1700-01-01T00:00:00.000Z'}];
    const result = await host.run(temporalRows(host.installed.mappings,
      rows), 'temporal-update');
    assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
    // Independently expected: each value is sent exactly as approved, in
    // canonical key order.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`,
        '{"Due_At__c":"2024-06-01T09:30:00.000Z","Due_Date__c":"2024-06-01"}'],
      [`Test_Record__c/${ids[1]}`,
        '{"Due_At__c":"1700-01-01T00:00:00.000Z","Due_Date__c":"4000-12-31"}'],
    ]);
    // The approved Preview names the same values, and the observed target's
    // `+0000` datetime as the same UTC instant ending in Z.
    const preview = host.captured[0] as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Due_At__c: '2012-07-12T17:49:01.123Z',
        Due_Date__c: '2024-05-22'}})));
    assert.deepEqual(changes.map(change => change.after).sort((a, b) =>
      a.value.Due_Date__c < b.value.Due_Date__c ? -1 : 1), [
      {state: 'present', value: {Due_At__c: '2024-06-01T09:30:00.000Z',
        Due_Date__c: '2024-06-01'}},
      {state: 'present', value: {Due_At__c: '1700-01-01T00:00:00.000Z',
        Due_Date__c: '4000-12-31'}}]);
  });

test('a written value outside its declared type is refused before any write',
  async t => {
    const cases = [
      // Milliseconds are refused, never rounded.
      [{due: '2024-06-01', at: '2024-06-01T09:30:00.500Z'},
        {expected_type: 'timestamp', field: 'Due_At__c', kind: 'precision'}],
      // Outside Salesforce's documented range.
      [{due: '4001-01-01', at: '2024-06-01T09:30:00.000Z'},
        {expected_type: 'date', field: 'Due_Date__c', kind: 'range'}],
      [{due: '2024-06-01', at: '4000-12-31T00:00:01.000Z'},
        {expected_type: 'timestamp', field: 'Due_At__c', kind: 'range'}],
    ];
    for (const [row, refusal] of cases) {
      await t.test(`${refusal.field} ${refusal.kind}`, async t => {
        const installation = await temporalEffect(t);
        const host = await openSalesforceValuesHost(installation);
        await assert.rejects(host.run(temporalRows(host.installed.mappings,
          [{id: ids[0], due: '2024-06-02', at: '2024-06-02T00:00:00.000Z'},
            {id: ids[1], ...row}]), 'temporal-refused'), {code: 'ClientHostFailure'});
        assert.equal(host.captureFailures.length, 1);
        const [failure] = host.captureFailures as {code: string; refusal: object}[];
        assert.equal(failure.code, 'SalesforceWriteValueRefused');
        assert.deepEqual(failure.refusal, {...refusal, resource: 'Test_Record__c'});
        assert.equal(JSON.stringify(failure.refusal).includes(row.at!), false);
        assert.equal(host.captured.length, 0);
        assert.equal(writesOf(installation.org).length, 0);
      });
    }
  });

test('an Effect runtime missing a required entry is refused before provider I/O',
  async t => {
    // The value refusal, and the row value the Preview states.
    for (const entry of ['salesforceWriteValueRefusal',
      'salesforceSingleWriteRequestValue']) {
      const installation = await temporalEffect(t);
      const before = installation.org.seen.length;
      const {[entry]: _omitted, ...runtime} = salesforceMoon as typeof salesforceMoon & Record<string, unknown>;
      await assert.rejects(installation.load({}, {salesforceMoon: runtime as typeof salesforceMoon}),
        initializedFailure('InvalidSalesforceEffectRuntime'), entry);
      assert.equal(installation.org.seen.length, before, entry);
    }
  });

// An update of the Number(15,2) `Amount__c` from a Result of ActQL decimals.
const numberUpdate = {resource: 'Test_Record__c', kind: 'update',
  fields: ['Amount__c']};
const numberRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id', set: {Amount__c: {field: 'amount'}}}}},
rows, {id: {type: 'string', nullable: false},
  amount: {type: 'decimal', precision: 15, scale: 2, nullable: false}});
const numberEffect = (t: TestContext) => installedSalesforceValues(t, {writes: [numberUpdate],
  org: {numberFields: true, patchFields: ['Amount__c']}});

test('an approved decimal is previewed as decimal text and sent as the same number text',
  async t => {
    const installation = await numberEffect(t);
    const host = await openSalesforceValuesHost(installation);
    const rows = [{id: ids[0], amount: '9999999999999.99'},
      {id: ids[1], amount: '-0.10'}];
    const result = await host.run(numberRows(host.installed.mappings,
      rows), 'number-update');
    assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
    // Independently expected: the provider bodies spell the approved digits
    // as JSON numbers, trailing zero kept.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`, '{"Amount__c":9999999999999.99}'],
      [`Test_Record__c/${ids[1]}`, '{"Amount__c":-0.10}'],
    ]);
    // The Preview states the approved decimal text, and the observed
    // `1.2345678E7` as the same decimal at scale 2.
    const preview = host.captured[0] as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Amount__c: '12345678.00'}})));
    assert.deepEqual(changes.map(change => change.after.value.Amount__c)
      .sort(), ['-0.10', '9999999999999.99']);
  });

for (const numberNativeType of ['currency', 'percent']) {
test(`an approved ${numberNativeType} preserves original preview digits and physical PATCH bytes`,
  async t => {
    const installation = await installedSalesforceValues(t, {writes: [numberUpdate],
      org: {numberFields: true, numberNativeType, patchFields: ['Amount__c']}});
    const host = await openSalesforceValuesHost(installation);
    const rows = [{id: ids[0], amount: '9999999999999.99'},
      {id: ids[1], amount: '-0.10'}];
    const result = await host.run(numberRows(host.installed.mappings,
      rows), `${numberNativeType}-update`);
    assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
    // Independently expected: the provider bodies spell the approved digits
    // as JSON numbers, trailing zero kept.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`, '{"Amount__c":9999999999999.99}'],
      [`Test_Record__c/${ids[1]}`, '{"Amount__c":-0.10}'],
    ]);
    // The Preview states the approved decimal text, and the observed
    // `1.2345678E7` as the same decimal at scale 2.
    const preview = host.captured[0] as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Amount__c: '12345678.00'}})));
    assert.deepEqual(changes.map(change => change.after.value.Amount__c)
      .sort(), ['-0.10', '9999999999999.99']);
  });

}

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


const multiSelectRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id', set: {Choices__c: {field: 'choices'}}}}}, rows,
{id: {type: 'string', nullable: false}, choices: {type: 'array', nullable: true,
  items: {type: 'string', nullable: false}}});
const multiSelectEffect = (t: TestContext) => installedSalesforceValues(t, {writes: [{
  resource: 'Test_Record__c', kind: 'update', fields: ['Choices__c']}],
org: {multiPicklistFields: true, patchFields: ['Choices__c']}});

test('approved multi-select arrays keep original target Preview and exact physical PATCH text', async t => {
  const installation = await multiSelectEffect(t);
  const host = await openSalesforceValuesHost(installation);
  const rows = [
    {id: ids[0], choices: ['red', '東京', 'red']},
    {id: ids[1], choices: ['', 'a', '', '']},
    {id: 'a00000000000003', choices: []},
    {id: 'a00000000000004', choices: null},
  ];
  const result = await host.run(multiSelectRows(host.installed.mappings, rows), 'multi-select-update');
  assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
  assert.deepEqual(writesOf(installation.org).map(item => [
    item.path!.split('/').at(-1), item.body]), [
    [ids[0], '{"Choices__c":"red;東京;red"}'],
    [ids[1], '{"Choices__c":";a;;"}'],
    ['a00000000000003', '{"Choices__c":""}'],
    ['a00000000000004', '{"Choices__c":null}'],
  ]);
  const preview = host.captured[0] as Preview;
  assert.deepEqual(preview.effects[0].changes.map(change => change.before),
    rows.map(() => ({state: 'present', value: {Choices__c: ['old', '元']}})));
  assert.deepEqual(preview.effects[0].changes.map(change => change.after.value.Choices__c),
    rows.map(row => row.choices));
});

test('unrepresentable multi-select singleton empty or separator item refuses before physical write', async t => {
  for (const choices of [[''], ['a;b']]) {
    await t.test(JSON.stringify(choices), async t => {
      const installation = await multiSelectEffect(t);
      const host = await openSalesforceValuesHost(installation);
      await assert.rejects(host.run(multiSelectRows(host.installed.mappings,
        [{id: ids[0], choices}]), 'multi-select-unrepresentable'), {code: 'ClientHostFailure'});
      assert.equal(host.captureFailures.length, 1);
      const [failure] = host.captureFailures as {code: string; refusal: object}[];
      assert.equal(failure.code, 'SalesforceWriteValueRefused');
      assert.deepEqual(failure.refusal, {expected_type: 'array', field: 'Choices__c',
        kind: 'format', resource: 'Test_Record__c'});
      assert.equal(host.captured.length, 0);
      assert.equal(writesOf(installation.org).length, 0);
    });
  }
});


test('approved geolocation component decimals preserve original Preview and physical PATCH bytes', async t => {
  const installation = await installedSalesforceValues(t, {writes: [{
    resource: 'Test_Record__c', kind: 'update',
    fields: ['Location__Latitude__s', 'Location__Longitude__s']}],
  org: {geolocationFields: true,
    patchFields: ['Location__Latitude__s', 'Location__Longitude__s']}});
  const host = await openSalesforceValuesHost(installation);
  const [mapping] = host.installed.mappings as [Mappings[number]];
  const rows = [{id: ids[0], latitude: '37.750000000000000',
    longitude: '-122.500000000000000'}];
  const program = effectProgram({save: {update: {
    target: mapping.target, mapping: mapping.mappingRef, from: {result: 'rows'},
    id: 'id', set: {Location__Latitude__s: {field: 'latitude'},
      Location__Longitude__s: {field: 'longitude'}}}}}, rows,
  {id: {type: 'string', nullable: false},
    latitude: {type: 'decimal', precision: 18, scale: 15, nullable: false},
    longitude: {type: 'decimal', precision: 18, scale: 15, nullable: false}});
  const result = await host.run(program, 'geolocation-components-update');
  assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
  assert.deepEqual(writesOf(installation.org).map(item => [
    item.path!.split('/').at(-1), item.body]), [[ids[0],
    '{"Location__Latitude__s":37.750000000000000,"Location__Longitude__s":-122.500000000000000}']]);
  const preview = host.captured[0] as Preview;
  assert.deepEqual(preview.effects[0].changes.map(change => change.before), [
    {state: 'present', value: {Location__Latitude__s: '37.500000000000000',
      Location__Longitude__s: '-122.250000000000000'}}]);
  assert.deepEqual(preview.effects[0].changes.map(change => change.after.value), [
    {Location__Latitude__s: rows[0].latitude, Location__Longitude__s: rows[0].longitude}]);
});


test('approved Address component writes preserve original values and physical PATCH text', async t => {
  for (const custom of [false, true]) {
    await t.test(custom ? 'custom Address' : 'standard Address', async t => {
      const fields = custom ? ['Address__CountryCode__s', 'Address__StateCode__s']
        : ['BillingCity', 'BillingStreet'];
      const original = custom ? ['JP', '13'] : ['東京', 'line 1\nline 2'];
      const installation = await installedSalesforceValues(t, {writes: [{
        resource: 'Test_Record__c', kind: 'update', fields}],
      org: {addressFields: true, addressCustom: custom, patchFields: fields}});
      const host = await openSalesforceValuesHost(installation);
      const [mapping] = host.installed.mappings as [Mappings[number]];
      const document = effectProgram({save: {update: {
        target: mapping.target, mapping: mapping.mappingRef, from: {result: 'rows'},
        id: 'id', set: {[fields[0]]: {field: 'first'}, [fields[1]]: {field: 'second'}}}}},
      [{id: ids[0], first: original[0], second: original[1]}],
      {id: {type: 'string', nullable: false}, first: {type: 'string', nullable: false},
        second: {type: 'string', nullable: false}});
      const result = await host.run(document, `address-components-${custom}`);
      assert.equal(result.status, 'succeeded', JSON.stringify(host.dispatchFailures));
      const expected = custom ? '{"Address__CountryCode__s":"JP","Address__StateCode__s":"13"}'
        : '{"BillingCity":"東京","BillingStreet":"line 1\\nline 2"}';
      assert.deepEqual(writesOf(installation.org).map(item => item.body), [expected]);
      const preview = host.captured[0] as Preview;
      assert.deepEqual(preview.effects[0].changes.map(change => change.before), [
        {state: 'present', value: custom ? {Address__CountryCode__s: 'JP', Address__StateCode__s: '13'}
          : {BillingCity: 'old city', BillingStreet: 'old street'}}]);
      assert.deepEqual(preview.effects[0].changes.map(change => change.after.value), [
        {[fields[0]]: original[0], [fields[1]]: original[1]}]);
    });
  }
});
