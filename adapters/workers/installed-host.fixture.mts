import {getSubmissionOutcome, type Client, type Execution} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {valuesDocument} from './fixtures/relation-documents.mjs';

export const options = {mode: 'local', owner: 'local', durability: 'volatile'} as const;

export async function refusal(operation: () => Promise<unknown>) {
  try { await operation(); }
  catch (error) {
    if (error instanceof Error && 'code' in error && !('cleanupPending' in error && error.cleanupPending)) return error.code;
    throw error;
  }
  throw new Error('Expected refusal');
}

async function read(run: Execution, result = 'main') {
  const waited = await run.wait({signal: AbortSignal.timeout(15000)});
  const status = await run.status();
  if (status.status !== waited.status) throw new Error('Run state changed after termination');
  const plan = (await run.explain()).plan_view;
  if (!plan) throw new Error('Missing retained plan');
  const step = plan.logical_map.steps.find(candidate => candidate.ports.some(port =>
    port.role === 'output' && port.carrier === 'relation'));
  if (!step) throw new Error('No output step');
  const sample = await run.sample({step: {by: 'id', step_id: step.step_id}, role: 'output'});
  return {ref: run.ref, status: status.status, sample, rows: await run.result(result).all()};
}

export function testInstallation(originals: WorkerdHostInstallation['originals'],
  observe: (name: unknown, detail: unknown) => void): WorkerdHostInstallation {
  return {
    hashSeed: 1, originals, now: Date.now, isProxy: () => true,
    storage: {
      stateParent: '/home/worker/state', operatorHome: '/home/worker', projectDirectory: '/home/worker', effectiveUser: 42,
      readEffectiveAccount(bytes) {
        const name = new TextEncoder().encode('worker');
        if (name.length > bytes.length) return 0;
        bytes.set(name);
        return name.length;
      },
    },
    observe,
    resolveSourceSecret: async () => ({kind: 'refused', issue: new Error('SourceCredentialUnavailable'), close: async () => true}),
    decodeSourceBody: () => ({kind: 'invalid'}),
  };
}

type InstalledHost = Awaited<ReturnType<ReturnType<typeof installWorkersHost>>>;

export async function session<T>(host: InstalledHost, execute: (client: Client) => Promise<T>) {
  try {
    const client = await host.connect();
    try {return await execute(client);}
    finally {await client.close();}
  } finally {await host.close();}
}

async function exerciseMaximumHashSeed(originals: WorkerdHostInstallation['originals']) {
  const starts: Execution['ref'][] = [];
  const returns: {ref: Execution['ref']; resourceUsage: Record<string, string>}[] = [];
  const installation = testInstallation(originals, (name, detail) => {
    if (name === 'physical_start_reserved') starts.push((detail as {ref: Execution['ref']}).ref);
    if (name === 'dispatch_cleanup_completed') returns.push(detail as (typeof returns)[number]);
  });
  const open = installWorkersHost({...installation, hashSeed: 2147483647});
  const document = valuesDocument([{id: 2}]);
  const snapshot = async (run: Execution) => {
    const value = await read(run, 'answer');
    const result = await run.result('answer').describe();
    const columns = result.columns.map(({name, contract}) =>
      ({name, type: contract.type, nullable: contract.nullable}));
    const {execution_attempts: attempts} = await run.explain();
    const status = await run.status();
    return {value, columns, tasks: attempts?.map(attempt => attempt.task),
      runId: status.run_id, revision: status.revision, stop: status.control?.physical_stop};
  };
  const original = await session(await open(options), async client => {
    const submissionRef = client.newSubmission();
    const run = await client.run(document, {format: 'json', submissionRef});
    return {submissionRef, snapshot: await snapshot(run)};
  });
  const reopened = await session(await open(options), async client => {
    const run = await client.run(document, {format: 'json', submissionRef: original.submissionRef});
    return snapshot(run);
  });
  return {original: original.snapshot, reopened, starts, returns};
}

export async function exercise(originals: WorkerdHostInstallation['originals']) {
  let starts = 0;
  const installation = testInstallation(originals, name => {
    if (name === 'physical_start_reserved') starts++;
  });
  const install = () => installWorkersHost(installation);
  const open = install();
  const owner = await open(options);
  const original = await session(owner, async client => {
    const text = 'SELECT 7 AS n';
    const check = (program: string) => client.check(program, {kind: 'text', scope: 'bound_input', format: 'sql'});
    const checked = await check(text);
    const unsupported = await check("SELECT fetch('https://must-not-resolve.invalid/') AS n");
    const plan = (await client.explain(text, {format: 'sql'})).plan;
    const planning = {
      accepted: checked.outcome === 'completed' && checked.report.verdict === 'verified',
      unsupportedVerified: unsupported.outcome === 'completed' && unsupported.report.verdict === 'verified',
      steps: 'logical_map' in plan ? plan.logical_map.steps.length : 0,
      starts,
    };
    const aborted = await refusal(() => client.run('SELECT 5 AS n',
      {format: 'sql', requestId: 'before-start', signal: AbortSignal.abort()}));
    let siblingStarts = 0;
    const sibling = installWorkersHost(testInstallation(originals, name => {
      if (name === 'physical_start_reserved') siblingStarts++;
    }));
    const [stopped, siblingRows] = await session(await sibling(options), async other => {
      const controller = new AbortController();
      const pending = client.run('SELECT 6 AS n',
        {format: 'sql', requestId: 'immediate-stop', signal: controller.signal});
      const independent = other.run(valuesDocument([{id: 8}, {id: 8}]),
        {format: 'json', requestId: 'independent'});
      controller.abort();
      const [code, completed] = await Promise.all([refusal(() => pending), independent]);
      await completed.wait({signal: AbortSignal.timeout(15000)});
      return [code, await completed.result('answer').all()] as const;
    });
    const startsBeforeSubmission = starts;
    const run = await client.run(text, {format: 'sql', requestId: 'workerd-original'});
    const issued = getSubmissionOutcome(run);
    if (issued?.kind !== 'ready') throw new Error('Missing original admission');
    const result = await read(run);
    // The original connection is still leased. Session cleanup retries the
    // same owner after the client returns it, without repeating consumption.
    const closeWhileLeased = await refusal(() => owner.close());
    return {result, submissionRef: issued.submissionRef, admission: issued.admission,
      durability: client.profile.durability, aborted, stopped, startsBeforeSubmission, siblingRows, siblingStarts,
      closeWhileLeased, planning};
  });
  const closed = await refusal(() => owner.connect());
  const reopened = await session(await open(options), async client => {
    const submission = await client.lookupSubmission(original.submissionRef);
    const lookup = await client.lookupRequest('workerd-original');
    if (submission.kind !== 'ready' || lookup.kind !== 'found') {
      throw new Error('Missing admission ' + submission.kind + '/' + lookup.kind);
    }
    return {submission: submission.admission, lookup, result: await read(await client.attach(original.result.ref))};
  });
  const foreign = await session(await install()(options), client => refusal(() => client.attach(original.result.ref)));
  const maximumSeed = await exerciseMaximumHashSeed(originals);
  return {original, reopened, starts, closed, foreign, maximumSeed};
}

export default {async fetch(request: Request) {
  return Response.json(await exercise(await request.json()));
}};

function valuesAccount(outcome: 'allow' | 'deny') {
  const entry = (entry_id: string, resource: string, operations: string[], decision = 'allow') => ({
    entry_id, outcome: decision, principal: {any_of: ['local-cli']}, connection: {any_of: ['local']},
    resource: {any_of: [resource]}, operation: {any_of: operations}, exclusions: [],
  });
  return new TextEncoder().encode(JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'local-cli',
    entries: [entry('local-result-original-read', 'result', ['read']),
      entry('local-run-control', 'run', ['cancel', 'publish', 'read', 'submit']),
      entry('protected-values', 'source-free-values', ['write'], outcome)],
  }));
}

export async function exerciseProtected(originals: WorkerdHostInstallation['originals']) {
  const starts: unknown[] = [];
  const cleanups: unknown[] = [];
  const failures: unknown[] = [];
  const installation = testInstallation(originals, (name, detail) => {
    if (name === 'physical_start_reserved') starts.push(detail);
    if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
    if (name === 'dispatch_failed') failures.push(detail);
  });
  const protectedValues: {account: Uint8Array | undefined} = {account: undefined};
  const open = installWorkersHost({...installation, protectedValues});
  const missing = await refusal(() => open(options));
  const submit = (client: Client, requestId = 'protected-original') =>
    client.run('SELECT 7 AS n', {format: 'sql', requestId});
  async function denied(client: Client, requestId?: string) {
    try { await submit(client, requestId); }
    catch (error) {
      const outcome = getSubmissionOutcome(error);
      if (outcome?.kind !== 'preparation_failed') throw error;
      return {submissionRef: outcome.submissionRef, code: outcome.problem.code, intentCid: outcome.intentCid};
    }
    throw new Error('Protected Values executed');
  }
  protectedValues.account = valuesAccount('deny');
  const first = await session(await open(options), client => denied(client));
  protectedValues.account = undefined;
  const lost = await refusal(() => open(options));
  protectedValues.account = valuesAccount('allow');
  const changed = await refusal(() => open(options));
  protectedValues.account = valuesAccount('deny');
  const cold = await session(await open(options), async client => {
    const saved = await client.lookupSubmission(first.submissionRef);
    if (saved.kind !== 'preparation_failed') throw new Error(saved.kind);
    return {saved: {submissionRef: saved.submissionRef, code: saved.problem.code, intentCid: saved.intentCid},
      next: await denied(client, 'protected-next')};
  });
  const beforeAllow = {starts: starts.length, cleanups: cleanups.length};
  const allow = installWorkersHost({...installation, protectedValues: {account: valuesAccount('allow')}});
  const result = await session(await allow(options), async client => read(await submit(client)));
  const reopened = await session(await allow(options), async client => read(await client.attach(result.ref)));
  return {missing, lost, changed, first, cold, beforeAllow, result, reopened, starts, cleanups, failures};
}
