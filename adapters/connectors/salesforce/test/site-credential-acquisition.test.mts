import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import test, {type TestContext} from 'node:test';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {callHttpsCredentialResource, withHttpsCredentialRunResponseOriginal} from
  '../../../site-node/https-credential-resource.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';
import {installedRowCredentialOperationSite} from '../../../host-node/installed-row-source.mjs';
import {createInstalledCredentialSourceReader} from '../../../host-node/fixtures/installed-source-reader.fixture.mjs';
import {readSalesforceSourceChild} from '../site/salesforce-query-read.mjs';

type SiteFixtureOptions = Parameters<typeof openSalesforceEffectSiteFixture>[1];
type CredentialSite = Extract<ReturnType<typeof installedRowCredentialOperationSite>,
  {bindReadResourceChild: unknown}>;
type Site = Awaited<ReturnType<typeof openSalesforceEffectSiteFixture>>['site'];
type RecordBorrow = ReturnType<Site['bindRecordAcquisition']>;
type CredentialBorrow = RecordBorrow | ReturnType<RecordBorrow['forAuthorization']> |
  ReturnType<CredentialSite['bindRunAcquisition']>;
type CredentialRequest = Parameters<typeof callHttpsCredentialResource>[0];
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce & SiteFixtureOptions['salesforceMoon'];

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const current = () => ({assertCurrent() {}, async observeCurrent() {}});
function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>(done => { resolve = done; });
  return {promise, resolve};
}
async function fixture(t: TestContext, options: Partial<SiteFixtureOptions> = {}) {
  let secret = 'test-only-secret', resolutions = 0;
  const setup = await openSalesforceEffectSiteFixture(t, {commonMoon, salesforceMoon,
    runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
    runAcquisitionLimits: {maxBindings: 2, maxSecretBytes: 64},
    resolveSecret: async () => { resolutions++; return secret; }, ...options});
  const initialRequests = setup.seen.length;
  const invoke = (borrow: CredentialBorrow, useId: string, write = false) => callHttpsCredentialResource({
    ...borrow.credential, ...borrow.authorization, useId,
    operations: new Map([[write ? 'salesforce:record:update' : 'salesforce:record:observe',
      {method: write ? 'PATCH' : 'GET',
        path: '/services/data/v62.0/sobjects/Test_Record__c/001000000000001',
        ...(write ? {body: '{"Name":"approved"}'} : {})}]]),
    maxRequestBytes: 1024, maxResponseBytes: 4096, retainRunResponseOriginal: true} as CredentialRequest);
  return {setup, invoke, initialRequests,
    resolutions: () => resolutions, rotate: (value: string) => { secret = value; }};
}

test('Salesforce query Site retains its same issuer and original metadata child in the shared Reader', async t => {
  const f = await fixture(t), site = f.setup.site;
  const decision = await f.setup.authorization.authorize('acquisition', {
    connection: site.connection, resource: 'Test_Record__c', operation: 'read'}, {subjectCid: cid('7')});
  const original = site.issueGrant({operation: 'salesforce:query:read', decision,
    resource: 'Test_Record__c', runInvocationCid: cid('1'), dispatchRequestCid: cid('2'), maxUses: 1});
  const originalSite = installedRowCredentialOperationSite(site.credential) as CredentialSite;
  assert.equal(originalSite.site, site);
  assert.equal(originalSite.authorizationPurpose(original).kind, 'read');
  assert.equal(originalSite.authorizationPurpose(original).decision, decision);
  let charges = 0, observations = 0, children = 0;
  const charged = Object.freeze({});
  // The physical Site/current/issuer/Journal/provider are real; capacity and
  // row-accounting ports are explicit. No normal recipe is admitted here.
  const readerFactory = createInstalledCredentialSourceReader({capacity: {}, originalSite,
    assertCurrent() {}, maxResponses: 1, maxResponseBytes: 4_000_000,
    prepareReadSequence() {
      return Object.freeze({async read(context: {consumeObservation(): Promise<void>}) {
        const described = await site.describeForAcquisition({resource: 'Test_Record__c',
          occurrence: 'shared-reader-describe', runInvocationCid: cid('1'), dispatchRequestCid: cid('2'),
          readChild(raw, input) {children++;return readSalesforceSourceChild(context, raw, input);}});
        assert.equal(described.evidence!.names[0], 'Test_Record__c');
        await context.consumeObservation();
      }, retire() {return true;}});
    }});
  const reader = readerFactory.prepare(Object.freeze({columns: ['Id'], originalAuthorization: original,
    verifyRead() {}, authorizationFor() {return {...original, useId: 'original-query-use'};},
    authorizeReadChild(operation: string, index: number, occurrence: {grant: unknown},
      supplied: {originalAuthorization: typeof original}) {
      assert.equal(operation, 'salesforce:catalog:describe');assert.equal(index, 0);
      assert.equal(occurrence.grant, supplied.originalAuthorization.grant);return supplied;
    }, consumePage() {assert.fail('Metadata does not construct rows');},
    chargePage(bytes: ArrayBufferView) {assert(bytes.byteLength > 0);charges++;return charged;},
    consumeObservation(actual: unknown) {assert.equal(actual, charged);observations++;}}));
  try {
    assert.deepEqual(await reader.read(), {pages: 1, rowCount: 0});
    assert.equal(f.setup.seen.length - f.initialRequests, 1);
    assert.deepEqual({charges, observations, children}, {charges: 1, observations: 1, children: 1});
  } finally {
    reader.requestStop();assert.equal(reader.observe().cleanupConfirmed, true);
    assert.equal(readerFactory.retire(), true);
  }
});

test('Salesforce Site binds original Account read and write grants to the same private material', async t => {
  const f = await fixture(t);
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, current());
  const read = await f.invoke(acquired, 'same-original-read');
  const write = acquired.forAuthorization(f.setup.write, current());
  assert.equal(acquired.authorization, f.setup.observe);
  assert.equal(write.authorization, f.setup.write);
  assert.equal(acquired.credential.binding, write.credential.binding);
  const result = await f.invoke(write, 'same-original-write', true);
  assert.equal(read.statusCode, 200);
  assert.equal(result.statusCode, 204);
  const journal = f.setup.journal;
  assert.equal(journal.inspect(read.useCid)!.outcome, 'succeeded');
  assert.equal(journal.inspect(result.useCid)!.outcome, 'succeeded');
  assert.notEqual(read.useCid, result.useCid);
  withHttpsCredentialRunResponseOriginal(read, acquired.credential.control, journal, facts => {
    assert.equal(facts.scope, f.setup.observe.scope);
    assert.equal(facts.method, 'GET');
  });
  withHttpsCredentialRunResponseOriginal(result, write.credential.control, journal, facts => {
    assert.equal(facts.scope, f.setup.write.scope);
    assert.equal(facts.method, 'PATCH');
  });
  assert.equal(f.setup.seen.length - f.initialRequests, 2);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site refuses copied grants and a foreign acquisition without replacing its original', async t => {
  const f = await fixture(t);
  assert.throws(() => f.setup.site.bindRecordAcquisition({...f.setup.observe}, current()),
    {code: 'ForeignSalesforceRecordAcquisitionAuthorization'});
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, current());
  assert.throws(() => acquired.forAuthorization({...f.setup.write}, current()),
    {code: 'ForeignSalesforceRecordAcquisitionAuthorization'});
  const decision = await f.setup.authorization.authorize('acquisition', {
    connection: f.setup.site.connection, resource: 'Test_Record__c', operation: 'read'},
  {subjectCid: cid('9')});
  const foreign = f.setup.site.issueGrant({operation: 'salesforce:record:observe',
    decision, resource: 'Test_Record__c', runInvocationCid: cid('9'),
    dispatchRequestCid: cid('2'), taskAttempt: 2, maxUses: 2});
  assert.throws(() => acquired.forAuthorization(foreign, current()),
    {code: 'ForeignSalesforceRecordAcquisitionAuthorization'});
  assert.equal(f.setup.seen.length, f.initialRequests);
  const result = await f.invoke(acquired, 'still-original-read');
  assert.equal(result.statusCode, 200);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site rechecks the original Account after an awaited Host current observation', async t => {
  const f = await fixture(t);
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, {
    assertCurrent() {}, async observeCurrent() { f.setup.authorization.close(); },
  });
  let failure: unknown;
  await assert.rejects(f.invoke(acquired, 'closed-account-before-send'), cause => {
    failure = cause; return typeof (cause as {code?: unknown} | undefined)?.code === 'string';
  });
  assert.throws(() => acquired.forAuthorization(f.setup.write, current()), cause => cause === failure);
  assert.equal(f.setup.seen.length, f.initialRequests);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site refuses changed original profile and stays refused after byte restoration', async t => {
  const f = await fixture(t);
  const original = await readFile(f.setup.profilePath);
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, {
    assertCurrent() {}, async observeCurrent() {
      const changed = JSON.parse(original.toString('utf8'));
      changed.siteGeneration++;
      await writeFile(f.setup.profilePath, JSON.stringify(changed));
    },
  });
  let failure: unknown;
  try {
    await assert.rejects(f.invoke(acquired, 'changed-profile-before-send'), cause => {
      failure = cause; return (cause as {code?: string}).code === 'SalesforceRecordAcquisitionProfileChanged';
    });
  } finally { await writeFile(f.setup.profilePath, original); }
  assert.throws(() => acquired.forAuthorization(f.setup.write, current()), cause => cause === failure);
  assert.equal(f.setup.seen.length, f.initialRequests);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site cannot send replacement material after its original read', async t => {
  const f = await fixture(t);
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, current());
  await f.invoke(acquired, 'before-material-rotation');
  const write = acquired.forAuthorization(f.setup.write, current());
  f.rotate('different-account-material');
  await assert.rejects(f.invoke(write, 'after-material-rotation', true),
    {code: 'RemoteCredentialBindingChanged'});
  const resolutions = f.resolutions();
  await assert.rejects(f.invoke(write, 'no-material-reprobe', true),
    {code: 'RemoteCredentialBindingChanged'});
  assert.equal(f.resolutions(), resolutions);
  assert.equal(f.setup.seen.length - f.initialRequests, 1);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site holds the original Journal while a closing borrow is awaiting currentness', async t => {
  const f = await fixture(t);
  const entered = deferred(), released = deferred();
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, {
    assertCurrent() {}, async observeCurrent() { entered.resolve(); await released.promise; },
  });
  const result = f.invoke(acquired, 'held-current-observation');
  try {
    await entered.promise;
    assert.equal(acquired.close(), 'pending');
    assert.throws(() => f.setup.site.close(), {code: 'RowSourceCredentialAcquisitionCleanupPending'});
    assert.equal(f.setup.site.cleanupPending(), true);
  } finally { released.resolve(); }
  await assert.rejects(result);
  assert.equal(f.setup.seen.length, f.initialRequests);
  assert.equal(acquired.close(), 'closed');
  f.setup.site.close();
  assert.equal(f.setup.site.cleanupPending(), false);
});

test('Salesforce Site keeps a lost write reply Unknown without a second physical send', async t => {
  const f = await fixture(t, {loseWriteReplyOnce: true});
  const acquired = f.setup.site.bindRecordAcquisition(f.setup.observe, current());
  await f.invoke(acquired, 'before-lost-write-reply');
  const write = acquired.forAuthorization(f.setup.write, current());
  await assert.rejects(f.invoke(write, 'original-lost-write-reply', true));
  const uses = f.setup.journal.recover();
  assert.equal(uses.at(-1)!.outcome, 'unknown');
  const count = f.setup.seen.length;
  await assert.rejects(f.invoke(write, 'original-lost-write-reply', true));
  assert.equal(f.setup.seen.length, count);
  assert.equal(count - f.initialRequests, 2);
  assert.equal(acquired.close(), 'closed');
});

test('Salesforce Site does not infer acquisition capacity from its issued grants', async t => {
  const f = await fixture(t, {runAcquisitionLimits: undefined});
  assert.throws(() => f.setup.site.bindRecordAcquisition(f.setup.observe, current()),
    {code: 'SalesforceRecordAcquisitionUnavailable'});
  assert.equal(f.setup.seen.length, f.initialRequests);
});

test('managed Salesforce registry preserves original target and write purpose and refuses Account closure before send', async t => {
  const f = await fixture(t), originalSite = installedRowCredentialOperationSite(f.setup.site.credential) as CredentialSite;
  assert.equal(originalSite.authorizationPurpose(f.setup.observe).kind, 'target-read');
  assert.equal(originalSite.authorizationPurpose(f.setup.write).kind, 'effect');
  assert.throws(() => originalSite.authorizationPurpose({...f.setup.observe}),
    {code: 'RowSourceAuthorizationPurposeUnavailable'});
  const acquired = originalSite.bindRunAcquisition(f.setup.observe, {
    assertCurrent() {}, async observeCurrent() {f.setup.authorization.close();},
  });
  try {
    await assert.rejects(f.invoke(acquired, 'managed-original-account-closure'),
      {code: 'AuthorizationDecisionScopeClosed'});
    assert.equal(f.setup.seen.length, f.initialRequests);
  } finally {assert.equal(acquired.close(), 'closed');}
});

test('managed Salesforce registry keeps the original profile fence before target IO', async t => {
  const f = await fixture(t), originalSite = installedRowCredentialOperationSite(f.setup.site.credential) as CredentialSite;
  const original = await readFile(f.setup.profilePath);
  const acquired = originalSite.bindRunAcquisition(f.setup.observe, {
    assertCurrent() {}, async observeCurrent() {
      const changed = JSON.parse(original.toString('utf8')); changed.siteGeneration++;
      await writeFile(f.setup.profilePath, JSON.stringify(changed));
    },
  });
  try {
    await assert.rejects(f.invoke(acquired, 'managed-original-profile-fence'),
      {code: 'SalesforceRecordAcquisitionProfileChanged'});
    assert.equal(f.setup.seen.length, f.initialRequests);
  } finally {
    await writeFile(f.setup.profilePath, original);
    assert.equal(acquired.close(), 'closed');
  }
});

test('managed Salesforce metadata child binds the original Describe issuer without minting another grant', async t => {
  const f = await fixture(t), site = f.setup.site, originalSite = installedRowCredentialOperationSite(site.credential) as CredentialSite;
  let reads = 0;
  const catalog = await site.describeEffectCatalog({resources: ['Test_Record__c'],
    runInvocationCid: cid('1'), dispatchRequestCid: cid('2'), occurrence: 'managed-original-description',
    async readChild(original, input) {
      const purpose = originalSite.authorizationPurpose(original);
      assert.equal(purpose.kind, 'read'); assert.equal(purpose.resource, 'Test_Record__c');
      assert.strictEqual(input.grant, original.grant);
      const acquired = originalSite.bindRunAcquisition(original, current());
      try {
        reads++;
        return await callHttpsCredentialResource({...input, ...acquired.credential} as CredentialRequest);
      } finally {assert.equal(acquired.close(), 'closed');}
    }});
  assert.equal(reads, 1);
  assert.equal(f.setup.seen.length - f.initialRequests, 1);
  assert.deepEqual(catalog.evidence!.names, ['Test_Record__c']);
});

test('managed Salesforce Describe enters the same synchronous construction frame around native phases while leaving HTTP outside', async t => {
  let active = false, checking = false, entries = 0;
  const observed: string[] = [];
  const names = ['salesforceCatalogBeginNamed', 'salesforceCatalogAcceptHttpDescribe',
    'salesforceCatalogResponseSha256', 'salesforcePrepareCatalogObservation', 'salesforceCatalogObservationJson'] as const;
  const provider = Object.freeze({...salesforceMoon, ...Object.fromEntries(names.map(name =>
    [name, (...args: unknown[]) => {
      if (checking) {assert(active, `${name} must have original before-call backing`);observed.push(name);}
      return Reflect.apply(salesforceMoon[name], salesforceMoon, args);
    }]))});
  const f = await fixture(t, {salesforceMoon: provider}), site = f.setup.site;
  const originalSite = installedRowCredentialOperationSite(site.credential) as CredentialSite;
  checking = true;
  try {
    const catalog = await site.describeEffectCatalog({resources: ['Test_Record__c'],
      runInvocationCid: cid('1'), dispatchRequestCid: cid('2'), occurrence: 'managed-construction-description',
      controlConstruction(receiver, method, args) {
        assert.equal(active, false);assert.equal(receiver, undefined);entries++;active = true;
        try {return Reflect.apply(method, receiver, args);} finally {active = false;}
      },
      async readChild(original, input) {
        assert.equal(active, false, 'a synchronous construction borrow never spans the HTTP await');
        const acquired = originalSite.bindRunAcquisition(original, current());
        try {return await callHttpsCredentialResource({...input, ...acquired.credential} as CredentialRequest);}
        finally {assert.equal(acquired.close(), 'closed');}
      }});
    assert.equal(catalog.evidence!.names[0], 'Test_Record__c');
    assert.equal(f.setup.seen.length - f.initialRequests, 1);
    assert.equal(entries, 4, 'begin, original Grant, response projection and final observation');
    assert.deepEqual(new Set(observed), new Set(names));
    assert.equal(active, false);
  } finally {checking = false;}
});
