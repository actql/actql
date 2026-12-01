import { accessSync, constants, readFileSync, readdirSync, statSync, lstatSync, realpathSync, writeFileSync, unlinkSync, mkdirSync, existsSync, copyFileSync } from 'node:fs';
import { join, dirname, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import type { SpawnSyncReturns } from 'node:child_process';
import { spawnProofCommand } from '../bounded-session/native-command.mjs';
import { createHash } from 'node:crypto';
import type { BinaryLike } from 'node:crypto';
import type { Stats } from 'node:fs';
import { program, type Case, type Registry } from './engine.mjs';
// @ts-expect-error TS7016: The bounded Session evidence inventory is still authored in JavaScript.
import { artifacts } from '../bounded-session/evidence.mjs';
import { body, boundFixture, executionCommand, fixturePath, payload, inputVariable } from './fixture.mjs';
import type { ExecutionTarget, PipelineProgram } from './fixture.mjs';
import assert from 'node:assert/strict';
import { workspaceIdentity } from './workspaces.mjs';
import type { WorkspaceIdentity } from './workspaces.mjs';
import { invocationIdentity, receiptBasename } from './execution-names.mjs';

import type {expectedContracts} from './evidence.mjs';

type ToolchainPin = { version: string; moonc: string };
type ArtifactDigests = Record<string, string>;
export type RawPipelineObservation = {
  id: string;
  checked: boolean;
  registered: boolean;
  source: string;
  steps: string;
  stepCount: number;
  contracts: ReturnType<typeof expectedContracts>;
  orderOrigin: string;
  kind: 'complete' | 'failed';
  columns: string[];
  rows: unknown[][];
  schemaColumns: string[];
  wireRows: Record<string, unknown>[];
  work: number;
  correspondence: boolean;
  referenceWork?: number;
  cancelConfirmedChildren?: number;
  alreadyTerminalChildren?: number;
  stageValues?: {
    columns: string[];
    schemaColumns: string[];
    tableRows: unknown[][];
    wireRows: Record<string, unknown>[];
  }[];
};
type PipelineObservation = RawPipelineObservation & { tableRows: unknown[][]; faults: unknown[] };
export type ExecutionBoundary = {
  version: 'actql-pipeline-execution-boundary/0.1';
  workspace: string;
  root: string;
  role: WorkspaceIdentity['role'];
  sourceDigest: string;
  toolchainDigest: string;
  environmentDigest: string;
  fixtureDigest: string;
  target: ExecutionTarget;
  command: string[];
};
export type PipelineReceipt = {
  target: ExecutionTarget;
  correspondence: boolean;
  boundary: ExecutionBoundary;
  buildIdentity: string;
  compiler: string;
  sourceDigest: string;
  sourcePath: string;
  command: string[];
  exit: number;
  fixtureDigest: string;
  fixturePath: string;
  inputVariable: string;
  inputDigest: string;
  inputPath: string;
  logPath: string;
  logDigest: string;
  artifacts: ArtifactDigests;
  archives: Record<string, string>;
  cases: { testCase: Case; id: string; program: PipelineProgram; caseDigest: string; observation: PipelineObservation }[];
};
export type PipelineExecution = { path: string; digest: string; receipt: PipelineReceipt };
type Execute = (cases: readonly Case[], registry: Registry, target: ExecutionTarget,
  correspondence?: boolean, label?: string) => PipelineObservation[];
type Executor = Readonly<{ execute: Execute; close(): void }>;

export const root: string = fileURLToPath(new URL('../../', import.meta.url));
export const fixture: string = fixturePath;
export const digest = (value: BinaryLike): string => createHash('sha256').update(value).digest('hex');
const pin: ToolchainPin = JSON.parse(readFileSync(join(root, 'toolchain.json'), 'utf8'));
const home = process.env.MOON_HOME ?? join(root, '.toolchains', `moonbit-${pin.version}`);
export const environment: Readonly<NodeJS.ProcessEnv & { MOON_HOME: string; PATH: string }> =
  Object.freeze({ ...process.env, MOON_HOME: home, PATH: `${home}/bin:${process.env.PATH}` });
export const moon: string = join(home, 'bin/moon');
export const toolchain: ToolchainPin = pin;
const compiler = spawnSync(join(home, 'bin/moonc'), ['-v'], { env: environment, encoding: 'utf8' });
if (compiler.status !== 0 || compiler.stdout.trim() !== pin.moonc) throw new Error('Wrong MoonBit compiler');
let serial = 0;
const part = process.env.ACTQL_PIPELINE_PART ?? '';
// Namespace at production, before receipt/observation identities are formed.
// Aggregation never edits a receipt to resolve coincidental process IDs.
const invocation = invocationIdentity(part);
export const executions: PipelineExecution[] = [];
const phaseTimingEnabled = environment.ACTQL_PIPELINE_PHASE_TIMING === '1';
let phaseTimingSerial = 0;
function executionPhaseTiming(target: ExecutionTarget) {
  if (!phaseTimingEnabled) return undefined;
  try {
    const phases = Object.fromEntries(['workspaceBefore', 'toolsBefore', 'fixturePreparation',
      'priorArtifacts', 'inputEvidenceIO', 'spawnBuildRun', 'outputIO', 'toolsAfter',
      'observations', 'workspaceAfter', 'finalArtifacts', 'archive', 'receiptIO'].map(name => [name, 0]));
    const counts = { cases: 0, observations: 0, toolFiles: 0, toolBytes: 0,
      fixtureBytes: 0, inputBytes: 0, outputBytes: 0, priorArtifactChecks: 0,
      finalArtifactFiles: 0, archivedFiles: 0 };
    const sequence = phaseTimingSerial++;
    const clock = performance.now.bind(performance);
    const started = clock();
    let current: string | undefined, since = started;
    const settle = () => {
      const now = clock();
      if (current !== undefined) phases[current] += now - since;
      since = now;
      return now;
    };
    return {
      counts,
      phase(name: string) {
        try { settle(); current = name; }
        catch { /* A clock failure is not an execution failure. */ }
      },
      finish(returned: boolean) {
        // Diagnostic failure must never replace an original result or throw,
        // including a thrown undefined. This does not authorize any execution.
        try {
          const record = { version: 'actql-pipeline-execution-phase-timing/0.1',
            part: part || null, target, sequence, returned, lastPhase: current,
            milliseconds: phases, counts, totalMilliseconds: settle() - started };
          const bytes = JSON.stringify(record) + '\n';
          // Separate from scientific evidence inventories; no receipt changes,
          // input/tool paths, payloads, error text or per-file log records.
          try {
            const directory = join(root, '.artifacts/pipeline-execution-timing');
            mkdirSync(directory, { recursive: true });
            const state = lstatSync(directory);
            assert(state.isDirectory() && !state.isSymbolicLink());
            writeFileSync(join(directory, `${invocation}-${sequence}.json`), bytes, { flag: 'wx' });
          } catch { /* The same diagnostic is still available on stdout. */ }
          try { console.log(`ACTQL_PIPELINE_PHASE_TIMING:${bytes.trimEnd()}`); }
          catch { /* Reporting cannot change the original execution outcome. */ }
        } catch { /* Timing/encoding failures are diagnostic-only. */ }
      },
    };
  } catch { return undefined; }
}
// All contexts share only receipt storage and serial IDs, never source/build trees.
export function createExecutor(workspace: WorkspaceIdentity = workspaceIdentity(root, 'normal'),
  {targets = ['js', 'wasm', 'native'], jobs}: {targets?: readonly ExecutionTarget[]; jobs?: number} = {}): Executor {
  assert(Array.isArray(targets) && targets.length > 0 && new Set(targets).size === targets.length &&
    targets.every(target => ['js', 'wasm', 'native'].includes(target)), 'Invalid execution target scope');
  const allowedTargets = new Set(targets);
  executionCommand(targets[0], jobs);
  const workspaceRoot = workspace.root;
  const built = new Map<ExecutionTarget, { buildIdentity: string; artifacts: ArtifactDigests }>();
  let ownedFixture: string | null = null;
  let fixtureIdentity: Stats;
  let closed = false;
  const path = join(workspaceRoot, fixture);
  const resolveTool = (name: string) => {
    const candidates = isAbsolute(name) ? [name] : environment.PATH.split(':').map(directory => join(directory, name));
    const path = candidates.find(path => {
      try { accessSync(path, constants.X_OK); return statSync(path).isFile(); } catch { return false; }
    });
    assert(path, `Missing execution tool ${name}`);
    return realpathSync(path);
  };
  const toolIdentity = (counts?: { toolFiles: number; toolBytes: number }) => {
    const inputs = [...['moon', 'moonc', 'moonrun'].map(name => join(home, 'bin', name)),
      ...[...new Set(['node', ...(allowedTargets.has('native')
        ? ['cc', 'c++', 'ar', environment.CC ?? 'cc', environment.CXX ?? 'c++', environment.AR ?? 'ar'] : [])])].map(resolveTool)];
    const directoryAliases: [string, string][] = [], completed = new Set<string>();
    const files = (directory: string, ancestors = new Set<string>()): string[] => {
      const actual = realpathSync(directory);
      assert(!ancestors.has(actual), 'Cyclic Moon toolchain directory input');
      if (completed.has(actual)) return [];
      const next = new Set(ancestors).add(actual);
      const selected = readdirSync(directory, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
        .flatMap(entry => { const path = join(directory, entry.name);
          if (entry.isSymbolicLink()) {
            const target = statSync(path), canonical = realpathSync(path);
            assert(canonical.startsWith(realpathSync(home) + '/') &&
              (target.isFile() || target.isDirectory()), 'External or directory-linked Moon toolchain input');
            if (!target.isDirectory()) return [path];
            // Retain even empty aliases; deduplicate only completed directory
            // traversals, after their actual regular inputs have been selected.
            directoryAliases.push([path, canonical]);
            const members = files(path, next);
            assert.equal(realpathSync(path), canonical, 'Replaced Moon toolchain directory alias');
            assert(lstatSync(path).isSymbolicLink() && statSync(path).isDirectory(),
              'Replaced Moon toolchain directory alias');
            return members;
          }
          return entry.isDirectory() ? files(path, next) : entry.isFile() ? [path] : [];
        });
      completed.add(actual);
      return selected;
    };
    for (const directory of ['lib/core', 'lib/runtime', 'include']) inputs.push(...files(join(home, directory)));
    const identities = inputs.map(path => {
      const resolved = realpathSync(path), bytes = readFileSync(path);
      if (counts !== undefined) { counts.toolFiles++; counts.toolBytes += bytes.byteLength; }
      return [path, resolved, digest(bytes)];
    });
    return digest(JSON.stringify(directoryAliases.length ? {files: identities, directoryAliases} : identities));
  };
  const expectedTools = toolIdentity();
  const environmentDigest = digest(JSON.stringify(Object.entries(environment).sort(([a], [b]) => a.localeCompare(b))));
  const assertOwnedFixture = () => {
    assert(existsSync(path), 'Owned fixture was removed');
    const current = lstatSync(path);
    assert(current.isFile() && current.dev === fixtureIdentity.dev && current.ino === fixtureIdentity.ino,
      'Owned fixture was replaced');
    assert.equal(readFileSync(path, 'utf8'), ownedFixture, 'Owned fixture was changed');
  };
  // Physical identity and exact bytes belong to this executor, not a matching
  // file another owner placed at the same path. Close is terminal/idempotent.
  const close = () => {
    if (ownedFixture !== null) {
      assertOwnedFixture();
      unlinkSync(path);
      assert(!existsSync(path), 'Owned fixture cleanup failed');
      ownedFixture = null;
    }
    closed = true;
    process.removeListener('exit', close);
  };
  process.once('exit', close);
  function execute(cases: readonly Case[], registry: Registry, target: ExecutionTarget,
    correspondence = false, label = 'probe'): PipelineObservation[] {
    assert(!closed, 'Execution workspace is closed');
    if (!allowedTargets.has(target) || !cases.length) throw new Error('Bad execution request or target outside owner scope');
    const prefix = receiptBasename(invocation, serial, label, target);
    const command = executionCommand(target, jobs).slice(1);
    const timing = executionPhaseTiming(target);
    let returned = false;
    try {
      timing?.phase('workspaceBefore');
      const source = workspace.check();
      timing?.phase('toolsBefore');
      assert.equal(toolIdentity(timing?.counts), expectedTools, 'Execution toolchain changed');
      timing?.phase('fixturePreparation');
      const boundary: ExecutionBoundary = { version: 'actql-pipeline-execution-boundary/0.1', workspace: workspace.id,
        root: workspaceRoot, role: workspace.role, sourceDigest: source.digest,
        toolchainDigest: expectedTools, environmentDigest, fixtureDigest: digest(body), target, command: ['moon', ...command] };
      const buildIdentity = digest(JSON.stringify(boundary));
      const fixtureBody = boundFixture(boundary, {jobs});
      if (ownedFixture !== null) assertOwnedFixture();
      else {
        assert(!existsSync(path), 'Another pipeline batch owns the temporary fixture');
        writeFileSync(path, fixtureBody, { flag: 'wx' });
        fixtureIdentity = lstatSync(path);
        ownedFixture = fixtureBody;
      }
      if (ownedFixture !== fixtureBody) { writeFileSync(path, fixtureBody); ownedFixture = fixtureBody; }
      const prior = built.get(target);
      timing?.phase('priorArtifacts');
      if (prior?.buildIdentity === buildIdentity) {
        if (timing !== undefined) timing.counts.priorArtifactChecks++;
        assert.deepEqual(artifacts(workspaceRoot, target, 'query_integration'), prior.artifacts,
          'Previously built execution artifacts changed');
      }
      timing?.phase('inputEvidenceIO');
      const entries = cases.map((testCase, i) => ({ testCase, id: `${invocation}:${serial}:${i}:${testCase.id}`, program: program(testCase, registry) }));
      const inputs = payload(entries, correspondence);
      if (timing !== undefined) {
        timing.counts.cases = entries.length;
        timing.counts.fixtureBytes = Buffer.byteLength(fixtureBody);
        timing.counts.inputBytes = Buffer.byteLength(inputs);
      }
      const directory = join(root, '.artifacts/relation-pipeline');
      mkdirSync(directory, { recursive: true });
      const sourcePath = `.artifacts/relation-pipeline/sources/${source.digest}.json`;
      mkdirSync(join(directory, 'sources'), { recursive: true });
      if (!existsSync(join(root, sourcePath))) writeFileSync(join(root, sourcePath), JSON.stringify(source, null, 2) + '\n');
      serial++;
      writeFileSync(join(directory, `${prefix}.fixture.mbt`), fixtureBody);
      writeFileSync(join(directory, `${prefix}.inputs.json`), inputs);
      timing?.phase('spawnBuildRun');
      const result: SpawnSyncReturns<string> = spawnProofCommand(moon, command, target, { cwd: workspaceRoot,
        env: { ...environment, [inputVariable]: inputs }, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
      timing?.phase('outputIO');
      const output = `${result.stdout ?? ''}${result.stderr ?? ''}`;
      if (timing !== undefined) timing.counts.outputBytes = Buffer.byteLength(output);
      writeFileSync(join(directory, `${prefix}.log`), output);
      if (result.error || result.status !== 0) {
        process.stderr.write(output);
        throw result.error ?? new Error(`Generated observation execution failed: ${prefix}`);
      }
      timing?.phase('toolsAfter');
      assert.equal(toolIdentity(timing?.counts), expectedTools, 'Execution toolchain changed');
      timing?.phase('observations');
      assertOwnedFixture();
      const markers = output.split('\n').filter(line => line.startsWith('ACTQL_PIPELINE_BUILD:'));
      assert.deepEqual(markers, [`ACTQL_PIPELINE_BUILD:${buildIdentity}`], 'Executed binary/source/workspace identity mismatch');
      assert.match(output, /Total tests: 1, passed: 1, failed: 0/, 'Observation fixture did not pass exactly once');
      const observations: PipelineObservation[] = [];
      let currentId: string | undefined;
      let faults: unknown[] = [];
      for (const line of output.split('\n')) {
        if (line.startsWith('ACTQL_PIPELINE_CASE:')) { currentId = JSON.parse(line.slice('ACTQL_PIPELINE_CASE:'.length)); faults = []; }
        if (line.startsWith('ACTQL_PIPELINE_FAULT:')) faults.push(JSON.parse(line.slice('ACTQL_PIPELINE_FAULT:'.length)));
        if (line.startsWith('ACTQL_PIPELINE:')) {
          const value: RawPipelineObservation = JSON.parse(line.slice('ACTQL_PIPELINE:'.length));
          if (value.id !== currentId) throw new Error('Unbound execution event');
          observations.push({ ...value, tableRows: value.rows,
            rows: value.wireRows.map(row => value.columns.map(field => row[field])), faults });
        }
      }
      if (observations.length !== entries.length) throw new Error(`Missing actual observations ${observations.length}/${entries.length}: ${prefix}`);
      observations.forEach((observation, i) => {
        if (observation.id !== entries[i].id || !observation.checked || !observation.registered) throw new Error('Execution identity mismatch');
      });
      if (timing !== undefined) timing.counts.observations = observations.length;
      timing?.phase('workspaceAfter');
      if (workspace.check().digest !== source.digest) throw new Error('Source changed during generated execution');
      timing?.phase('finalArtifacts');
      const actualArtifacts: ArtifactDigests = artifacts(workspaceRoot, target, 'query_integration');
      if (prior?.buildIdentity === buildIdentity) assert.deepEqual(actualArtifacts, prior.artifacts, 'Unchanged-source execution artifacts changed');
      built.set(target, { buildIdentity, artifacts: actualArtifacts });
      if (timing !== undefined) timing.counts.finalArtifactFiles = Object.keys(actualArtifacts).length;
      timing?.phase('archive');
      const archives: Record<string, string> = {};
      if (label === 'normal') {
        mkdirSync(join(directory, 'final-artifacts', target), { recursive: true });
        for (const [path, expected] of Object.entries(actualArtifacts)) {
          const suffix = path.slice(`_build/${target}/debug/test/query_integration/`.length);
          const archive = `.artifacts/relation-pipeline/final-artifacts/${target}/${suffix}`;
          mkdirSync(dirname(join(root, archive)), { recursive: true });
          copyFileSync(join(workspaceRoot, path), join(root, archive));
          if (digest(readFileSync(join(root, archive))) !== expected) throw new Error('Archive differs from executed artifact');
          archives[path] = archive;
          if (timing !== undefined) timing.counts.archivedFiles++;
        }
      }
      timing?.phase('receiptIO');
      const receipt: PipelineReceipt = { target, correspondence, boundary, buildIdentity, compiler: compiler.stdout.trim(), sourceDigest: source.digest, sourcePath,
        command: ['moon', ...command], exit: result.status, fixtureDigest: digest(fixtureBody),
        fixturePath: `.artifacts/relation-pipeline/${prefix}.fixture.mbt`,
        inputVariable, inputDigest: digest(inputs), inputPath: `.artifacts/relation-pipeline/${prefix}.inputs.json`,
        logPath: `.artifacts/relation-pipeline/${prefix}.log`,
        logDigest: digest(output), artifacts: actualArtifacts, archives,
        cases: entries.map((e, i) => ({ ...e, caseDigest: digest(JSON.stringify(e.testCase)), observation: observations[i] })) };
      writeFileSync(join(directory, `${prefix}.json`), JSON.stringify(receipt) + '\n');
      executions.push({ path: `.artifacts/relation-pipeline/${prefix}.json`, digest: digest(JSON.stringify(receipt)), receipt });
      const recorded: PipelineReceipt = JSON.parse(readFileSync(join(directory, `${prefix}.json`), 'utf8'));
      const values = recorded.cases.map(e => e.observation);
      returned = true;
      return values;
    } finally { timing?.finish(returned); }
  }

  return Object.freeze({ execute, close });
}
// The default owner retains all targets, but an unused default export must not
// discover Native tools before an explicitly scoped owner can be constructed.
let normal: Executor | undefined, normalClosed = false;
export const execute: Execute = (...arguments_) => {
  assert(!normalClosed, 'Execution workspace is closed');
  return (normal ??= createExecutor()).execute(...arguments_);
};
export const closeExecutor = (): void => { normalClosed = true; normal?.close(); };
