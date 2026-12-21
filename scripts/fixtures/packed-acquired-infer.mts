// Independent application run from an installed package directory.
import assert from 'node:assert/strict';
import type {FixtureEnvironment, FixtureModelPorts} from './source-multi-infer-evidence.mjs';
import {readCombinedModelEvidence} from './model-custody-fixture.mjs';
import {providerBindingOriginals} from './model-provider-binding-fixture.mjs';
import {appendFileSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createDecipheriv, createHash, generateKeyPairSync} from 'node:crypto';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
import {canonical, configuration, configureAcquiredInferSource, expected, program, sourceRef} from
  './installed-acquired-infer-fixture.mjs';

const mode = process.argv[2];
assert.ok(['success', 'cancel', 'usage', 'capture', 'replay',
  'capture-change', 'replay-changed'].includes(mode));
const replaying = mode === 'replay' || mode === 'replay-changed';
const capturing = mode === 'capture' || mode === 'capture-change';
const root = resolve(mode === 'replay' ? 'capture' : mode === 'replay-changed' ? 'capture-change' : mode);
const hostRoot = join(root, 'host');
mkdirSync(root, {recursive: true});
const base = JSON.parse(readFileSync('base-environment.json', 'utf8'));
const environment: FixtureEnvironment = JSON.parse(readFileSync('source-environment.json', 'utf8'));
configureAcquiredInferSource(environment, base.host_policy_profile);
const database = join(root, 'records.duckdb');
const {DuckDBInstance} = createRequire(new URL(
  './node_modules/@actql/local-node/package.json', import.meta.url))(
  '@duckdb/node-api');
const instance = await DuckDBInstance.create(database);
const connection = await instance.connect();
try {
  if (!replaying) {
    await connection.run('CREATE TABLE records(id DOUBLE, amount VARCHAR)');
    await connection.run("INSERT INTO records VALUES (1, 'urgent')");
  } else if (mode === 'replay-changed') {
    await connection.run("UPDATE records SET amount = 'changed'");
  }
} finally {
  connection.closeSync();
  instance.closeSync();
}
const accountConfiguration = canonical({
  version: 'actql-execution-account-config/0.1', account_id: 'packed-infer-source',
  entries: [{entry_id: 'allow', outcome: 'allow', principal: {all: true},
    connection: {all: true}, resource: {all: true}, operation: {all: true},
    exclusions: []}],
});
writeFileSync(join(root, 'source-profile.json'), canonical({
  version: 'actql-installed-duckdb-source/0.1', database,
  schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v',
  acquisitionPlanning: {policy: 'priority',
    priority: ['nativeQuery', 'broadQuery']},
  checkEnvironmentWire: canonical(environment),
  accountConfigurationWire: accountConfiguration,
}));
const {installation, taskCid} = configuration(base);
const keyPath = join(root, 'fixture-keys.json');
const keys = replaying ? JSON.parse(readFileSync(keyPath, 'utf8')) :
  (() => {
    const pair = generateKeyPairSync('ed25519');
    return {privateKey: pair.privateKey.export({type: 'pkcs8', format: 'pem'}),
      publicKey: pair.publicKey.export({type: 'spki', format: 'pem'})};
  })();
if (capturing) writeFileSync(keyPath, JSON.stringify(keys), {mode: 0o600});
let calls = 0;
let cancelled = false;
let run: Awaited<ReturnType<import('@actql/sdk').Client['start']>>;
let started!: () => void;
const startedRun = new Promise<void>(resolve => { started = resolve; });

function readSourceOriginal(ref: typeof run.ref, inspectCapture: boolean) {
  const db = new DatabaseSync(join(hostRoot, 'state', 'client.sqlite3'), {readOnly: true});
  let runId: string | undefined;
  try {
    const acquisitions = db.prepare(`SELECT revision, body FROM actql_records
      WHERE namespace = 'client_source_acquisition_originals'`).all();
    assert.equal(acquisitions.length, 1);
    const [selected] = acquisitions;
    assert.equal(selected.revision, 0);
    assert(selected?.body instanceof Uint8Array);
    const original = JSON.parse(Buffer.from(selected.body).toString('utf8'));
    assert.equal(original.authority_scope_cid, ref.authorityScopeCid);
    assert.equal(original.run_definition_cid, ref.runDefinitionCid);
    assert.deepEqual(original.acquisitions.map((source: {source_ref: string}) => source.source_ref), [sourceRef]);
    if (inspectCapture) {
      const captures = db.prepare(`SELECT record_key FROM actql_records
        WHERE namespace = 'client_source_capture_reservations'`).all();
      assert.equal(captures.length, 1);
      assert.equal(typeof captures[0].record_key, 'string');
      runId = captures[0].record_key as string;
    }
  } finally { db.close(); }
  if (runId === undefined) return;

  const checkpoint = join(hostRoot, 'checkpoints');
  const roster = JSON.parse(readFileSync(join(checkpoint, 'attempts', `effect-${runId}.json`), 'utf8'));
  assert.equal(roster.request_cid, ref.runDefinitionCid);
  assert.equal(roster.holdings.length, 1);
  const [holding] = roster.holdings;
  assert.equal(holding.name, 'source_capture');
  const physical = JSON.parse(readFileSync(join(checkpoint, 'private-store', 'physical-holdings',
    `${holding.holding_cid.slice(7)}.json`), 'utf8'));
  assert.equal(physical.holding_cid, holding.holding_cid);
  assert.equal(physical.manifest_cid, holding.semantic_cid);
  assert.equal(physical.objects.length, 1);
  const [object] = physical.objects;
  const bytes = readFileSync(join(checkpoint, 'private-store', 'objects', object.cid.slice(7)));
  assert.equal(bytes.byteLength, object.byte_count);
  assert.equal(`sha256:${createHash('sha256').update(bytes).digest('hex')}`, object.cid);
  const envelope = JSON.parse(bytes.toString('utf8'));
  assert.equal(envelope.version, 'actql-private-publication-evidence/0.1');
  const key = readFileSync(join(checkpoint, 'private-evidence.key'));
  try {
    const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(envelope.nonce, 'base64'));
    decipher.setAAD(Buffer.from(`${envelope.version}\0source_capture\0${holding.semantic_cid}`));
    decipher.setAuthTag(Buffer.from(envelope.tag, 'base64'));
    const plaintext = Buffer.concat([decipher.update(Buffer.from(envelope.ciphertext, 'base64')), decipher.final()]);
    assert.equal(`sha256:${createHash('sha256').update(plaintext).digest('hex')}`, holding.semantic_cid);
    const original = JSON.parse(plaintext.toString('utf8'));
    assert.equal(original.run_definition_cid, ref.runDefinitionCid);
    assert.equal(JSON.parse(original.source_evidence_wire).source_ref, sourceRef);
  } finally { key.fill(0); }
}

const authorization = {
  accountConfiguration,
  hostKey: {keyId: 'host', privateKey: keys.privateKey},
  reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer',
    principalId: userInfo().username, publicKey: keys.publicKey}],
  async faultInjection(name: string) {
    if (mode === 'cancel' && calls === 1 && !cancelled &&
        name === 'infer_execution_advanced') {
      cancelled = true;
      await startedRun;
      readSourceOriginal(run.ref, true);
      await run.cancel();
    }
    if ((capturing || mode === 'success') && name === 'infer_capture_committed') {
      await startedRun;
      readSourceOriginal(run.ref, true);
    }
    if (capturing && name === 'infer_capture_committed') {
      assert.equal(calls, 1);
      writeFileSync(join(root, 'capture-boundary.json'), JSON.stringify({calls, name}));
      process.exit(0);
    }
  },
};
const checked = (value: {$tag: number; _0: unknown}) => {
  assert.equal(value.$tag, 1);
  return value._0;
};
const client = await connect({mode: 'local', owner: 'local',
  durability: 'durable', installation: {directory: join(root, 'host'),
    sourceProfilePath: join(root, 'source-profile.json'),
    hostCapacityPolicy: base.host_policy_profile.capacity,
    modelInstallation: installation, authorization,
    llm: {transport: (moon: FixtureModelPorts) => [{providerId: 'models/packed',
      bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-acquired-risk-model'}),
      invoke() { throw new Error('UnpreparedModelCall'); },
      validatePrompt(actual: string, selector: string, wire: string) {
        return actual === taskCid &&
          selector === 'packed-acquired-risk-model' &&
          JSON.parse(wire).format === 'packed-acquired-risk/0.1';
      },
      quantityCapacity: {
        limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
        perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
      observeEgress: () => ({_0: 'public', _1: 'fixture-region',
        _2: false, _3: false}),
      physicalPreflight: (request: unknown) => moon.clientProgramModelRequestPreflight(
        () => ({_0: true,
          _1: checked(moon.clientProgramModelPhysicalRequestPlan(
            request, 1000n, 33n, 0n, 500n, () => {
              calls++;
              appendFileSync('provider-calls.jsonl', JSON.stringify({mode}) + '\n');
              assert.equal(moon.clientProgramModelRequestInput(request, 'text'),
                '"urgent"');
              return moon.clientProgramModelResponse(request,
                '{"reason":null,"risk":"high"}', 'packed-acquired-risk-model',
                'packed-acquired-request', 1n, mode === 'usage' ? 1000n : 2n, new Date().toISOString());
            }))}), () => true),
    }]},
  }});

try {
  const submissionPath = join(root, 'submission.json');
  const submissionRef = replaying
    ? JSON.parse(readFileSync(submissionPath, 'utf8'))
    : client.newSubmission({nonce: 'packed-acquired-infer'});
  if (capturing) writeFileSync(submissionPath, JSON.stringify(submissionRef));
  run = await client.start(program, {submissionRef});
  started();
  const terminal = await run.wait();
  assert.equal(terminal.status, mode === 'cancel' ? 'cancelled' : mode === 'usage' ? 'failed' : 'succeeded');
  if (mode === 'cancel' || mode === 'usage') await assert.rejects(run.result('answer').all());
  else assert.deepEqual(await run.result('answer').all(), expected);
  assert.equal(calls, replaying ? 0 : 1);
  const storeCid = `sha256:${createHash('sha256').update(JSON.stringify({
    version: 'actql-local-store-owner/0.1', root: join(hostRoot, 'source', 'results'),
    principalId: userInfo().username})).digest('hex')}`;
  readSourceOriginal(run.ref, false);
  const evidence = readCombinedModelEvidence(hostRoot, run.ref.runDefinitionCid, storeCid,
    ['model_attempt_accounting', 'model_attempt_outcome', 'model_dispatch_authority']);
  const accounting = evidence.get('model_attempt_accounting');
  assert.equal(accounting.input_tokens, 1);
  assert.equal(accounting.output_tokens, mode === 'usage' ? 1000 : 2);
  assert.equal(accounting.cost_units, null);
  assert.ok(accounting.cumulative_work > 0);
  if (mode === 'cancel' || mode === 'usage') {
    const outcome = evidence.get('model_attempt_outcome');
    assert.equal(outcome.category, mode === 'usage' ? 'contract_violation' : 'ok');
    assert.equal(outcome.failure, mode === 'usage' ? 'budget_exceeded' : null);
  }
  console.log(JSON.stringify({mode, status: terminal.status, calls,
    evidenceHoldings: 4}));
} finally { await client.close(); }
