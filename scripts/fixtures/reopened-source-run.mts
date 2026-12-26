import assert from 'node:assert/strict';
import type {Client, RunReference} from '@actql/node';

type AttachedRun = Awaited<ReturnType<Client['attach']>>;
type ColdRead = Pick<AttachedRun, 'ref' | 'status' | 'result'>;

export async function assertReopenedSourceRun(
  run: ColdRead,
  original: {ref: RunReference; run_definition: string},
  expected: {status: 'succeeded'; rows: readonly unknown[]} | {status: 'needs_reconciliation'},
) {
  // Use the definition captured by the producer before it exited. A replay or
  // explicit reconciliation could otherwise hide a stale ordinary status.
  const definition = JSON.parse(original.run_definition);
  assert.deepEqual(run.ref, original.ref);
  assert.equal(definition.run_definition_cid, run.ref.runDefinitionCid);
  assert.equal(typeof definition.run_id, 'string');
  const state = await run.status();
  assert.equal(state.run_id, definition.run_id);
  assert.equal(state.status, expected.status);
  if (expected.status === 'succeeded') {
    assert.equal(state.result_available, true);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await run.result('joined').all(), expected.rows);
  } else {
    assert.equal(state.control?.physical_stop, 'unknown');
    assert.equal(state.result_available, false);
    assert.deepEqual(state.next_action, {kind: 'reconcile_run', reason: 'execution_unknown'});
    await assert.rejects(run.result('joined').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  }
  return state;
}
