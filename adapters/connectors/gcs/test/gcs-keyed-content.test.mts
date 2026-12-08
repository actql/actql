import assert from 'node:assert/strict';
import test from 'node:test';
import {readGcsKeyedContent} from '../site/gcs-keyed-content.mjs';
import {ownRuntimeRequestValidation} from '../../../host-common/node-http-request-validation.mjs';
import {registerCredentialHttpAdmission} from '../../../host-common/remote-credential-control.mjs';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as providerMoon from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import {fixtureHttpControl} from '../../../host-common/fixtures/credential-http.fixture.mjs';

type Options = Parameters<typeof readGcsKeyedContent>[0];
type Capture = Parameters<Options['captureContent']>[0];
type Page = Parameters<Options['consumePage']>[0];
type Charge = {body: Buffer};
type PhysicalRequest = Readonly<{method: string; path: string; headers: unknown; body?: unknown}>;
type Invocation = Readonly<{
  operations: ReadonlyMap<string, PhysicalRequest>;
  returnRejectedResponse: boolean;
  maxResponseBytes: number;
  signal: AbortSignal;
  useId: string;
  journal: Readonly<{fixture?: boolean}>;
}>;
type PhysicalResponse = {
  accepted: boolean; statusCode: number; headers: readonly (readonly [string, string])[];
  body: Buffer; useCid?: string;
};
type Mutable<T> = {-readonly [Key in keyof T]: T[Key]};
type FixtureOptions = Mutable<Omit<Options, 'callResource' | 'limits' | 'columns'>> & {
  callResource(invocation: Invocation): Promise<PhysicalResponse>;
  limits: Mutable<Options['limits']>;
  columns?: string[];
};
type FixtureState = {
  requests: {method: string; target: string; headers: unknown}[];
  calls: Invocation[];
  charges: Charge[];
  pages: Page[];
  verification: number[];
  captures: Capture[];
  currentChecks: number;
  pending?: Charge;
  resolvedResource?: object;
};

const generation = '9007199254740993';
const metadata = {bucket: 'actql-fixture', name: 'test/e\u0301%2F.csv',
  generation, metageneration: '9007199254740995', size: '9',
  contentType: 'text/csv', crc32c: '4waSgw=='};
const payload = Buffer.from('123456789');
const resource = Object.freeze({$fixtureResource: 'original-resource'});
const content = Object.freeze({$fixtureContent: 'actually-verified-bytes'});
const expectedRow = (mediaType = 'text/csv') => ({resource, version: generation,
  name: 'test/e\u0301%2F.csv', media_type: mediaType, content});
const scope = {operation: 'gcs:file:read', resourceOrigin: 'https://storage.googleapis.com',
  siteGeneration: 1, connectorRegistration: 'gcs', connectorRevision: 'gcs/0.1'};

function fixture(reportedMediaType = 'text/csv') {
  const state: FixtureState = {requests: [], calls: [], charges: [], pages: [], verification: [],
    captures: [], currentChecks: 0, pending: undefined};
  const options: FixtureOptions = {moon: providerMoon, requestWire: JSON.stringify({resource, version: generation}),
    credential: {control: fixtureHttpControl, journal: {fixture: true}},
    limits: {maxMetadataBytes: 4096, maxContentBytes: 9, maxRequestBytes: 4096,
      maxAttempts: 2, maxTimeMs: 1000},
    resolveResource: async observed => {
      assert.deepEqual(observed, resource);
      state.resolvedResource = observed;
      return {bucket: metadata.bucket, objectName: metadata.name, prefix: 'test/'};
    },
    beginRequest: async body => {
      assert.equal(state.pending, undefined, 'one charge must settle before another send');
      state.requests.push(JSON.parse(body.toString('utf8')));
      return {grant: {}, useId: `request-${state.requests.length}`, scope};
    },
    chargePage: body => {
      assert.equal(state.pending, undefined);
      const ticket = {body: Buffer.from(body)};
      state.charges.push(ticket); state.pending = ticket; return ticket;
    },
    consumePage: async (rows, {charge}) => {
      assert.equal(charge, state.pending, 'consume the exact actual-body ticket once');
      state.pages.push(rows); state.pending = undefined;
    },
    chargeVerification: async bytes => { state.verification.push(bytes); },
    verifyRead: async () => { state.currentChecks++; },
    captureContent: async observed => {
      assert.deepEqual(observed.bytes, payload);
      assert.equal(observed.mediaType, reportedMediaType);
      assert.equal(observed.contentCid,
        'sha256:15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225');
      state.captures.push(observed); return content;
    },
    callResource: async invocation => {
      state.calls.push(invocation);
      return {accepted: true, statusCode: 200, headers: [],
        body: state.calls.length === 1 ? Buffer.from(JSON.stringify({
          ...metadata, contentType: reportedMediaType})) : payload};
    }};
  return {options, state};
}

test('keyed GCS capture sequences actual request observations and consumes metadata/media tickets once', async () => {
  const {options, state} = fixture();
  const validateBody = ownRuntimeRequestValidation(commonMoon)!.body!;
  let validated = 0;
  const control = registerCredentialHttpAdmission({}, {...commonMoon,
    clientCredentialHttpDraftBody(...args: Parameters<typeof validateBody>) {
      validated++;
      return validateBody(...args);
    },
  });
  options.credential = {journal: {fixture: true}, control};
  const begin = options.beginRequest;
  const authorizedAt: number[] = [];
  options.beginRequest = wire => {authorizedAt.push(validated);return begin(wire);};
  await readGcsKeyedContent(options);
  assert.deepEqual(authorizedAt, [1, 4]);
  assert.equal(validated, 5);
  assert.equal(state.requests.length, 2); assert.equal(state.calls.length, 2);
  assert.deepEqual(state.pages, [[], [expectedRow()]]);
  assert.equal(state.charges.length, 2); assert.equal(state.pending, undefined);
  assert.equal(state.captures.length, 1); assert.equal(state.currentChecks, 1);
  assert.deepEqual(state.verification, [9]);
  for (const [index, call] of state.calls.entries()) {
    const actual = call.operations.get(scope.operation)!;
    assert.equal(state.requests[index].method, actual.method);
    assert.equal(state.requests[index].target, actual.path);
    assert.deepEqual(state.requests[index].headers, actual.headers);
    assert.equal(call.useId, `request-${index + 1}`);
  }
  assert.equal(state.requests[0].target,
    '/storage/v1/b/actql-fixture/o/test%2Fe%CC%81%252F.csv?generation=9007199254740993&ifGenerationMatch=9007199254740993');
  assert.equal(state.requests[1].target,
    '/storage/v1/b/actql-fixture/o/test%2Fe%CC%81%252F.csv?generation=9007199254740993&ifGenerationMatch=9007199254740993&alt=media&ifMetagenerationMatch=9007199254740995');
});

for (const [name, reportedMediaType] of [
  ['type and subtype case', 'Application/PDF'],
  ['decomposed parameter value', 'Text/Plain;Label="e\u0301";X-ID=AbC'],
  ['composed parameter value', 'Text/Plain;Label="\u00e9";X-ID=AbC'],
  ['quoted escapes and parameter case', 'Text/Plain;Label="A\\"B\\\\C";CHARSET=UTF-8'],
]) {
  test(`keyed GCS capture preserves the original MIME report: ${name}`, async () => {
    const {options, state} = fixture(reportedMediaType);
    await readGcsKeyedContent(options);
    // This executes the provider transport with fixture exchanges and a
    // fixture capture owner. It does not issue a ContentRef or prove real GCS
    // acceptance. Canonical projection belongs to the checked Core issuer;
    // the transport must not discard the original report before that boundary.
    assert.equal(state.captures.length, 1);
    const captured = state.captures[0];
    assert.equal(captured.mediaType, reportedMediaType);
    assert.equal(captured.metadata.mediaType, reportedMediaType);
    assert.equal(JSON.parse(state.charges[0].body.toString('utf8')).contentType, reportedMediaType);
    assert.equal(captured.metadata.generation, generation);
    assert.equal(captured.metadata.metageneration, '9007199254740995');
    assert.deepEqual(captured.bytes, payload);
    assert.deepEqual(state.pages, [[], [expectedRow(reportedMediaType)]]);
    assert.equal(state.pending, undefined);
    assert.equal(state.requests.length, 2);
    assert.equal(state.calls.length, 2, 'report preservation does not reacquire content');
    assert.equal(state.currentChecks, 1);
    assert.deepEqual(state.verification, [9]);
  });
}

test('the explicit source-only legacy path retains its original three-column content row', async () => {
  const {options, state} = fixture();
  options.moon = undefined;
  await readGcsKeyedContent(options);
  assert.deepEqual(state.pages, [[], [{resource, version: generation, content}]]);
  assert.equal(state.calls.length, 2);
  assert.equal(state.charges.length, 2);
  assert.equal(state.pending, undefined);
});

test('an original three-column response port with the modern provider receives no undeclared fields', async () => {
  const {options, state} = fixture();
  options.columns = ['content', 'resource', 'version'];
  const resolve = options.resolveResource;
  options.resolveResource = async (...args) => {
    const result = await resolve(...args);
    options.columns!.push('name', 'media_type');
    return result;
  };
  await readGcsKeyedContent(options);
  assert.deepEqual(state.pages, [[], [{resource, version: generation, content}]]);
  assert.equal(state.calls.length, 2);
  assert.equal(state.captures.length, 1);
  assert.equal(state.pending, undefined);
});

for (const columns of [['name', 'name'], ['resource', 'unknown'],
  ['resource', 'version', 'name', 'media_type', 'content', 'unknown'], {}]) {
  test(`invalid original content response columns ${JSON.stringify(columns)} refuse before I/O`, async () => {
    const {options, state} = fixture();
    options.columns = columns as string[];
    await assert.rejects(readGcsKeyedContent(options), {code: 'InvalidGcsKeyedContentRead'});
    assert.equal(state.calls.length, 0);
    assert.equal(state.requests.length, 0);
    assert.equal(state.charges.length, 0);
    assert.equal(state.captures.length, 0);
  });
}

test('the public name and media type borrow original metadata across the asynchronous capture', async () => {
  const {options, state} = fixture('Text/Plain;Label="e\u0301"');
  const capture = options.captureContent;
  options.captureContent = async observed => {
    await Promise.resolve();
    // A capture callback cannot change the checked original metadata which
    // supplies both the ContentRef report and its public companion columns.
    assert.equal(Object.isFrozen(observed.metadata), true);
    assert.throws(() => { (observed.metadata as Mutable<Capture['metadata']>).objectName = 'foreign/name'; }, TypeError);
    assert.throws(() => { (observed.metadata as Mutable<Capture['metadata']>).mediaType = 'application/octet-stream'; }, TypeError);
    return capture(observed);
  };
  await readGcsKeyedContent(options);
  const row = state.pages[1][0];
  assert.deepEqual(row, expectedRow('Text/Plain;Label="e\u0301"'));
  assert.equal(row.name, state.captures[0].metadata.objectName);
  assert.equal(row.media_type, state.captures[0].metadata.mediaType);
  assert.equal(row.resource, state.resolvedResource,
    'reuse the same original parsed request Resource DATA, not the fixture object before JSON encoding');
  assert.equal(row.content, content);
  assert.equal(state.calls.length, 2);
  assert.equal(state.charges.length, 2);
});

test('wrong media bytes leave the original physical ticket pending and produce no ContentRef row', async () => {
  const {options, state} = fixture(); const call = options.callResource;
  options.callResource = async invocation => {
    const response = await call(invocation);
    return state.calls.length === 2 ? {...response, body: Buffer.from('wrongbyte')} : response;
  };
  await assert.rejects(readGcsKeyedContent(options), {code: 'GcsContentDigestMismatch'});
  assert.deepEqual(state.pages, [[]]); assert.equal(state.captures.length, 0);
  assert.equal(state.pending, state.charges[1]); assert.equal(state.calls.length, 2);
});

test('current authorization refusal after positive read work stops before Store transfer', async () => {
  const {options, state} = fixture();
  options.verifyRead = async () => { throw Object.assign(new Error('FixtureRevoked'), {code: 'FixtureRevoked'}); };
  await assert.rejects(readGcsKeyedContent(options), {code: 'FixtureRevoked'});
  assert.equal(state.calls.length, 2); assert.equal(state.captures.length, 0);
  assert.deepEqual(state.pages, [[]]); assert.equal(state.pending, state.charges[1]);
});

test('cancellation after capture keeps the original media ticket and publishes no keyed row', async () => {
  const {options, state} = fixture();
  const controller = new AbortController();
  const reason = new Error('FixtureCancelledAfterCapture');
  const capture = options.captureContent;
  options.signal = controller.signal;
  options.captureContent = async observed => {
    const captured = await capture(observed);
    controller.abort(reason);
    return captured;
  };
  await assert.rejects(readGcsKeyedContent(options), error => error === reason);
  // Actual verified bytes remain with their capture owner. Cancellation is
  // neither cleanup proof nor permission to consume/replace its media ticket.
  assert.equal(state.captures.length, 1);
  assert.deepEqual(state.captures[0].bytes, payload);
  assert.deepEqual(state.pages, [[]]);
  assert.equal(state.pending, state.charges[1]);
  assert.equal(state.charges.length, 2);
  assert.equal(state.requests.length, 2);
  assert.equal(state.calls.length, 2, 'no replacement read after cancellation');
});

test('keyed row consumer failure keeps captured bytes and the exact media charge for its owner', async () => {
  const {options, state} = fixture();
  const failure = new Error('FixtureRowConsumerFailed');
  const consume = options.consumePage;
  const attempted: {rows: Page; charge: unknown}[] = [];
  options.consumePage = async (rows, observation) => {
    if (rows.length === 0) return consume(rows, observation);
    attempted.push({rows, charge: observation.charge});
    throw failure;
  };
  await assert.rejects(readGcsKeyedContent(options), error => error === failure);
  assert.deepEqual(attempted, [{rows: [expectedRow()],
    charge: state.charges[1]}]);
  assert.equal(attempted[0].charge, state.pending);
  assert.equal(state.captures.length, 1);
  assert.deepEqual(state.pages, [[]]);
  assert.equal(state.charges.length, 2);
  assert.equal(state.requests.length, 2);
  assert.equal(state.calls.length, 2, 'consumer failure cannot resend a read');
});

for (const missing of [undefined, null]) {
  test(`missing capture receipt ${missing} publishes no keyed row and retains the media ticket`, async () => {
    const {options, state} = fixture();
    const capture = options.captureContent;
    options.captureContent = async observed => {
      await capture(observed);
      return missing;
    };
    await assert.rejects(readGcsKeyedContent(options),
      {code: 'GcsContentCaptureReceiptMissing'});
    // This uses the actual transport/dispatcher with fixture credential and
    // capture ports, not Core ContentRef admission or installed GCS evidence.
    assert.equal(state.captures.length, 1);
    assert.deepEqual(state.captures[0].bytes, payload);
    assert.deepEqual(state.pages, [[]]);
    assert.equal(state.pending, state.charges[1]);
    assert.equal(state.charges.length, 2);
    assert.equal(state.requests.length, 2);
    assert.equal(state.calls.length, 2, 'missing capture receipt cannot reacquire content');
  });
}

test('foreign Resource resolution refuses before any request or credential use', async () => {
  const {options, state} = fixture();
  options.resolveResource = (async () => undefined) as unknown as Options['resolveResource'];
  await assert.rejects(readGcsKeyedContent(options), {code: 'GcsKeyedResourceUnavailable'});
  assert.equal(state.requests.length, 0); assert.equal(state.calls.length, 0);
});

test('unknown media exchange is never retried and never invokes the capture owner', async () => {
  const {options, state} = fixture(); const call = options.callResource;
  options.callResource = async invocation => {
    const response = await call(invocation);
    if (state.calls.length === 2) throw new Error('FixtureExchangeUnknown');
    return response;
  };
  await assert.rejects(readGcsKeyedContent(options), /FixtureExchangeUnknown/u);
  assert.equal(state.calls.length, 2); assert.equal(state.charges.length, 1);
  assert.deepEqual(state.pages, [[]]); assert.equal(state.captures.length, 0);
});

for (const phase of ['resolveResource', 'beginRequest'] as const) {
  test(`keyed limits cannot widen while awaiting ${phase}`, async () => {
    const {options, state} = fixture();
    options.limits.maxContentBytes = 8;
    const original = options[phase] as (originalInput: object, signal?: AbortSignal) => unknown;
    options[phase] = (async (...args: Parameters<typeof original>) => {
      await Promise.resolve();
      options.limits.maxContentBytes = 9;
      options.limits.maxMetadataBytes = 8192;
      return original(...args);
    }) as Options['resolveResource'] & Options['beginRequest'];
    await assert.rejects(readGcsKeyedContent(options), {code: 'GcsContentMetadataMismatch'});
    assert.equal(state.requests.length, 1);
    assert.equal(state.calls.length, 1);
    assert.equal(state.calls[0].maxResponseBytes, 4096);
    assert.deepEqual(state.pages, [[]]);
    assert.equal(state.pending, undefined);
    assert.equal(state.captures.length, 0);
  });
}

for (const [name, change] of [
  ['outside prefix', {objectName: 'other/secret.csv'}],
  ['invalid object text', {objectName: 'test/\uD800'}],
  ['invalid bucket', {bucket: ''}],
  ['invalid prefix', {prefix: 1}],
]) {
  test(`resolved keyed locator ${name} refuses before attempt observation or credential use`, async () => {
    const {options, state} = fixture();
    options.resolveResource = async () => ({bucket: metadata.bucket,
      objectName: metadata.name, prefix: 'test/', ...change as Partial<Awaited<ReturnType<Options['resolveResource']>>>});
    await assert.rejects(readGcsKeyedContent(options), {code: 'InvalidGcsContentRead'});
    assert.equal(state.requests.length, 0);
    assert.equal(state.calls.length, 0);
    assert.equal(state.charges.length, 0);
    assert.equal(state.captures.length, 0);
  });
}
