import {readFileSync} from 'node:fs';
import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp, writeFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {readCatalog, catalogPath, type Action} from './actions.mjs';
import {encode} from '../bounded-session/action-inputs.mjs';
import {checkApplications} from './applications.mjs';
import {checkPlan} from './check.mjs';
import {checkCertificate} from './final.mjs';
import {actionInputs, hash, sharedFiles, pipelineInventoryBoundary, typescriptPreparationInputs, type SourceTree} from './inputs.mjs';
import {sealReceipt, canonicalReceipt, parseReceipt, authenticateOrigin, readOriginReceipt, readOriginReceipts, observationUnits, mutationIds} from './receipts.mjs';

type Receipt = ReturnType<typeof sealReceipt>;
type Catalog = ReturnType<typeof readCatalog>;
type ReadGroup = Parameters<typeof readOriginReceipts>[0];
type Applications = Parameters<typeof checkApplications>[0];
type Prover = NonNullable<Applications['prove']>;
type ZipMember = readonly [path: string, bytes: string | Buffer];
type WorkflowRun = {id: number; run_attempt: number; workflow_id: number; path: string; head_sha: string; event: string;
  head_branch: string; status: string; conclusion: string | null; repository: {id: number; full_name: string};
  head_repository: {id: number}};
type Job = {id: number; name: string; run_id: number; run_attempt: number; head_sha: string; status: string; conclusion: string};
type Artifact = {id: number; expired: boolean; expires_at: string; workflow_run: {id: number; head_sha: string;
  repository_id: number; head_repository_id: number}; name: string; digest?: string; size_in_bytes: number};
type ApiFixture = {run: WorkflowRun; jobs: {total_count: number; jobs: Job[]}; artifact: Artifact};
type EditApi = (api: ApiFixture) => void;

const revision = 'a'.repeat(40), candidate = 'b'.repeat(40);
const action = readCatalog().actions.find(entry => entry.id === 'session-js')!;
const output = 'Total tests: 7, passed: 7, failed: 0.\n';
const origin = {repository: 'actql/actql', repositoryId: 1, testedRevision: revision,
  runHeadRevision: revision, workflowId: 2, workflowPath: '.github/workflows/ci.yml',
  runId: 3, runAttempt: 4, jobId: 5, event: 'push', branch: 'main'};
const expected = {repository: 'actql/actql', repositoryId: 1, workflowId: 2,
  ancestors: [revision], candidateRevision: candidate, runHeadRevision: 'c'.repeat(40), runId: 30, runAttempt: 1};
function sourceTree(catalog: Catalog | null = null): SourceTree {
  const files = new Map<string,string>([...sharedFiles.map(path => [path, path] as const),
    ['scripts/ci-core-partitions.mjs', 'legacy CI partitions'],
    ['src/bounded_execution/moon.pkg', ''], ['src/bounded_execution/session.mbt', 'kernel'],
    ['proofs/bounded-session/a.mjs', 'proof'],
    ...['check.mjs', 'Session.lean', 'Claims.lean', 'lean-toolchain', 'setup-lean.mjs'].map(name => [`proofs/bounded-session/${name}`, name] as const)]);
  for (const {path} of [pipelineInventoryBoundary, ...pipelineInventoryBoundary.dependencies]) files.delete(path);
  for (const path of [pipelineInventoryBoundary.authoredPath, ...typescriptPreparationInputs,
    ...pipelineInventoryBoundary.dependencies.map(entry => entry.authoredPath)])
    files.set(path, readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8'));
  if (catalog) files.set(catalogPath, encode(catalog));
  return {entries: new Map([...files].map(([path]) => [path, {kind: 'blob', mode: '100644'}])),
    read: path => Buffer.from(files.get(path)!)};
}
function inputs(selected: Action = action, rev = revision) {
  return actionInputs({tree: sourceTree(), revision: rev, action: selected,
    runtime: {profile: 'controlled-test-runtime', unresolved: []}});
}
const receipt = () => sealReceipt({origin, action, inputs: inputs(), output, status: 0, milliseconds: 15});

// A small independent stored-only ZIP fixture, never a production ZIP writer.
function zip(members: readonly ZipMember[]) {
  let offset = 0;
  const local = [], central = [];
  for (const [path, bytes] of members) {
    const name = Buffer.from(path), data = Buffer.from(bytes);
    let crc = 0xffffffff;
    for (const byte of data) { crc ^= byte; for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0); }
    crc = (crc ^ 0xffffffff) >>> 0;
    const l = Buffer.alloc(30), c = Buffer.alloc(46);
    l.writeUInt32LE(0x04034b50); l.writeUInt16LE(20, 4); l.writeUInt16LE(0x800, 6);
    l.writeUInt32LE(crc, 14); l.writeUInt32LE(data.length, 18); l.writeUInt32LE(data.length, 22); l.writeUInt16LE(name.length, 26);
    c.writeUInt32LE(0x02014b50); c.writeUInt16LE(0x0314, 4); c.writeUInt16LE(20, 6); c.writeUInt16LE(0x800, 8);
    c.writeUInt32LE(crc, 16); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(data.length, 24); c.writeUInt16LE(name.length, 28);
    c.writeUInt32LE((0o100644 << 16) >>> 0, 38); c.writeUInt32LE(offset, 42);
    local.push(l, name, data); central.push(c, name); offset += l.length + name.length + data.length;
  }
  const end = Buffer.alloc(22); end.writeUInt32LE(0x06054b50);
  end.writeUInt16LE(members.length, 8); end.writeUInt16LE(members.length, 10);
  end.writeUInt32LE(Buffer.concat(central).length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, ...central, end]);
}

// Metadata comes from this independent API fixture, not from receipt labels.
function api(archiveDigest = '1'.repeat(64), mutate: EditApi = () => {}): ReadGroup['request'] {
  const run: WorkflowRun = {id: 3, run_attempt: 4, workflow_id: 2, path: '.github/workflows/ci.yml',
    repository: {id: 1, full_name: 'actql/actql'}, head_repository: {id: 1}, head_sha: revision,
    event: 'push', head_branch: 'main', status: 'completed', conclusion: 'success'};
  const jobs = {total_count: 1, jobs: [{id: 5, name: 'session-evidence', run_id: 3, run_attempt: 4,
    head_sha: revision, status: 'completed', conclusion: 'success'}]};
  const artifact: Artifact = {id: 6, expired: false, expires_at: '2050-01-01T00:00:00Z',
    workflow_run: {id: 3, head_sha: revision, repository_id: 1, head_repository_id: 1},
    name: `session-actions-3-4-${revision}`, digest: `sha256:${archiveDigest}`, size_in_bytes: 500};
  mutate({run, jobs, artifact});
  return async path => {
    if (path === '/actions/runs/3') return structuredClone(run);
    if (path === '/actions/runs/3/attempts/4/jobs?per_page=100') return structuredClone(jobs);
    if (path === '/actions/artifacts/6') return structuredClone(artifact);
    throw new Error(`Unexpected API path ${path}`);
  };
}

test('canonical immutable receipt binds actual command output and independent execution identities', () => {
  const original = receipt();
  assert.deepEqual(parseReceipt(canonicalReceipt(original)), original);
  assert.throws(() => parseReceipt(Buffer.from(JSON.stringify(original))), /Noncanonical/u);
  assert.throws(() => parseReceipt(Buffer.from(`${JSON.stringify(original).replace('"version":', '"version":"forged","version":')}\n`)), /Noncanonical/u);
  assert.throws(() => sealReceipt({origin, action, inputs: inputs(), output, status: 1, milliseconds: 1}), /Failed/u);
  assert.throws(() => sealReceipt({origin, action, inputs: inputs(), output: 'Total tests: 0, passed: 0, failed: 0.\n', status: 0, milliseconds: 1}));
});

test('a completed main origin is authenticated by attempt, job and archive metadata', async () => {
  assert.equal((await authenticateOrigin({receipt: receipt(), artifactId: 6, expected, request: api(), acquisition: 'reused'})).id, 6);
});
test('manual receipt keeps its actual trigger and authenticates fresh and protected-main provenance', async () => {
  const manual = sealReceipt({origin: {...origin, event: 'workflow_dispatch'}, action, inputs: inputs(), output, status: 0, milliseconds: 15});
  assert.deepEqual(parseReceipt(canonicalReceipt(manual)), manual);
  const request = api('1'.repeat(64), ({run}) => { run.event = 'workflow_dispatch'; });
  await authenticateOrigin({receipt: manual, artifactId: 6, expected, request, acquisition: 'reused'});
  await authenticateOrigin({receipt: manual, artifactId: 6,
    expected: {...expected, candidateRevision: revision, runHeadRevision: revision, runId: 3, runAttempt: 4}, request, acquisition: 'fresh'});
  await assert.rejects(authenticateOrigin({receipt: manual, artifactId: 6, expected, request: api(), acquisition: 'reused'}));
  let runReads = 0;
  await assert.rejects(authenticateOrigin({receipt: manual, artifactId: 6, expected, acquisition: 'reused',
    request: async path => {
      const value = await request(path);
      if (path === '/actions/runs/3' && ++runReads > 1) (value as WorkflowRun).event = 'push';
      return value;
    }}));
  assert.equal(runReads, 2);
  const branch = {...manual, origin: {...manual.origin, branch: 'feature'}};
  await assert.rejects(authenticateOrigin({receipt: branch, artifactId: 6, expected,
    request: api('1'.repeat(64), ({run}) => { run.event = 'workflow_dispatch'; run.head_branch = 'feature'; }), acquisition: 'reused'}));
});

for (const [name, mutate] of [
  ['cancelled run', ({run}) => {run.conclusion = 'cancelled';}],
  ['incomplete run', ({run}) => {run.status = 'in_progress'; run.conclusion = null;}],
  ['fork origin', ({run}) => {run.head_repository.id = 7;}],
  ['other workflow', ({run}) => {run.workflow_id = 9;}],
  ['other attempt', ({run}) => {run.run_attempt = 5;}],
  ['failed job', ({jobs}) => {jobs.jobs[0].conclusion = 'failure';}],
  ['mixed job attempt', ({jobs}) => {jobs.jobs[0].run_attempt = 3;}],
  ['truncated jobs', ({jobs}) => {jobs.total_count = 2;}],
  ['expired archive', ({artifact}) => {artifact.expires_at = '2020-01-01T00:00:00Z';}],
  ['wrong artifact attempt', ({artifact}) => {artifact.name = `session-actions-3-3-${revision}`;}],
  ['missing archive digest', ({artifact}) => {delete artifact.digest;}],
  ['other archive repository', ({artifact}) => {artifact.workflow_run.repository_id = 7;}],
] satisfies [name: string, change: EditApi][]) test(`reject ${name} without satisfying an obligation`, async () => {
  await assert.rejects(authenticateOrigin({receipt: receipt(), artifactId: 6, expected, request: api(undefined, mutate), acquisition: 'reused'}));
});

test('current PR checkout SHA and run HEAD SHA are different independent bindings', async () => {
  const current = receipt();
  current.origin = {...origin, testedRevision: candidate, runHeadRevision: 'c'.repeat(40), event: 'pull_request', branch: 'feature'};
  current.inputs = inputs(action, candidate);
  const request = api(undefined, ({run, jobs, artifact}) => {
    Object.assign(run, {head_sha: 'c'.repeat(40), event: 'pull_request', head_branch: 'feature', status: 'in_progress', conclusion: null});
    jobs.jobs[0].head_sha = 'c'.repeat(40);
    artifact.workflow_run.head_sha = 'c'.repeat(40); artifact.name = `session-actions-3-4-${candidate}`;
  });
  const context = {...expected, runId: 3, runAttempt: 4};
  await authenticateOrigin({receipt: current, artifactId: 6, expected: context, request, acquisition: 'fresh'});
  await assert.rejects(authenticateOrigin({receipt: current, artifactId: 6,
    expected: {...context, candidateRevision: 'c'.repeat(40)}, request, acquisition: 'fresh'}));
  await assert.rejects(authenticateOrigin({receipt: current, artifactId: 6, expected: context, request, acquisition: 'reused'}));
});

test('actual ZIP entrance accepts bound original bytes and rejects missing, tampered and whole-target-swapped evidence', async () => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-action-origin-'));
  try {
    const filename = join(directory, 'origin.zip');
    const normal = receipt();
    const check = async (members: readonly ZipMember[], requested = action, archiveDigest?: string) => {
      const bytes = zip(members); await writeFile(filename, bytes);
      return readOriginReceipt({archive: filename, artifactId: 6, action: requested, expected,
        request: api(archiveDigest ?? hash(bytes)), acquisition: 'reused'});
    };
    const members: ZipMember[] = [['receipts/session-js.json', canonicalReceipt(normal)], ['observations/session-js.log', output]];
    assert.equal((await check(members))!.receipt.execution.units, 7);
    await assert.rejects(check(members.slice(0, 1)), /Missing/u);
    await assert.rejects(check([members[0], ['observations/session-js.log', 'forged']]), /wrong artifact size|digest mismatch/ui);
    await assert.rejects(check(members, action, 'f'.repeat(64)), /SHA-256 mismatch/u);
    const native = readCatalog().actions.find(entry => entry.id === 'session-native')!;
    const other = sealReceipt({origin, action: native, inputs: inputs(native), output, status: 0, milliseconds: 1});
    await assert.rejects(check([['receipts/session-js.json', canonicalReceipt(other)], ['observations/session-native.log', output]]), /target\/scope/u);
  } finally { await rm(directory, {recursive: true, force: true}); }
});

test('the mutation observation inventory cannot be replaced by thirteen unrelated labels', () => {
  const mutation = readCatalog().actions.find(entry => entry.id === 'mutations-js')!;
  assert.equal(observationUnits(mutation, mutationIds.map(id => `${id}: detected by replacement tests`).join('\n'), 0), 13);
  assert.throws(() => observationUnits(mutation, mutationIds.map((_, i) => `unrelated-${i}: detected by replacement tests`).join('\n'), 0), /mutation identities/u);
});

test('one archive group authenticates a common owner while retaining each independent target and receipt bytes', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-action-group-'));
  t.after(() => rm(directory, {recursive: true}));
  const filename = join(directory, 'origin.zip');
  const native = readCatalog().actions.find(entry => entry.id === 'session-native')!;
  const other = sealReceipt({origin, action: native, inputs: inputs(native), output, status: 0, milliseconds: 17});
  const members: ZipMember[] = [['receipts/session-js.json', canonicalReceipt(receipt())], ['observations/session-js.log', output],
    ['receipts/session-native.json', canonicalReceipt(other)], ['observations/session-native.log', output]];
  const bytes = zip(members); await writeFile(filename, bytes);
  const calls: string[] = [], request = api(hash(bytes));
  const options: ReadGroup = {archive: filename, artifactId: 6, actions: [action, native], expected, acquisition: 'reused',
    request: async path => { calls.push(path); return request(path); }};
  const result = await readOriginReceipts(options);
  assert.deepEqual([...result.keys()], ['session-js', 'session-native']);
  assert.deepEqual(result.get('session-native')!.receipt, other);
  assert.equal(result.get('session-js')!.receiptDigest, hash(members[0][1]));
  assert.equal(result.get('session-native')!.receiptDigest, hash(members[2][1]));
  assert.equal(calls.filter(path => path.includes('/jobs?')).length, 1);
  assert.equal(calls.filter(path => path === '/actions/artifacts/6').length, 1);
  assert.equal(calls.filter(path => path === '/actions/runs/3').length, 3);
  for (const actions of [[], [action, action]]) await assert.rejects(readOriginReceipts({...options, actions}));

  const wrongOwner = structuredClone(other); wrongOwner.origin.jobId = 99;
  const mixed = zip([...members.slice(0, 2), ['receipts/session-native.json', canonicalReceipt(wrongOwner)], members[3]]);
  await writeFile(filename, mixed);
  await assert.rejects(readOriginReceipts({...options, request: api(hash(mixed))}), /Mixed receipt archive owners/u);
  await writeFile(filename, zip(members.slice(0, 2)));
  await assert.rejects(readOriginReceipts(options), /member not found/u);
});

test('an attempt transition after all grouped member inspections refuses the entire group', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-action-group-transition-'));
  t.after(() => rm(directory, {recursive: true}));
  const filename = join(directory, 'origin.zip');
  const bytes = zip([['receipts/session-js.json', canonicalReceipt(receipt())], ['observations/session-js.log', output]]);
  await writeFile(filename, bytes);
  const request = api(hash(bytes)); let reads = 0;
  await assert.rejects(readOriginReceipts({archive: filename, artifactId: 6, actions: [action], expected, acquisition: 'reused',
    request: async path => {
      const value = await request(path);
      if (path === '/actions/runs/3' && ++reads === 3) (value as WorkflowRun).run_attempt++;
      return value;
    }}));
  assert.equal(reads, 3);
});

test('the actual family application path consumes one authenticated archive without dropping obligations', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-family-group-'));
  t.after(() => rm(directory, {recursive: true}));
  const archive = join(directory, 'origin.zip'), catalog = readCatalog();
  catalog.actions = catalog.actions.filter(value => ['model', 'session-js', 'session-native'].includes(value.id));
  const members = catalog.actions.flatMap<ZipMember>(action => {
    const observation = action.id === 'model' ? 'Checked 14 theorems, expected claim types and axiom dependencies\n' : output;
    const original = sealReceipt({origin, action, inputs: inputs(action), output: observation, status: 0, milliseconds: 1});
    return [[`receipts/${action.id}.json`, canonicalReceipt(original)], [`observations/${action.id}.log`, observation]];
  });
  const bytes = zip(members); await writeFile(archive, bytes);
  const request = api(hash(bytes)), calls: string[] = [];
  const result = await checkApplications({root: directory, context: expected,
    runtime: {profile: 'controlled-test-runtime', unresolved: []}, protectedRevision: revision,
    entries: catalog.actions.map(action => ({actionId: action.id, acquisition: 'reused', archive, artifactId: 6})),
    treeAt: () => sourceTree(catalog), request: async path => { calls.push(path); return request(path); },
    prove: (required, applications) => {
      assert.deepEqual(required.map(value => value.action), catalog.actions.map(value => value.id));
      assert.deepEqual(applications.map(value => value.target), ['model', 'js', 'native']);
      assert(applications.every(value => value.authenticated && value.successful && value.reused && value.closed));
      return {accepted: true} as ReturnType<Prover>;
    }});
  assert.equal(result.applications.length, 3);
  assert.equal(calls.filter(path => path.includes('/jobs?')).length, 1);
  assert.equal(calls.filter(path => path === '/actions/artifacts/6').length, 1);
});

for (const event of ['push', 'workflow_dispatch']) test(`authenticated ${event}/main reuse reaches the executed Lean checker and final certificate`, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-main-application-final-'));
  t.after(() => rm(directory, {recursive: true}));
  const archive = join(directory, 'origin.zip'), catalog = readCatalog();
  catalog.actions = catalog.actions.filter(value => ['model', 'session-js'].includes(value.id));
  const bundle = (metadata: Partial<Receipt['origin']>) => catalog.actions.flatMap<ZipMember>(action => {
    const observation = action.id === 'model' ? 'Checked 14 theorems, expected claim types and axiom dependencies\n' : output;
    const original = sealReceipt({origin: {...origin, ...metadata}, action, inputs: inputs(action),
      output: observation, status: 0, milliseconds: 15});
    return [[`receipts/${action.id}.json`, canonicalReceipt(original)], [`observations/${action.id}.log`, observation]];
  });
  const members = bundle({event}), originalBytes = members.find(([path]) => path === 'receipts/session-js.json')![1] as Buffer;
  const bytes = zip(members);
  await writeFile(archive, bytes);
  const request = api(hash(bytes), ({run}) => { run.event = event; });
  const options: Applications = {root: directory, context: expected, runtime: {profile: 'controlled-test-runtime', unresolved: []},
    protectedRevision: revision, entries: catalog.actions.map(action => ({actionId: action.id, acquisition: 'reused', archive, artifactId: 6})),
    treeAt: () => sourceTree(catalog), request};
  let leanOutput: Buffer, submitted: {required: Parameters<Prover>[0]; applications: Parameters<Prover>[1];
    receiptDigests: Parameters<Prover>[2]['receiptDigests']};
  const produced = await checkApplications({...options, prove: (required, applications, {receiptDigests}) => {
    submitted = {required, applications, receiptDigests};
    assert(applications.every(value => value.mainOrigin));
    return checkPlan(required, applications, {onOutput: value => { leanOutput = Buffer.from(value); }});
  }});
  const certificate = {version: 'actql-verification-family-certificate/0.1', mode: 'scoped-execution', context: expected,
    catalogDigest: hash(encode(catalog)), receiptDigests: submitted!.receiptDigests, lean: produced.lean as ReturnType<typeof checkPlan>};
  const verified = await checkApplications({...options, prove: (required, applications, {receiptDigests}) =>
    checkCertificate({certificate, output: leanOutput!, context: expected, catalog, required, applications, receiptDigests})});
  assert.equal(verified.lean.accepted, true);
  assert.equal(verified.lean.inputDigest, produced.lean.inputDigest);
  assert.equal(verified.applications.find(value => value.actionId === 'session-js')!.originReceiptDigest, hash(originalBytes));
  assert(canonicalReceipt(parseReceipt(originalBytes)).equals(originalBytes));

  for (const denied of [{event: 'workflow_dispatch', branch: 'feature'}, {event: 'pull_request', branch: 'main'}]) {
    const invalidBytes = zip(bundle(denied));
    await writeFile(archive, invalidBytes);
    await assert.rejects(checkApplications({...options,
      request: api(hash(invalidBytes), ({run}) => { run.event = denied.event; run.head_branch = denied.branch; })}),
    /protected main integration/u);
  }
});

const bridgeObservation = [
  'ACTQL_EVENTS_BRIDGE:{"case":"empty-number","clock":"number","rows":0}',
  'ACTQL_EVENTS_BRIDGE:{"case":"nullable-number","clock":"number","rows":2}',
  'ACTQL_EVENTS_BRIDGE:{"case":"duplicate-payload-number","clock":"number","rows":2}',
  'ACTQL_EVENTS_BRIDGE:{"case":"timestamp-original-text","clock":"timestamp","rows":1}',
];
test('Bridge receipt sealing and authenticated archive reading require actual per-case coverage', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-bridge-scope-origin-'));
  t.after(() => rm(directory, {recursive: true}));
  const archive = join(directory, 'origin.zip');
  const action = readCatalog().actions.find(row => row.id === 'events-connection-js')!;
  const summary = 'Total tests: 1, passed: 1, failed: 0.\n';
  const log = bridgeObservation.join('\n') + '\n' + summary;
  const original = sealReceipt({origin, action, inputs: inputs(action), output: log, status: 0, milliseconds: 1});
  const consume = async (receipt: Receipt, observation: string) => {
    const bytes = zip([[`receipts/${action.id}.json`, canonicalReceipt(receipt)], [`observations/${action.id}.log`, observation]]);
    await writeFile(archive, bytes);
    return readOriginReceipt({archive, artifactId: 6, action, expected, request: api(hash(bytes)), acquisition: 'reused'});
  };
  assert.deepEqual((await consume(original, log))!.receipt, original);
  // Consistent receipt, archive and API digests cannot substitute for missing
  // semantic-scope observations. The real reader must reject the actual bytes.
  for (const observation of [summary,
    ...bridgeObservation.map((_, index) => bridgeObservation.filter((_, i) => i !== index).join('\n') + '\n' + summary),
    log + bridgeObservation[0] + '\n', log.replace('"rows":2', '"rows":0'),
  ]) {
    assert.throws(() => sealReceipt({origin, action, inputs: inputs(action), output: observation, status: 0, milliseconds: 1}),
      /actual Bridge cases/u);
    const changed = structuredClone(original);
    changed.execution.observationDigest = hash(observation);
    changed.artifacts[0].digest = hash(observation);
    changed.artifacts[0].bytes = Buffer.byteLength(observation);
    await assert.rejects(consume(changed, observation), /actual Bridge cases/u);
  }
  assert.deepEqual((await consume(original, log))!.receipt, original);
});

test('scheduled receipt authenticates fresh main provenance without permitting arbitrary branch or event substitution', async () => {
  const scheduled = sealReceipt({origin: {...origin, event: 'schedule'}, action, inputs: inputs(), output, status: 0, milliseconds: 15});
  const sameRun = {...expected, candidateRevision: revision, runHeadRevision: revision, runId: 3, runAttempt: 4};
  const request = api('1'.repeat(64), ({run}) => { run.event = 'schedule'; });
  await authenticateOrigin({receipt: scheduled, artifactId: 6, expected: sameRun, request, acquisition: 'fresh'});
  await assert.rejects(authenticateOrigin({receipt: scheduled, artifactId: 6, expected: sameRun, request: api(), acquisition: 'fresh'}));
  assert.throws(() => sealReceipt({origin: {...origin, event: 'schedule', branch: 'feature'}, action, inputs: inputs(), output, status: 0, milliseconds: 15}));
});
