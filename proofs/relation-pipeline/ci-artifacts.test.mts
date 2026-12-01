import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, readdirSync, rmSync,
  symlinkSync, linkSync, statSync, realpathSync, truncateSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createHash, type BinaryLike } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import test, {type TestContext} from 'node:test';
import { parse } from 'yaml';
import {partJobs} from './proof-parts.mjs';
import { selectTargets } from '../../scripts/ci-targets.mjs';
import { safePath, inventory, validateEnvelope, requiredStages, contextFromEnvironment,
  packArchive, unpackArchive, verifyArchive, joinEvidence, inspectProducerEvidence } from './ci-artifacts.mjs';
import { body, boundFixture, executionCommand, type ExecutionTarget } from './fixture.mjs';
import * as artifactTransport from './ci-artifacts.mjs';

// Only synthetic evidence is used here. Real compiler execution and source,
// semantic and capacity acceptance remain in the existing gates.
type Envelope = Parameters<typeof validateEnvelope>[0];
type Expected = Parameters<typeof joinEvidence>[0]['expected'];
type Producer = Envelope['producer'];
type WorkflowStep = {id?: string; run?: string; uses?: string; if?: string;
  'continue-on-error'?: boolean; env?: Record<string, string>;
  with?: {name?: string; path?: string} & Record<string, unknown>};
type WorkflowJob = {if?: string; needs: string[]; strategy?: unknown; 'runs-on'?: string;
  env?: Record<string, string>; permissions?: unknown; outputs?: Record<string,string>; steps: WorkflowStep[]};
type JobOutcome = {result?: string; outputs: Record<string, string | undefined>};
const digest = (value: BinaryLike) => createHash('sha256').update(value).digest('hex');
function scratch(t: TestContext) {
  // Resolve only the directory this fixture just created. macOS /var and an
  // aliased TMPDIR can have linked ancestors; production paths remain strict.
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-pipeline-ci-artifacts-')));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  return root;
}
function put(root: string, path: string, bytes: string | Uint8Array = path) {
  mkdirSync(dirname(join(root, path)), { recursive: true });
  writeFileSync(join(root, path), bytes);
  return join(root, path);
}
function git(root: string, ...args: string[]) {
  const result = spawnSync('git', args, { cwd: root, encoding: 'utf8',
    env: { ...process.env, GIT_AUTHOR_NAME: 'Fixture', GIT_AUTHOR_EMAIL: 'fixture@example.invalid',
      GIT_COMMITTER_NAME: 'Fixture', GIT_COMMITTER_EMAIL: 'fixture@example.invalid' } });
  assert.equal(result.status, 0, result.stderr);
  return result.stdout.trim();
}

test('canonical evidence paths are accepted without normalization', () => {
  for (const path of ['sources/' + 'a'.repeat(64) + '.json',
    'capacity/backing-core/binaries/native/probe.exe', '123-45-0000-normal-js.fixture.mbt']) {
    assert.doesNotThrow(() => safePath(path), path);
  }
});

for (const path of ['', '.', '..', '../outside', 'a/../outside', './report.json',
  '/tmp/outside', 'a//report.json', 'a/./report.json', 'a/', 'a\\report.json',
  'C:/outside', 'report\u0000.json', 'report\n.json', '_build/report', 'a/_build/report',
  'workspaces/report', 'a/workspaces/report', 'node_modules/report', 'a/node_modules/report']) {
  test(`unsafe evidence path is rejected: ${JSON.stringify(path)}`, () => {
    assert.throws(() => safePath(path), /Unsafe evidence path|Build\/workspace payload is forbidden/);
  });
}

test('inventory binds exact file bytes and sizes in deterministic path order', t => {
  const root = scratch(t);
  const files: Record<string, Buffer> = { 'z.log': Buffer.from('line\n'), 'sources/a.json': Buffer.from('{}\n'),
    'capacity/binaries/native/a': Buffer.from([0, 255, 0, 128]) };
  for (const [path, bytes] of Object.entries(files)) put(root, path, bytes);
  const expected = Object.keys(files).sort().map(path => ({ path, kind: 'file',
    size: files[path].length, sha256: digest(files[path]) }));
  assert.deepEqual(inventory(root), expected);
  put(root, 'z.log', 'other\n');
  assert.notDeepEqual(inventory(root), expected);
});

for (const kind of ['file', 'directory']) {
  test(`inventory rejects a ${kind} symlink instead of following it`, t => {
    const root = scratch(t), evidence = join(root, 'evidence');
    mkdirSync(evidence);
    const target = kind === 'file' ? put(root, 'outside/report.json', '{}') : dirname(put(root, 'outside/report.json', '{}'));
    symlinkSync(target, join(evidence, 'linked'));
    assert.throws(() => inventory(evidence), /Linked artifact input/);
  });
}

test('inventory rejects a symbolic-link evidence root', t => {
  const root = scratch(t);
  put(root, 'actual/report.json', '{}');
  symlinkSync(join(root, 'actual'), join(root, 'linked'));
  assert.throws(() => inventory(join(root, 'linked')), /Linked evidence path/);
});

test('inventory rejects a hard-linked file and retained workspace contents', t => {
  const root = scratch(t), evidence = join(root, 'evidence');
  const original = put(root, 'outside', 'unchanged');
  mkdirSync(evidence); linkSync(original, join(evidence, 'report.json'));
  assert.throws(() => inventory(evidence), /Evidence must be an unlinked regular file/);
  rmSync(join(evidence, 'report.json'));
  mkdirSync(join(evidence, 'workspaces'));
  assert.deepEqual(inventory(evidence), [], 'Only the empty scratch parent may remain after successful closure');
  put(evidence, 'workspaces/mutation/source.mbt', 'retained workspace');
  assert.throws(() => inventory(evidence), /Mutation workspaces are not closed/);
});

test('context records the tested checkout and keeps PR head separate from the event SHA', t => {
  const root = scratch(t);
  git(root, 'init', '-q');
  put(root, 'tracked', 'fixture');
  git(root, 'add', 'tracked');
  git(root, 'commit', '-qm', 'Fixture');
  const testedSha = git(root, 'rev-parse', 'HEAD');
  const prHeadSha = 'b'.repeat(40);
  const eventPath = put(root, 'event.json', JSON.stringify({ pull_request: { head: { sha: prHeadSha } } }));
  const env = { GITHUB_REPOSITORY: 'actql/actql', GITHUB_RUN_ID: '12345',
    GITHUB_RUN_ATTEMPT: '2', GITHUB_SHA: testedSha, GITHUB_EVENT_PATH: eventPath };
  const context = contextFromEnvironment(root, env);
  assert.equal(context.repository, 'actql/actql');
  assert.equal(String(context.runId), '12345');
  assert.equal(String(context.runAttempt), '2');
  assert.equal(context.testedSha, testedSha);
  assert.equal(context.prHeadSha, prHeadSha);
  assert.throws(() => contextFromEnvironment(root, { ...env, GITHUB_SHA: prHeadSha }),
    /Checkout is not the actual CI tested SHA/);
});

function envelope(producer: Producer = 'mutations'): {expected: Expected & {producer: Producer}; manifest: Envelope} {
  const boundary: Envelope['receipts'][number]['boundary'] = { version: 'actql-pipeline-execution-boundary/0.1',
    workspace: 'original-workspace', root: '/home/runner/work/actql/actql', role: 'normal',
    sourceDigest: digest('source'), toolchainDigest: digest('toolchain'), environmentDigest: digest('environment'),
    fixtureDigest: digest('fixture'), target: 'js',
    command: ['moon', 'test', 'src/query_integration/relation_pipeline_batch_wbtest.mbt', '--target', 'js', '--deny-warn'] };
  const expected = { producer, context: { repository: 'actql/actql', runId: '12345', runAttempt: '2',
    testedSha: 'a'.repeat(40), prHeadSha: 'b'.repeat(40) },
    source: { digest: boundary.sourceDigest },
    exploration: { required: true, reason: 'CI change', paths: ['.github/workflows/ci.yml'],
      revision: 'a'.repeat(40), base: 'c'.repeat(40), classifierDigest: digest('classifier') },
    toolchain: { moonbit: { version: 'fixture-pin', moonc: 'fixture-compiler' }, lean: 'fixture-lean',
      setupDigest: digest('setup'), leanSetupDigest: digest('lean-setup'), node: '22.22.0' } };
  const manifest: Envelope = { ...structuredClone(expected), schema: 'actql-pipeline-ci-artifact/0.1',
    completedStages: [...requiredStages[producer]],
    restoration: { sourceRestored: true, fixtureClosed: true, workspacesClosed: true },
    files: [{ path: '1790000000000-123-0000-base-js.json', kind: 'file', size: 123, sha256: digest('receipt') }],
    receipts: [{ path: '1790000000000-123-0000-base-js.json', target: 'js', boundary, buildIdentity: digest(JSON.stringify(boundary)) }] };
  return { expected, manifest };
}

for (const producer of ['mutations', 'capacity'] as const) {
  test(`complete ${producer} envelope preserves the original workspace boundary`, () => {
    const { expected, manifest } = envelope(producer), before = structuredClone(manifest);
    assert.deepEqual(validateEnvelope(manifest, expected), manifest);
    assert.deepEqual(manifest, before, 'Validation must not relocate or rewrite evidence');
  });
}

for (const [name, change] of [
  ['unknown schema', (m: Envelope) => { m.schema += '-unreviewed'; }],
  ['unreviewed envelope field', (m: Envelope) => { (m as Envelope & {unreviewed?: boolean}).unreviewed = true; }],
  ['wrong producer', (m: Envelope) => { m.producer = 'capacity'; }],
  ['unknown producer', (m: Envelope) => { (m as {producer: string}).producer = 'other'; }],
  ['different repository', (m: Envelope) => { m.context.repository = 'other/actql'; }],
  ['different run', (m: Envelope) => { m.context.runId = '12346'; }],
  ['different attempt', (m: Envelope) => { m.context.runAttempt = '3'; }],
  ['different tested checkout', (m: Envelope) => { m.context.testedSha = 'c'.repeat(40); }],
  ['different PR head', (m: Envelope) => { m.context.prHeadSha = 'c'.repeat(40); }],
  ['missing context field', (m: Envelope) => { delete (m.context as Partial<Envelope['context']>).prHeadSha; }],
  ['unexpected context field', (m: Envelope) => { (m.context as typeof m.context & {branch?: string}).branch = 'main'; }],
  ['different source', (m: Envelope) => { m.source.digest = digest('other'); }],
  ['different exploration decision', (m: Envelope) => { m.exploration.required = false; }],
  ['different toolchain', (m: Envelope) => { m.toolchain.node = 'different'; }],
  ['missing stage', (m: Envelope) => { m.completedStages.pop(); }],
  ['duplicate stage', (m: Envelope) => { m.completedStages.push(m.completedStages.at(-1)!); }],
  ['reordered stages', (m: Envelope) => { m.completedStages.reverse(); }],
  ['unrestored source', (m: Envelope) => { m.restoration.sourceRestored = false; }],
  ['open fixture', (m: Envelope) => { m.restoration.fixtureClosed = false; }],
  ['open mutation workspaces', (m: Envelope) => { m.restoration.workspacesClosed = false; }],
  ['missing restoration claim', (m: Envelope) => { delete (m as Partial<Envelope>).restoration; }],
  ['empty inventory', (m: Envelope) => { m.files = []; }],
  ['duplicate inventory path', (m: Envelope) => { m.files.push(structuredClone(m.files[0])); }],
  ['unreviewed inventory field', (m: Envelope) => { (m.files[0] as Envelope['files'][number] & {link?: string}).link = '/tmp/other'; }],
  ['link inventory kind', (m: Envelope) => { (m.files[0] as {kind: string}).kind = 'symlink'; }],
  ['unsafe inventory path', (m: Envelope) => { m.files[0].path = '../outside'; }],
  ['manifest includes itself', (m: Envelope) => { m.files[0].path = 'ci-seal.json'; }],
  ['invalid file digest', (m: Envelope) => { m.files[0].sha256 = 'a'.repeat(63); }],
  ['negative file size', (m: Envelope) => { m.files[0].size = -1; }],
  ['fractional file size', (m: Envelope) => { m.files[0].size = 1.5; }],
  ['oversized file', (m: Envelope) => { m.files[0].size = 4 * 1024 ** 3 + 1; }],
  ['oversized inventory', (m: Envelope) => { m.files = Array.from({ length: 5 }, (_, i) => ({ ...m.files[0], path: `1790000000000-123-000${i}-base-js.json`, size: 4 * 1024 ** 3 })); }],
  ['noncanonical inventory order', (m: Envelope) => { m.files.push({ ...m.files[0], path: '100-1-0000-other-js.json' }); }],
  ['empty receipts', (m: Envelope) => { m.receipts = []; }],
  ['duplicate receipt', (m: Envelope) => { m.receipts.push(structuredClone(m.receipts[0])); }],
  ['receipt absent from inventory', (m: Envelope) => { m.receipts[0].path = 'missing.json'; }],
  ['unknown receipt target', (m: Envelope) => { (m.receipts[0] as {target: string}).target = 'other'; }],
  ['unreviewed receipt field', (m: Envelope) => { (m.receipts[0] as Envelope['receipts'][number] & {unreviewed?: boolean}).unreviewed = true; }],
  ['substituted receipt target', (m: Envelope) => { m.receipts[0].target = 'native'; }],
  ['substituted boundary target', (m: Envelope) => { m.receipts[0].boundary.target = 'native'; }],
  ['changed workspace identity', (m: Envelope) => { m.receipts[0].boundary.workspace = 'another-workspace'; }],
  ['relocated workspace root', (m: Envelope) => { m.receipts[0].boundary.root = '/another-runner'; }],
  ['unknown workspace role', (m: Envelope) => { (m.receipts[0].boundary as {role: string}).role = 'other'; }],
  ['changed build identity', (m: Envelope) => { m.receipts[0].buildIdentity = digest('different'); }],
] as const) {
  test(`producer envelope rejects ${name}`, () => {
    const { manifest, expected } = envelope();
    change(manifest);
    assert.throws(() => validateEnvelope(manifest, expected));
  });
}

for (const [producer, path] of [
  ['mutations', 'capacity/all.json'], ['mutations', 'js.json'],
  ['mutations', 'final-artifacts/native/test.exe'], ['capacity', 'base-js.json'],
  ['capacity', 'fixed-mutations.json'], ['capacity', 'exploration-decision.json'],
  ['mutations', 'unlisted.json'], ['capacity', 'unlisted.json'],
  ['mutations', 'sources/not-a-digest.json'], ['capacity', 'sources/not-a-digest.json'],
] as const) {
  test(`${producer} envelope rejects unowned payload ${path}`, () => {
    const { manifest, expected } = envelope(producer);
    manifest.files[0].path = path; manifest.receipts[0].path = path;
    assert.throws(() => validateEnvelope(manifest, expected), /outside producer ownership/);
  });
}

// Independent ustar bytes make hostile-path/entry tests exercise the reader,
// rather than relying on the writer to create inputs it is meant to reject.
function tarMember(path: string, body: Buffer = Buffer.alloc(0), { type = '0', link = '', size = body.length } = {}) {
  body = Buffer.from(body);
  const header = Buffer.alloc(512);
  const text = (value: string, start: number, length: number) => header.write(value, start, length, 'utf8');
  const octal = (value: number, start: number, length: number) => text(value.toString(8).padStart(length - 1, '0') + '\0', start, length);
  text(path, 0, 100); octal(0o644, 100, 8); octal(0, 108, 8); octal(0, 116, 8);
  octal(size, 124, 12); octal(0, 136, 12); header.fill(32, 148, 156);
  text(type, 156, 1); text(link, 157, 100); text('ustar\0', 257, 6); text('00', 263, 2);
  const checksum = header.reduce((sum, byte) => sum + byte, 0);
  text(checksum.toString(8).padStart(6, '0') + '\0 ', 148, 8);
  return Buffer.concat([header, body, Buffer.alloc((512 - body.length % 512) % 512)]);
}
const tarBytes = (...members: readonly Buffer[]) => Buffer.concat([...members, Buffer.alloc(1024)]);

test('archive extraction preserves arbitrary binary bytes at their relative paths', async t => {
  const root = scratch(t), destination = join(root, 'unpacked');
  const bytes = Buffer.from([0, 255, 128, 10, 0]);
  const archive = put(root, 'valid.tar', tarBytes(tarMember('capacity/binaries/native/example', bytes)));
  await unpackArchive(archive, destination);
  assert.deepEqual(readFileSync(join(destination, 'capacity/binaries/native/example')), bytes);
});

for (const [name, members] of [
  ['parent traversal', [tarMember('../outside', Buffer.from('unsafe'))]],
  ['absolute path', [tarMember('/tmp/actql-absolute-path', Buffer.from('unsafe'))]],
  ['nested parent traversal', [tarMember('capacity/../../outside', Buffer.from('unsafe'))]],
  ['backslash path', [tarMember('capacity\\outside', Buffer.from('unsafe'))]],
  ['duplicate regular entries', [tarMember('same.json', Buffer.from('{}')), tarMember('same.json', Buffer.from('{}'))]],
  ['symbolic link', [tarMember('linked', Buffer.alloc(0), { type: '2', link: '../outside' })]],
  ['hard link', [tarMember('original', Buffer.from('bytes')), tarMember('linked', Buffer.alloc(0), { type: '1', link: 'original' })]],
  ['FIFO', [tarMember('fifo', Buffer.alloc(0), { type: '6' })]],
  ['device', [tarMember('device', Buffer.alloc(0), { type: '3' })]],
] as const) {
  test(`archive rejects ${name}`, async t => {
    const root = scratch(t), archive = put(root, 'hostile.tar', tarBytes(...members));
    const outside = put(root, 'outside', 'unchanged');
    const reason = name.includes('traversal') || ['absolute path', 'backslash path'].includes(name)
      ? /Unsafe evidence path/ : name === 'duplicate regular entries'
        ? /Duplicate TAR path/ : /Unsupported TAR kind/;
    await assert.rejects(async () => unpackArchive(archive, join(root, 'destination')), reason);
    assert.equal(readFileSync(outside, 'utf8'), 'unchanged');
  });
}

test('archive rejects a truncated header, body and end marker', async t => {
  const root = scratch(t);
  const complete = tarBytes(tarMember('report.json', Buffer.from('payload')));
  const fixtures = [Buffer.from('not a tar'), complete.subarray(0, 515), complete.subarray(0, -513)];
  for (const [index, bytes] of fixtures.entries()) {
    const archive = put(root, `truncated-${index}.tar`, bytes);
    await assert.rejects(async () => unpackArchive(archive, join(root, `destination-${index}`)), /Invalid TAR size/);
  }
});

test('archive rejects a bad checksum and bytes appended after the end marker', async t => {
  const root = scratch(t), good = tarBytes(tarMember('report.json', Buffer.from('{}')));
  const badChecksum = Buffer.from(good); badChecksum[1] ^= 1;
  for (const [index, bytes] of [badChecksum, Buffer.concat([good, Buffer.from('trailing')])].entries()) {
    const archive = put(root, `invalid-${index}.tar`, bytes);
    await assert.rejects(async () => unpackArchive(archive, join(root, `destination-${index}`)),
      index === 0 ? /Invalid TAR checksum/ : /Invalid TAR size/);
  }
});

test('archive rejects high-bit path aliases rather than ASCII-decoding them', async t => {
  const root = scratch(t), member = tarMember('a.json', Buffer.from('{}'));
  member[0] |= 128;
  member.fill(32, 148, 156);
  const checksum = member.subarray(0, 512).reduce((sum, byte) => sum + byte, 0);
  member.write(checksum.toString(8).padStart(6, '0') + '\0 ', 148, 8);
  const archive = put(root, 'high-bit.tar', tarBytes(member));
  await assert.rejects(async () => unpackArchive(archive, join(root, 'destination')), /Non-ASCII TAR field/);
});

test('archive pack and unpack round-trip without restoring a compiler build tree', async t => {
  const root = scratch(t), evidence = join(root, 'evidence'), restored = join(root, 'restored');
  put(evidence, 'report.json', '{}\n');
  put(evidence, 'ci-seal.json', '{}\n');
  put(evidence, 'capacity/binaries/native/example', Buffer.from([0, 255, 128]));
  const archive = join(root, 'evidence.tar');
  await packArchive(evidence, archive);
  await unpackArchive(archive, restored);
  assert.deepEqual(inventory(restored), inventory(evidence));
  assert.deepEqual(readdirSync(restored).sort(), ['capacity', 'ci-seal.json', 'report.json']);
});

test('transport verifies the exact inner digest and sole expected filename before extraction', t => {
  const root = scratch(t), evidence = join(root, 'evidence'), staging = join(root, 'staging');
  put(evidence, 'ci-seal.json', '{}\n'); put(evidence, 'report.json', '{}\n');
  const actual = packArchive(evidence, join(staging, 'evidence.tar'));
  assert.equal(actual, digest(readFileSync(join(staging, 'evidence.tar'))));
  assert.throws(() => verifyArchive(staging, join(root, 'wrong-digest'), '0'.repeat(64)), /Inner archive digest differs/);
  assert.throws(() => verifyArchive(staging, join(root, 'missing-digest'), undefined as unknown as string), /Missing inner archive digest/);
  put(staging, 'unrequested.json', '{}');
  assert.throws(() => verifyArchive(staging, join(root, 'extra'), actual), /Unexpected transport payload/);
  rmSync(join(staging, 'unrequested.json'));
  verifyArchive(staging, join(root, 'valid'), actual);
  assert.deepEqual(inventory(join(root, 'valid')), inventory(evidence));
  assert.throws(() => verifyArchive(staging, join(root, 'valid'), actual), /Extraction destination already exists/);
});

// These minimal reports satisfy only the custody boundary. The existing
// acceptance auditors deliberately remain responsible for semantic coverage.
const canonical = (value: unknown) => JSON.stringify(value, null, 2) + '\n';
type SyntheticRef = {path: string; digest: string;
  receipt: Omit<Envelope['receipts'][number], 'path'> & {cases: {id: string}[]; compiler: string; command: string[];
    sourceDigest: string; exit: number; fixtureDigest: string; fixturePath: string; logPath: string}};
type ProducerChange = (input: {directory: string; refs: SyntheticRef[]; json(path: string, value: unknown): void}) => void;
type JoinOptions = ReturnType<typeof joinFixture>;
function producerFixture(root: string, producer: Producer, expected: Expected, mutate: ProducerChange = () => {}) {
  const directory = join(root, producer), refs: SyntheticRef[] = [];
  const source = { sources: { 'fixture/source.mbt': digest('source bytes') } } as {sources: {'fixture/source.mbt': string}; digest: string};
  source.digest = digest(JSON.stringify(source.sources));
  expected.source = { digest: source.digest };
  function json(path: string, value: unknown) { put(directory, path, canonical(value)); }
  json(`sources/${source.digest}.json`, source);
  put(directory, 'session-model.log', 'shared session model\n');
  put(directory, 'chain-model.log', 'shared chain model\n');
  function execution(label: string, target: ExecutionTarget, role: SyntheticRef['receipt']['boundary']['role'] = 'normal') {
    const stem = `${producer === 'mutations' ? '1790000000000-123' : '1790000000001-456'}-${String(refs.length).padStart(4, '0')}-${label}-${target}`;
    const path = stem + '.json', prefix = '.artifacts/relation-pipeline/';
    const boundary: SyntheticRef['receipt']['boundary'] = { version: 'actql-pipeline-execution-boundary/0.1',
      workspace: `${producer}-${role}-workspace`, root: '/home/runner/work/actql/actql', role,
      sourceDigest: source.digest, toolchainDigest: digest(`${producer}-tools`),
      environmentDigest: digest(`${producer}-environment`), fixtureDigest: digest(body), target,
      command: executionCommand(target) };
    const buildIdentity = digest(JSON.stringify(boundary)), fixture = boundFixture(boundary);
    const receipt = { target, boundary, buildIdentity, compiler: expected.toolchain.moonbit.moonc,
      sourceDigest: source.digest, command: executionCommand(target), exit: 0,
      fixtureDigest: digest(fixture), fixturePath: prefix + stem + '.fixture.mbt', logPath: prefix + stem + '.log',
      cases: [{ id: `${producer}:${label}:${target}` }] };
    put(directory, stem + '.fixture.mbt', fixture);
    put(directory, stem + '.log', `ACTQL_PIPELINE_BUILD:${buildIdentity}\nTotal tests: 1, passed: 1, failed: 0.\n`);
    put(directory, path, JSON.stringify(receipt) + '\n');
    const ref = { path: prefix + path, digest: digest(JSON.stringify(receipt)), receipt };
    refs.push(ref); return ref;
  }
  const report = { revision: expected.context.testedSha, source, toolchain: expected.toolchain.moonbit };
  if (producer === 'mutations') {
    json('exploration-decision.json', expected.exploration);
    json('base-js.json', { ...report, target: 'js', executions: [execution('base', 'js')] });
    json('fixed-mutations.json', { ...report, decision: expected.exploration,
      results: [{ executions: [execution('fixed', 'js', 'mutable')],
        healthyExecutions: [execution('healthy', 'js', 'pristine')] }] });
    if (expected.exploration.required) json('mutations.json', { ...report, decision: expected.exploration,
      results: [{ executions: [execution('explore', 'js', 'mutable')],
        healthyExecutions: [execution('restored', 'js', 'pristine')] }] });
  } else {
    json('capacity/all.json', { ...report, executions: [execution('capacity', 'js')] });
    for (const target of ['js', 'wasm', 'native'] as const) {
      json(`${target}.json`, { ...report, target, executions: [execution('normal', target)] });
      put(directory, `final-artifacts/${target}/fixture.${target === 'native' ? 'exe' : target}`, Buffer.from([0, 255, 1]));
    }
  }
  mutate({ directory, refs, json });
  const manifest = syntheticSeal(directory, producer, expected, refs);
  return { producer, directory, result: 'success', artifactId: producer === 'mutations' ? '123' : '456',
    artifactDigest: digest(`${producer}-outer`), archiveDigest: digest(`${producer}-inner`),
    manifestDigest: digest(canonical(manifest)) };
}
function syntheticSeal(directory: string, producer: Producer, expected: Expected, refs: readonly SyntheticRef[]): Envelope {
  const manifest = { ...structuredClone(expected), producer, schema: 'actql-pipeline-ci-artifact/0.1',
    completedStages: [...requiredStages[producer]],
    restoration: { sourceRestored: true, fixtureClosed: true, workspacesClosed: true },
    files: inventory(directory, { excludeManifest: true }),
    receipts: refs.map(({ path, receipt }) => ({ path: path.slice('.artifacts/relation-pipeline/'.length),
      target: receipt.target, boundary: receipt.boundary, buildIdentity: receipt.buildIdentity }))
      .sort((a, b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0) };
  put(directory, 'ci-seal.json', canonical(manifest));
  return manifest;
}
function joinFixture(t: TestContext, mutate: Partial<Record<Producer, ProducerChange>> = {}) {
  const root = scratch(t), expected = envelope().expected as Expected & {producer?: Producer};
  delete expected.producer;
  const inputs = (['mutations', 'capacity'] as const).map(producer => producerFixture(root, producer, expected, mutate[producer]));
  return { root, expected, inputs, destination: join(root, 'joined') };
}

test('compact execution receipts keep every original observation and logical identity through transport', t => {
  const options = joinFixture(t);
  const before = options.inputs.map(input => inventory(input.directory));
  const report = joinEvidence(options);
  assert.equal(report.receiptCount, 9);
  assert.equal(report.observationCount, 9);
  assert.deepEqual(options.inputs.map(input => inventory(input.directory)), before);
});

test('compact receipt codec retains nested observations within the original 32 MiB physical bound', t => {
  const root = scratch(t);
  const receipt = {target: 'native', boundary: {workspace: 'original-owner'},
    cases: Array.from({length: 28}, (_, id) => ({id: `case-${id}`,
      observation: {rows: Array.from({length: 15000}, (_, row) => [row, null, 'é💡'])}}))};
  const compact = JSON.stringify(receipt) + '\n';
  assert(Buffer.byteLength(canonical(receipt)) > 32 * 1024 ** 2);
  assert(Buffer.byteLength(compact) < 32 * 1024 ** 2);
  const path = put(root, 'original.json', compact);
  const originalDigest = digest(compact);
  const read = artifactTransport.canonicalExecutionReceipt(path);
  assert.deepEqual(read, receipt);
  assert.equal(digest(JSON.stringify(read)), digest(JSON.stringify(receipt)));
  assert.equal(digest(readFileSync(path)), originalDigest, 'The reader must not rewrite its input');
});

test('compact receipt codec refuses alternate encodings and preserves strict report and file boundaries', t => {
  const root = scratch(t), receipt = {target: 'native', cases: [{id: 'original', row: [null, 'é💡']}]};
  const path = put(root, 'receipt.json', JSON.stringify(receipt) + '\n');
  assert.deepEqual(artifactTransport.canonicalExecutionReceipt(path), receipt);
  for (const bytes of [canonical(receipt), JSON.stringify(receipt), JSON.stringify(receipt) + '\n\n',
    '{"target":"js","target":"native"}\n', '{ "target":"native" }\n']) {
    writeFileSync(path, bytes);
    assert.throws(() => artifactTransport.canonicalExecutionReceipt(path), /Noncanonical or ambiguous JSON evidence/);
  }
  writeFileSync(path, JSON.stringify(receipt) + '\n');
  assert.throws(() => artifactTransport.canonicalJson(path), /Noncanonical or ambiguous JSON evidence/);
  const manifest = put(root, 'manifest.json', canonical(receipt));
  assert.deepEqual(artifactTransport.canonicalJson(manifest), receipt);
  const linked = join(root, 'linked.json');
  symlinkSync(path, linked);
  assert.throws(() => artifactTransport.canonicalExecutionReceipt(linked), /Linked evidence path/);
  rmSync(linked);
  linkSync(path, linked);
  assert.throws(() => artifactTransport.canonicalExecutionReceipt(path), /unlinked regular file/);
});

test('the existing large capacity aggregate has a separate bounded read allowance', t => {
  const options = joinFixture(t, { capacity: ({ directory, json }) => {
    const report = JSON.parse(readFileSync(join(directory, 'capacity/all.json'), 'utf8'));
    report.largeAggregateFixture = 'x'.repeat(33 * 1024 ** 2);
    json('capacity/all.json', report);
  } });
  assert(statSync(join(options.inputs[1].directory, 'capacity/all.json')).size > 32 * 1024 ** 2);
  assert.equal(joinEvidence(options).receiptCount, 9);
});

test('aggregate allowance stays bounded and does not expand receipt or manifest limits', t => {
  const options = joinFixture(t), directory = options.inputs[1].directory;
  const aggregate = join(directory, 'capacity/all.json');
  const original = readFileSync(aggregate);
  truncateSync(aggregate, 512 * 1024 ** 2 + 1);
  assert.throws(() => inspectProducerEvidence(directory, 'capacity', options.expected), /Oversized JSON evidence/);
  writeFileSync(aggregate, original);
  const receipt = join(directory, '1790000000001-456-0000-capacity-js.json');
  truncateSync(receipt, 32 * 1024 ** 2 + 1);
  assert.throws(() => inspectProducerEvidence(directory, 'capacity', options.expected), /Oversized JSON evidence/);
  const seal = join(options.inputs[0].directory, 'ci-seal.json');
  truncateSync(seal, 32 * 1024 ** 2 + 1);
  options.inputs[0].manifestDigest = digest(readFileSync(seal));
  assert.throws(() => joinEvidence(options), /Oversized JSON evidence/);
});

test('join accepts only the three exact shared paths and preserves relocated read-only evidence', t => {
  const options = joinFixture(t);
  const snapshots = options.inputs.map(input => inventory(input.directory));
  const report = joinEvidence(options);
  assert.equal(report.receiptCount, 9);
  assert.equal(report.observationCount, 9);
  assert.deepEqual(options.inputs.map(input => inventory(input.directory)), snapshots);
  assert.equal(report.fileCount, snapshots.flat().filter(file => file.path !== 'ci-seal.json').length - 3);
  assert.equal(readdirSync(options.destination).includes('_build'), false);
  for (const file of inventory(options.destination)) {
    assert.equal(statSync(join(options.destination, file.path)).mode & 0o222, 0, file.path);
  }
  const fixed = '1790000000000-123-0001-fixed-js.json';
  assert.deepEqual(JSON.parse(readFileSync(join(options.destination, fixed), 'utf8')).boundary,
    JSON.parse(readFileSync(join(options.inputs[0].directory, fixed), 'utf8')).boundary);
});

for (const result of ['failure', 'cancelled', 'skipped', 'in_progress', undefined]) {
  test(`join cannot succeed when a producer is ${result}`, t => {
    const options = joinFixture(t); options.inputs[0].result = result!;
    assert.throws(() => joinEvidence(options), /Producer failed, cancelled or skipped/);
  });
}

for (const [name, change] of [
  ['absent producer', (o: JoinOptions) => { o.inputs.pop(); }],
  ['duplicate producer', (o: JoinOptions) => { o.inputs[1].producer = 'mutations'; }],
  ['repeated artifact ID', (o: JoinOptions) => { o.inputs[1].artifactId = o.inputs[0].artifactId; }],
  ['missing artifact ID', (o: JoinOptions) => { delete (o.inputs[0] as Partial<JoinOptions['inputs'][number]>).artifactId; }],
  ['multiple artifact IDs', (o: JoinOptions) => { o.inputs[0].artifactId = '123,456'; }],
  ['changed manifest digest', (o: JoinOptions) => { o.inputs[0].manifestDigest = digest('other'); }],
  ['wrong expected attempt', (o: JoinOptions) => { o.expected.context.runAttempt = '3'; }],
  ['wrong expected checkout', (o: JoinOptions) => { o.expected.context.testedSha = 'e'.repeat(40); }],
  ['tampered archived binary', (o: JoinOptions) => { put(o.inputs[1].directory, 'final-artifacts/native/fixture.exe', 'different'); }],
  ['missing input file', (o: JoinOptions) => { rmSync(join(o.inputs[0].directory, '1790000000000-123-0000-base-js.log')); }],
  ['unmanifested input file', (o: JoinOptions) => { put(o.inputs[0].directory, 'extra.json', '{}'); }],
] as const) {
  test(`join rejects ${name}`, t => {
    const options = joinFixture(t); change(options);
    const reasons = {
      'absent producer': /Missing or duplicate producers/,
      'duplicate producer': /Missing or duplicate producers/,
      'repeated artifact ID': /Repeated producer artifact ID/,
      'missing artifact ID': /Missing exact producer artifact ID/,
      'multiple artifact IDs': /Missing exact producer artifact ID/,
      'changed manifest digest': /Manifest digest differs/,
      'wrong expected attempt': /Different run, attempt or tested checkout/,
      'wrong expected checkout': /Different run, attempt or tested checkout/,
      'tampered archived binary': /Transferred file inventory differs/,
      'missing input file': /Transferred file inventory differs/,
      'unmanifested input file': /Transferred file inventory differs/,
    };
    assert.throws(() => joinEvidence(options), reasons[name]);
  });
}

test('join rejects different bytes even at an allowed shared model-log path', t => {
  const options = joinFixture(t, { capacity: ({ directory }) => put(directory, 'session-model.log', 'different model\n') });
  assert.throws(() => joinEvidence(options), /Shared artifact bytes differ/);
});

test('join rejects equal bytes at an unapproved overlapping path', t => {
  const extra: ProducerChange = ({ directory }) => put(directory, '1790000000999-999-0000-extra-js.log', '{}');
  const options = joinFixture(t, { mutations: extra, capacity: extra });
  assert.throws(() => joinEvidence(options), /Evidence path collision/);
});

test('join rejects duplicate receipt paths even when their archived bytes match', t => {
  const options = joinFixture(t);
  const path = '1790000000000-123-0000-base-js.json';
  const first = JSON.parse(readFileSync(join(options.inputs[0].directory, path), 'utf8'));
  const capacity = options.inputs[1].directory;
  const ref = { path: '.artifacts/relation-pipeline/' + path, receipt: first, digest: digest(JSON.stringify(first)) };
  for (const path of ['1790000000000-123-0000-base-js.json', '1790000000000-123-0000-base-js.fixture.mbt', '1790000000000-123-0000-base-js.log']) {
    put(capacity, path, readFileSync(join(options.inputs[0].directory, path)));
  }
  const reportPath = join(capacity, 'capacity/all.json');
  const report = JSON.parse(readFileSync(reportPath, 'utf8')); report.executions = [ref];
  writeFileSync(reportPath, canonical(report));
  const refs = [ref, ...['js', 'wasm', 'native'].flatMap(target => JSON.parse(readFileSync(join(capacity, `${target}.json`), 'utf8')).executions)];
  const manifest = syntheticSeal(capacity, 'capacity', options.expected, refs);
  options.inputs[1].manifestDigest = digest(canonical(manifest));
  assert.throws(() => joinEvidence(options), /Receipt path collides across producers/);
});

test('join rejects a reused observation under a different producer receipt path', t => {
  const options = joinFixture(t);
  const directory = options.inputs[1].directory;
  const report = JSON.parse(readFileSync(join(directory, 'capacity/all.json'), 'utf8'));
  const ref = report.executions[0]; ref.receipt.cases[0].id = 'mutations:base:js';
  ref.digest = digest(JSON.stringify(ref.receipt));
  put(directory, ref.path.slice('.artifacts/relation-pipeline/'.length), JSON.stringify(ref.receipt) + '\n');
  put(directory, 'capacity/all.json', canonical(report));
  const refs = [ref, ...['js', 'wasm', 'native'].flatMap(target => JSON.parse(readFileSync(join(directory, `${target}.json`), 'utf8')).executions)];
  const manifest = syntheticSeal(directory, 'capacity', options.expected, refs);
  options.inputs[1].manifestDigest = digest(canonical(manifest));
  assert.throws(() => joinEvidence(options), /Observation identity collides across producers/);
});

test('join independently rejects a capacity report claiming another tested revision', t => {
  const options = joinFixture(t, { capacity: ({ directory, json }) => {
    const report = JSON.parse(readFileSync(join(directory, 'capacity/all.json'), 'utf8'));
    report.revision = 'f'.repeat(40); json('capacity/all.json', report);
  } });
  assert.throws(() => joinEvidence(options), /Report is not from the tested checkout/);
});

const repositoryRoot = fileURLToPath(new URL('../../', import.meta.url));
const workflow: {jobs: Record<string,WorkflowJob>; env?: Record<string,string>; permissions?: unknown} =
  parse(readFileSync(join(repositoryRoot, '.github/workflows/ci.yml'), 'utf8'));
const { jobs } = workflow;
const producerJobs = Object.values(partJobs);
const partNames = Object.fromEntries(Object.entries(partJobs).map(([part,job])=>[job,part]));
const normalSchedule = "${{ github.event.repository.visibility == 'public' && toJSON(github.event.repository.private) == 'false' && !inputs.performance_matrix && !inputs.packed_query_evidence_probe && needs.select-targets.outputs.profile == 'full' }}";
const runLines = (job: string) => jobs[job].steps.filter(step => step.run).flatMap(step => step.run!.trim().split('\n'));
const shell = (script: string, env: NodeJS.ProcessEnv) => spawnSync('bash', ['-eo', 'pipefail', '-c', script], {
  cwd: repositoryRoot, env: { ...process.env, ...env }, encoding: 'utf8', timeout: 10_000,
});
function successfulNeeds(): Record<string,JobOutcome> {
  return {...Object.fromEntries(producerJobs.map((name, i) => [name, { result: 'success', outputs: {
    'artifact-id': String(100 + i), 'artifact-digest': digest(name + '-outer'),
    'archive-digest': digest(name + '-inner'), 'manifest-digest': digest(name + '-manifest'),
  } }])), 'pipeline-validation': {result:'success',outputs:{}}};
}

test('workflow partitions complete campaigns into exactly eight owners with mandatory tests once', () => {
  const artifactCommand = 'node --test proofs/relation-pipeline/ci-artifacts.test.mjs';
  assert.equal(runLines('preflight').filter(line => line === artifactCommand).length, 1);
  assert.equal(jobs.preflight.steps.find(step => step.run === artifactCommand)!.if, undefined);
  const focused = jobs['pipeline-validation'].steps.find(step => step.run?.includes('tests=()'))!.run!;
  const listed = shell(focused.split('node --test')[0] + 'printf "%s\\n" "${tests[@]}"', {});
  assert.equal(listed.status,0,listed.stderr);
  const expected = readdirSync(join(repositoryRoot,'proofs/relation-pipeline'))
    .filter(name=>name.endsWith('.test.mjs')&&name!=='ci-artifacts.test.mjs')
    .map(name=>`proofs/relation-pipeline/${name}`).sort();
  assert.deepEqual(listed.stdout.trim().split('\n').sort(),expected);
  for(const name of producerJobs) {
    const job=jobs[name], part=partNames[name], lines=runLines(name);
    assert.equal(job.if,normalSchedule.replace(" }}", " && needs.select-targets.outputs.deep_proofs == 'true' }}")); assert.deepEqual(job.needs,['select-targets']);
    assert.equal(job.strategy,undefined);assert.equal(job['runs-on'],'ubuntu-24.04');
    assert.deepEqual(job.env,{ACTQL_PIPELINE_PART:part,ACTQL_PIPELINE_PHASE_TIMING:'1'});
    assert(!lines.some(line=>line.includes('node --test')),'Synthetic tests run once elsewhere');
    assert.equal(lines.at(-1),`node proofs/relation-pipeline/ci-parts.mjs seal ${part}`);
    for(const step of job.steps.filter(step=>step.run)) {
      assert.equal(step.if,undefined); assert.equal(step['continue-on-error'],undefined);
    }
    if(part.startsWith('L-M')) {
      assert(lines.includes('node proofs/relation-pipeline/run.mjs js base'));
      assert(lines.includes('node proofs/relation-pipeline/mutations.mjs verify'));
    } else assert(lines.includes(`node proofs/relation-pipeline/capacity/run.mjs all ${part}`));
  }
  assert(runLines('pipeline-capacity').includes('node proofs/relation-pipeline/run.mjs all'));
  assert(!runLines('pipeline-capacity-mutants').includes('node proofs/relation-pipeline/run.mjs all'));
  for(const command of ['mutation-action-archive.mjs seal','audit-target-regression.mjs','capacity/audit-target-regression.mjs'])
    assert(runLines('pipeline-evidence').includes(`node proofs/relation-pipeline/${command}`));
  assert(!runLines('pipeline-evidence').includes('node proofs/relation-pipeline/capacity/audit.mjs'));
  const capacity = readFileSync(new URL('./capacity/audit-target-regression.mjs', import.meta.url), 'utf8');
  assert.match(capacity, /if \(original.kind === 'capacity-union' && slot !== 'healthy'\)/u);
  assert.match(capacity, /retained\.withUncompressed\(path => spawnSync\(process\.execPath,\s*\['proofs\/relation-pipeline\/capacity\/audit\.mjs', path\]/u);
  assert(capacity.includes('inspectResult(slot, result);'));
  assert(capacity.includes("assert.equal(result.status === 0, slot === 'healthy'"));
  assert(capacity.includes("assert(Number.isInteger(result.status), 'Audit did not finish normally')"));
  assert.equal(jobs['pipeline-validation'].if,normalSchedule);
  assert.deepEqual(jobs['pipeline-validation'].needs,['select-targets']);
  assert(runLines('pipeline-validation').includes('node proofs/relation-pipeline/ci-parts.mjs validation'));
  // Phase timing is stdout diagnostics for the eight selected producers only.
  // Validation and the final authoritative evidence join keep their own gates.
  assert.equal(workflow.env?.ACTQL_PIPELINE_PHASE_TIMING,undefined);
  for(const [name,job] of Object.entries(jobs)) {
    assert.equal(job.env?.ACTQL_PIPELINE_PHASE_TIMING,producerJobs.includes(name)?'1':undefined);
    for(const step of job.steps??[]) assert.equal(step.env?.ACTQL_PIPELINE_PHASE_TIMING,undefined);
  }
});

test('workflow downloads exact producer IDs only after its success and identity guard', () => {
  const final = jobs['pipeline-evidence'];
  assert.deepEqual(final.needs, [...producerJobs,'pipeline-validation']);
  assert.match(final.if!, /always\(\)/u);
  for(const name of producerJobs) assert(final.if!.includes(`needs.${name}.result == 'skipped'`));
  assert.deepEqual(final.steps[0].env, { PIPELINE_NEEDS: '${{ toJSON(needs) }}' });
  assert(final.steps[0].run, 'Guard must run before all downloads');
  for (const name of producerJobs) {
    const producer = name.slice('pipeline-'.length), part = partNames[name];
    const job = jobs[name];
    const upload = job.steps.find(step => step.id === 'evidence');
    assert.equal(upload!.uses, 'actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02');
    assert.equal(upload!.with!.path, `.artifacts/pipeline-ci/${part}/evidence.tar`);
    assert.equal(upload!.with!.name, `relation-pipeline-${part}-` + '${{ github.run_id }}-${{ github.run_attempt }}-${{ github.sha }}');
    assert.equal(upload!.with!['if-no-files-found'], 'error');
    assert.deepEqual(job.outputs, {
      'artifact-id': '${{ steps.evidence.outputs.artifact-id }}',
      'artifact-digest': '${{ steps.evidence.outputs.artifact-digest }}',
      'archive-digest': '${{ steps.seal.outputs.archive-digest }}',
      'manifest-digest': '${{ steps.seal.outputs.manifest-digest }}',
    });
    const download = final.steps.find(step => step.with?.['artifact-ids'] === '${{ needs.pipeline-' + producer + '.outputs.artifact-id }}');
    assert(download, producer);
    assert.equal(download.uses, 'actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093');
    assert.deepEqual(download.with, { 'artifact-ids': '${{ needs.pipeline-' + producer + '.outputs.artifact-id }}',
      path: '${{ runner.temp }}/pipeline-ci/' + part, 'merge-multiple': true });
    assert.equal(download.if, undefined);
    assert.equal(download['continue-on-error'], undefined);
  }
  for (const name of [...producerJobs, 'pipeline-evidence']) {
    assert.equal(jobs[name].permissions, undefined);
    assert(!jobs[name].steps.some(step => /cache@/u.test(step.uses ?? '')), 'Producer evidence cannot be restored from a cache');
    const checkout = jobs[name].steps.find(step => step.uses?.startsWith('actions/checkout@'));
    assert.equal(checkout!.with!['persist-credentials'], false);
    assert.equal(checkout!.with!['fetch-depth'], 0);
  }
  assert.deepEqual(workflow.permissions, { contents: 'read' });
});

test('workflow compacts only a successful audited union and preserves complete failure diagnostics', () => {
  const final = jobs['pipeline-evidence'];
  const upload = final.steps.find(step => step.with?.name?.startsWith('relation-pipeline-evidence-'));
  const expected = [
    '.artifacts/relation-pipeline/capacity/all.json',
    '.artifacts/relation-pipeline/fixed-mutations.json',
    '.artifacts/relation-pipeline/mutations.json',
    '.artifacts/relation-pipeline/capacity/target-substitution/',
    '.artifacts/pipeline-ci/join.json',
    '.artifacts/pipeline-ci/action-original.json',
    '.artifacts/relation-pipeline-target-regression/run-*/*.json',
    '.artifacts/relation-pipeline-target-regression/run-*/*.log',
  ];
  const failure = final.steps.find(step => step.with?.name?.startsWith('relation-pipeline-evidence-incomplete-'));
  const paths = (step: WorkflowStep) => step.with!.path!.trim().split('\n');
  // Status functions belong in step conditions, not upload input expressions.
  assert.equal(upload!.if, '${{ success() }}');
  assert.equal(failure!.if, '${{ always() && !success() }}');
  const enabled = (step: WorkflowStep, successful: boolean) => Function('success', 'always',
    `return (${step.if!.slice(4, -3)});`)(() => successful, () => true);
  assert.deepEqual(paths(upload!), expected);
  assert.deepEqual(paths(failure!), [
    '.artifacts/relation-pipeline/', ...expected.slice(4),
  ]);
  assert(final.steps.indexOf(upload!) < final.steps.indexOf(failure!));
  assert(final.steps.indexOf(failure!) < final.steps.findIndex(step => step.id === 'pipeline-actions'));
  assert.equal(upload!.with!['include-hidden-files'], true);
  assert.equal(upload!.with!['if-no-files-found'], 'error');
  const commands = [
    'ci-parts.mjs join', 'mutation-action-archive.mjs seal', 'audit-target-regression.mjs',
    'capacity/audit-target-regression.mjs',
  ];
  for (const command of commands) {
    const step = final.steps.find(step => step.run === `node proofs/relation-pipeline/${command}`);
    assert(step && final.steps.indexOf(step) < final.steps.indexOf(upload!), command);
    assert.equal(step.if, undefined, command);
    assert.equal(step['continue-on-error'], undefined, command);
    for (const outcome of ['failure', 'cancelled', 'skipped']) {
      const outcomes = commands.map(value => value === command ? outcome : 'success');
      const successful = outcomes.every(value => value === 'success');
      assert.equal(enabled(upload!, successful), false, `${command}: ${outcome}`);
      assert.equal(enabled(failure!, successful), true, `${command}: ${outcome}`);
    }
  }
  // Cancellation or any other earlier failure must also retain the full root.
  assert.equal(enabled(upload!, true), true);
  assert.equal(enabled(failure!, true), false);
  assert.equal(enabled(upload!, false), false);
  assert.equal(enabled(failure!, false), true);
  assert.equal(failure!.with!['include-hidden-files'], true);
  assert.equal(failure!.with!['if-no-files-found'], 'error');
  for (const name of producerJobs) {
    const original = jobs[name].steps.find(step => step.id === 'evidence');
    assert.equal(original!.with!['retention-days'], upload!.with!['retention-days'], name);
    assert.equal(original!.with!.path, `.artifacts/pipeline-ci/${partNames[name]}/evidence.tar`);
  }
  assert(!paths(upload!).some(path => /\/binaries\/|\/sources\/|L-[CM][0-9]/u.test(path)));
  assert.equal(final.outputs!['artifact-id'], '${{ steps.pipeline-actions.outputs.artifact-id }}');
  assert.equal(final.outputs!['artifact-digest'], '${{ steps.pipeline-actions.outputs.artifact-digest }}');
});

test('workflow producer guard rejects unsuccessful, missing or ambiguous producer identities', () => {
  const script = jobs['pipeline-evidence'].steps[0].run!;
  const invoke = (needs: unknown) => shell(script, { PIPELINE_NEEDS: JSON.stringify(needs) });
  const healthy = invoke(successfulNeeds()); assert.equal(healthy.status, 0, healthy.stderr);
  for (const name of producerJobs) {
    for (const result of ['failure', 'cancelled', 'skipped', 'in_progress', undefined]) {
      const needs = successfulNeeds(); needs[name].result = result;
      assert.notEqual(invoke(needs).status, 0, `${name} ${result}`);
    }
    for (const id of ['', '0', '01', '-1', '1,2', '1\n2', '1.2', undefined]) {
      const needs = successfulNeeds(); needs[name].outputs['artifact-id'] = id;
      assert.notEqual(invoke(needs).status, 0, `${name} ${id}`);
    }
    for (const field of ['artifact-digest', 'archive-digest', 'manifest-digest']) {
      const needs = successfulNeeds(); delete needs[name].outputs[field];
      assert.notEqual(invoke(needs).status, 0, `${name} ${field}`);
    }
  }
  for(const result of ['failure','cancelled','skipped',undefined]) {
    const needs=successfulNeeds(); needs['pipeline-validation'].result=result; assert.notEqual(invoke(needs).status,0);
  }
  const repeated = successfulNeeds();
  repeated['pipeline-capacity'].outputs['artifact-id'] = repeated['pipeline-mutations'].outputs['artifact-id'];
  assert.notEqual(invoke(repeated).status, 0);
  const missing = successfulNeeds(); delete missing['pipeline-capacity'];
  assert.notEqual(invoke(missing).status, 0);
  assert.notEqual(invoke({ ...successfulNeeds(), unexpected: { result: 'success' } }).status, 0);
});

test('global check continues to require the final pipeline-evidence verdict', t => {
  const root = scratch(t);
  const eventPath = put(root, 'event.json', JSON.stringify({action: 'synchronize', pull_request: {draft: false}}));
  assert(jobs.check.needs.includes('pipeline-evidence'));
  assert(!producerJobs.some(name => jobs.check.needs.includes(name)), 'Final audited join remains the required check boundary');
  const script = jobs.check.steps.find(step => step.run?.includes('node scripts/ci-targets.mjs gate'))!.run!;
  const needs: Record<string, {result: string; outputs?: Record<string,string>}> = Object.fromEntries(jobs.check.needs.map(name => [name, { result: ['focused-tests', 'health-quick'].includes(name) ? 'skipped' : 'success' }]));
  const revision = 'b'.repeat(40);
  const selection = selectTargets(['.github/workflows/ci.yml']);
  assert.equal(selection.profile, 'full');
  assert.deepEqual(selection.targets, ['js', 'wasm', 'native']);
  assert.equal(selection.macos, true);
  needs['python-wheels'].outputs = {'linux-x64': revision, 'darwin-arm64': revision};
  const gateEnv = { GITHUB_EVENT_PATH: eventPath, GITHUB_SHA: revision, GITHUB_EVENT_NAME: 'pull_request', GITHUB_STEP_SUMMARY: '',
    CI_PLAN: '', RESULTS: '', CI_PLAN_PATH: join(root, 'plan.json'), RESULTS_PATH: join(root, 'results.json') };
  const invoke = (outcomes: unknown) => shell(script
    .replaceAll('${{ needs.select-targets.outputs.plan }}', JSON.stringify({ sourceRevision: revision, selection }))
    .replaceAll('${{ toJSON(needs) }}', JSON.stringify(outcomes)), gateEnv);
  for (const result of ['failure', 'cancelled', 'skipped']) {
    const child = invoke({ ...needs, 'pipeline-evidence': { result } });
    assert.notEqual(child.status, 0, result);
  }
  assert.equal(invoke(needs).status, 0);
});

