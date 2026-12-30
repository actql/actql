import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test, {mock} from 'node:test';
import {connect, ClientError} from './index.mjs';
import {connectInProcess, type EmbeddedLocalOptions} from './host-port.mjs';
import type {RuntimeHostPort} from './internal/transport.mjs';
import type {ClientHostOperation} from '@actql/client-wire';
import {resultDescriptionLimits, validResultDescription,
  withinResultDescriptionLimits} from '../client-wire/index.mjs';

type DigestInput = string | number | boolean | null | DigestInput[] | {[key: string]: DigestInput};

const canonical = (value: DigestInput): string => Array.isArray(value)
  ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const cid = (value: DigestInput) => `sha256:${createHash('sha256')
  .update(canonical(value)).digest('hex')}`;
// These fixtures supply synchronous Host values through the runtime port.
const connectSynchronous: (options: EmbeddedLocalOptions, port: RuntimeHostPort) =>
  ReturnType<typeof connectInProcess> = (options, port) =>
  Reflect.apply(connectInProcess, undefined, [options, port]);

const ref = {namespaceId: 'description', authorityScopeCid: cid('authority'),
  runDefinitionCid: cid('run')};
const admission = {ref, durability: 'durable', revision: 1};
const profile = (mode: 'local' | 'remote') => ({version: 'actql-client-host/0.1', mode,
  owner: mode, durability: 'durable', scopeRef: 'description',
  capabilities: ['result-jsonl'], limits: {maxReadWireBytes: 4096,
    maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3,
    maxBatchRetainedValueBytes: 1024}});
const schema = {z: {type: 'object', nullable: true,
  additional_properties: false,
  fields: {nested: {type: 'array', nullable: false, max_items: 2,
    items: {type: 'decimal', nullable: true, precision: 12, scale: 3}}}},
  a: {type: 'vector', nullable: false, element_type: 'f32', dimensions: 4}};
function descriptionColumns(): [{name: string; contract: typeof schema.z}, {name: string; contract: typeof schema.a}] {
  return [{name: 'z', contract: structuredClone(schema.z)}, {name: 'a', contract: structuredClone(schema.a)}];
}

const description = () => ({ref: {...ref}, resultName: 'answer',
  programDefinitionCid: cid('program'),
  resultDefinitionCid: cid({version: 'actql-result-definition/0.1',
    program_definition_cid: cid('program'), result_name: 'answer'}),
  resultArtifactCid: cid('artifact'), resultSchemaCid: cid(schema),
  columns: descriptionColumns(),
  serialization: {format: 'jsonl', version: 'actql-jsonl/0.1',
    // Independent wire-law vector in portability/corpus/typed-json-literals.json.
    contractCid: cid({json_value_wire_contract_cid:
      'sha256:8ce92036074141bdc4b39436fe2460c7d1460810af1c345b45c6fc102b36791b',
    version: 'actql-jsonl/0.1'})}});
const expected = {ref, resultName: 'answer', format: 'jsonl'} as const;

test('describe verifies changed Result and Schema identities without using Web Crypto', async t => {
  let answer = description();
  const calls: ClientHostOperation[] = [];
  const digest = t.mock.method(crypto.subtle, 'digest', () => {
    assert.fail('Result description identity verification belongs to the common runtime');
  });
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {
    perform(operation) {
      calls.push(operation);
      if (operation === 'connect') return profile('local');
      if (operation === 'attach') return admission;
      if (operation === 'result-describe') return answer;
      assert.fail(`Unexpected:${operation}`);
    },
  });
  t.after(() => client.close());
  const result = (await client.attach(ref)).result('answer');
  for (const format of ['json', 'jsonl', 'csv'] as const) {
    answer = description();
    answer.serialization = {format, version: `actql-${format}/0.1`,
      contractCid: cid({json_value_wire_contract_cid:
        'sha256:8ce92036074141bdc4b39436fe2460c7d1460810af1c345b45c6fc102b36791b',
      version: `actql-${format}/0.1`})};
    assert.deepEqual(await result.describe({format}), answer);
    const programDefinitionCid = cid(`${format}-second-program`);
    const vector = {...schema.a, dimensions: schema.a.dimensions + 1};
    answer = {...answer, programDefinitionCid,
      resultDefinitionCid: cid({version: 'actql-result-definition/0.1',
        program_definition_cid: programDefinitionCid, result_name: 'answer'}),
      resultSchemaCid: cid({...schema, a: vector}),
      columns: [answer.columns[0], {name: 'a', contract: vector}],
    };
    assert.deepEqual(await result.describe({format}), answer);
    answer.serialization.contractCid = cid('foreign');
    await assert.rejects(result.describe({format}), {code: 'InvalidHostResultDescription'});
  }
  assert.equal(digest.mock.callCount(), 0);
  assert.equal(calls.filter(value => value === 'attach').length, 1);
  assert.equal(calls.filter(value => value === 'result-describe').length, 9,
    'Every public operation still reaches its current Host boundary');
});

test('Result description retains its captured Run during identity verification', async t => {
  const answer = description(), columns = answer.columns;
  let reads = 0;
  Object.defineProperty(answer, 'columns', {enumerable: true, get() {
    reads++;
    queueMicrotask(() => {answer.ref.runDefinitionCid = cid('foreign');});
    return columns;
  }});
  const calls: ClientHostOperation[] = [];
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {
    perform(operation) {
      calls.push(operation);
      if (operation === 'connect') return profile('local');
      if (operation === 'attach') return admission;
      if (operation === 'result-describe') return answer;
      assert.fail(`Unexpected:${operation}`);
    },
  });
  t.after(() => client.close());
  const captured = await (await client.attach(ref)).result('answer').describe();
  assert.deepEqual(captured.ref, ref);
  assert.equal(reads, 1);
  assert.equal(answer.ref.runDefinitionCid, cid('foreign'));
  assert.equal(Object.isFrozen(answer), false);
  assert.equal(Object.isFrozen(captured), true);
  assert.equal(Object.isFrozen(captured.ref), true);
  const column = captured.columns[0].contract;
  assert.ok(column.type === 'object');
  assert.equal(Object.isFrozen(column.fields), true);
  assert.deepEqual(calls, ['connect', 'attach', 'result-describe']);
});

test('Result description capture refuses unreadable data without retaining private errors', async t => {
  const privateFailure = new Error('private description getter');
  const client = await connectSynchronous({mode: 'local', owner: 'local'}, {
    perform(operation) {
      if (operation === 'connect') return profile('local');
      if (operation === 'attach') return admission;
      if (operation === 'result-describe') return {get ref() {throw privateFailure;}};
      assert.fail(`Unexpected:${operation}`);
    },
  });
  t.after(() => client.close());
  await assert.rejects((await client.attach(ref)).result('answer').describe(), error => {
    assert.ok(error instanceof ClientError);
    assert.equal(error.code, 'InvalidHostResultDescription');
    assert.equal(error.cause, undefined);
    return true;
  });
});

test('generated contracts validate full recursive types and exact bindings', () => {
  assert.equal(validResultDescription(description(), expected), true);
  const changes: ((value: ReturnType<typeof description>) => void)[] = [
    value => { value.ref.namespaceId = 'foreign'; },
    value => { value.ref.authorityScopeCid = cid('foreign'); },
    value => { value.ref.runDefinitionCid = cid('foreign'); },
    value => { value.resultName = 'other'; },
    value => { value.serialization.version = 'actql-csv/0.1'; },
    value => { value.columns[1].name = 'z'; },
    value => { Object.assign(value, {columns: []}); },
    value => { value.columns[0].contract.fields.nested.items.precision = 0; },
    value => { value.columns[0].contract.fields.nested.items.scale = 13; },
    value => { Reflect.deleteProperty(value.columns[0].contract.fields.nested.items, 'nullable'); },
    value => { value.columns[1].contract.dimensions = 0; },
    value => { Object.assign(value.columns[1].contract, {storageCodec: 'secret'}); },
  ];
  for (const change of changes) {
    const value = description(); change(value);
    assert.equal(validResultDescription(value, expected), false);
  }
});

test('wire bounds cover UTF-8 bytes, complete structure and cycles', () => {
  const value = description(); value.ref.namespaceId = '日本語';
  const bytes = Buffer.byteLength(JSON.stringify(value), 'utf8');
  assert.equal(withinResultDescriptionLimits(value,
    {...resultDescriptionLimits, maxWireBytes: bytes}), true);
  assert.equal(withinResultDescriptionLimits(value,
    {...resultDescriptionLimits, maxWireBytes: bytes - 1}), false);
  for (const limits of [{maxNodes: 1}, {maxDepth: 3}]) {
    assert.equal(withinResultDescriptionLimits(value,
      {...resultDescriptionLimits, ...limits}), false);
  }
  Object.assign(value.columns[0].contract.fields, {cycle: value});
  assert.equal(validResultDescription(value, expected), false);
  assert.equal(withinResultDescriptionLimits(Array(10001).fill(null)), false);
});

for (const mode of ['local', 'remote'] as const) {
  test(`${mode} describe verifies identities without reading or replaying`, async t => {
    let answer = description();
    const calls: (string | undefined)[] = [];
    const perform = async (operation: string | undefined) => {
      calls.push(operation);
      if (operation === 'connect') return profile(mode);
      if (operation === 'attach') return admission;
      if (operation === 'result-describe') return answer;
      throw new Error(`Unexpected:${operation}`);
    };
    mock.method(globalThis, 'fetch', async (url: URL) => {
      if (mode === 'local') throw new Error('UnexpectedNetwork');
      return Response.json(await perform(url.pathname.split('/').at(-1)));
    });
    t.after(() => mock.restoreAll());
    const client = mode === 'local'
      ? await connectInProcess({mode, owner: 'local'}, {perform})
      : await connect({mode, endpoint: 'https://host.example/', token: 'test'});
    t.after(() => client.close());
    const result = (await client.attach(ref)).result('answer');
    assert.deepEqual(await result.describe(), description());
    for (const field of ['resultSchemaCid', 'resultDefinitionCid',
      'programDefinitionCid'] as const) {
      answer = description(); answer[field] = cid('foreign');
      await assert.rejects(result.describe(),
        {code: 'InvalidHostResultDescription'});
    }
    answer = description(); answer.serialization.contractCid = cid('wrong');
    await assert.rejects(result.describe(), {code: 'InvalidHostResultDescription'});
    answer = description(); answer.ref.runDefinitionCid = cid('wrong');
    await assert.rejects(result.describe(), {code: 'InvalidHostResultDescription'});
    answer = description(); answer.columns.reverse();
    assert.deepEqual((await result.describe()).columns, answer.columns);
    const before = calls.length;
    for (const options of [{format: 'parquet'}, {maxWireBytes: 0},
      {maxNodes: 10001}, {maxDepth: 65}, {other: true}]) {
      await assert.rejects(Reflect.apply(result.describe, result, [options]), ClientError);
    }
    assert.equal(calls.length, before);
    assert.equal(calls.filter(value => value === 'attach').length, 1);
    assert.ok(calls.every(value =>
      value !== undefined && ['connect', 'attach', 'result-describe'].includes(value)));
  });
}

test('an oversized HTTP description cancels the body with a typed error', async t => {
  let cancelled = false;
  mock.method(globalThis, 'fetch', async (url: URL) => {
    const operation = url.pathname.split('/').at(-1);
    if (operation === 'connect') return Response.json(profile('remote'));
    if (operation === 'attach') return Response.json(admission);
    return new Response(new ReadableStream({
      start(controller) { controller.enqueue(new Uint8Array(4096)); },
      cancel() { cancelled = true; },
    }), {headers: {'content-length': '1'}});
  });
  t.after(() => mock.restoreAll());
  const client = await connect({mode: 'remote', endpoint: 'https://host.example/',
    token: 'test'});
  t.after(() => client.close());
  await assert.rejects((await client.attach(ref)).result('answer')
    .describe({maxWireBytes: 100}), {code: 'InvalidHostResultDescription'});
  assert.equal(cancelled, true);
});
