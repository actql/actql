import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {withinResultDescriptionLimits} from '../../packages/client-wire/index.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {acceptedResumeLookup, cid, resumeOperationRef} from '../../scripts/fixtures/interactive-run-control-vectors.mjs';
import {buildCoreConformance} from './build.mjs';
import {createTestRuntime} from './runtime.mjs';

type StatusObservation = Readonly<{
  status: Readonly<{
    run_id: string;
    status: string;
    revision: number;
    control: Readonly<{revision: number; cancellation_requested: boolean}>;
    result_available: boolean;
  }> | null;
  cause: string | null;
  trace: readonly string[];
  savedRevision: number;
}>;

test('workerd projects the selected original control history through Common', async t => {
  const {source} = await buildCoreConformance();
  const runtime = createTestRuntime(source);
  const found = acceptedResumeLookup();
  const input = {
    reference: canonicalText(resumeOperationRef), history: 'retained',
    receipt: canonicalText(found.receipt), maxNodes: 1000,
  };
  const project = async (options: Partial<typeof input>) => {
    const response = await runtime.dispatchFetch('http://worker.test/core/control-history', {
      method: 'POST', body: JSON.stringify({...input, ...options}),
    });
    assert.equal(response.status, 200, await response.clone().text());
    return response.json();
  };
  try {
    await t.test('original receipt and observation', async () => {
      assert.deepEqual(await project({}), found);
    });
    await t.test('no observation and accepted without a retained receipt', async () => {
      assert.deepEqual(await project({history: 'unobserved', receipt: ''}),
        {state: 'unknown', reason: 'control_operation_unobserved'});
      assert.deepEqual(await project({history: 'unavailable', receipt: ''}),
        {state: 'history_unavailable', reason: 'control_receipt_not_retained'});
    });
    await t.test('node limit includes keys in the whole reply', async () => {
      const maxNodes = Array.from({length: input.maxNodes}, (_, i) => i + 1).find(nodes =>
        withinResultDescriptionLimits(found, {maxNodes: nodes, maxWireBytes: 65536, maxDepth: 32}));
      assert.ok(maxNodes && maxNodes > 1);
      assert.deepEqual(await project({maxNodes}), found);
      assert.deepEqual(await project({maxNodes: maxNodes - 1}), {error: 'RunControlReadLimit'});
      assert.deepEqual(await project({history: 'unobserved', receipt: '', maxNodes: 4}),
        {error: 'RunControlReadLimit'});
    });
    await t.test('foreign reference, revision and manual origin are refused', async () => {
      for (const reference of [
        {...resumeOperationRef, run_ref: {...resumeOperationRef.run_ref, runDefinitionCid: cid('0')}},
        {...resumeOperationRef, accepted_from_revision: resumeOperationRef.accepted_from_revision + 1},
      ]) {
        assert.deepEqual(await project({reference: canonicalText(reference)}),
          {error: 'InvalidClientHostControlOperationLookup'});
      }
      assert.deepEqual(await project({receipt: canonicalText(acceptedResumeLookup(cid('0')).receipt)}),
        {error: 'InvalidClientHostControlOperationLookup'});
    });
  } finally {
    await runtime.dispose();
  }
});

test('shared Run status confirms a lost COMMIT reply inside the original Journal read on workerd', async t => {
  const {source} = await buildCoreConformance();
  const runtime = createTestRuntime(source);
  try {
    for (const [mode, match, savedRevision, confirmed] of [
      ['lost-committed', 'matched', 7, true],
      ['lost-uncommitted', 'mismatched', 6, false],
      ['lost-read-interrupted', 'matched', 7, false],
      ['lost-cancelled', 'matched', 7, true],
    ] as const) {
      await t.test(mode, async () => {
        const response = await runtime.dispatchFetch('http://worker.test/core/status', {method: 'POST', body: mode});
        assert.equal(response.status, 200, await response.clone().text());
        assert.ok(Number(response.headers.get('x-test-scheduler-turns')) > 0);
        const actual = await response.json() as StatusObservation;
        const cancellation = mode === 'lost-cancelled' ? ['cancel'] : [];
        assert.deepEqual(actual.trace, ['read', 'read', 'cas', ...cancellation, 'read-attempt', match, 'release']);
        assert.equal(actual.savedRevision, savedRevision);
        if (confirmed) {
          assert.equal(actual.cause, null);
          assert.ok(actual.status);
          assert.equal(actual.status.run_id, 'saved-manifest-fixture');
          assert.equal(actual.status.status, 'succeeded');
          assert.equal(actual.status.revision, 8);
          assert.equal(actual.status.result_available, true);
          assert.equal(actual.status.control.revision, 3);
          assert.equal(actual.status.control.cancellation_requested, false);
        } else {
          assert.equal(actual.status, null);
          assert.equal(actual.cause, 'COMMIT reply lost');
        }
      });
    }
  } finally {
    await runtime.dispose();
  }
});

test('shared saved Result read preserves acknowledged bytes and the original attempt in workerd', async t => {
  const {source} = await buildCoreConformance();
  const runtime = createTestRuntime(source);
  const opening = ['clock', 'read', 'authorize', 'grant', 'usage', 'clock', 'start'];
  const firstChunk = ['clock', 'open', 'clock', 'chunk'];
  const output = '{"value":7}\n';
  const transfer = [...firstChunk, 'clock', 'write', 'chunk', 'write', 'chunk', 'release', 'finish', 'clock', 'terminal'];
  const failed = [...firstChunk, 'clock', 'write', 'chunk', 'write', 'release', 'clock', 'terminal'];
  try {
    for (const [mode, reply, delivered, state, trace] of [
      ['complete', 'delivered', output, 'succeeded', [...opening, ...transfer]],
      ['retained', 'retained', output, 'succeeded', [...opening, ...transfer, 'clock', 'read', 'authorize']],
      ['reused-grant', 'delivered', output + output, 'succeeded', [...opening, ...transfer, ...opening, ...transfer]],
      ['denied', 'denied', '', undefined, ['clock', 'read', 'authorize']],
      ['cancel', 'cancelled', '{"value":', 'cancelled', [...opening, ...firstChunk, 'clock', 'write', 'release', 'clock', 'terminal']],
      ['cancel-during-read', 'cancelled', '', 'cancelled', [...opening, ...firstChunk, 'release', 'clock', 'terminal']],
      ['start-lost', 'start-unknown', '', 'streaming', [...opening, 'read-attempt']],
      ['terminal-lost', 'recovered', output, 'succeeded', [...opening, ...transfer, 'read-attempt']],
      ['terminal-read-return-lost', 'terminal-read-recovered', output, 'succeeded',
        [...opening, ...transfer, 'read-attempt', 'read-attempt', 'read-attempt']],
      ['terminal-write-unavailable', 'success-recorded', output, 'succeeded', [...opening, ...transfer, 'terminal']],
      ['terminal-write-aborted', 'success-recorded', output, 'succeeded', [...opening, ...transfer, 'terminal']],
      ['terminal-write-conflict', 'terminal-conflict', output, 'streaming', [...opening, ...transfer]],
      ['terminal-retry-conflict', 'terminal-retry-conflict', output, 'streaming', [...opening, ...transfer, 'terminal']],
      ['sink-failed', 'sink-failed', '{"value":7', 'failed', [...opening, ...failed]],
      ['material-return-lost', 'material-return-unknown', '{"value":7', 'failed', [...opening, ...failed]],
      ['material-failure-write-refused', 'material-failure-recorded', '{"value":7', 'failed',
        [...opening, ...failed, 'terminal']],
      ['output-limited', 'output-limited', '', 'failed',
        [...opening, ...firstChunk, 'release', 'clock', 'terminal']],
      ['invalid-chunk-bound', 'invalid-chunk-bound', '', undefined, []],
      ['failure-write-refused', 'failure-recorded', '{"value":7', 'failed', [...opening, ...failed, 'terminal']],
    ] as const) {
      const name = mode === 'complete' ? 'public Result delivers the original saved row on workerd' : mode;
      await t.test(name, async () => {
        const response = await runtime.dispatchFetch('http://worker.test/core/read', {method: 'POST', body: mode});
        assert.equal(response.status, 200, await response.clone().text());
        const turns = Number(response.headers.get('x-test-scheduler-turns'));
        assert.equal(turns > 0, [...trace].includes('chunk'));
        const actual = await response.json() as {
          reply: string; output: string; trace: string[]; records: string[];
          usage: null | {use_count: number};
          record: null | {state: string; confirmed_byte_count: number; delivered_sha256?: string;
            possible_unconfirmed_max_bytes?: number; result_delivery_receipt_cid?: string};
        };
        assert.equal(actual.reply, reply);
        assert.equal(actual.output, delivered);
        assert.deepEqual(actual.trace, trace);
        if (mode === 'complete') {
          assert.equal(actual.trace.filter(event => event === 'start').length, 1);
          assert.equal(actual.trace.filter(event => event === 'open').length, 1);
          assert.deepEqual(actual.records, ['streaming', 'succeeded']);
          assert.equal(runtime.outboundAttempts, 0);
        }
        assert.equal(actual.record?.state, state);
        assert.equal(actual.usage?.use_count ?? 0, state === undefined ? 0 : mode === 'reused-grant' ? 2 : 1);
        if (actual.record !== null) {
          const recordedBytes = state === 'streaming' ? 0 : Buffer.byteLength(mode === 'reused-grant' ? output : delivered);
          assert.equal(actual.record.confirmed_byte_count, recordedBytes);
          if (state === 'succeeded') {
            assert.equal(actual.record.delivered_sha256, createHash('sha256').update(output).digest('hex'));
            assert.match(actual.record.result_delivery_receipt_cid ?? '', /^sha256:[a-f0-9]{64}$/u);
          } else {
            assert.equal(actual.record.result_delivery_receipt_cid ?? null, null);
            assert.equal(actual.record.possible_unconfirmed_max_bytes ?? null, state === 'failed' && mode !== 'output-limited' ? 2 : null);
          }
        }
      });
    }
  } finally {
    await runtime.dispose();
  }
});

test('workerd Check exposes only aliases confirmed by the authorized Catalog', async () => {
  const wire = JSON.parse(await readFile(new URL('../host-node/fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  const {source} = await buildCoreConformance();
  const runtime = createTestRuntime(source);
  try {
    const reply = await runtime.dispatchFetch('http://worker.test/core/resource-aliases', {method: 'POST',
      body: JSON.stringify({environment: canonicalText(wire), environmentCid: wire.evidence_bundle_cid,
        sourceRef: wire.connector_capabilities[0].source_ref, viewCid: wire.source_views[0].contract_cid,
        catalogCid: wire.connector_catalogs[0].catalog_cid})});
    assert.equal(reply.status, 200, await reply.clone().text());
    assert.deepEqual(await reply.json(), [
      [0],    // The Catalog confirms the matching view, even with its view CID followed by an unknown one.
      [],     // An authorized but unconfirmed view stays hidden.
      [],     // No current authorization.
      [0, 1], // This installed source has no Catalog requirement.
    ]);
  } finally {
    await runtime.dispose();
  }
});
