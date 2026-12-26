import {getSubmissionOutcome, type Client, type Execution} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';

export const options = {mode: 'local', owner: 'local', durability: 'volatile'} as const;

export async function refusal(operation: () => Promise<unknown>) {
  try { await operation(); }
  catch (error) {
    if (error instanceof Error && 'code' in error && !('cleanupPending' in error && error.cleanupPending)) return error.code;
    throw error;
  }
  throw new Error('Expected refusal');
}

async function read(run: Execution) {
  const waited = await run.wait({signal: AbortSignal.timeout(15000)});
  const status = await run.status();
  if (status.status !== waited.status) throw new Error('Run state changed after termination');
  const plan = (await run.plan()).plan_view;
  const step = plan.logical_map.steps.find(candidate => candidate.ports.some(port =>
    port.role === 'output' && port.carrier === 'relation'));
  if (!step) throw new Error('No output step');
  const sample = await run.sample({step: {by: 'id', step_id: step.step_id}, role: 'output'});
  return {ref: run.ref, status: status.status, sample, rows: await run.result('main').all()};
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

export async function exercise(originals: WorkerdHostInstallation['originals']) {
  let starts = 0;
  const installation = testInstallation(originals, name => {
    if (name === 'physical_start_reserved') starts++;
  });
  const install = () => installWorkersHost(installation);
  const open = install();
  const owner = await open(options);
  const original = await session(owner, async client => {
    const aborted = await refusal(() => client.startSource('SELECT 5 AS n',
      {format: 'sql', requestId: 'before-start', signal: AbortSignal.abort()}));
    const controller = new AbortController();
    const pending = client.startSource('SELECT 6 AS n',
      {format: 'sql', requestId: 'immediate-stop', signal: controller.signal});
    controller.abort();
    const stopped = await refusal(() => pending);
    const startsBeforeSubmission = starts;
    const run = await client.startSource('SELECT 7 AS n', {format: 'sql', requestId: 'workerd-original'});
    const issued = getSubmissionOutcome(run);
    if (issued?.kind !== 'ready') throw new Error('Missing original admission');
    const result = await read(run);
    // The original connection is still leased. Session cleanup retries the
    // same owner after the client returns it, without repeating consumption.
    const closeWhileLeased = await refusal(() => owner.close());
    return {result, submissionRef: issued.submissionRef, admission: issued.admission,
      durability: client.profile.durability, aborted, stopped, startsBeforeSubmission, closeWhileLeased};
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
  return {original, reopened, starts, closed, foreign};
}

export default {async fetch(request: Request) {
  return Response.json(await exercise(await request.json()));
}};
