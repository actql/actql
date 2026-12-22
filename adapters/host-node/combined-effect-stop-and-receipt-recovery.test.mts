import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test from 'node:test';
import type {RunReference} from '../../packages/sdk/index.mjs';
import {observeLegacyModelDatabaseOpens} from '../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {localSqliteCombinedFormat, localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';

const cleanup = new URL('./client-dispatch-cleanup.mjs', import.meta.url).href;
let observeReceipt: ((receipt: object) => void) | undefined;
const receiver = import.meta.url + '?stop-receipt-probe';
const commonRuntime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href;
const reconciliationReceiver = import.meta.url + '?recorded-effect-reconciliation-probe';
let reconciliationProbe: Readonly<{selected(): void; beforeReconcile(): Promise<void>}> | undefined;
// Observe the original receipt at the proof boundary; the real check and the
// real Journal write still run in the installed Host.
const hooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  if (resolved.url === cleanup && context.parentURL !== receiver) {
    return {...resolved, url: receiver, shortCircuit: true};
  }
  if (resolved.url === commonRuntime && context.parentURL !== reconciliationReceiver) {
    return {...resolved, url: reconciliationReceiver, shortCircuit: true};
  }
  return resolved;
}, load(url, context, next) {
  if (url === reconciliationReceiver) return {format: 'module', shortCircuit: true, source: `
    import {clientRunNodeEffectReconciliation as reconcile} from ${JSON.stringify(commonRuntime)};
    export * from ${JSON.stringify(commonRuntime)};
    export function clientRunNodeEffectReconciliation(owner, key, readOnly, installed, ports) {
      return reconcile(owner, key, readOnly, installed, {...ports, prepare() {
        const read = ports.prepare();
        return {...read, read_saved(select) {
          const selection = read.read_saved(select);
          probe.selected();
          return selection;
        }, reconcile(target) {
          const pending = probe.beforeReconcile();
          return pending === undefined ? read.reconcile(target) : pending.then(() => read.reconcile(target));
        }};
      }});
    }
    export const probe = {selected() {}, beforeReconcile() {}};
  `};
  if (url !== receiver) return next(url, context);
  return {format: 'module', shortCircuit: true, source: `
    import {matchesSettledDispatchExecution as original} from ${JSON.stringify(cleanup)};
    export * from ${JSON.stringify(cleanup)};
    export function matchesSettledDispatchExecution(receipt, execution) {
      const matches = original(receipt, execution);
      if (matches) exportsToTest.observe(receipt);
      return matches;
    }
    export const exportsToTest = {observe() {}};
  `};
}});
const {exportsToTest} = await import(receiver) as {exportsToTest: {observe(receipt: object): void}};
exportsToTest.observe = receipt => observeReceipt?.(receipt);
const {probe} = await import(reconciliationReceiver) as
  {probe: {selected(): void; beforeReconcile(): Promise<void> | undefined}};
probe.selected = () => reconciliationProbe?.selected();
probe.beforeReconcile = () => reconciliationProbe?.beforeReconcile();
const {effectProgram} = await import('../connectors/salesforce/test/installed-salesforce-provider.fixture.mjs');
test.after(() => hooks.deregister());

test('Effect publication keeps Store exceptions and issues no receipt while waiting', async () => {
  const {clientCompleteEffectRunPublication: complete} =
    await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const waiting = Object.freeze({status: 'waiting', dispatched: 0});
  const progress = Object.freeze({status: 'interrupted', dispatched: 0});
  const receipt = Object.freeze({receipt: 'original'});
  const issue = async () => receipt;
  assert.deepEqual(await complete(waiting,
    () => assert.fail('Issued a receipt before the Effect finished'),
    () => assert.fail('Published before the Effect finished')), {status: 'waiting', progress: waiting});
  for (const code of ['EffectfulRunNeedsReconciliation', 'EffectfulRunFailed', 'StoreFailure']) {
    const failure = Object.assign(new Error(code), {code});
    await assert.rejects(complete(progress, issue, async issued => {
      assert.equal(issued, receipt);
      throw failure;
    }), (cause: unknown) => cause === failure);
    await assert.rejects(complete(progress, async () => { throw failure; },
      () => assert.fail('Published after receipt issuance failed')),
    (cause: unknown) => cause === failure);
  }

  const otherFailure = new Error('Original publication failure');
  await assert.rejects(complete(progress, issue, () => { throw otherFailure; }),
    (cause: unknown) => cause === otherFailure);
});

const firstId = 'a00000000000001';
const secondId = 'a00000000000002';
const deadline = () => AbortSignal.timeout(10_000);
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
function binding(values: unknown[], position: number): unknown {
  const first = values[0];
  return typeof first === 'object' && first !== null
    ? Reflect.get(first, `?${position}`) : values[position - 1];
}


function effectPublicationIndex(journal: DatabaseSync, ref: RunReference) {
  return journal.prepare(`SELECT revision, body FROM actql_records WHERE namespace = 'public_index'
    AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
    AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`)
    .all(ref.authorityScopeCid, ref.runDefinitionCid);
}
