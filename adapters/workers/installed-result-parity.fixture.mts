import type {Client, Execution} from '@actql/sdk';
import {
  crossJoinDocument, groupedJoinDocument, valuesDeriveDocument,
} from '../../scripts/fixtures/native-workerd-relations.mjs';
import {type WorkerdHostInstallation, installWorkersHost} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
import {observedPublication} from './installed-journal-observer.fixture.mjs';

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
  return {status, rows, tasks, artifactCid: description.resultArtifactCid, publication: observedPublication(run.ref)};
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

function observeStarts(originals: WorkerdHostInstallation['originals']) {
  const starts: Execution['ref'][] = [];
  const open = installWorkersHost(testInstallation(originals, (event, details) => {
    if (event === 'physical_start_reserved') starts.push((details as {ref: Execution['ref']}).ref);
  }));
  return {starts, open};
}

async function snapshot(run: Execution) {
  const {status, ...result} = await read(run);
  return {ref: run.ref, runId: status.run_id, revision: status.revision, control: status.control, result};
}

export async function exerciseParity(originals: WorkerdHostInstallation['originals']) {
  const {starts, open} = observeStarts(originals);
  return session(await open(options), async client => {
    const values = await start(client, valuesDeriveDocument, 'installed-values');
    const valuesResult = await read(values);
    const cross = await start(client, crossJoinDocument, 'installed-cross-join');
    const crossResult = await read(cross);
    const grouped = await start(client, groupedJoinDocument, 'installed-grouped-join');
    const groupedResult = await read(grouped);

    const startsBeforeRetry = starts.slice();
    const retry = await readAfterCancellation(cross, values);
    const startsAfterRetry = starts.slice();

    const limited = JSON.parse(groupedJoinDocument);
    limited.stages[2].steps[1].join.max_output_rows = 1;
    const bounded = await start(client, JSON.stringify(limited), 'installed-grouped-join-row-limit');
    const status = await wait(bounded);
    const refused = await resultRefusal(() => bounded.result('answer').all());
    const capacity = {status, refused, publication: observedPublication(bounded.ref) ?? null};

    return {valuesResult, crossResult, groupedResult, retry, startsBeforeRetry, startsAfterRetry,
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
  const restored = await session(await open(options), async client => {
    const changed = {...original.ref, runDefinitionCid: 'sha256:' + 'c'.repeat(64)};
    const denied = await refusal(() => client.attach(changed));
    return {denied, snapshot: await snapshot(await client.attach(original.ref))};
  });
  return {original, restored, starts};
}

export default {async fetch(request: Request) {
  if (new URL(request.url).pathname === '/reopen') return Response.json(await reopenRelation(await request.json()));
  return Response.json(await exerciseParity(await request.json()));
}};
