// Conformance only. No product entry imports this fixture-backed driver.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import { runFixedCompute, matchesFixedCompute, releaseFixedCompute } from '../fixed-compute.mjs';
import { runFixedHostCompute, runRetainedFixedHostCompute, consumeRetainedComputeInput,
  importRetainedComputeInput } from '../host.mjs';

type Runtime = {
  ownedFixedCreate(producer: unknown, output: unknown, ...contracts: string[]): unknown;
  ownedFixedConfiguration(fixed: unknown): unknown;
  ownedFixedRetainedCid(fixed: unknown, output: unknown): string;
  ownedFixedRetainedInput(fixed: unknown, output: unknown): Parameters<typeof consumeRetainedComputeInput>[1];
  ownedFixedConsumeOutput(fixed: unknown, output: unknown): string;
  ownedFixedRowCount(fixed: unknown): number;
  ownedFixedColumnCount(fixed: unknown): number;
  ownedFixedSql(fixed: unknown, role: number): string;
  ownedFixedParameter(fixed: unknown, row: number, column: number, query: boolean): string;
  ownedFixedBegin(fixed: unknown, fields: string, rows: number): boolean;
  ownedFixedAccept(fixed: unknown, rows: number, columns: string): boolean;
  ownedFixedFinish(fixed: unknown): boolean;
  ownedFixedRows(fixed: unknown): string;
  ownedFixedLocalCid(fixed: unknown): string;
  ownedFixedAbort(fixed: unknown): unknown;
};
type Limits = Parameters<typeof runFixedHostCompute>[1];
type FixedPort = Parameters<typeof runFixedCompute>[0];
type Consume = Parameters<typeof runFixedCompute>[3];
type Result = Awaited<ReturnType<typeof runFixedCompute>>;
type Cleanup = {cleanupHandle?: {retry(): unknown}};

const hash = (value: unknown) => `sha256:${createHash('sha256').update(JSON.stringify(value)).digest('hex')}`;

export async function exerciseOwnedFixedTransport(moon: Runtime, producer: unknown, output: unknown, contracts: readonly string[],
  limits: Limits, expectedIds: readonly number[]) {
  const create = () => moon.ownedFixedCreate(producer, output, ...contracts);
  const configured = create();
  const setup = moon.ownedFixedConfiguration(configured);
  const hostLimits = { maxRows: 100, maxCells: 1000 };
  const expectedCid = hash(expectedIds.map(id => ({ id })));
  const retained = await runRetainedFixedHostCompute(setup, limits, hostLimits, {
    parentDirectory: tmpdir(), maxFrameBytes: 4096,
    wire: { max_bytes: 100000, max_nodes: 10000, max_depth: 100, max_columns: 10, max_order_work: 10000 },
  }).catch(async error => { await (error as Cleanup)?.cleanupHandle?.retry(); throw error; });
  const retainedOutput = retained.output() as object;
  try {
    assert.equal(moon.ownedFixedRetainedCid(configured, retainedOutput), expectedCid);
    assert.equal(moon.ownedFixedRetainedCid(create(), retainedOutput), 'null');
    // Local requires an explicit conversion; no hidden all-row fallback.
    assert.equal(moon.ownedFixedConsumeOutput(configured, retainedOutput), 'null');
    assert.equal((retained.storageUsage() as {holdings: number}).holdings, 1);
    assert.equal((retained.storageUsage() as {admittedWriteBytes: number}).admittedWriteBytes,
      Buffer.byteLength(JSON.stringify(expectedIds.map(id => ({ id })))));
    const read = moon.ownedFixedRetainedInput(configured, retainedOutput);
    assert.ok(read);
    let text = '';
    await consumeRetainedComputeInput(retainedOutput, read, bytes => { text += (bytes as Buffer).toString('utf8'); });
    assert.equal(text, JSON.stringify(expectedIds.map(id => ({ id }))));
    await assert.rejects(consumeRetainedComputeInput(retainedOutput, null, () => {}), {
      code: 'RetainedInputUnavailable',
    });
    const conversionLimits = {
      maxRows: 100, maxBatchBytes: 4096,
      values: { max_nodes: 10000, max_text_bytes: 100000, max_depth: 10, max_work: 200000 },
      wire: { max_bytes: 100000, max_nodes: 10000, max_depth: 10, max_columns: 10, max_order_work: 10000 },
      row: { max_bytes: 4096, max_nodes: 100, max_depth: 10, max_text_bytes: 4096 },
      frames: { maxBytes: 100000, maxRows: 100, maxRowBytes: 4096, maxDepth: 10, maxFrameBytes: 4096 },
    };
    const imported = await importRetainedComputeInput(retainedOutput, read, conversionLimits);
    assert.equal(moon.ownedFixedConsumeOutput(configured, imported), expectedCid);
    // A failed conversion cannot revoke the independent source result.
    await assert.rejects(importRetainedComputeInput(retainedOutput, read, {
      ...conversionLimits, frames: { ...conversionLimits.frames, maxBytes: 1 },
    }));
    assert.equal(moon.ownedFixedRetainedCid(configured, retainedOutput), expectedCid);
    const cancelledImport = new AbortController();
    cancelledImport.abort();
    await assert.rejects(importRetainedComputeInput(retainedOutput, read, conversionLimits, cancelledImport.signal));
  } finally {
    retained.close();
    assert.equal(retained.cleanupHandle!.status().pending, true);
    await retained.cleanupHandle!.retry();
  }
  assert.equal(retained.cleanupHandle!.status().pending, false);
  assert.equal(retained.storageUsage()!.reservedBytes, 0);
  assert.equal(moon.ownedFixedRetainedCid(configured, retainedOutput), 'null');
  const forbidden = () => assert.fail('fixed Host used caller replacement');
  const actual = await runFixedHostCompute(setup, { ...limits,
    verifier: forbidden, verify: forbidden, sql: forbidden,
    runtime: { computeHostOpen: forbidden },
  } as unknown as Limits, hostLimits);
  const actualOutput = actual.output();
  assert.equal(moon.ownedFixedConsumeOutput(configured, actualOutput), expectedCid);
  assert.equal(actual.usage.statements, actual.importedRows + 2);
  const foreign = create();
  assert.equal(moon.ownedFixedConsumeOutput(foreign, actualOutput), 'null');
  const again = await runFixedHostCompute(setup, limits, hostLimits);
  actual.close();
  actual.close();
  assert.throws(() => actual.output(), { code: 'ReleasedCompute' });
  assert.equal(moon.ownedFixedConsumeOutput(configured, actualOutput), 'null');
  assert.equal(moon.ownedFixedConsumeOutput(configured, again.output()), expectedCid);
  again.close();
  if (moon.ownedFixedRowCount(configured) > 0) {
    await assert.rejects(runFixedHostCompute(setup, limits, { maxRows: 0, maxCells: 1000 }), { code: 'ImportRows' });
  }
  const cancelled = new AbortController();
  cancelled.abort();
  await assert.rejects(runFixedHostCompute(setup, limits, hostLimits, cancelled.signal));
  const retried = await runFixedHostCompute(setup, limits, hostLimits);
  assert.equal(moon.ownedFixedConsumeOutput(configured, retried.output()), expectedCid);
  retried.close();
  const accepted = (value: unknown) => { if (!value) throw new Error('OwnedFixedReceiverRejected'); };
  async function receive(maxRows: number, signal?: AbortSignal, onChunk?: () => void) {
    const fixed = create();
    let result: Result | undefined;
    let begun = false;
    let parameterReads = 0;
    const port = Object.freeze<FixedPort>({
      importCount: () => 1,
      rowCount: () => moon.ownedFixedRowCount(fixed),
      columnCount: () => moon.ownedFixedColumnCount(fixed),
      createSql: () => moon.ownedFixedSql(fixed, 0),
      insertSql: () => moon.ownedFixedSql(fixed, 1),
      parameter(_input, row, column) {
        parameterReads++;
        return JSON.parse(moon.ownedFixedParameter(fixed, row, column, false));
      },
      querySql: () => moon.ownedFixedSql(fixed, 2),
      queryParameters: () => [JSON.parse(moon.ownedFixedParameter(fixed, 0, 0, true))],
    });
    const begin = (fields: Parameters<Consume>[0]['fields']) => {
      accepted(moon.ownedFixedBegin(fixed, JSON.stringify(fields), maxRows));
      begun = true;
    };
    const consume: Consume = chunk => {
      assert.equal(matchesFixedCompute(result, port, consume), false);
      if (!begun) begin(chunk.fields);
      accepted(moon.ownedFixedAccept(fixed, chunk.rowCount, JSON.stringify(chunk.columns)));
      assert.equal(moon.ownedFixedRows(fixed), 'null'); // not sealed during execution
      onChunk?.();
    };
    try {
      result = await runFixedCompute(port, limits, { maxRows: 100, maxCells: 1000 }, consume, signal);
      assert.equal(matchesFixedCompute(result, port, consume), true);
      assert.equal(matchesFixedCompute({ ...result }, port, consume), false);
      assert.equal(matchesFixedCompute(result, { ...port }, consume), false);
      if (!begun) begin(result.value.fields);
      accepted(moon.ownedFixedFinish(fixed));
      assert.equal(parameterReads, result.value.importedCells);
      assert.equal(result.usage.statements, result.value.importedRows + 2);
      // These are provisional, admitted rows, NOT a successful Compute output.
      assert.deepEqual(JSON.parse(moon.ownedFixedRows(fixed)), expectedIds);
      assert.equal(moon.ownedFixedLocalCid(fixed), hash(expectedIds.map(id => ({ id }))));
      return { fixed, close() {
        releaseFixedCompute(result!);
        moon.ownedFixedAbort(fixed);
        assert.equal(matchesFixedCompute(result, port, consume), false);
        assert.equal(moon.ownedFixedRows(fixed), 'null');
      } };
    } catch (error) {
      if (result !== undefined) releaseFixedCompute(result);
      moon.ownedFixedAbort(fixed);
      assert.equal(moon.ownedFixedRows(fixed), 'null');
      throw error;
    }
  }
  if (expectedIds.length) {
    for (const maxRows of [0, expectedIds.length - 1]) {
      await assert.rejects(receive(maxRows), /OwnedFixedReceiverRejected/);
    }
    const cancel = new AbortController();
    await assert.rejects(receive(100, cancel.signal, () => cancel.abort()));
  }
  const first = await receive(expectedIds.length);
  const second = await receive(100);
  first.close();
  assert.deepEqual(JSON.parse(moon.ownedFixedRows(second.fixed)), expectedIds);
  second.close();
  const unstarted = create();
  return () => {
    assert.equal(moon.ownedFixedLocalCid(unstarted), 'null');
    assert.equal(moon.ownedFixedParameter(unstarted, 0, 0, false), 'null');
    assert.equal(moon.ownedFixedBegin(unstarted, JSON.stringify([{ name: 'id', type: { id: 'DOUBLE' } }]), 100), false);
  };
}
