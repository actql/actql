// Actual account-read JS with explicit projection, authorization, current,
// transport and accounting ports. No Common issuer, Account/RowRun, physical
// HTTPS or ordinary Host qualification is inferred from these interleavings.
import {fixtureHttpCredential} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {credentialInvocationBindingKeys} from
  '../../../host-common/credential-scope-fields.generated.mjs';
import {observeHubSpotAccount, HUBSPOT_ACCOUNT_DETAILS_OPERATION,
  HubSpotAccountObservationFailure} from '../site/hubspot-account-read.mjs';
import type {HubSpotResourceInput} from '../site/hubspot-account-read.mjs';

type Response = {accepted: boolean; statusCode: number; body: Buffer};
type ObserveOptions = Parameters<typeof observeHubSpotAccount>[0];
const runtime = await import(new URL(
  '../../../../_build/js/release/build/connectors/hubspot/host_node/host_node.js', import.meta.url).href) as ObserveOptions['moon'];

type Options = Omit<ObserveOptions, 'callResource'> & {
  current(): Promise<void>;
  signal?: AbortSignal;
  callResource(input: HubSpotResourceInput): Promise<Response>;
};

function fixture({accepted, statusCode, accounting}: {
  accepted: boolean; statusCode: number; accounting?: (response: Response) => unknown;
}) {
  const body = Buffer.from('{"portalId":7}');
  const response = {accepted, statusCode, body};
  const grant = Object.freeze({componentPort: 'original-grant'});
  const scope = Object.freeze({
    ...Object.fromEntries(credentialInvocationBindingKeys.map(name => [name, 'same'])),
    operation: HUBSPOT_ACCOUNT_DETAILS_OPERATION, siteGeneration: 1,
    resourceOrigin: 'https://api.hubapi.com',
  });
  const events: string[] = [];
  let projections = 0, consumptions = 0, requests = 0;
  const options: Options = {
    moon: {...runtime, hubspotProjectBoundAccountIdentity(actual, portalId, ...limits) {
      assert.strictEqual(actual, body); assert.equal(portalId, '7');
      assert.deepEqual(limits, [1024, 100, 8]); projections++;
      return runtime.hubspotProjectBoundAccountIdentity(actual, portalId, ...limits);
    }},
    originalPortalId: '7', authorization: {grant, scope, useId: 'same-account-use'},
    credential: {...fixtureHttpCredential, binding: Object.freeze({componentPort: 'original-binding'})},
    limits: {maxResponseBytes: 1024, maxNodes: 100, maxDepth: 8},
    async current() {events.push('current');},
    async callResource(input) {
      assert.strictEqual(input.grant, grant);
      assert.equal(input.returnRejectedResponse, true);
      assert.deepEqual([...(input.operations as ReadonlyMap<string, unknown>)], [[HUBSPOT_ACCOUNT_DETAILS_OPERATION,
        {method: 'GET', path: '/account-info/v3/details', headers: [['accept', 'application/json']]}]]);
      await input.currentBeforeSend!(); requests++; events.push('response');
      return response;
    },
    async chargeResponse(actual) {
      assert.strictEqual(actual, body); events.push('charge');
      await accounting?.(response);
      events.push('charged'); return Object.freeze({componentPort: 'same-charge'});
    },
    async consumeObservation() {consumptions++; events.push('consume');},
  };
  return {response, body, events, options, run: () => observeHubSpotAccount(options as ObserveOptions),
    get projections() {return projections;}, get consumptions() {return consumptions;},
    get requests() {return requests;}};
}

for (const field of ['accepted', 'statusCode'] as const) {
  test(`HubSpot account preserves original ${field} while response accounting is pending`, async () => {
    let entered!: () => void, release!: () => void;
    const started = new Promise<void>(resolve => {entered = resolve;});
    const held = new Promise<void>(resolve => {release = resolve;});
    const f = fixture({accepted: field === 'statusCode', statusCode: field === 'accepted' ? 200 : 503,
      async accounting(response) {
        (response as Record<typeof field, boolean | number>)[field] = field === 'accepted' ? true : 200;
        entered(); await held;
      }});
    let settled = false;
    const refused = assert.rejects(f.run(), error => {
      assert.ok(error instanceof HubSpotAccountObservationFailure);
      assert.equal(error.code, 'HubSpotAccountObservationRejected');
      assert.strictEqual(error.observation, f.response);
      assert.strictEqual(error.observation.body, f.body);
      return true;
    }).finally(() => {settled = true;});
    try {
      await started;
      assert.equal(settled, false);
      assert.equal(f.projections, 0); assert.equal(f.consumptions, 0);
      assert.deepEqual(f.events, ['current', 'current', 'response', 'charge']);
    } finally {release();}
    await refused;
    assert.equal(f.requests, 1); assert.equal(f.projections, 0); assert.equal(f.consumptions, 0);
    assert.deepEqual(f.events, ['current', 'current', 'response', 'charge', 'charged', 'current']);
  });
}

test('HubSpot account keeps original accounting failure ahead of HTTP classification', async () => {
  const cause = new Error('Original accounting failure');
  const f = fixture({accepted: false, statusCode: 503, accounting() {throw cause;}});
  await assert.rejects(f.run(), error => {
    assert.ok(error instanceof HubSpotAccountObservationFailure);
    assert.strictEqual(error.cause, cause);
    assert.strictEqual(error.observation, f.response);
    return true;
  });
  assert.equal(f.requests, 1); assert.equal(f.projections, 0); assert.equal(f.consumptions, 0);
  assert.deepEqual(f.events, ['current', 'current', 'response', 'charge']);
});

test('HubSpot account keeps current refusal separate from the received successful HTTP outcome', async () => {
  const cause = Object.assign(new Error('Original current refusal'), {code: 'ComponentCurrentRefusal'});
  const f = fixture({accepted: true, statusCode: 200});
  let checks = 0;
  f.options.current = async () => {
    f.events.push('current');
    if (++checks === 3) throw cause;
  };
  await assert.rejects(f.run(), error => {
    assert.strictEqual((error as HubSpotAccountObservationFailure).cause, cause);
    assert.equal((error as HubSpotAccountObservationFailure).code, cause.code);
    assert.strictEqual((error as HubSpotAccountObservationFailure).observation, f.response);
    return true;
  });
  assert.equal(f.requests, 1); assert.equal(f.projections, 0); assert.equal(f.consumptions, 0);
  assert.deepEqual(f.events, ['current', 'current', 'response', 'charge', 'charged', 'current']);
});

test('HubSpot account retains cancellation and original response custody after accounting', async () => {
  const controller = new AbortController(), cause = new Error('Original cancellation');
  const f = fixture({accepted: true, statusCode: 200, accounting() {controller.abort(cause);}});
  f.options.signal = controller.signal;
  await assert.rejects(f.run(), error => {
    assert.strictEqual((error as HubSpotAccountObservationFailure).cause, cause);
    assert.strictEqual((error as HubSpotAccountObservationFailure).observation, f.response);
    assert.strictEqual((error as HubSpotAccountObservationFailure).observation.body, f.body);
    return true;
  });
  assert.equal(f.requests, 1); assert.equal(f.projections, 0); assert.equal(f.consumptions, 0);
  assert.deepEqual(f.events, ['current', 'current', 'response', 'charge', 'charged', 'current']);
});
