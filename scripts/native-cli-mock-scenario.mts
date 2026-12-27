import {nativeMockAcceptanceObservations, projectInitialAdoptionArguments} from '../packages/native-cli/lib/project-scaffold.mjs';
import {mixedDeleteUpdateMockProject, sameResourceMixedMockProject,
  threeWriteMockProject} from '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs';
import {fileCreateMockProject} from '../adapters/connectors/salesforce/test/mock-file-create.fixture.mjs';
import {orderedFileMockProjects} from '../adapters/host-node/fixtures/mock-ordered-file.fixture.mjs';
import {signedMixedDealReviewFiles} from './fixtures/deal-review-two-models.mjs';
import {checkMixedApplyOutcome, mockProjectWorkflowChecks} from '../adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs';
import {readWholeResults} from '../adapters/host-node/fixtures/work-observation.fixture.mjs';
import {nativeModelLeadingDeleteFiles} from './native-project-configuration-fixture.mjs';
import {checkStoredResultRetentionVariants} from './fixtures/saved-result-retention-variants.mjs';
// Public README/Quickstart commands only. The installed runner supplies a new
// exited process for every invocation. Unit doubles validate these assertions,
// not Native execution, signatures, custody or an installed package.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {fstatSync} from 'node:fs';
import {lstat, mkdir, open, readFile, stat, unlink, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

type CaptureOptions = {cwd: string; env?: NodeJS.ProcessEnv; stderrPath: string;
  timeout?: number; maxBuffer?: number; killSignal?: NodeJS.Signals};
type ChildOutcome = {code: number | null; signal: NodeJS.Signals | null; pid?: number};
type CommandFailure = NodeJS.ErrnoException & {groupStopError?: string};
type LauncherTiming = {units: 'nanoseconds'; preparation: number; child: number; total: number};
type LauncherTimings = 'optional' | 'required';
type MockWorkOptions = {minimumWrites?: number; modelRows?: number; modelUnitRows?: readonly number[]; writeOrdinals?: readonly number[]};
type Work = ReturnType<typeof requireNativeMockWork>;
type CommandRecord = {stdout: string; stderr: string; signal: string | null; code: string | number | null;
  launcherTiming?: LauncherTiming; acceptance?: Work};
type ObservedCommand = CommandRecord & {args: readonly string[]; cwd: string; workflowPhase: string};
type ScenarioOptions<Command extends CommandRecord> = {root: string; template: keyof typeof expectedChanges;
  run: (args: readonly string[], cwd: string) => Command | Promise<Command>;
  launcherTimings?: LauncherTimings;
  observeWaiting?: (project: string, runId: string) => Promise<void>};
// Parsed fixture and receipt views are interpreted by the existing assertions.
type Checkpoint = {checkpoint_id: string; checkpoint_cid: string};
type RunState = {version: string; status: string; run_id: string; checkpoint: Checkpoint;
  result_availability?: Readonly<Record<string, unknown>>};
type SourceRow = {id: string; [field: string]: unknown};
type TargetData = {salesforce: Record<string, {rows: SourceRow[]}>};
type PreviewRow = {state: string; value: Record<string, unknown>};
type ResultRow = SourceRow & {review: {outcome: string; value: unknown}; risk: {outcome: string; value: unknown}};
type ObservationGroup = Pick<ReturnType<typeof nativeProjectAcceptanceObservations>[number], 'events'>;
type EffectWrite = {ordinal: number; key: string; dispatch: string; fileReceipt: string; rowReceipt: string};

export const mockTemplates = Object.freeze(['deal-review-mock', 'churn-risk-mock'] as const);

const projectProfileDiagnosticPrefix = 'ACTQL_PROFILE ';

// Human profile reports share stderr with the original work observations.
// Validate those reports separately before checking the complete work stream.
export function nativeProjectAcceptanceObservations(stderr: string) {
  if (!stderr.includes(projectProfileDiagnosticPrefix)) return nativeMockAcceptanceObservations(stderr);
  assert(Buffer.byteLength(stderr) <= 65536, 'Oversized Native diagnostic stream');
  assert(stderr.endsWith('\n'), 'Truncated Native diagnostic row');
  const work = stderr.split('\n').filter(line => {
    if (!line.startsWith(projectProfileDiagnosticPrefix)) return true;
    assert(line.length <= 2048, 'Oversized project profile diagnostic');
    const body = line.slice(projectProfileDiagnosticPrefix.length);
    const fields = JSON.parse(body) as Record<string, unknown>;
    assert(fields && typeof fields === 'object' && !Array.isArray(fields) && JSON.stringify(fields) === body,
      'Invalid project profile diagnostic');
    const {profile, mode, connection, connector} = fields;
    const named = (value: unknown) => typeof value === 'string' && value.length > 0;
    assert.deepEqual(Object.keys(fields).sort(), [
      'mode', 'profile', ...(connection === undefined ? [] : ['connection']),
      ...(connector === undefined ? [] : ['connector']),
    ].sort(), 'Unexpected project profile field');
    assert(profile === null ? mode === 'LOCAL' && named(connection) : named(profile), 'Invalid project profile');
    assert(connection === undefined || named(connection), 'Invalid project profile connection');
    assert(mode === 'MOCK'
      ? profile === 'mock' && (connection === undefined ? connector === undefined : named(connector))
      : mode === 'LOCAL' && connector === undefined, 'Invalid project profile mode');
    return false;
  });
  return nativeMockAcceptanceObservations(work.join('\n'));
}

export const expectedChanges = Object.freeze({
  'deal-review-mock': {
    resource: 'Opportunity', model: 'review' as const, answers: [
      {changed: true, stage: 'Negotiation', next_step: 'Send revised pricing by Friday'},
      {changed: true, stage: 'Closed Lost', next_step: 'Revisit next fiscal year'},
    ],
    rows: [
      {id: '006Acme', StageName: 'Negotiation', NextStep: 'Send revised pricing by Friday'},
      {id: '006Globex', StageName: 'Closed Lost', NextStep: 'Revisit next fiscal year'},
    ],
  },
  'churn-risk-mock': {
    resource: 'Account', model: 'risk' as const, answers: [
      {level: 'high', reason: 'falling usage and a competitor evaluation'},
      {level: 'high', reason: 'support tickets about pricing'},
    ],
    rows: [
      {id: '001Acme', Churn_Risk__c: 'high', Risk_Reason__c: 'falling usage and a competitor evaluation'},
      {id: '001Globex', Churn_Risk__c: 'high', Risk_Reason__c: 'support tickets about pricing'},
    ],
  },
});

// The caller's existing scratch owner retains this exclusive diagnostic file.
// Native deliberately drops observations on pipe backpressure. A regular sink
// preserves its unchanged best-effort writer while the parent registry stays
// asynchronous. Read the original bytes only after the command has closed.
export async function captureNativeMockCommand(command: string, args: readonly string[], {
  cwd, env, stderrPath, timeout = 120_000, maxBuffer = 8 * 1024 * 1024,
  killSignal = 'SIGKILL',
}: CaptureOptions) {
  assert(Number.isSafeInteger(timeout) && timeout > 0);
  assert(Number.isSafeInteger(maxBuffer) && maxBuffer > 0);
  const sink = await open(stderrPath, 'wx+', 0o600);
  try {
    const stdout: Buffer[] = [];
    let stdoutBytes = 0, failure: CommandFailure | undefined, killed = false;
    const outcome = await new Promise<ChildOutcome>(resolve => {
      // Same owned-group pattern as the existing Resident watchdog: only this
      // fresh command and its inherited Native descendants receive a signal.
      const child = spawn(command, args, {cwd, env, detached:true, stdio: ['ignore', 'pipe', sink.fd]});
      let stopping = false;
      const stop = (error: CommandFailure) => {
        failure ??= error;
        if (stopping) return;
        stopping = true;
        if (Number.isInteger(child.pid) && child.pid! > 0) {
          try {process.kill(-child.pid!, killSignal); killed = true;}
          catch (issue) {if ((issue as NodeJS.ErrnoException).code !== 'ESRCH') failure.groupStopError = (issue as NodeJS.ErrnoException).code ?? (issue as Error).message;}
        }
      };
      const timer = setTimeout(() => stop(Object.assign(new Error('Native command timed out'),
        {code: 'ETIMEDOUT'})), timeout);
      // Keep the original live output ceiling, not just the final read bound.
      // This is the existing owned-process inspection cadence, not a new
      // product timeout, allocation tariff or Native diagnostic wait.
      const monitor = setInterval(() => {
        try {
          if (fstatSync(sink.fd).size > maxBuffer)
            stop(Object.assign(new Error('stderr maxBuffer exceeded'),
              {code:'ERR_CHILD_PROCESS_STDIO_MAXBUFFER'}));
        } catch (error) {stop(error as CommandFailure);}
      }, 25);
      const onTerm = () => stop(Object.assign(new Error('Native command observer interrupted'), {code:'ECANCELED'}));
      process.once('SIGTERM', onTerm); process.once('SIGINT', onTerm);
      child.stdout!.on('data', chunk => {
        const remaining = maxBuffer - stdoutBytes;
        if (remaining > 0) stdout.push(chunk.subarray(0, remaining));
        stdoutBytes += chunk.length;
        if (stdoutBytes > maxBuffer) stop(Object.assign(new Error('stdout maxBuffer exceeded'),
          {code: 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER'}));
      });
      child.stdout!.once('error', stop);
      child.once('error', error => {failure ??= error;});
      child.once('close', (code, signal) => {
        clearTimeout(timer); clearInterval(monitor);
        process.removeListener('SIGTERM', onTerm); process.removeListener('SIGINT', onTerm);
        resolve({code, signal, pid: child.pid});
      });
    });
    const size = (await sink.stat()).size;
    const body = Buffer.alloc(Math.min(size, maxBuffer));
    let offset = 0;
    while (offset < body.length) {
      const {bytesRead} = await sink.read(body, offset, body.length - offset, offset);
      if (bytesRead === 0) break;
      offset += bytesRead;
    }
    if (size > maxBuffer) failure ??= Object.assign(new Error('stderr maxBuffer exceeded'),
      {code: 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER'});
    if (offset !== body.length || (await sink.stat()).size !== size)
      failure ??= Object.assign(new Error('Native diagnostic file changed after child close'),
        {code: 'ERR_NATIVE_MOCK_STDERR'});
    const result = {pid: outcome.pid, stdout: Buffer.concat(stdout).toString('utf8'),
      stderr: body.subarray(0, offset).toString('utf8')};
    if (failure || outcome.code !== 0 || outcome.signal !== null) {
      throw Object.assign(failure ?? new Error('Native command failed'), result,
        {code: failure?.code ?? outcome.code, exitCode: outcome.code, signal: outcome.signal, killed});
    }
    return result;
  } finally {await sink.close();}
}

async function targetSnapshot(file: string) {
  const bytes = await readFile(file);
  const info = await stat(file, {bigint: true});
  // atime is deliberately excluded: a metadata/Result read may inspect DATA,
  // but must not rewrite it, even with identical bytes or a replacement inode.
  return {sha256: createHash('sha256').update(bytes).digest('hex'),
    bytes: bytes.toString('utf8'), device: String(info.dev), inode: String(info.ino),
    size: String(info.size), mtimeNs: String(info.mtimeNs), ctimeNs: String(info.ctimeNs)};
}

function runState(record: CommandRecord, expectedStatus: string, runId?: string) {
  const value = JSON.parse(record.stdout) as RunState;
  assert.equal(value.version, 'actql-run-state/0.1', 'A command receipt is not a Run state');
  assert.equal(value.status, expectedStatus);
  assert.doesNotMatch(record.stdout,
    /"(?:preview|effect_preview|review_projection|displayed_rows|before|after)"\s*:/u,
    'JSON Run state must not embed restricted Preview contents');
  assert.equal(typeof value.run_id, 'string');
  assert(value.run_id.length > 0, 'The original Run identity must be present');
  if (runId !== undefined) assert.equal(value.run_id, runId, 'Recovery must retain the original Run');
  return value;
}

function checkpointId(state: RunState) {
  assert.equal(typeof state.checkpoint?.checkpoint_id, 'string');
  assert(state.checkpoint.checkpoint_id.length > 0);
  assert.equal(typeof state.checkpoint.checkpoint_cid, 'string');
  assert.match(state.checkpoint.checkpoint_cid, /^sha256:[0-9a-f]{64}$/u);
  return state.checkpoint.checkpoint_id;
}

// One read-only presentation of the SAME saved Checkpoint. The independent
// template rows supply the expected changes, never parsed product output.
function waitingHuman(record: CommandRecord, original: RunState, before: Awaited<ReturnType<typeof targetSnapshot>>,
  change: Readonly<{resource: string; rows: readonly SourceRow[]}>, {completeBefore = false}: {completeBefore?: boolean} = {}) {
  const lines = record.stdout.trimEnd().split('\n');
  for (const [prefix, expected] of [
    ['Run: ', `Run: ${JSON.stringify(original.run_id)}`],
    ['State: ', 'State: "waiting_checkpoint"'],
    ['Checkpoint: ', `Checkpoint: ${JSON.stringify(original.checkpoint.checkpoint_id)}`],
    ['  Original CID: ', `  Original CID: ${JSON.stringify(original.checkpoint.checkpoint_cid)}`],
    ['Stored Effect Preview', 'Stored Effect Preview (read-only; not approval):'],
    ['  Effect: ', `  Effect: "update"  Target: ${JSON.stringify('connector://salesforce/' + change.resource)}`],
    ['  Items: ', `  Items: ${change.rows.length}`],
    ['  Preview strength: ', '  Preview strength: "full_diff"'],
    ['  Changes:', '  Changes:'],
  ]) assert.deepEqual(lines.filter(line => line.startsWith(prefix)), [expected],
    `Human waiting Preview must retain original ${prefix}`);
  const values = <T,>(prefix: string): T[] => lines.filter(line => line.startsWith(prefix))
    .map(line => JSON.parse(line.slice(prefix.length)) as T);
  const identities = values<string>('    Row: '), previous = values<PreviewRow>('      Before: '), next = values<PreviewRow>('      After: ');
  assert.deepEqual([...identities].sort(), change.rows.map(row => row.id).sort(),
    'Human Preview must display the exact original target rows');
  assert.equal(previous.length, change.rows.length, 'Human Preview must retain every before row');
  assert.equal(next.length, change.rows.length, 'Human Preview must retain every after row');
  const originals = (JSON.parse(before.bytes) as TargetData).salesforce[change.resource].rows;
  for (const [index, id] of identities.entries()) {
    const expected = change.rows.find(row => row.id === id)!;
    const source = originals.find(row => row.id === id)!;
    const fields = Object.fromEntries(Object.entries(expected).filter(([name]) => name !== 'id'));
    assert.equal(previous[index].state, 'present', 'Human Preview must retain observed before evidence');
    assert.equal(next[index].state, 'present', 'Human Preview must retain the original intended change');
    if (completeBefore) assert.deepEqual(previous[index].value, source);
    for (const field of Object.keys(fields)) assert.deepEqual(previous[index].value[field], source[field],
      `Human Preview must retain original before ${field}`);
    assert.deepEqual(next[index].value, fields, 'Human Preview must retain the exact intended after fields');
  }
  return {runId: original.run_id, checkpointId: original.checkpoint.checkpoint_id,
    checkpointCid: original.checkpoint.checkpoint_cid, rows: identities.length};
}


export function requireNativeMockWork(args: readonly string[], groups: readonly ObservationGroup[], rows: number, {
  minimumWrites = rows, modelRows = rows, modelUnitRows = [modelRows], writeOrdinals,
}: MockWorkOptions = {}) {
  assert(Number.isSafeInteger(minimumWrites) && minimumWrites >= 0 && minimumWrites <= rows);
  assert(Number.isSafeInteger(modelRows) && modelRows >= 0);
  if (writeOrdinals !== undefined) assert(Array.isArray(writeOrdinals) &&
    minimumWrites === rows && writeOrdinals.length === rows &&
    writeOrdinals.every(value => Number.isSafeInteger(value) && value >= 0 && value < rows),
  'A multi-member observation requires every expected member-local row ordinal');
  const model: string[] = [], modelSlots: number[] = [], writes: EffectWrite[] = [];
  for (const group of groups) {
    const events = group.events;
    if (args[0] === 'run') {
      for (let index = 0; index < events.length; index += 3) {
        const chain = events.slice(index, index + 3);
        assert.deepEqual(chain.map(event => event.tag), [0, 1, 2], 'Model entry must return without retry/failure');
        assert(chain.every(event => event.ordinal === chain[0].ordinal && event.identity === chain[0].identity), 'Changed original Model attempt');
        model.push(chain[0].identity); modelSlots.push(chain[0].ordinal);
      }
    } else if (args[0] === 'approve') {
      for (let index = 0; index < events.length; index += 7) {
        const chain = events.slice(index, index + 7);
        assert.deepEqual(chain.map(event => event.tag), [5, 6, 7, 8, 9, 10, 11], 'Effect replacement must retain attempt, rename, final ACK and receipts');
        assert.equal(chain[0].identity, chain[3].identity, 'Changed original Effect dispatch key');
        assert(chain.filter(event => event.tag !== 6 && event.tag !== 7).every(event => event.ordinal === chain[0].ordinal), 'Changed original Effect row');
        writes.push({ordinal: chain[0].ordinal, key: chain[0].identity, dispatch: chain[4].identity, fileReceipt: chain[5].identity, rowReceipt: chain[6].identity});
      }
    } else assert.equal(events.length, 0, 'Status/Result/initialization replayed Model or Effect work');
  }
  assert.equal(model.length, args[0] === 'run' ? modelRows : 0, 'Actual Model start count differs');
  assert.equal(new Set(model).size, model.length, 'Repeated original Model attempt');
  assert(modelUnitRows.every(count => Number.isSafeInteger(count) && count >= 0));
  assert.equal(modelUnitRows.reduce((total, count) => total + count, 0), modelRows);
  if (args[0] === 'run') {
    // Slot ordinals restart at each dependent Unit. Each Unit has to settle
    // before its successor, with distinct physical attempts across the Run.
    let start = 0;
    for (const count of modelUnitRows) {
      assert.deepEqual(modelSlots.slice(start, start + count).sort((a,b)=>a-b),
        Array.from({length: count}, (_, index) => index), 'Changed original Model slots');
      start += count;
    }
  }
  if (args[0] === 'approve') {
    assert(writes.length >= minimumWrites && writes.length <= rows, 'Actual target replacement count differs');
    assert(writes.every(row => Number.isSafeInteger(row.ordinal) && row.ordinal >= 0 && row.ordinal < rows));
    if (writeOrdinals === undefined) {
      assert.equal(new Set(writes.map(row => row.ordinal)).size, writes.length, 'Repeated original Effect ordinal');
      if (minimumWrites === rows)
        assert.deepEqual(writes.map(row=>row.ordinal).sort((a,b)=>a-b), Array.from({length:rows},(_,index)=>index), 'Changed original Effect ordinals');
    } else {
      assert.deepEqual(writes.map(row => row.ordinal), writeOrdinals, 'Changed original Effect member row ordinals');
      assert.equal(new Set(writes.map(row => row.dispatch)).size, writes.length, 'Repeated original Effect dispatch');
    }
  } else assert.equal(writes.length, 0, 'Unexpected target replacement');
  for (const field of ['key', 'fileReceipt', 'rowReceipt'] as const) assert.equal(new Set(writes.map(row => row[field])).size, writes.length, 'Repeated Effect operation/receipt');
  return {modelAttempts: model, writes};
}

// The Node launcher's PID-less timing envelope is outside the Native stream.
// Remove only its one canonical final line; never filter Native diagnostics.
export function nativeLauncherEnvelope(stderr: string, mode: LauncherTimings) {
  assert.equal(typeof stderr, 'string', 'Launcher diagnostic stream unavailable');
  const prefix = 'ACTQL_NATIVE_LAUNCHER_TIMINGS ';
  const start = stderr.indexOf(prefix);
  if (start < 0) {
    assert(mode === 'optional', 'Required Node launcher timing trailer missing');
    return {native: stderr};
  }
  assert(start > 0 && stderr[start - 1] === '\n' && stderr.indexOf('\n', start) === stderr.length - 1,
    'Node launcher timing trailer must occur exactly once at the end');
  const body = stderr.slice(start + prefix.length, -1);
  assert(body.length <= 256, 'Oversized Node launcher timing trailer');
  let timing: LauncherTiming;
  try { timing = JSON.parse(body); } catch { assert.fail('Malformed Node launcher timing trailer'); }
  assert(timing && !Array.isArray(timing) && typeof timing === 'object' &&
    Object.keys(timing).join(',') === 'units,preparation,child,total' && JSON.stringify(timing) === body,
    'Noncanonical Node launcher timing trailer fields');
  assert(timing.units === 'nanoseconds', 'Invalid Node launcher timing units');
  assert((['preparation','child','total'] as const).every(key => Number.isSafeInteger(timing[key]) && timing[key] >= 0 && !Object.is(timing[key], -0)),
    'Invalid Node launcher timing quantity');
  assert(timing.preparation <= Number.MAX_SAFE_INTEGER - timing.child && timing.preparation + timing.child === timing.total,
    'Inconsistent Node launcher timing total');
  return {native: stderr.slice(0, start), timing};
}

function assertNativeFirstHostClose(stderr: string) {
  const prefix = 'ACTQL_NATIVE_PHASE ';
  const phases = stderr.split('\n').filter(line => line.startsWith(prefix))
    .map(line => JSON.parse(line.slice(prefix.length)) as {
      tag: number; name: string; begins: number; ends: number; active: number; unmatched_end: number;
    });
  const close = phases.filter(phase => phase.tag === 5);
  assert.deepEqual(close.map(({name, begins, ends, active, unmatched_end}) =>
    [name, begins, ends, active, unmatched_end]), [['close', 1, 1, 0, 0]],
  'Native Shared File command must return from its first Host close');
}

export function nativeFirstClosePid(stderr: string) {
  const {native} = nativeLauncherEnvelope(stderr, 'required');
  const prefix = 'ACTQL_NATIVE_TIMINGS ';
  const lines = native.split('\n');
  const metadata = lines.filter(line => line.startsWith(prefix));
  assert(metadata.length === 1 && metadata[0] === lines[0] && metadata[0] !== undefined,
    'Expected one original Native process for first close');
  const {pid, origin, overflow, initializing_drops, invalid_tags, invalid_amounts, clock_failures, stack_overflows} =
    JSON.parse(metadata[0].slice(prefix.length)) as Record<string, unknown>;
  assert(typeof pid === 'number' && Number.isSafeInteger(pid) && pid > 0 && origin === 'first_hook',
    'Missing original Native process identity');
  assert(overflow === false && [initializing_drops, invalid_tags, invalid_amounts, clock_failures,
    stack_overflows].every(count => count === 0), 'Incomplete original Native close observation');
  assertNativeFirstHostClose(native);
  return pid;
}

function nativeMockScenarioCommands<Command extends CommandRecord>({project, run, launcherTimings, rows, work, requireFirstClose = false}:
  Readonly<{project: string; run: ScenarioOptions<Command>['run']; launcherTimings: LauncherTimings; rows: number;
    work?: MockWorkOptions; requireFirstClose?: boolean}>) {
  assert(['optional','required'].includes(launcherTimings), 'Invalid launcher observation contract');
  assert.equal(typeof run, 'function');
  const commands: (ObservedCommand & Command)[] = [];
  const processIds = requireFirstClose ? new Set<number>() : undefined;
  async function invoke(workflowPhase: string, args: readonly string[], cwd = project,
    resultRefusal?: string) {
    const record = await run(args, cwd);
    commands.push({args, cwd, ...record, workflowPhase});
    assert.equal(record.signal, null, `${args[0]} terminated by signal`);
    assert.equal(record.code, resultRefusal === undefined ? 0 : 1,
      `${args.join(' ')} returned an unexpected status: ${record.stderr}`);
    const envelope = nativeLauncherEnvelope(record.stderr, launcherTimings);
    let observed = envelope.native;
    if (resultRefusal !== undefined) {
      assert.equal(record.stdout, '', 'Rejected Run must not disclose Result rows');
      const primary = `actql-native-client: ${resultRefusal}\n`;
      assert(observed.startsWith(primary), 'Rejected Run must refuse the original named Result');
      observed = observed.slice(primary.length);
    }
    const observations = nativeProjectAcceptanceObservations(observed);
    if (envelope.timing) { record.launcherTiming = envelope.timing; commands.at(-1)!.launcherTiming = envelope.timing; }
    assert.equal(observations.length, args[0] === 'init' ? 2 : 1, 'Native child observations missing or duplicated');
    if (processIds !== undefined) {
      assertNativeFirstHostClose(observed);
      const [{pid}] = observations;
      assert(!processIds.has(pid), 'Native Shared File commands require separate Native processes');
      processIds.add(pid);
    }
    record.acceptance = requireNativeMockWork(args, observations, rows, work);
    commands.at(-1)!.acceptance = record.acceptance;
    return record;
  }
  return {commands, invoke};
}

export async function observeDefaultNativeMockProject<Command extends CommandRecord>(
  root: string, run: ScenarioOptions<Command>['run'],
) {
  const project = join(root, 'default-mock');
  const initialized = await run(['init', project], root);
  assert.equal(initialized.code, 0, initialized.stderr);
  assert.equal(initialized.signal, null);
  const config = JSON.parse(await readFile(join(project, 'actql.config.json'), 'utf8'));
  assert.equal(config.profile, 'mock');
  assert.deepEqual(config.profiles.dev, {});
  assert.deepEqual(config.profiles.prod, {});
  const result = await run(['sql', 'SELECT 1 AS id', '--format', 'jsonl'], project);
  assert.equal(result.code, 0, result.stderr);
  assert.equal(result.signal, null);
  assert.deepEqual(JSON.parse(result.stdout), {id: 1});
  const profiles = (stderr: string) => stderr.split('\n').filter(line => line.startsWith(projectProfileDiagnosticPrefix))
    .map(line => JSON.parse(line.slice(projectProfileDiagnosticPrefix.length)));
  assert.deepEqual(profiles(result.stderr), [{profile: 'mock', mode: 'MOCK'}]);

  const named = join(root, 'named-mock-connections');
  const scaffold = await run(['init', '--template', 'deal-review-mock', named], root);
  assert.equal(scaffold.code, 0, scaffold.stderr);
  assert.equal(scaffold.signal, null);
  const seed = join(named, 'mock', 'data.json'), before = await readFile(seed);
  const check = await run(['check', 'deal-review.aql'], named);
  assert.equal(check.code, 0, check.stderr);
  assert.equal(check.signal, null);
  assert.deepEqual(profiles(check.stderr), [
    {profile: 'mock', mode: 'MOCK'},
    {profile: 'mock', mode: 'MOCK', connection: 'salesforce', connector: 'salesforce'},
    {profile: 'mock', mode: 'MOCK', connection: 'drive', connector: 'drive'},
  ]);
  assert.deepEqual(await readFile(seed), before, 'Checking a named profile must not write records');
  return {configuration: config, stdout: result.stdout, connections: profiles(check.stderr)};
}

export async function runNativeCliMockScenario<Command extends CommandRecord>(
  {root, template, run, launcherTimings = 'optional', observeWaiting}: ScenarioOptions<Command>,
) {
  assert(mockTemplates.includes(template), 'Unknown Native mock acceptance template');
  const project = join(root, template), file = join(project, 'mock/data.json');
  const {commands, invoke} = nativeMockScenarioCommands({project, run, launcherTimings,
    rows: expectedChanges[template].rows.length});
  await invoke('scaffold', ['init', '--template', template, project], root);
  const before = await targetSnapshot(file);
  const original = runState(await invoke('prepare', ['run', `${template.slice(0, -5)}.aql`,
    '--stop-before', 'commit', '--json']), 'waiting_checkpoint');
  const runId = original.run_id, checkpoint = checkpointId(original);
  // Resume must consume retained preparation, never recompile the input file.
  await unlink(join(project, `${template.slice(0, -5)}.aql`));
  // The waiting checkpoint already retains its Model outcome. Approval and
  // Result recovery must not need the original answer supplier again.
  await unlink(join(project, 'mock', `${template.slice(0, -5)}.v1.answers.yaml`));
  assert.deepEqual(await targetSnapshot(file), before, 'Run must not write before approval');

  // All commands have exited. The next command must find the same durable
  // Run/Checkpoint, not prepare another program or reconstruct a new preview.
  const pending = runState(await invoke('waiting-status', ['status', runId, '--json']), 'waiting_checkpoint', runId);
  assert.equal(checkpointId(pending), checkpoint);
  assert.equal(pending.checkpoint.checkpoint_cid, original.checkpoint.checkpoint_cid);
  await observeWaiting?.(project, runId);
  assert.deepEqual(await targetSnapshot(file), before, 'Pending status must not write');
  // The AQL and Model answers are already gone. HUMAN status must consume the
  // same saved review, not prepare another Run or repeat Source/Model work.
  const humanWaiting = waitingHuman(await invoke('waiting-review', ['status', runId]), original, before, expectedChanges[template]);
  assert.deepEqual(await targetSnapshot(file), before, 'Human waiting status must not write');

  await invoke('approval', ['approve', checkpoint, '--wait', '--json']);
  const after = await targetSnapshot(file);
  const actual = JSON.parse(after.bytes), expected = JSON.parse(before.bytes) as TargetData;
  const change = expectedChanges[template];
  for (const update of change.rows) {
    const row = expected.salesforce[change.resource].rows.find(value => value.id === update.id);
    assert(row, 'Independent fixture target must exist');
    Object.assign(row, update);
  }
  assert.deepEqual(actual, expected, 'Only the independently expected target fields may change');
  assert.notEqual(after.sha256, before.sha256, 'Approval must perform the mock write');
  runState(await invoke('completed-status', ['status', runId, '--json']), 'succeeded', runId);
  assert.deepEqual(await targetSnapshot(file), after, 'Completed status must not rewrite the target');

  const resultArguments = ['result', runId, '--result', 'updates', '--format', 'jsonl'];
  const first = await invoke('result', resultArguments);
  const rows = first.stdout.trim().split('\n').map(line => JSON.parse(line) as ResultRow);
  assert.equal(rows.length, 2, 'Both independently expected updates must be retained');
  assert.deepEqual(rows.map(value => value.id).sort(), change.rows.map(value => value.id).sort());
  const originalRows = (JSON.parse(before.bytes) as TargetData).salesforce[change.resource].rows;
  for (const [index, update] of change.rows.entries()) {
    const row = rows.find(value => value.id === update.id)!;
    assert.equal(row[change.model]?.outcome, 'ok', 'The retained mock Model outcome must be present');
    assert.deepEqual(row[change.model].value, change.answers[index]);
    if (template === 'deal-review-mock') {
      const originalRow = originalRows.find(value => value.id === update.id)!;
      assert.equal(row.StageName, originalRow.StageName, 'Result must retain the pre-write Source');
      assert.equal(row.NextStep, originalRow.NextStep, 'Result must retain the pre-write Source');
    }
  }
  assert.deepEqual(await targetSnapshot(file), after, 'Reading Result must not replay the Effect');
  runState(await invoke('saved-status', ['status', runId, '--json']), 'succeeded', runId);
  const reread = await invoke('saved-result', resultArguments);
  assert.equal(reread.stdout, first.stdout, 'Fresh-process Result must retain original bytes');
  assert.deepEqual(await targetSnapshot(file), after, 'Saved Run/Result reread must not rewrite the target');
  return {template, runId, checkpointId: checkpoint, checkpointCid: original.checkpoint.checkpoint_cid,
    beforeSha256: before.sha256, afterSha256: after.sha256, humanWaiting, resultRows: rows.length,
    resultSha256: createHash('sha256').update(first.stdout).digest('hex'), commands};
}

export function runNativeSharedFileMockScenario<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: Omit<ScenarioOptions<Command>, 'template'>,
) {
  const fixture = threeWriteMockProject();
  const changes: readonly SharedMockChange[] = fixture.changes.map(change => ({...change, kind: 'update'}));
  return runNativeSharedFileMutation({project: join(root, 'native-shared-file-mock'),
    fixture, expected: sharedMockExpectation(fixture, changes), decision: 'approve', run, launcherTimings});
}

export async function runNativeFileNamedResults<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional', pairedRead = false}:
    Omit<ScenarioOptions<Command>, 'template'> & {pairedRead?: boolean},
) {
  const project = join(root, 'native-file-named-results'), fixture = threeWriteMockProject();
  // The installed compatibility run includes a row wider than Native's
  // 16 KiB input window and smaller than the adopted 64 KiB output ceiling.
  const selectedValue = pairedRead ? '界'.repeat(20_000) : 'A2-old';
  const expectedSource = fixture.before.replace('"A2-old"', JSON.stringify(selectedValue));
  // One authored File Project, one original Run, two independently expected
  // Result occurrences. The second Result consumes the first step's relation.
  const program = "FROM salesforce.accounts |> SELECT id, value |> ORDER BY id |> RESULT original |> WHERE id = 'a2' |> RESULT selected\n";
  const programPath = join(project, 'two-results.aql');
  const file = join(project, 'mock/data.json');
  const configuration = join(project, 'actql.config.json'), stateDirectory = join(project, '.actql');
  const {commands, invoke} = nativeMockScenarioCommands({project, run, launcherTimings,
    rows: 0, work: {modelRows: 0}, requireFirstClose: true});
  await mkdir(project, {mode: 0o700});
  for (const [name, body] of Object.entries(fixture.files)) {
    const path = join(project, name);
    await mkdir(dirname(path), {recursive: true, mode: 0o700});
    await writeFile(path, name === 'mock/data.json' ? expectedSource : body, {flag: 'wx', mode: 0o600});
  }
  await writeFile(programPath, program, {flag: 'wx', mode: 0o600});
  const before = await targetSnapshot(file);
  assert.equal(before.bytes, expectedSource);
  await invoke('file-results-adoption', projectInitialAdoptionArguments({configuration, stateDirectory}));
  function assertNoFreshRun(record: CommandRecord) {
    const {native} = nativeLauncherEnvelope(record.stderr, launcherTimings);
    const prefix = 'ACTQL_NATIVE_PHASE ';
    const phases = native.split('\n').filter(line => line.startsWith(prefix))
      .map(line => JSON.parse(line.slice(prefix.length)) as {tag: number; begins: number});
    assert(phases.every(value => ![2, 3, 4].includes(value.tag) || value.begins === 0),
      'Cold Named Result must not restart preparation, execution or publication');
  }
  const names = ['original', 'selected'] as const;
  function requireOriginalNames(state: RunState) {
    assert.deepEqual(Object.keys(state.result_availability ?? {}).sort(), names,
      'Run must enumerate both original Result names');
  }
  const started = await invoke('file-results-run', ['run', 'two-results.aql', '--format', 'aql', '--json']);
  const state = runState(started, 'succeeded');
  requireOriginalNames(state);
  const runId = state.run_id;
  const expected = {
    original: [{id: 'a-control', value: 'keep-account'}, {id: 'a1', value: 'A-old'}, {id: 'a2', value: selectedValue}],
    selected: [{id: 'a2', value: selectedValue}],
  };
  const read = (name: typeof names[number], phase: string) =>
    invoke(phase, ['result', runId, '--result', name, '--format', 'jsonl']);
  const live = new Map<string, string>();
  for (const name of names) {
    const record = await read(name, 'file-results-result');
    assertNoFreshRun(record);
    assert.deepEqual(record.stdout.trim().split('\n').map(line => JSON.parse(line)), expected[name]);
    live.set(name, record.stdout);
  }
  await unlink(programPath);
  const saved = await invoke('file-results-saved-status', ['status', runId, '--json']);
  assertNoFreshRun(saved);
  requireOriginalNames(runState(saved, 'succeeded', runId));
  for (const name of names) {
    const record = await read(name, 'file-results-saved-result');
    assertNoFreshRun(record);
    assert.equal(record.stdout, live.get(name), 'Cold Result retains the original committed bytes');
  }
  if (pairedRead) {
    // Read only the original submission identity created by this test's one
    // Run. The public lookup supplies its reference with current authority.
    const journal = new DatabaseSync(join(stateDirectory, 'state/client.sqlite3'), {readOnly: true});
    let submission;
    try {
      const rows = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
      assert.equal(rows.length, 1);
      submission = rows[0]!.body;
      assert(typeof submission === 'string' || submission instanceof Uint8Array);
    } finally { journal.close(); }
    const submissionFile = 'saved-submission.json', runFile = 'saved-run.json';
    await writeFile(join(project, submissionFile), submission, {flag: 'wx', mode: 0o600});
    const original = JSON.parse((await invoke('file-results-submission',
      ['lookup-submission', '--submission-ref-file', submissionFile])).stdout);
    assert.equal(original.requestId, runId);
    await writeFile(join(project, runFile), JSON.stringify(original.ref), {flag: 'wx', mode: 0o600});
    const selection = (attemptId: string) => ['--submission-ref-file', submissionFile, '--ref-file', runFile,
      '--result-name', 'selected', '--purpose', 'cli-read', '--attempt-id', attemptId];
    const lookup = async (phase: string, attemptId = 'saved-file-wide') => JSON.parse((await invoke(phase,
      ['--mode', 'local', 'delivery-attempt', ...selection(attemptId)])).stdout);
    assert.equal((await lookup('file-results-attempt-before')).history, 'unresolved');
    const actual = await invoke('file-results-paired-read',
      ['--mode', 'local', 'read', ...selection('saved-file-wide'), '--format', 'jsonl', '--max-output-bytes', '65536']);
    assertNoFreshRun(actual);
    assert.equal(actual.stdout, live.get('selected'));
    const observed = await lookup('file-results-attempt-after');
    assert.equal(observed.history, 'retained');
    assert.deepEqual(observed.ref, original.ref);
    assert.equal(observed.record.state, 'succeeded');
    assert.equal(observed.record.confirmed_byte_count, Buffer.byteLength(actual.stdout));
    assert.equal(observed.hostReleaseReceipt.delivered_sha256, createHash('sha256').update(actual.stdout).digest('hex'));
    assert.equal(observed.record.result_delivery_receipt_cid, observed.hostReleaseReceipt.result_delivery_receipt_cid);

    // A one-byte output cap cannot fit the CSV header and records a failed delivery.
    const attemptId = 'saved-file-reader-refused';
    const refused = await invoke('file-results-reader-refused',
      ['--mode', 'local', 'read', ...selection(attemptId), '--format', 'csv', '--max-output-bytes', '1'], project,
      `LocalReadPreparationRefused cause=Delivery attempt-id=${attemptId} lookup=delivery-attempt`);
    assertNoFreshRun(refused);
    assert.equal(refused.stdout, '');
    const recordedFailure = await lookup('file-results-refused-reader-attempt', attemptId);
    assert.equal(recordedFailure.history, 'retained');
    assert.equal(recordedFailure.attempt.attempt_id, attemptId);
    assert.deepEqual(recordedFailure.ref, original.ref);
    assert.equal(recordedFailure.record.state, 'failed');
    assert.equal(recordedFailure.record.sequence, 1);
    assert.equal(recordedFailure.record.confirmed_byte_count, 0);
    assert.equal(recordedFailure.hostReleaseReceipt, null);

    const retentionStore = new DatabaseSync(join(stateDirectory, 'state/client.sqlite3'));
    try {
      await checkStoredResultRetentionVariants(retentionStore, async field => {
        const attemptId = 'saved-file-retention-' + field;
        const refusal = await invoke('file-results-retention-' + field,
          ['--mode', 'local', 'read', ...selection(attemptId), '--format', 'jsonl', '--max-output-bytes', '65536'],
          project, `LocalReadStartRefused attempt-id=${attemptId} lookup=delivery-attempt`);
        assertNoFreshRun(refusal);
      });
    } finally { retentionStore.close(); }
    assert.equal((await read('selected', 'file-results-original-retention')).stdout, live.get('selected'));

    await writeFile(programPath, program, {flag: 'wx', mode: 0o600});
    const unrelated = runState(await invoke('file-results-unrelated-run',
      ['run', 'two-results.aql', '--format', 'aql', '--json']), 'succeeded');
    assert.notEqual(unrelated.run_id, runId);
    const inspect = async (phase: string) => {
      const record = await invoke(phase, ['--mode', 'local', 'delivery-attempt', ...selection('saved-file-wide')]);
      const prefix = 'ACTQL_NATIVE_COUNTER ';
      const {native} = nativeLauncherEnvelope(record.stderr, launcherTimings);
      const counters = native.split('\n').filter(line => line.startsWith(prefix))
        .map(line => JSON.parse(line.slice(prefix.length)) as {tag: number; count: number})
        .filter(counter => counter.tag === 2); // ACTQL_NATIVE_COUNT_SQL_STEP
      assert.equal(counters.length, 1);
      assert(Number.isSafeInteger(counters[0]!.count) && counters[0]!.count > 0);
      return {output: JSON.parse(record.stdout), sqliteSteps: counters[0]!.count};
    };
    const baseline = await inspect('file-results-no-unrelated-checkpoint-history');
    const journalPath = join(stateDirectory, 'state/client.sqlite3');
    const history = new DatabaseSync(journalPath);
    try {
      const rows = history.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'").all();
      const originals = rows.map(row => {
        assert(row.body instanceof Uint8Array);
        return {key: row.record_key, body: row.body, run: JSON.parse(Buffer.from(row.body).toString('utf8'))};
      });
      const other = originals.find(row => JSON.parse(row.run.run_definition).run_id === unrelated.run_id);
      assert(other && typeof other.key === 'string' && typeof other.run.request === 'string');
      const insert = history.prepare("INSERT INTO actql_records VALUES ('client_checkpoint_id_index', ?, 0, ?)");
      const replace = history.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_runs' AND record_key = ?");
      const keys: string[] = [];
      try {
        for (let index = 0; index < 64; index++) {
          const id = `fixture-unrelated-checkpoint-${index}`;
          const key = createHash('sha256').update(`${original.ref.authorityScopeCid}\0${id}`).digest('hex');
          const body = {checkpoint_cid: `sha256:${key}`, checkpoint_id: id, request: other.run.request};
          insert.run(key, Buffer.from(JSON.stringify(body)));
          keys.push(key);
        }
        const withHistory = await inspect('file-results-unrelated-checkpoint-history');
        replace.run(Buffer.from(JSON.stringify({...other.run, version: 'fixture-invalid-run-version'})), other.key);
        const withUnrelatedFailure = await inspect('file-results-unrelated-run-read-refused');
        assert.deepEqual(withHistory, baseline);
        assert.deepEqual(withUnrelatedFailure, baseline);
      } finally {
        replace.run(other.body, other.key);
        const remove = history.prepare("DELETE FROM actql_records WHERE namespace = 'client_checkpoint_id_index' AND record_key = ?");
        for (const key of keys) remove.run(key);
      }
    } finally { history.close(); }
  }
  const after = await targetSnapshot(file);
  assert.deepEqual(after, before, 'Read and cold Saved must retain the original physical file');
  await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'});
  return {runId, names, commands, beforeSha256: before.sha256, afterSha256: after.sha256,
    resultRows: Object.fromEntries(names.map(name => [name, expected[name].length])),
    sourceSha256: createHash('sha256').update(program).digest('hex'), firstCloseObserved: true};
}

type SharedMockChange = Readonly<{kind: 'update' | 'delete'; resource: string; id: string; after?: string}>
  | Readonly<{kind: 'create'; resource: string; id: Readonly<{content_cid: string; occurrence: number}>; after: unknown}>;
type SharedMockFixture = Readonly<{files: Readonly<Record<string, string>>;
  before: string; after?: string; programFile: string; rows: readonly unknown[];
  resultName?: string; model?: Readonly<{rows: number; answersFile: string}>; assertCreatedFile?(bytes: string): void}>;
type SharedMockExpectation = Readonly<{
  effects: readonly Readonly<{
    kind: 'create' | 'update' | 'delete' | 'upsert';
    target: string;
    rows: readonly Readonly<{identity: unknown; before: unknown; after: unknown}>[];
  }>[];
  checkApprovedFile(bytes: string): void;
}>;

function sharedMockExpectation(fixture: SharedMockFixture, changes: readonly SharedMockChange[]): SharedMockExpectation {
  const original = JSON.parse(fixture.before) as TargetData;
  return {
    effects: changes.map(({kind, resource, id, after}) => ({
      kind, target: 'connector://salesforce/' + resource,
      rows: [{identity: id, before: kind === 'create' ? {state: 'absent'} :
        {state: 'present', value: original.salesforce[resource].rows.find(row => row.id === id)},
      after: kind === 'create' ? after : kind === 'delete' ? {state: 'absent'} : {state: 'present', value: {value: after}}}],
    })),
    checkApprovedFile(bytes) {
      if (fixture.assertCreatedFile) {
        fixture.assertCreatedFile(bytes);
      } else {
        assert(typeof fixture.after === 'string', 'Existing-row fixtures require independent expected file bytes');
        if (changes.some(change => change.kind === 'delete')) {
          assert.equal(bytes, fixture.after, 'The ordered DELETE and UPDATE must preserve every untouched byte');
        } else {
          assert.deepEqual(JSON.parse(bytes), JSON.parse(fixture.after), 'Only the independently expected updates may change');
        }
      }
    },
  };
}

type SharedMockScenario<Command extends CommandRecord> = Omit<ScenarioOptions<Command>, 'template'>;
export function runNativeMixedFileMockScenarios<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const fixture = mixedDeleteUpdateMockProject();
  const changes: readonly SharedMockChange[] = [
    {kind: 'delete', resource: 'Account', id: 'a1'},
    {kind: 'update', resource: 'Contact', id: 'c1', after: 'C-new'},
  ];
  return runNativeSharedFileDecisions({root, run, launcherTimings}, 'native-mixed-file', fixture,
    sharedMockExpectation(fixture, changes));
}

export function runNativeSameResourceMockScenarios<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const fixture = sameResourceMixedMockProject();
  const changes: readonly SharedMockChange[] = [
    {kind: 'update', resource: 'Account', id: 'a2', after: 'A2-new'},
    {kind: 'delete', resource: 'Account', id: 'a1'},
  ];
  return runNativeSharedFileDecisions({root, run, launcherTimings}, 'native-same-resource', fixture,
    sharedMockExpectation(fixture, changes));
}

async function runNativeSharedFileDecisions<Command extends CommandRecord>(
  {root, run, launcherTimings}: SharedMockScenario<Command> & {launcherTimings: LauncherTimings},
  projectName: string, fixture: SharedMockFixture, expected: SharedMockExpectation) {
  const results = [];
  for (const decision of ['approve', 'reject'] as const) {
    const result = await runNativeSharedFileMutation({project: join(root, projectName + '-' + decision),
      fixture, expected, decision, run, launcherTimings});
    results.push({decision, ...result});
  }
  return results;
}

export async function runNativeFileCreateMockScenarios<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const fixture = fileCreateMockProject();
  const decisions = await runNativeSharedFileDecisions({root, run, launcherTimings}, 'native-file-create', fixture,
    sharedMockExpectation(fixture, fixture.changes));
  const sourceFixture = fileCreateMockProject({fromSource: true});
  const sourceBacked = await runNativeSharedFileMutation({project: join(root, 'native-source-backed-create'),
    fixture: sourceFixture, expected: sharedMockExpectation(sourceFixture, sourceFixture.changes),
    decision: 'approve', run, launcherTimings});
  const modelFixture = fileCreateMockProject({fromModel: true});
  const modelBacked = await runNativeSharedFileMutation({project: join(root, 'native-model-backed-create'),
    fixture: modelFixture, expected: sharedMockExpectation(modelFixture, modelFixture.changes),
    decision: 'approve', run, launcherTimings});
  return {decisions, sourceBacked, modelBacked};
}

export async function runNativeOrderedFileMockScenarios<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const cases = [];
  for (const fixture of orderedFileMockProjects()) {
    const decisions = await runNativeSharedFileDecisions({root, run, launcherTimings}, 'native-' + fixture.name,
      fixture, fixture);
    cases.push({name: fixture.name, decisions});
  }
  return cases;
}

export async function runNativeMixedDealReview<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const project = join(root, 'native-mixed-apply'), files = signedMixedDealReviewFiles();
  const checks = await mockProjectWorkflowChecks({template: 'deal-review-mock', variant: 'two-models-mixed'});
  const {commands, invoke} = nativeMockScenarioCommands({project, run, launcherTimings, rows: 2,
    requireFirstClose: launcherTimings === 'required', work: {modelRows: 4, modelUnitRows: [2, 2]}});
  await mkdir(project, {mode: 0o700});
  for (const [name, body] of Object.entries(files)) {
    const path = join(project, name);
    await mkdir(dirname(path), {recursive: true, mode: 0o700});
    await writeFile(path, body, {flag: 'wx', mode: 0o600});
  }
  const file = join(project, 'mock/data.json'), before = await targetSnapshot(file);
  assert.equal(before.bytes, files['mock/data.json']);
  const program = 'deal-review.program.json';
  await invoke('adoption', projectInitialAdoptionArguments({
    configuration: join(project, 'actql.config.json'), stateDirectory: join(project, '.actql'),
  }));
  checkMixedApplyOutcome(JSON.parse((await invoke('check', ['check', '--program-file', program,
    '--format', 'json', '--json'])).stdout));
  assert.deepEqual(await targetSnapshot(file), before);
  const original = runState(await invoke('prepare', ['run', program, '--format', 'aql-json',
    '--stop-before', 'commit', '--json']), 'waiting_checkpoint');
  const runId = original.run_id, checkpoint = checkpointId(original);
  const answers = (JSON.parse(files['actql.config.json']) as {mock: {answers: Record<string, string>}}).mock.answers;
  const inputs = [program, ...Object.values(answers).map(path => path.replace(/^\.\//u, ''))];
  assert.equal(new Set(inputs).size, 3);
  for (const name of inputs) {
    assert(Object.hasOwn(files, name));
    assert.equal(await readFile(join(project, name), 'utf8'), files[name]);
    await unlink(join(project, name));
  }
  const waiting = runState(await invoke('waiting-status', ['status', runId, '--json']), 'waiting_checkpoint', runId);
  assert.equal(checkpointId(waiting), checkpoint);
  assert.equal(waiting.checkpoint.checkpoint_cid, original.checkpoint.checkpoint_cid);
  waitingHuman(await invoke('waiting-review', ['status', runId]), original, before, expectedChanges['deal-review-mock']);
  assert.deepEqual(await targetSnapshot(file), before);
  await invoke('approval', ['approve', checkpoint, '--wait', '--json']);
  const after = await targetSnapshot(file);
  assert.equal(after.bytes, checks.expectedBytes(before.bytes));
  const read = async (phase: string, name: string) => {
    const {stdout} = await invoke(phase + '-' + name, ['result', runId, '--result', name, '--format', 'jsonl']);
    return stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  };
  const results = async (phase: string) => {
    runState(await invoke(phase + '-status', ['status', runId, '--json']), 'succeeded', runId);
    const updates = await read(phase, 'updates');
    checks.checkRows(updates);
    const originals = await readWholeResults({result: name => ({all: () => read(phase, name)})}, updates);
    assert.deepEqual(await targetSnapshot(file), after);
    return {updates, originals};
  };
  const published = await results('published');
  assert.deepEqual(await results('saved'), published);
  await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'});
  return {runId, checkpoint, commands, targetSha256: after.sha256};
}

export function runNativeModelDeleteMockScenarios<Command extends CommandRecord>(
  {root, run, launcherTimings = 'optional'}: SharedMockScenario<Command>) {
  const files = nativeModelLeadingDeleteFiles();
  const before = files['mock/data.json'];
  // The independent byte oracle removes only the authored Account row.
  const removed = `{
          "id": "001Acme",
          "name": "Acme Corp",
          "description": "Evaluating a competitor; usage down since June.",
          "Churn_Risk__c": "low",
          "Risk_Reason__c": null
        },`;
  assert.equal(before.split(removed).length, 2);
  const fixture = {files, programFile: 'churn-risk.aql', before, after: before.replace(removed, ''),
    rows: [{id: '001Acme'}], model: {rows: 2, answersFile: 'mock/churn-risk.v1.answers.yaml'}};
  const changes: readonly SharedMockChange[] = [{kind: 'delete', resource: 'Account', id: '001Acme'}];
  return runNativeSharedFileDecisions({root, run, launcherTimings}, 'native-model-delete', fixture,
    sharedMockExpectation(fixture, changes));
}

async function runNativeSharedFileMutation<Command extends CommandRecord>(
  {project, fixture, expected, decision, run, launcherTimings}: Omit<SharedMockScenario<Command>, 'root' | 'launcherTimings'> & {
    launcherTimings: LauncherTimings;
    project: string; fixture: SharedMockFixture; expected: SharedMockExpectation; decision: 'approve' | 'reject';
  }) {
  const file = join(project, 'mock/data.json');
  const configuration = join(project, 'actql.config.json'), stateDirectory = join(project, '.actql');
  const writeOrdinals = expected.effects.flatMap(effect => effect.rows.map((_, index) => index));
  const {commands, invoke} = nativeMockScenarioCommands({project, run, launcherTimings,
    rows: writeOrdinals.length, requireFirstClose: launcherTimings === 'required',
    work: {modelRows: fixture.model?.rows ?? 0, writeOrdinals}});
  await mkdir(project, {mode: 0o700});
  for (const [name, body] of Object.entries(fixture.files)) {
    const path = join(project, name);
    await mkdir(dirname(path), {recursive: true, mode: 0o700});
    await writeFile(path, body, {flag: 'wx', mode: 0o600});
  }
  const before = await targetSnapshot(file);
  assert.equal(before.bytes, fixture.before);
  await invoke('adoption', projectInitialAdoptionArguments({configuration, stateDirectory}));
  const original = runState(await invoke('prepare', ['run', fixture.programFile,
    '--format', fixture.programFile.endsWith('.aql') ? 'aql' : 'aql-json', '--stop-before', 'commit', '--json']), 'waiting_checkpoint');
  const runId = original.run_id, checkpoint = checkpointId(original);
  await unlink(join(project, fixture.programFile));
  if (fixture.model !== undefined) await unlink(join(project, fixture.model.answersFile));
  assert.deepEqual(await targetSnapshot(file), before, 'Preparation must retain all original target bytes');
  const pending = runState(await invoke('waiting-status', ['status', runId, '--json']), 'waiting_checkpoint', runId);
  assert.equal(checkpointId(pending), checkpoint);
  assert.equal(pending.checkpoint.checkpoint_cid, original.checkpoint.checkpoint_cid);
  const review = await invoke('waiting-review', ['status', runId]);
  const reviewLines = review.stdout.trimEnd().split('\n');
  const header = 'Stored Effect Preview (read-only; not approval):';
  const previewIndex = reviewLines.indexOf(header);
  assert(previewIndex >= 0, 'Original waiting Preview missing');
  for (const line of [`Run: ${JSON.stringify(runId)}`, `Checkpoint: ${JSON.stringify(checkpoint)}`,
    `  Original CID: ${JSON.stringify(original.checkpoint.checkpoint_cid)}`]) {
    assert(reviewLines.slice(0, previewIndex).includes(line), 'Waiting Review changed original identity');
  }
  assert.deepEqual(reviewLines.slice(previewIndex + 1).map(line => {
    const field = /^      (Before|After): (.+)$/u.exec(line);
    return field ? [field[1], JSON.parse(field[2])] : line;
  }), expected.effects.flatMap(({kind, target, rows}) => [
    `  Effect: ${JSON.stringify(kind)}  Target: ${JSON.stringify(target)}`,
    `  Items: ${rows.length}`, '  Preview strength: "full_diff"', '  Changes:',
    ...rows.flatMap(({identity, before, after}) => [
      `    Row: ${JSON.stringify(identity)}`, ['Before', before], ['After', after],
    ]),
  ]), 'Original Review must preserve ordered targets and every intended change');
  assert.deepEqual(await targetSnapshot(file), before, 'Pending status must not write');

  await invoke(decision === 'approve' ? 'approval' : 'rejection',
    [decision, checkpoint, ...(decision === 'approve' ? ['--wait'] : []), '--json']);
  await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'},
    'The original target lock path must be absent when the decision command returns');
  const after = await targetSnapshot(file);
  const common = {runId, checkpointId: checkpoint, checkpointCid: original.checkpoint.checkpoint_cid,
    beforeSha256: before.sha256, afterSha256: after.sha256, lockPathAbsent: true};
  const resultArguments = ['result', runId, '--result', fixture.resultName ?? 'updates', '--format', 'jsonl'];
  if (decision === 'reject') {
    assert.deepEqual(after, before, 'Rejection must not replace the original file');
    runState(await invoke('saved-status', ['status', runId, '--json']), 'cancelled', runId);
    assert.deepEqual(await targetSnapshot(file), before, 'Saved rejection must not write');
    const resultRefusal = 'LocalResultPublicationUnavailable';
    await invoke('saved-result-refusal', resultArguments, project, resultRefusal);
    assert.deepEqual(await targetSnapshot(file), before, 'Refused Result must not write');
    await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'});
    return {...common, resultRefusal, commands};
  }
  expected.checkApprovedFile(after.bytes);
  assert.notEqual(after.sha256, before.sha256);
  runState(await invoke('completed-status', ['status', runId, '--json']), 'succeeded', runId);
  assert.deepEqual(await targetSnapshot(file), after, 'Completed status must not rewrite the target');

  const first = await invoke('result', resultArguments);
  const rows = first.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(rows, fixture.rows, 'Result must retain every independently expected field');
  assert.deepEqual(await targetSnapshot(file), after, 'Result must not replay any update');
  runState(await invoke('saved-status', ['status', runId, '--json']), 'succeeded', runId);
  const saved = await invoke('saved-result', resultArguments);
  assert.equal(saved.stdout, first.stdout, 'Fresh-process Saved Result must retain the original bytes');
  assert.deepEqual(await targetSnapshot(file), after, 'Saved lookup must not replay the Effect');
  await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'});
  return {...common, resultRows: rows.length,
    resultSha256: createHash('sha256').update(first.stdout).digest('hex'), commands};
}

export async function runNativeNullableMockScenarios<Command extends CommandRecord>({root, run, launcherTimings}:
  Omit<ScenarioOptions<Command>, 'template' | 'launcherTimings'> & {launcherTimings: LauncherTimings}) {
  const {definition, files, before: expectedBefore, after: expectedAfter} =
    await import('../adapters/host-node/fixtures/mock-nullable-update.fixture.mjs');
  const results = [];
  for (const decision of ['approve', 'reject'] as const) {
    const project = join(root, 'native-nullable-' + decision), file = join(project, 'mock/data.json');
    const {commands, invoke} = nativeMockScenarioCommands({project, run, launcherTimings, rows: 1, work: {modelRows: 0}});
    await mkdir(project, {mode: 0o700});
    const parameters = Object.fromEntries((['effect', 'read'] as const).flatMap(kind => [
      [kind + '-declarations.json', JSON.stringify(definition[kind].parameterDeclarations)],
      [kind + '-parameters.json', JSON.stringify(definition[kind].parameters)],
    ]));
    for (const [name, contents] of Object.entries({...files, ...parameters})) {
      const path = join(project, name);
      await mkdir(dirname(path), {recursive: true, mode: 0o700});
      await writeFile(path, contents, {flag: 'wx', mode: 0o600});
    }
    const before = await targetSnapshot(file);
    assert.equal(before.bytes, expectedBefore);
    await invoke('adoption', projectInitialAdoptionArguments({configuration: join(project, 'actql.config.json'),
      stateDirectory: join(project, '.actql')}));
    const runInput = (kind: 'effect' | 'read', filename: string, ...options: string[]) => ['run', filename, '--parameter-declarations-file',
      kind + '-declarations.json', '--params', kind + '-parameters.json', ...options, '--json'];
    const resultInput = (id: string, name: string) => ['result', id, '--result', name, '--format', 'jsonl'];
    const requireRows = (record: CommandRecord, expected: readonly SourceRow[]) =>
      assert.deepEqual(record.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expected);
    async function readAll(phase: string, rows: readonly SourceRow[]) {
      const scoped = runState(await invoke(phase + '-read', runInput('read', 'nullable-read.aql')), 'succeeded');
      requireRows(await invoke(phase + '-read-result', resultInput(scoped.run_id, definition.read.resultName)), rows);
    }
    if (decision === 'approve') {
      // Check the same valid SET against overbroad and implicit Mapping
      // declarations in independent original installations. Never edit a
      // project's adopted Mapping or rewrite its approval scope in place.
      for (const declaration of ['overbroad', 'implicit'] as const) {
        const invalidProject = join(root, 'native-nullable-' + declaration);
        const invalidTarget = join(invalidProject, 'mock/data.json');
        const invalidCatalog = JSON.parse(files['mock/catalog.json']) as {
          connections: {salesforce: {writes: Array<{writable_fields: string[]; update_fields?: string[]}>}};
        };
        const update = invalidCatalog.connections.salesforce.writes[0];
        if (declaration === 'overbroad') update.update_fields = [...update.writable_fields];
        else delete update.update_fields;
        for (const [name, contents] of Object.entries({...files, ...parameters,
          'mock/catalog.json': JSON.stringify(invalidCatalog)})) {
          const path = join(invalidProject, name);
          await mkdir(dirname(path), {recursive: true, mode: 0o700});
          await writeFile(path, contents, {flag: 'wx', mode: 0o600});
        }
        const invalidBefore = await targetSnapshot(invalidTarget);
        assert.equal(invalidBefore.bytes, expectedBefore);
        await invoke(declaration + '-adoption', projectInitialAdoptionArguments({
          configuration: join(invalidProject, 'actql.config.json'), stateDirectory: join(invalidProject, '.actql'),
        }), invalidProject);
        const args = runInput('effect', 'nullable-update.aql', '--stop-before', 'commit');
        const record = await run(args, invalidProject);
        commands.push({args, cwd: invalidProject, ...record, workflowPhase: declaration + '-mismatched-set'});
        assert.equal(record.signal, null);
        assert.equal(record.code, 1, record.stderr);
        assert.equal(record.stdout, '');
        const primary = nativeLauncherEnvelope(record.stderr, launcherTimings).native.split('\n')[0];
        const response = JSON.parse(primary) as {code: string; message: string};
        assert.equal(response.code, 'ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH');
        assert.match(response.message, /match SET to update_fields/);
        assert.doesNotMatch(response.message, /clear_value|blank_value|omitted_value/);
        assert.deepEqual(await targetSnapshot(invalidTarget), invalidBefore,
          'Rejected field set must not replace the file');
        await assert.rejects(lstat(invalidTarget + '.actql-write.lock'), {code: 'ENOENT'});
      }
    }
    const original = runState(await invoke('prepare',
      runInput('effect', 'nullable-update.aql', '--stop-before', 'commit')), 'waiting_checkpoint');
    const runId = original.run_id, checkpoint = checkpointId(original);
    await unlink(join(project, 'nullable-update.aql'));
    const humanWaiting = waitingHuman(await invoke('waiting-review', ['status', runId]), original, before,
      {resource: 'Account', rows: [{id: definition.review.identity, ...definition.review.changes}]},
      {completeBefore: true});
    await readAll('before', definition.read.beforeRows);
    assert.deepEqual(await targetSnapshot(file), before, 'Preview and Read must leave all original bytes unchanged');

    await invoke('decision', [decision, checkpoint, ...(decision === 'approve' ? ['--wait'] : []), '--json']);
    await assert.rejects(lstat(file + '.actql-write.lock'), {code: 'ENOENT'});
    const after = await targetSnapshot(file);
    if (decision === 'approve') {
      assert.equal(after.bytes, expectedAfter, 'Only the explicit NULL and empty Text fields may change');
      const result = resultInput(runId, definition.effect.resultName);
      const first = await invoke('result', result);
      requireRows(first, definition.effect.expectedRows);
      const saved = await invoke('saved-result', result);
      assert.equal(saved.stdout, first.stdout, 'Separate-process Saved must reuse the original Result');
      await readAll('after', definition.read.afterRows);
    } else assert.deepEqual(after, before, 'Rejection must not replace the original file');
    runState(await invoke('saved-status', ['status', runId, '--json']),
      decision === 'approve' ? 'succeeded' : 'cancelled', runId);
    assert.deepEqual(await targetSnapshot(file), after, 'Saved reads must never replay a write');
    results.push({decision, runId, checkpointId: checkpoint, checkpointCid: original.checkpoint.checkpoint_cid,
      beforeSha256: before.sha256, afterSha256: after.sha256, humanWaiting, lockPathAbsent: true, commands});
  }
  return results;
}
