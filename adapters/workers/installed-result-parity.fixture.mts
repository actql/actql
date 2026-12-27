import type {Client, Execution} from '@actql/sdk';
import {
  crossJoinDocument, groupedJoinDocument, valuesDeriveDocument,
} from '../../scripts/fixtures/native-workerd-relations.mjs';
import {type WorkerdHostInstallation, installWorkersHost} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
import {reopenNamedResults} from './installed-named-results.fixture.mjs';
import {durableSiteCase} from './durable-site.fixture.mjs';
import {forgetObservedPublication, holdNextJournalClose, observedPublication, observeNextStaticPlan,
  pauseNextDeliveryFinish} from './installed-journal-observer.fixture.mjs';

function start(client: Client, document: string, requestId: string) {
  return client.startSource(document, {format: 'json', requestId});
}

function wait(run: Execution) {
  return run.wait({signal: AbortSignal.timeout(15000)});
}

async function resultRefusal(operation: () => Promise<unknown>) {
  try {await operation();}
  catch (error) {
    if (!(error instanceof Error) || !('code' in error) || !('rowsYielded' in error)) throw error;
    return {code: error.code, rowsYielded: error.rowsYielded};
  }
  throw new Error('Expected Result refusal');
}

async function read(run: Execution) {
  const status = await wait(run);
  if (status.status !== 'succeeded') throw new Error(JSON.stringify(status));
  const answer = run.result('answer');
  const rows = await answer.all();
  const description = await answer.describe();
  const tasks = (await run.plan()).execution_attempts?.map(task => task.task);
  const columns = description.columns.map(({name, contract}) => ({name, type: contract.type, nullable: contract.nullable}));
  return {status, rows, tasks, columns, artifactCid: description.resultArtifactCid,
    publication: observedPublication(run.ref)};
}

async function readAfterCancellation(cross: Execution, values: Execution) {
  const answer = cross.result('answer');
  const bounded = await resultRefusal(() => answer.all({maxRows: 1}));
  const cancellation = new AbortController();
  const stopped = answer.rows({signal: cancellation.signal});
  const iterator = stopped[Symbol.asyncIterator]();
  const first = await iterator.next();
  cancellation.abort();
  const [refused, siblingRows] = await Promise.all([
    resultRefusal(() => iterator.next()), values.result('answer').all(),
  ]);
  const delivery = await answer.deliveryAttempt(stopped.attemptId);
  const rows = await answer.all();
  const originalDelivery = await answer.deliveryAttempt(stopped.attemptId);
  const statuses = await Promise.all([cross.status(), values.status()]);
  return {first, bounded, refused, siblingRows, delivery, originalDelivery, rows, statuses};
}

async function readAfterDirectReturn(run: Execution) {
  const answer = run.result('answer');
  pauseNextDeliveryFinish();
  const reader = answer.rows();
  const iterator = reader[Symbol.asyncIterator]();
  const first = await iterator.next();
  if (!iterator.return) throw new Error('Result iterator has no return operation');
  const returned = await iterator.return();
  const next = await iterator.next();
  const delivery = await answer.deliveryAttempt(reader.attemptId);
  return {first, returned, next, delivery, snapshot: await snapshot(run)};
}

function observeStarts(originals: WorkerdHostInstallation['originals']) {
  const starts: Execution['ref'][] = [];
  const returns: {ref: Execution['ref']; resourceUsage: Record<string, string>}[] = [];
  const open = installWorkersHost(testInstallation(originals, (event, details) => {
    if (event === 'physical_start_reserved') starts.push((details as {ref: Execution['ref']}).ref);
    if (event === 'dispatch_cleanup_completed') returns.push(details as (typeof returns)[number]);
  }));
  return {starts, returns, open};
}

async function snapshot(run: Execution) {
  const {status, ...result} = await read(run);
  return {ref: run.ref, runId: status.run_id, revision: status.revision, control: status.control, result};
}

export async function exerciseParity(originals: WorkerdHostInstallation['originals']) {
  const {starts, returns, open} = observeStarts(originals);
  return session(await open(options), async client => {
    const values = await start(client, valuesDeriveDocument, 'installed-values');
    const valuesResult = await read(values);
    const cross = await start(client, crossJoinDocument, 'installed-cross-join');
    const crossResult = await read(cross);
    const grouped = await start(client, groupedJoinDocument, 'installed-grouped-join');
    const groupedResult = await read(grouped);

    const startsBeforeRetry = starts.slice();
    const retry = await readAfterCancellation(cross, values);
    const directReturn = await readAfterDirectReturn(cross);
    const startsAfterRetry = starts.slice();

    const limited = JSON.parse(groupedJoinDocument);
    limited.stages[2].steps[1].join.max_output_rows = 1;
    const bounded = await start(client, JSON.stringify(limited), 'installed-grouped-join-row-limit');
    const status = await wait(bounded);
    const refused = await resultRefusal(() => bounded.result('answer').all());
    const capacity = {status, refused, publication: observedPublication(bounded.ref) ?? null};

    return {valuesResult, crossResult, groupedResult, retry, directReturn, startsBeforeRetry, startsAfterRetry, returns,
      starts, refs: {values: values.ref, cross: cross.ref, grouped: grouped.ref, bounded: bounded.ref}, capacity};
  });
}

export async function reopenRelation({originals, document}: {
  originals: WorkerdHostInstallation['originals']; document: string;
}) {
  const {starts, open} = observeStarts(originals);
  const original = await session(await open(options), async client => {
    const run = await start(client, document, 'relation');
    return snapshot(run);
  });
  const discardedOriginalObservation = forgetObservedPublication(original.ref) &&
    observedPublication(original.ref) === undefined;
  const restored = await session(await open(options), async client => {
    const changed = {...original.ref, runDefinitionCid: 'sha256:' + 'c'.repeat(64)};
    const denied = await refusal(() => client.attach(changed));
    const reopened = await snapshot(await client.attach(original.ref));
    return {denied, snapshot: reopened, publicationFromJournal: observedPublication(original.ref, 'answer', true)};
  });
  return {original, discardedOriginalObservation, restored, starts};
}

export async function retryJournalClose(originals: WorkerdHostInstallation['originals']) {
  const {starts, open} = observeStarts(originals);
  const owner = await open(options);
  const client = await owner.connect();
  let original;
  try {
    original = await snapshot(await start(client, valuesDeriveDocument, 'retry-journal-close'));
  } finally {
    await client.close();
  }
  const held = holdNextJournalClose();
  const pending = await refusal(() => owner.close());
  const before = held.observed();
  const fenced = await refusal(() => owner.connect());
  const sibling = observeStarts(originals);
  let independent;
  let whileSiblingReturned;
  let recovery;
  try {
    independent = await session(await sibling.open(options), async client =>
      snapshot(await start(client, valuesDeriveDocument, 'independent-of-busy-journal')));
    whileSiblingReturned = held.observed();
  } finally {
    held.release();
    recovery = (await Promise.allSettled([owner.close(), owner.close()]))
      .map(reply => reply.status);
  }
  const after = held.observed();
  const restored = await session(await open(options), async client => snapshot(await client.attach(original.ref)));
  return {original, restored, pending, fenced, before, whileSiblingReturned, recovery, after, starts,
    independent, siblingStarts: sibling.starts};
}

const capturedFetch = globalThis.fetch.bind(globalThis);

async function auditStaticPlan({originals, outbound}: {
  originals: WorkerdHostInstallation['originals'];
  outbound?: 'unchecked' | 'caught';
}) {
  const {starts, open} = observeStarts(originals);
  return session(await open(options), async client => {
    let plans = 0;
    let attempted: Promise<void> | undefined;
    observeNextStaticPlan(() => {
      plans++;
      if (outbound) {
        const request = async () => {
          const response = await capturedFetch('https://must-not-resolve.invalid/');
          await response.body?.cancel();
          if (outbound === 'caught' && !response.ok) throw new Error('PlanningOutboundDenied');
        };
        attempted = outbound === 'caught' ? request().catch(() => {}) : request();
      }
    });
    const plan = await client.plan('SELECT 7 AS n', {format: 'sql'});
    await attempted;
    if (!('logical_map' in plan)) throw new Error('ExpectedRelationPlan');
    return {steps: plan.logical_map.steps, providerIo: plan.provider_io, plans, starts};
  });
}

export default {async fetch(request: Request) {
  const path = new URL(request.url).pathname;
  if (path === '/reopen') return Response.json(await reopenRelation(await request.json()));
  if (path === '/named-results') return Response.json(await reopenNamedResults(await request.json()));
  if (path === '/plan-audit') return Response.json(await auditStaticPlan(await request.json()));
  if (path === '/retry-close') return Response.json(await retryJournalClose(await request.json()));
  if (path === '/durable-site') {
    return new Response(JSON.stringify(durableSiteCase(), (_, item) => typeof item === 'bigint' ? String(item) : item));
  }
  return Response.json(await exerciseParity(await request.json()));
}};
