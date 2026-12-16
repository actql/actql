import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {existsSync, mkdtempSync, rmSync} from 'node:fs';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {registerCredentialHttpAdmission} from '../../../host-common/remote-credential-control.mjs';
import {GCS_FILE_LIST_OPERATION} from '../site/gcs-file-listing.mjs';
import {runGcsFileListingFixture} from './gcs-file-listing.fixture.mjs';
import * as driver from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';

const root = new URL('../../../../', import.meta.url);
const commonArtifact = 'js/release/build/connectors_builtin_node/connectors_builtin_node.js';
async function loadCommon() {
  const build = new URL('_build/', root);
  const prepared = new URL(commonArtifact, build);
  if (existsSync(prepared)) return import(prepared.href);
  // This independent test also runs before the TypeScript cache check.
  // Keep the cold build out of the compiler's inputs while preserving the
  // generated runtime's relative imports from the repository root.
  const scratch = mkdtempSync(fileURLToPath(new URL('.gcs-http-fixture-', root)));
  try {
    execFileSync('moon', ['build', '--target', 'js', '--release', '--frozen', '-j', '2',
      '--target-dir', scratch, 'src/connectors_builtin_node'], {cwd: root, stdio: 'inherit'});
    return await import(pathToFileURL(join(scratch, commonArtifact)).href);
  } finally {
    rmSync(scratch, {recursive: true, force: true});
  }
}
const fixtureHttpControl = registerCredentialHttpAdmission(Object.freeze({}), await loadCommon());

type ListingOptions = Parameters<typeof runGcsFileListingFixture>[0];
type Mutable<T> = {-readonly [Key in keyof T]: T[Key]};
type Ticket = {bytes: Buffer};
type Selection = Parameters<ListingOptions['resourceFor']>[0];
type Call = {
  operations: Map<string, {method: string; path: string; body?: string}>;
  journal: Record<string, boolean>;
  returnRejectedResponse: boolean;
  beginPhysicalAttempt?(): void;
};
type Reply = {accepted: boolean; statusCode: number; headers: string[][]; body: Buffer};
type Options = Omit<Mutable<ListingOptions>, 'target' | 'limits' | 'credential' | 'listing' | 'chargePage' | 'callResource'> & {
  target: Mutable<ListingOptions['target']>; limits: Mutable<ListingOptions['limits']>;
  credential: {control?: object; journal: Record<string, boolean>}; listing: Mutable<ListingOptions['listing']>;
  chargePage(bytes: Buffer): Ticket; callResource(call: Call): Promise<Reply>;
};
type ListingEnvelope = {items: {name: string; path: string; resource: unknown}[]};

const scope = Object.freeze({operation: GCS_FILE_LIST_OPERATION,
  resourceOrigin: 'https://storage.googleapis.com', siteGeneration: 1,
  issuerAuthority: 'fixture', principal: 'fixture', namespaceId: 'fixture',
  environment: 'fixture', siteKey: 'fixture', runtimeBundleCid: 'fixture',
  connectorRegistration: 'gcs', connectorRevision: 'gcs/0.1',
  runInvocationCid: 'fixture', taskAttempt: 'fixture', dispatchRequestCid: 'fixture'});
const metadata = {bucket: 'actql-fixture', name: 'test/e\u0301%2F.csv',
  generation: '9007199254740993', size: '7', contentType: 'text/csv'};

function fixture(pages: readonly unknown[] = [
  {kind: 'storage#objects', nextPageToken: 'empty'},
  {kind: 'storage#objects', items: [metadata], nextPageToken: 'terminal'},
  {kind: 'storage#objects'},
]) {
  const state = {calls: [] as Call[], charges: [] as Ticket[], envelopes: [] as ListingEnvelope[],
    tokens: [] as (string | undefined)[], events: [] as string[]};
  const options: Options = {driver, target: {bucket: 'actql-fixture', prefix: 'test/'},
    limits: {maxPageBytes: 4096, maxPageItems: 3, maxRequestBytes: 4096, maxTimeMs: 1000},
    credential: {control: fixtureHttpControl, journal: {fixture: true}},
    listing: {
      beginRequest: async token => { state.tokens.push(token); state.events.push('begin'); },
      consumePage: async (body, {charge}) => {
        state.events.push('consume');
        assert.equal(charge, state.charges.at(-1));
        state.envelopes.push(JSON.parse(body.toString('utf8')));
      },
    },
    authorizationFor: async index => ({grant: {}, useId: `list-${index}`, scope}),
    resourceFor: target => ({$fixtureResource: target}),
    chargePage: bytes => {
      const ticket = {bytes: Buffer.from(bytes)};
      state.charges.push(ticket); state.events.push('charge'); return ticket;
    },
    callResource: async call => {
      state.events.push('send'); state.calls.push(call);
      return {accepted: true, statusCode: 200, headers: [],
        body: Buffer.from(JSON.stringify(pages[state.calls.length - 1]))};
    }};
  return {options, state};
}

test('opaque prefix listing retains exact query bytes, original page charge and Resource input', async () => {
  const prefix = 'test/e\u0301\t\0\u007f%2F/';
  const name = prefix + 'file.csv';
  const {options, state} = fixture([{kind: 'storage#objects', items: [{...metadata, name}]}]);
  options.target.prefix = prefix;
  await runGcsFileListingFixture(options);
  assert.equal(state.calls.length, 1);
  assert.equal(state.charges.length, 1);
  assert.equal(state.calls[0].operations.get(GCS_FILE_LIST_OPERATION)!.path,
    '/storage/v1/b/actql-fixture/o?prefix=test%2Fe%CC%81%09%00%7F%252F%2F&maxResults=3&projection=noAcl');
  assert.equal(state.envelopes[0].items[0].name, name);
  assert.equal(state.envelopes[0].items[0].path, name);
  assert.deepEqual(state.envelopes[0].items[0].resource,
    {$fixtureResource: {bucket: 'actql-fixture', objectName: name}});
  assert.equal(JSON.parse(state.charges[0].bytes.toString('utf8')).items[0].name, name);
});

test('GCS listing retains empty continuation pages, exact keys and string generations', async () => {
  const {options, state} = fixture();
  await runGcsFileListingFixture(options);
  assert.deepEqual(state.tokens, [undefined, 'empty', 'terminal']);
  assert.equal(state.calls.length, 3);
  assert.deepEqual(state.envelopes.map(value => value.items.length), [0, 1, 0]);
  assert.deepEqual(state.envelopes[1].items, [{
    resource: {$fixtureResource: {bucket: 'actql-fixture', objectName: 'test/e\u0301%2F.csv'}},
    name: 'test/e\u0301%2F.csv', path: 'test/e\u0301%2F.csv',
    version: '9007199254740993', size_bytes: 7, media_type: 'text/csv', modified_at: null,
  }]);
  assert.deepEqual(state.events, Array.from({length: 3}, () =>
    ['begin', 'send', 'charge', 'consume']).flat());
  for (const [index, call] of state.calls.entries()) {
    const request = call.operations.get(GCS_FILE_LIST_OPERATION)!;
    assert.equal(request.method, 'GET');
    assert.equal(request.path, '/storage/v1/b/actql-fixture/o?prefix=test%2F&maxResults=3&projection=noAcl' +
      (index === 0 ? '' : `&pageToken=${['empty', 'terminal'][index - 1]}`));
    assert.equal(request.body, undefined);
    assert.equal(call.returnRejectedResponse, true);
  }
});

test('GCS listing charges the original UTF-8 mark before decoding its metadata', async () => {
  const {options, state} = fixture([{kind: 'storage#objects', items: [metadata]}]);
  const read = options.callResource;
  const mark = Buffer.from([0xef, 0xbb, 0xbf]);
  let original: Buffer | undefined;
  options.callResource = async call => {
    const response = await read(call);
    original = Buffer.concat([mark, response.body]);
    return {...response, body: original};
  };
  await runGcsFileListingFixture(options);
  assert.equal(state.calls.length, 1);
  assert.equal(state.charges.length, 1);
  assert.deepEqual(state.charges[0].bytes, original);
  assert.deepEqual(state.envelopes[0].items.map(row => row.name), [metadata.name]);
});

test('GCS file listing hands its original attempt to the transport before a lost reply', async () => {
  const {options, state} = fixture();
  let debits = 0;
  options.beginPhysicalAttempt = () => { debits++; };
  options.callResource = async call => {
    assert.equal(call.beginPhysicalAttempt, options.beginPhysicalAttempt);
    call.beginPhysicalAttempt!();
    state.calls.push(call);
    throw new Error('LostGcsListingResponse');
  };
  await assert.rejects(runGcsFileListingFixture(options), /LostGcsListingResponse/u);
  assert.equal(debits, 1);
  assert.equal(state.calls.length, 1);
  assert.deepEqual(state.charges, []);
});

test('flat GCS listing refuses unexpected prefix pages without partial admission', async () => {
  const {options, state} = fixture([{kind: 'storage#objects',
    items: [metadata], prefixes: ['test/folder/'], nextPageToken: 'unfinished'}]);
  const resources: Selection[] = [];
  options.resourceFor = target => {
    resources.push(target);
    return {$fixtureResource: target};
  };
  await assert.rejects(runGcsFileListingFixture(options), {code: 'InvalidGcsFileListingPage'});
  assert.equal(state.calls.length, 1);
  assert.equal(state.charges.length, 1);
  assert.equal(state.envelopes.length, 0);
  assert.deepEqual(resources, []);
  assert.deepEqual(state.tokens, [undefined]);
  assert.deepEqual(state.events, ['begin', 'send', 'charge']);
  assert.deepEqual(JSON.parse(state.charges[0].bytes.toString('utf8')), {
    kind: 'storage#objects', items: [metadata], prefixes: ['test/folder/'],
    nextPageToken: 'unfinished',
  });
  assert.equal(state.calls[0].operations.get(GCS_FILE_LIST_OPERATION)!.path,
    '/storage/v1/b/actql-fixture/o?prefix=test%2F&maxResults=3&projection=noAcl');
});

test('JSON object names retain legal controls in original listing metadata and Resource input', async () => {
  const names = ['test/a\tb', 'test/a\u0000\u007fb', 'test/e\u0301%2F#?.csv'];
  const {options, state} = fixture([{kind: 'storage#objects',
    items: names.map(name => ({...metadata, name}))}]);
  const originals: Selection[] = [];
  options.resourceFor = target => {
    originals.push(target);
    return {$fixtureResource: target};
  };
  await runGcsFileListingFixture(options);
  assert.deepEqual(originals, names.map(objectName => ({bucket: 'actql-fixture', objectName})));
  assert.deepEqual(state.envelopes[0].items.map(row => [row.name, row.path]),
    names.map(name => [name, name]));
  assert.deepEqual(JSON.parse(state.charges[0].bytes.toString('utf8')).items.map((item: {name: string}) => item.name), names);
  assert.equal(state.calls.length, 1);
});

test('CR and LF in original listing metadata retain charges without Resource admission', async () => {
  for (const name of ['test/a\rb', 'test/a\nb']) {
    const {options, state} = fixture([{kind: 'storage#objects', items: [{...metadata, name}]}]);
    let resources = 0;
    options.resourceFor = () => { resources++; assert.fail('Invalid object name'); };
    await assert.rejects(runGcsFileListingFixture(options), {code: 'GcsFileListingMetadataMismatch'});
    assert.equal(state.calls.length, 1);
    assert.equal(state.charges.length, 1);
    assert.equal(JSON.parse(state.charges[0].bytes.toString('utf8')).items[0].name, name);
    assert.equal(state.envelopes.length, 0);
    assert.equal(resources, 0);
  }
});

test('flat GCS listing accepts empty prefixes but follows an empty continuation page', async () => {
  const {options, state} = fixture([
    {kind: 'storage#objects', items: [], prefixes: [], nextPageToken: 'empty'},
    {kind: 'storage#objects', items: [], prefixes: []},
  ]);
  await runGcsFileListingFixture(options);
  assert.equal(state.calls.length, 2);
  assert.equal(state.charges.length, 2);
  assert.deepEqual(state.tokens, [undefined, 'empty']);
  assert.deepEqual(state.envelopes, [
    {items: [], request_token: null, next_token: 'empty'},
    {items: [], request_token: 'empty', next_token: null},
  ]);
  assert.deepEqual(state.calls.map(call =>
    call.operations.get(GCS_FILE_LIST_OPERATION)!.path), [
    '/storage/v1/b/actql-fixture/o?prefix=test%2F&maxResults=3&projection=noAcl',
    '/storage/v1/b/actql-fixture/o?prefix=test%2F&maxResults=3&projection=noAcl&pageToken=empty',
  ]);
});

for (const [name, changed] of [
  ['foreign bucket', {bucket: 'other'}],
  ['foreign prefix', {name: 'elsewhere/file'}],
  ['unpaired surrogate', {name: 'test/\ud800'}],
  ['numeric generation', {generation: 9007199254740992}],
  ['unsafe numeric size', {size: '9007199254740993'}],
] as const) {
  test(`GCS ${name} retains charge and rejects before common admission`, async () => {
    const {options, state} = fixture([{kind: 'storage#objects', items: [{...metadata, ...changed}]}]);
    await assert.rejects(runGcsFileListingFixture(options), {code: 'GcsFileListingMetadataMismatch'});
    assert.equal(state.calls.length, 1); assert.equal(state.charges.length, 1);
    assert.equal(state.envelopes.length, 0);
  });
}

test('a common request refusal prevents the next physical send without local cursor reinterpretation', async () => {
  const {options, state} = fixture([{kind: 'storage#objects', nextPageToken: 'repeat'}]);
  options.listing.beginRequest = async token => {
    if (token !== undefined) throw Object.assign(new Error('CommonListingLimit'), {code: 'CommonListingLimit'});
  };
  await assert.rejects(runGcsFileListingFixture(options), {code: 'CommonListingLimit'});
  assert.equal(state.calls.length, 1); assert.equal(state.envelopes.length, 1);
});

test('rejected provider body is charged before status interpretation', async () => {
  const {options, state} = fixture();
  options.callResource = async call => {
    state.calls.push(call);
    return {accepted: false, statusCode: 403, headers: [], body: Buffer.from('denied')};
  };
  await assert.rejects(runGcsFileListingFixture(options), {code: 'GcsFileListingRejected'});
  assert.equal(state.charges[0].bytes.toString(), 'denied');
  assert.equal(state.envelopes.length, 0);
});

test('authorization binding changes stop before a second credential invocation', async () => {
  const {options, state} = fixture();
  options.authorizationFor = async index => ({grant: {}, useId: `use-${index}`,
    scope: index === 0 ? scope : {...scope, taskAttempt: 'different'}});
  await assert.rejects(runGcsFileListingFixture(options), {code: 'InvalidGcsFileListingAuthorization'});
  assert.equal(state.calls.length, 1); assert.equal(state.envelopes.length, 1);
});

test('caller mutation across await cannot redirect installed bucket, prefix or limits', async () => {
  const {options, state} = fixture();
  const original = options.callResource;
  options.callResource = async call => {
    const response = await original(call);
    options.target.bucket = 'foreign'; options.target.prefix = 'foreign/';
    options.limits.maxPageItems = 1; options.limits.maxPageBytes = 1;
    options.credential.journal = {foreign: true};
    return response;
  };
  await runGcsFileListingFixture(options);
  assert.equal(state.calls.length, 3);
  assert.ok(state.calls.every(call => call.journal.fixture === true));
});

test('positive physical work followed by cancellation retains charge without admission', async () => {
  const {options, state} = fixture();
  const controller = new AbortController(); options.signal = controller.signal;
  const charge = options.chargePage;
  options.chargePage = bytes => {
    const ticket = charge(bytes); controller.abort(new Error('FixtureCancelled')); return ticket;
  };
  await assert.rejects(runGcsFileListingFixture(options), /FixtureCancelled/u);
  assert.equal(state.calls.length, 1); assert.equal(state.charges.length, 1);
  assert.equal(state.envelopes.length, 0);
});
