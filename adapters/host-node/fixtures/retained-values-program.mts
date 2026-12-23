import assert from 'node:assert/strict';
import type {Client, Execution} from '../../../packages/sdk/index.mjs';

export const retainedValuesResultNames = ['published', 'consumed_a', 'consumed_b'] as const;

export function retainedValuesProgram(rows: readonly object[], filter = 'id >= 2') {
  const consumers = ['a', 'b'].map(name => ({
    id: `consumer_${name}`,
    inputs: {r: {result: {stage: 'source', result: 'out'}}},
    steps: [{from: 'r', select: ['id'], as: 'selected'}],
    results: {out: {from: 'selected', fields: ['id']}},
  }));
  return JSON.stringify({version: 'actql/0.1', id: 'retained-values-chain',
    stages: [{id: 'source', inputs: {}, steps: [
      {values: {schema: {id: {type: 'number', nullable: false}}, rows},
        as: 'seed'},
      {filter, as: 'kept'},
      {select: ['id'], as: 'selected'},
    ], results: {out: {from: 'selected', fields: ['id']}}}, ...consumers],
    results: Object.fromEntries(retainedValuesResultNames.map((name, index) => [name,
      {from: {stage: index === 0 ? 'source' : `consumer_${index === 1 ? 'a' : 'b'}`,
        result: 'out'}}])),
  });
}

export function retainedTextValuesProgram(
  rows: readonly Readonly<{id: number; s?: string | null; note?: string | null}>[],
  {id, field = 's', orderBy}: {id: string; field?: 's' | 'note'; orderBy?: {s: 'asc'} | {id: 'desc'}},
) {
  const document = JSON.parse(retainedValuesProgram(rows, 'true'));
  document.id = id;
  document.stages[0].steps[0].values.schema[field] = {type: 'string', nullable: rows.some(row => row[field] === null)};
  document.stages[0].steps[2].select = ['id', field];
  for (const stage of document.stages) {
    stage.results.out.fields = ['id', field];
    if (orderBy !== undefined) stage.results.out.order_by = [orderBy];
    if (stage.inputs.r) stage.steps[0].select = ['id', field];
  }
  return document;
}

export function retainedStructValuesFixture() {
  const fields = Object.fromEntries(Array.from({length: 65}, (_, index) =>
    [`k${1000 + index}`, {type: 'number', nullable: false}]));
  const payload = (first: number) => Object.fromEntries(Object.keys(fields).map((name, index) =>
    [name, first + index]));
  const first = {id: 1, payload: payload(100)};
  const second = {id: 2, payload: payload(200)};
  const input = JSON.parse(retainedValuesProgram([first, second], 'true'));
  input.id = 'retained-result-schema-progress';
  input.stages[0].steps[0].values.schema.payload = {type: 'object', nullable: false, fields};
  input.stages[0].steps[2].select = ['id', 'payload'];
  for (const stage of input.stages) {
    stage.results.out.fields = ['id', 'payload'];
    stage.results.out.order_by = [{id: 'desc'}];
    if (stage.inputs.r) stage.steps[0].select = ['id', 'payload'];
  }
  return {input, rows: [second, first]};
}

export async function checkRetainedValues(open: () => Promise<Client>, input: Record<string, unknown>,
  expected: readonly object[]) {
  await checkReopenedRetainedValues(open, input, async run => {
    const signal = AbortSignal.timeout(10_000);
    const state = await run.wait({until: 'terminal', signal});
    assert.equal(state.status, 'succeeded');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(Object.keys(state.result_availability ?? {}).sort(), [...retainedValuesResultNames].sort());
    const attempts = (await run.explain({signal})).execution_attempts;
    assert.deepEqual(attempts?.map(value => ({task: value.task, attempt: value.attempt, site: value.site})), [
      {task: 0, attempt: 1, site: 'local'}, {task: 1, attempt: 1, site: 'local'},
      {task: 2, attempt: 1, site: 'local'},
    ]);
    for (const name of retainedValuesResultNames) {
      assert.deepEqual(await run.result(name).all(), expected);
    }
    return {runId: state.run_id, attempts};
  });
}

export async function checkRetainedValuesFailure(open: () => Promise<Client>, input: Record<string, unknown>,
  expectedMessage?: string) {
  await checkReopenedRetainedValues(open, input, async run => {
    const signal = AbortSignal.timeout(10_000);
    const state = await run.wait({until: 'terminal', signal});
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    if (expectedMessage !== undefined) assert.equal(state.terminal_error?.message, expectedMessage);
    const attempts = (await run.explain({signal})).execution_attempts;
    assert.deepEqual(attempts?.map(value => ({task: value.task, attempt: value.attempt, site: value.site})), [
      {task: 0, attempt: 1, site: 'local'},
    ]);
    for (const name of retainedValuesResultNames) {
      await assert.rejects(run.result(name).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    return {runId: state.run_id, attempts, terminalError: state.terminal_error};
  });
}

async function checkReopenedRetainedValues<Observation>(open: () => Promise<Client>, input: Record<string, unknown>,
  observe: (run: Execution) => Promise<Observation>) {
  const original = await open();
  const saved = await (async () => {
    try {
      const submissionRef = original.newSubmission({nonce: 'retained-values'});
      const run = await original.start(input, {submissionRef, signal: AbortSignal.timeout(10_000)});
      return {ref: run.ref, submissionRef, evidence: await observe(run)};
    } finally { await original.close(); }
  })();

  const reopened = await open();
  try {
    const signal = AbortSignal.timeout(10_000);
    const lookup = await reopened.lookupSubmission(saved.submissionRef, {signal});
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, saved.ref);
    const run = await reopened.attach(saved.ref, {signal});
    assert.deepEqual(run.ref, saved.ref);
    assert.deepEqual(await observe(run), saved.evidence);
  } finally { await reopened.close(); }
}
