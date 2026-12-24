// Actual exported JS sequencers with explicit compiler, authorization, current,
// transport and accounting ports. No nominal Core, RowRun, Account or HTTPS
// acceptance is inferred from these callback-boundary cases.
import assert from 'node:assert/strict';
import type {bindInstalledSourceConstruction} from '../../../host-node/installed-host-services.mjs';
import {fixtureHttpCredential} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import test from 'node:test';
import {createInstalledRowSourceAcquisition} from '../../../host-node/installed-row-source-acquisition.mjs';
import {readSalesforceQuery} from
  '../site/salesforce-query-read.mjs';
import {credentialInvocationBindingKeys} from
  '../../../host-common/credential-scope-fields.generated.mjs';
import {boundConstructionActualFixture} from
  '../../../host-node/fixtures/bound-construction-actual.fixture.mjs';
import {installedConnectors} from
  '../../../connectors-builtin/installations.generated.mjs';
import {createInstalledConnectorTable} from
  '../../../host-node/installed-connectors.mjs';

type AcquisitionPorts = Parameters<typeof createInstalledRowSourceAcquisition>[0];
type AcquisitionOpen = Parameters<ReturnType<typeof createInstalledRowSourceAcquisition>['open']>[0];
type QueryOptions = Parameters<typeof readSalesforceQuery>[0];
type Construction = ReturnType<typeof bindInstalledSourceConstruction>;
type BodyResponse = {accepted: boolean; statusCode: number; body: Buffer};
type Accounting = (original: {response: BodyResponse; events: string[]}) => unknown;
type PreparedSite = Awaited<ReturnType<Construction['openSpecializedSite']>> &
  {authorization: {assertConfigurationCurrent(): unknown}};

const operation = 'salesforce:query:read';
const path = '/services/data/v62.0/query?q=SELECT%20Id%20FROM%20Account';
// Explicit pinned-compiler Result port, not an opaque-value issuer or ABI test.
const ok = <Value,>(value: Value) => ({$tag: 1, _0: value});
const forbidden = () => assert.fail('Rejected response reached provider admission or delivery');
const fail = (code: string) => {throw Object.assign(new Error(code), {code});};

test('actual Salesforce discovery retains its original Site without a Run reader', async t => {
  const fixture = await boundConstructionActualFixture(t);
  const selected = await fixture.salesforceProfile();
  const original = installedConnectors.find(entry => entry.registration === 'salesforce')!;
  const module = await original.source!.load() as {load(profile: unknown, options: {construction: Construction}): Promise<unknown>};
  let opened!: PreparedSite;
  const connectorTable = createInstalledConnectorTable([{...original, source: {...original.source,
    async load() {return {...module, async load(profile: unknown, options: {construction: Construction}) {
      const bound = options.construction;
      const construction = Object.freeze({...bound,
        async openSpecializedSite(input: Parameters<Construction['openSpecializedSite']>[0]) {
          opened = await bound.openSpecializedSite(input) as PreparedSite;
          return opened;
        },
        createResourceDiscovery(input: Parameters<Construction['createResourceDiscovery']>[0]) {
          assert.ok(opened?.site);
          assert.doesNotThrow(() => opened.authorization.assertConfigurationCurrent());
          return bound.createResourceDiscovery(input);
        }});
      return module.load(profile, {...options, construction});
    }};}}}]);
  const source = await fixture.load(selected, {connectorTable});
  assert.equal(fixture.sources[0], source);
  assert.equal('openPhysicalCapture' in source, false);
  assert.ok('discoveryOnly' in source && source.discoveryOnly === true);
  assert.equal(typeof ('discovery' in source && source.discovery), 'function');
  assert.equal(fixture.retire(), false, 'the actual Source retains its original initialization parent');
  assert.doesNotThrow(() => opened.authorization.assertConfigurationCurrent());
  await source.close();
  assert.throws(() => opened.authorization.assertConfigurationCurrent(),
    {code: 'AuthorizationDecisionScopeClosed'});
  await fixture.close();
  assert.equal(fixture.retire(), true);
});

for (const refused of [true, false]) {
  test(`actual native read facts ${refused ? 'never precede refused Run backing' : 'keep failed preparation in the same admitted Run cleanup'}`, async () => {
    const prepared = Object.freeze({checkedSource: Object.freeze({requirementCid: 'original-requirement'})});
    const program = Object.freeze({}), access = Object.freeze({});
    const acquisition = Object.freeze({}), ledger = Object.freeze({}), run = Object.freeze({});
    const originalRead = Object.freeze({}), provider = Object.freeze({});
    const transport = Object.freeze({transferBytes: 12n, executionBytes: 4n});
    const preparingSourceReads = new Set([originalRead]);
    const failure = Object.freeze({originalFailure: true}), events: string[] = [];
    const owner = {checkedOwner: program, effectful: false, access, occurrence: {stage: 0, input: 0, task: 0},
      acquisition, originalRead, resource: 'Account', wholeInput: false};
    const ports = {preparations: new WeakMap([[prepared, owner]]), originalReader: {capacity: provider},
      sourceAccess: access, captureCapacity(actual: unknown) {assert.equal(actual, owner);events.push('quote');},
      currentRead: async () => ({basis: 'policy'}), directReadIdentity: undefined,
      moon: {clientProgramRowSourceColumns(actual: unknown) {assert.equal(actual, acquisition);return ['Id'];}},
      cid: () => 'original-cid',
      resourceTransport(resource: string) {assert.equal(resource, 'Account');events.push('transport');return transport;},
      limits: {maxPageBytes: 4}, readerDemand: undefined, listingReportCapacity: undefined, preparingSourceReads,
      closeSourceRead: undefined,
      async prepareRead(input: {prepared: unknown; acquisition: unknown; resource: string}) {
        assert.equal(input.prepared, prepared);assert.equal(input.acquisition, acquisition);
        assert.equal(input.resource, 'Account');
        events.push('facts');throw failure;
      },
      startInstalledRowRun(input: {ledger: unknown; acquisition: unknown; originalRead: unknown; capacity: {provider: unknown}}) {
        assert.equal(input.ledger, ledger);assert.equal(input.acquisition, acquisition);
        assert.strictEqual(input.originalRead, originalRead);
        assert.deepEqual(input.capacity, {...transport, provider});
        assert.strictEqual(input.capacity.provider, provider);
        events.push('reserve');if (refused) throw failure;
        return {run, closeAfterFailure(actual: {started: boolean}) {assert.equal(actual.started, false);events.push('original-cleanup');}};
      },
    };
    const {open} = createInstalledRowSourceAcquisition(ports as unknown as AcquisitionPorts);
    await assert.rejects(open({preparedProgram: program, sourceAccess: access,
      preparedSource: prepared, ledger} as unknown as AcquisitionOpen), error =>
      (error as {cause?: unknown; outcome?: string}).cause === failure && (error as {outcome?: string}).outcome === 'not_started');
    assert.deepEqual(events, refused ? ['quote', 'transport', 'reserve']
      : ['quote', 'transport', 'reserve', 'facts', 'original-cleanup']);
    assert.equal(preparingSourceReads.has(originalRead), refused);
  });
}

function fixture(accounting?: Accounting) {
  const plan = Object.freeze({port: 'projection'});
  const read = Object.freeze({port: 'original-read'});
  const observation = Object.freeze({port: 'current-catalog'});
  const grant = Object.freeze({port: 'original-grant'});
  const scope = Object.freeze({
    ...Object.fromEntries(credentialInvocationBindingKeys.map(key => [key, 'same'])),
    operation, siteGeneration: 1,
  });
  const response: BodyResponse = {accepted: false, statusCode: 503,
    body: Buffer.from('original rejected response')};
  const events: string[] = [];
  let requests = 0;
  const moon: Record<string, (...args: unknown[]) => unknown> = {
    salesforceReadProjectionScopeMatches(actualPlan, ...fields) {
      assert.equal(actualPlan, plan);
      assert.deepEqual(fields, ['namespaceId', 'principal', 'environment',
        'siteKey', 'siteGeneration', 'connectorRegistration',
        'connectorRevision', 'resourceOrigin', 'runInvocationCid',
        'dispatchRequestCid'].map(key => (scope as Readonly<Record<string, unknown>>)[key]));
      return true;
    },
    salesforceRecheckReadProjection(actualPlan, actualObservation) {
      assert.equal(actualPlan, plan); assert.equal(actualObservation, observation);
      events.push('current'); return ok(undefined);
    },
  };
  const prefix = 'salesforceQueryRead';
  const begin = (...args: unknown[]) => {
    assert.equal(args[0], plan); assert.equal(args[1], 'v62.0');
    assert.equal(args[8], 2n);
    events.push('begin'); return ok(read);
  };
  moon.salesforceBeginQueryRead = begin;
  moon[prefix + 'NextPath'] = actual => {
    assert.equal(actual, read); events.push('next'); return ok(path);
  };
  for (const suffix of ['AcceptPage', 'Complete', 'RowCount', 'Finish', 'AcknowledgePage']) {
    moon[prefix + suffix] = forbidden;
  }
  moon.salesforceQueryReadInterrupt = actual => {
    assert.equal(actual, read); events.push('interrupt');
  };
  const options = {
    moon, plan, apiVersion: 'v62.0',
    initialAuthorization: {grant, scope, useId: 'same-query-use'},
    authorizationForPage: forbidden,
    credential: {...fixtureHttpCredential, port: 'credential'},
    refreshCatalog: async () => ({status: 'complete', observation}),
    limits: {maxBytes: 1024, maxNodes: 100, maxDepth: 8, maxRows: 2,
      maxLocatorUnits: 1024, maxPages: 2, maxTotalRows: 2},
    async callResource(input: Parameters<NonNullable<QueryOptions['callResource']>>[0]) {
      assert.equal(++requests, 1); assert.equal(input.grant, grant);
      assert.equal(input.returnRejectedResponse, true);
      assert.equal(input.maxResponseBytes, 1024);
      assert.deepEqual([...(input.operations as Map<string, unknown>)], [[operation, {method: 'GET', path}]]);
      events.push('response'); return response;
    },
    async chargePage(body: Uint8Array) {
      assert.equal(body, response.body); events.push('charge');
      if (accounting) await accounting({response, events});
      events.push('charged'); return Object.freeze({port: 'original-charge'});
    },
    consumePage: forbidden,
  };
  return {events, response,
    run: () => readSalesforceQuery(options as unknown as QueryOptions)};
}

test(`Salesforce Peek query charges the original rejected body before refusal`, async () => {
  const f = fixture();
  await assert.rejects(f.run(), error => (error as {code?: string}).code === 'SalesforceQueryResourceRejected');
  assert.deepEqual(f.events, ['current', 'begin', 'next', 'response', 'charge', 'charged', 'interrupt']);
});

test(`Salesforce Peek query preserves accounting failure and interrupts the original read`, async () => {
  const originalError = new Error('Original accounting refusal');
  const f = fixture(() => { throw originalError; });
  await assert.rejects(f.run(), error => error === originalError);
  assert.deepEqual(f.events, ['current', 'begin', 'next', 'response', 'charge', 'interrupt']);
});

test(`Salesforce Peek query awaits pending accounting without upgrading the original rejection`, async () => {
  let entered!: () => void, release!: () => void;
  const started = new Promise<void>(resolve => { entered = resolve; });
  const pending = new Promise<void>(resolve => { release = resolve; });
  const f = fixture(async ({response}) => {
    response.accepted = true;
    entered();
    await pending;
  });
  let settled = false;
  const rejected = assert.rejects(f.run(), error => (error as {code?: string}).code === 'SalesforceQueryResourceRejected')
    .finally(() => { settled = true; });
  try {
    await started;
    assert.equal(settled, false);
    assert.deepEqual(f.events, ['current', 'begin', 'next', 'response', 'charge']);
  } finally {
    release();
  }
  await rejected;
  assert.deepEqual(f.events, ['current', 'begin', 'next', 'response', 'charge', 'charged', 'interrupt']);
});
