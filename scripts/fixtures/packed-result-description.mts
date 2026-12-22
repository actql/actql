// This app runs unchanged outside the checkout against installed packages.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createServer} from 'node:https';
import {readFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import type {AddressInfo} from 'node:net';
import {DatabaseSync} from 'node:sqlite';
import type {Client, NodeConnectionOptions} from '@actql/node';
import {connect} from '@actql/node';
import {DuckDBInstance} from '@duckdb/node-api';
import {openInstalledRemoteHttpHost} from
  '@actql/local-node/http-host';

type JsonValue = null | boolean | number | string | JsonValue[] | JsonObject;
type JsonObject = {[key: string]: JsonValue};
type DateArguments = [] | [value: string | number | Date] |
  [year: number, month: number, day?: number, hours?: number, minutes?: number, seconds?: number, ms?: number];

// Advance the installed Host's trusted wall clock, rather than altering its
// persisted publication or retention evidence. No payload is synthesized.
const RealDate = Date;
let offset = 0;
let fixedNow: number | undefined;
globalThis.Date = class extends RealDate {
  constructor(...args: DateArguments) {
    // Date's overloads do not accept a spread union. Forward the original
    // arguments unchanged; only the omitted-argument clock is shifted.
    super(...(args.length ? args : [fixedNow ?? RealDate.now() + offset]) as [number]);
  }
  static now() { return fixedNow ?? RealDate.now() + offset; }
} as DateConstructor;
const canonical = (value: JsonValue): string => Array.isArray(value)
  ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const cid = (value: JsonValue) => `sha256:${createHash('sha256')
  .update(canonical(value)).digest('hex')}`;
const scalarSchema = {a: {type: 'number', nullable: false},
  z: {type: 'string', nullable: true}};
const complexSchema = {
  arr: {type: 'array', nullable: true, max_items: 3,
    items: {type: 'string', nullable: false}},
  obj: {type: 'object', nullable: false, additional_properties: false,
    fields: {n: {type: 'decimal', nullable: true, precision: 12, scale: 3}}},
  vec: {type: 'vector', nullable: true, element_type: 'f32', dimensions: 2},
};
const inputContract = (contract: JsonObject): JsonObject => Object.fromEntries(Object.entries(contract)
  .filter(([key]) => !['additional_properties', 'element_type'].includes(key))
  .map(([key, value]) => [key, key === 'items' ? inputContract(value as JsonObject)
    : key === 'fields' ? Object.fromEntries(Object.entries(value as Record<string, JsonObject>)
      .map(([name, nested]) => [name, inputContract(nested)])) : value]));
const program = (schema: Record<string, JsonObject>, fields: string[], rows: JsonObject[]) => ({version: 'actql/0.1',
  id: 'result-description',
  stages: [{id: 's', inputs: {}, steps: [{as: 'v', values: {
    schema: Object.fromEntries(Object.entries(schema).map(([name, type]) =>
      [name, inputContract(type)])), rows}}],
    results: {out: {from: 'v', fields}}}],
  results: {answer: {from: {stage: 's', result: 'out'}}}});
type DescriptionFixture = {
  input: Record<string, unknown>;
  schema: Record<string, JsonObject>;
  fields: string[];
  rows: JsonObject[];
};
const documents: DescriptionFixture[] = [
  {input: program(scalarSchema, ['z', 'a'], [{a: 2, z: null}, {a: 1, z: 'é'}]),
    schema: scalarSchema, fields: ['z', 'a'], rows: [{z: null, a: 2}, {z: 'é', a: 1}]},
  {input: program(complexSchema, ['vec', 'obj', 'arr'], []),
    schema: complexSchema, fields: ['vec', 'obj', 'arr'], rows: []},
];
const code = (expected: string) => (error: unknown) => (error as {code?: string} | null)?.code === expected;
async function verifyUnpublishedResult(recordStart: () => void) {
  const directory = resolve('description-running-source');
  const account = await readFile(resolve(directory, 'source', 'account.json'));
  const entered = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
  const signal = AbortSignal.timeout(15_000);
  const physicalDatabase = resolve(directory, 'description.duckdb');
  const create = DuckDBInstance.create;
  let started = false;
  // Hold only the admitted query's real Source open. Once released, the
  // unchanged DuckDB operation must publish the same Run's Named Result.
  DuckDBInstance.create = async function(path, options) {
    if (started && path === physicalDatabase) {
      entered.resolve();
      await release.promise;
    }
    return create.call(this, path, options);
  };
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  let pending: ReturnType<Client['startSource']> | undefined;
  try {
    host = await openInstalledRemoteHttpHost({directory,
      authorization: {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
        currentAccount: principal => principal === 'operator' ? account : undefined,
        observe(name) {
          if (name === 'physical_start_reserved') {
            started = true;
            recordStart();
          }
        }},
      authenticate: token => token === 'Bearer description-token' ? 'operator' : undefined});
    server = createServer({key: await readFile('remote.key'),
      cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    client = await connect({mode: 'remote', endpoint, token: 'description-token'});
    const submissionRef = client.newSubmission({nonce: 'unpublished-description'});
    pending = client.startSource('FROM description.records |> SELECT id |> ORDER BY id |> RESULT answer',
      {format: 'aql-text', submissionRef, signal});
    await Promise.race([entered.promise, pending.then(() => assert.fail('Source was not held')),
      new Promise<never>((_, reject) => signal.addEventListener('abort',
        () => reject(signal.reason), {once: true}))]);
    const saved = await client.lookupSubmission(submissionRef, {signal});
    assert.equal(saved.kind, 'ready');
    const execution = await client.attach(saved.admission.ref, {signal});
    await assert.rejects(execution.result('answer').describe(), code('ResultDescriptionUnavailable'));
    await assert.rejects(execution.result('answer').all(), error =>
      code('ResultUnavailable')(error) && (error as {rowsYielded?: number}).rowsYielded === 0);
    const unauthorized = await fetch(new URL('actql/client/0.1/result-describe', endpoint),
      {method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer wrong'},
        body: '{}'});
    assert.equal(unauthorized.status, 403);
    release.resolve();
    assert.deepEqual((await pending).ref, execution.ref);
    await execution.wait({signal});
    const result = execution.result('answer');
    assert.deepEqual((await result.describe()).ref, execution.ref);
    assert.deepEqual(await result.all(), [{id: 1}, {id: 2}]);
  } finally {
    DuckDBInstance.create = create;
    release.resolve();
    await pending?.catch(() => {});
    try { await client?.close(); }
    finally {
      if (server) {
        server.closeAllConnections();
        await new Promise<Error | undefined>(resolve => server!.close(resolve));
      }
      await host?.close();
    }
  }
}

const observations = [];
for (const mode of ['local', 'remote'] as const) {
  offset = 0;
  const fetch = globalThis.fetch;
  if (mode === 'local') globalThis.fetch = () => {
    throw new Error('LocalDescriptionUnexpectedNetwork');
  };
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  const directory = resolve(`description-${mode}`);
  let options: NodeConnectionOptions;
  let dispatches = 0;
  const observe = (name: string) => {
    if (name === 'physical_start_reserved') dispatches++;
  };
  if (mode === 'local') {
    options = {mode, owner: 'local', installation: {directory}};
  } else {
    const account = await readFile(resolve(directory, 'source', 'account.json'));
    host = await openInstalledRemoteHttpHost({directory,
      authorization: {principal: 'operator', connection: 'cli',
        realization: 'source-free-values', observe,
        currentAccount: principal => principal === 'operator' ? account : undefined},
      authenticate: token => token === 'Bearer description-token' ? 'operator' : undefined});
    server = createServer({key: await readFile('remote.key'),
      cert: await readFile('remote.crt')}, host.handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    options = {mode, endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'description-token'};
  }
  const client = await connect(options);
  try {
    const completed = [];
    for (const fixture of documents) {
      const execution = await client.start(fixture.input);
      await execution.wait();
      const result = execution.result('answer');
      const description = await result.describe();
      assert.deepEqual(description.ref, execution.ref);
      assert.equal(description.resultName, 'answer');
      assert.deepEqual(description.columns, fixture.fields.map(name =>
        ({name, contract: fixture.schema[name]})));
      assert.equal(description.resultSchemaCid, cid(fixture.schema));
      assert.equal(description.resultDefinitionCid, cid({
        version: 'actql-result-definition/0.1',
        program_definition_cid: description.programDefinitionCid,
        result_name: 'answer'}));
      assert.deepEqual(description.serialization, {format: 'jsonl',
        version: 'actql-jsonl/0.1',
        contractCid: cid({json_value_wire_contract_cid: 'sha256:8ce92036074141bdc4b39436fe2460c7d1460810af1c345b45c6fc102b36791b', version: 'actql-jsonl/0.1'})});
      assert.deepEqual(await result.all(), fixture.rows);
      assert.deepEqual(await (await client.attach(execution.ref))
        .result('answer').describe(), description);
      for (const format of ['json', 'csv'] as const) {
        const other = await result.describe({format});
        assert.deepEqual(other.columns, description.columns);
        assert.deepEqual(other.serialization, {format,
          version: `actql-${format}/0.1`,
          contractCid: cid({json_value_wire_contract_cid: 'sha256:8ce92036074141bdc4b39436fe2460c7d1460810af1c345b45c6fc102b36791b', version: `actql-${format}/0.1`})});
      }
      // @ts-expect-error The runtime must also refuse this unsupported format.
      await assert.rejects(result.describe({format: 'parquet'}),
        code('UnsupportedResultDescriptionFormat'));
      const bytes = Buffer.byteLength(JSON.stringify(description), 'utf8');
      assert.deepEqual(await result.describe({maxWireBytes: bytes}), description);
      await assert.rejects(result.describe({maxWireBytes: bytes - 1}),
        code('ResultDescriptionTooLarge'));
      await assert.rejects(result.describe({maxNodes: 1}),
        code('ResultDescriptionTooLarge'));
      await assert.rejects(result.describe({maxDepth: 2}),
        code('ResultDescriptionTooLarge'));
      completed.push({execution, result, description});
      observations.push({mode, empty: fixture.rows.length === 0,
        logical: {columns: description.columns,
          programDefinitionCid: description.programDefinitionCid,
          resultDefinitionCid: description.resultDefinitionCid,
          resultSchemaCid: description.resultSchemaCid,
          serialization: description.serialization}});
    }
    if (mode === 'local') {
      const {execution, result, description} = completed[0]!;
      const database = new DatabaseSync(resolve(directory, 'state', 'client.sqlite3'));
      const clock = database.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'trusted_clock'");
      const write = database.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'trusted_clock' AND record_key = ?");
      const original = clock.get();
      assert(original?.body instanceof Uint8Array && typeof original.record_key === 'string');
      let lastGood = original.body;
      try {
        const rows = Array.from({length: 7}, (_, index) => ({a: index + 1, z: 'x'.repeat(10000)}));
        const streamed = await client.start(program(scalarSchema, ['z', 'a'], rows));
        await streamed.wait();
        const capture = database.prepare(`
          SELECT capture.record_key, capture.body FROM actql_records AS entry
          JOIN actql_records AS capture
            ON capture.record_key = json_extract(CAST(entry.body AS TEXT), '$.captured_run_cid')
          WHERE entry.namespace = 'publication_contract' AND capture.namespace = 'publication_contract'
            AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?
        `).get(streamed.ref.runDefinitionCid);
        assert(capture?.body instanceof Uint8Array && typeof capture.record_key === 'string');
        const wire = Buffer.from(capture.body).toString('utf8');
        const changed = wire.replace(/("result_payloads":\{"answer":\{[^}]*"physical_sha256":")[0-9a-f]/u,
          (original, prefix) => prefix + (original.endsWith('0') ? '1' : '0'));
        assert.notEqual(changed, wire);
        assert.equal(Buffer.byteLength(changed), capture.body.byteLength);
        const replace = database.prepare(
          "UPDATE actql_records SET body = ? WHERE namespace = 'publication_contract' AND record_key = ?");
        const savedResult = streamed.result('answer');
        const delivery = savedResult.rows();
        const stream = delivery[Symbol.asyncIterator]();
        assert.deepEqual(await stream.next(), {done: false, value: rows[0]});
        try {
          assert.equal(replace.run(Buffer.from(changed), capture.record_key).changes, 1);
          for (const row of rows.slice(1)) {
            assert.deepEqual(await stream.next(), {done: false, value: row});
          }
          assert.equal((await stream.next()).done, true);
        } finally {
          assert.equal(replace.run(capture.body, capture.record_key).changes, 1);
          await stream.return?.();
        }
        const accepted = await savedResult.deliveryAttempt(delivery.attemptId);
        assert.equal(accepted.kind, 'found');
        assert.equal(accepted.record?.state, 'succeeded');
        assert.notEqual(accepted.hostReleaseReceipt, null);

        const conflicting = savedResult.rows();
        const pending = conflicting[Symbol.asyncIterator]();
        assert.deepEqual(await pending.next(), {done: false, value: rows[0]});
        const attempt = database.prepare(
          "SELECT CAST(body AS TEXT) AS cid FROM actql_records WHERE namespace = 'delivery_attempt' AND record_key = ?")
          .get(createHash('sha256').update(conflicting.attemptId).digest('hex'));
        assert(typeof attempt?.cid === 'string');
        const setHeadRevision = database.prepare(
          "UPDATE actql_records SET revision = ? WHERE namespace = 'delivery_record_head' AND record_key = ?");
        try {
          assert.equal(setHeadRevision.run(2, attempt.cid).changes, 1);
          for (const row of rows.slice(1)) {
            assert.deepEqual(await pending.next(), {done: false, value: row});
          }
          await assert.rejects(pending.next(), code('ClientHostFailure'));
        } finally {
          assert.equal(setHeadRevision.run(0, attempt.cid).changes, 1);
          await pending.return?.();
        }
        const interrupted = await savedResult.deliveryAttempt(conflicting.attemptId);
        assert.equal(interrupted.kind, 'found');
        assert.equal(interrupted.record?.state, 'streaming');
        assert.equal(interrupted.hostReleaseReceipt, null);
        assert.deepEqual(await savedResult.all(), rows);
        const advanced = clock.get();
        assert(advanced?.body instanceof Uint8Array);
        lastGood = advanced.body;
        fixedNow = Date.parse(Buffer.from(lastGood).toString('utf8'));
        assert.ok(Number.isFinite(fixedNow));
        for (const [body, usable] of [
          [lastGood, true],
          [Buffer.concat([Buffer.from('\uFEFF'), lastGood]), false],
          [Uint8Array.of(0xff), false],
        ] as const) {
          assert.equal(write.run(body, original.record_key).changes, 1);
          const saved = clock.get();
          const availability = (await execution.status()).result_availability[description.resultName];
          assert.equal(availability?.state, usable ? 'available' : 'unknown');
          assert.equal(availability?.reason, usable ? 'confirmed_present' : 'clock_uncertain');
          assert.deepEqual(clock.get(), saved);
          if (usable) {
            fixedNow++;
            assert.deepEqual(await result.describe(), description);
            const advanced = clock.get();
            assert(advanced?.body instanceof Uint8Array && typeof saved?.revision === 'number');
            assert.equal(advanced.revision, saved.revision + 1);
            assert.equal(Buffer.from(advanced.body).toString('utf8'), new Date(fixedNow).toISOString());
            lastGood = advanced.body;
          } else {
            await assert.rejects(result.describe(), code('ClientHostFailure'));
            assert.deepEqual(clock.get(), saved);
          }
        }
      } finally {
        fixedNow = undefined;
        write.run(lastGood, original.record_key);
        database.close();
      }
    }
    // Installed Local Result payloads are retained for a day. Remote retains them for an hour.
    offset = (mode === 'local' ? 25 * 60 : 70) * 60 * 1000;
    for (const {result, description} of completed) {
      assert.deepEqual(await result.describe(), description);
      await assert.rejects(result.all(), code('ResultUnavailable'));
    }
    offset = 8 * 24 * 60 * 60 * 1000;
    for (const {execution, result} of completed) {
      await assert.rejects(result.describe(), code('ResultDescriptionUnavailable'));
      assert.equal((await execution.status()).status, 'succeeded');
    }
    if (mode === 'remote') {
      offset = 9 * 24 * 60 * 60 * 1000;
      await verifyUnpublishedResult(() => dispatches++);
      assert.equal(dispatches, 3, 'describe and attach never dispatch Compute');
    }
  } finally {
    await client.close();
    globalThis.fetch = fetch;
    if (server) await new Promise<Error | undefined>(resolve => server!.close(resolve));
    await host?.close();
  }
}
assert.deepEqual(observations.filter(v => v.mode === 'local').map(v => v.logical),
  observations.filter(v => v.mode === 'remote').map(v => v.logical));
console.log('Packed Result.describe: Local/HTTP, ordered/composite/empty types, ' +
  'attach, formats, bounds, retention, authorization and unpublished refusal passed');
