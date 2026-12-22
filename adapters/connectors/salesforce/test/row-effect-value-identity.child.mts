// One value-identity scenario of the installed row Effect, run as a node:test
// file with `--experimental-test-module-mocks`
// (installed-salesforce-effect.test.mjs runs it). The real Salesforce write
// driver is wrapped so that one fact it reports differs from the Program or
// the provider's reply only by Unicode normalization:
// - `value`: the request's value is reported composed; the Program's is
//   decomposed.
// - `target`: the request's target is reported composed; the Program's
//   selector is decomposed.
// - `outcome`: the provider's failure outcome carries decomposed text and
//   CRLF, which the combined Journal must keep exactly. The key cases
//   also recover the saved HTTP response across a Host restart.
import assert from 'node:assert/strict';
import {sign} from 'node:crypto';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {mock} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {observeEffectInput} from '../../../../scripts/fixtures/observe-effect-input-retirement.mjs';
import type * as DriverModule from '../host/salesforce-write-driver.mjs';

const scenario = process.env.ACTQL_ROW_VALUE_SCENARIO;
const decomposed = 'é';
const composed = 'é';
const driverUrl = new URL('../host/salesforce-write-driver.mjs',
  import.meta.url).href;
const realDriver = await import(`${driverUrl}?unwrapped`) as typeof DriverModule;
type Driver = ReturnType<typeof realDriver.salesforceWriteDriver>;
type ProjectionError = {outcome: {error: Record<string, unknown>}};
const projectedOutcomes: ProjectionError['outcome'][] = [];
const keyScenario = scenario === 'outcome-keys' ||
  scenario === 'outcome-single-key';
const exactDetails = scenario === 'outcome-single-key'
  ? {[`${decomposed}\r\n`]: `${decomposed}\r\nvalue`}
  : {[composed]: 'composed', [decomposed]: 'decomposed',
    '\r': 'CR', '\n': 'LF', '\r\n': 'CRLF',
    nested: [{$json: {[composed]: `${composed}\n`,
      [decomposed]: `${decomposed}\r\n`}}]};
let interruptAfterResponse = keyScenario;
const prefixed = <T,>(prefix: string, value: T) => typeof value === 'string'
  ? `${prefix}${value}` : value;
const unprefixed = (value: string) => typeof value === 'string' &&
  value.startsWith(decomposed) ? value.slice(decomposed.length) : value;

mock.module(driverUrl, {namedExports: {...realDriver,
  salesforceWriteDriver(options: Parameters<typeof realDriver.salesforceWriteDriver>[0]) {
    const driver = realDriver.salesforceWriteDriver(options);
    if (scenario === 'value') {
      return Object.freeze({...driver, requestFacts(request: Parameters<Driver['requestFacts']>[0]) {
        const facts = driver.requestFacts(request);
        return {...facts, value: Object.fromEntries(Object.entries(
          facts.value as Record<string, unknown>).map(([key, item]) => [key, typeof item === 'string'
          ? item.normalize('NFC') : item]))};
      }});
    }
    if (scenario === 'target') {
      // The provider sees the plain record Id; the driver reports the target
      // with a composed prefix where the Program's selector has it
      // decomposed.
      return Object.freeze({...driver,
        prepareRequest: (facts: Parameters<Driver['prepareRequest']>[0]) => driver.prepareRequest({...facts,
          selector: unprefixed(facts.selector)}),
        requestFacts(request: Parameters<Driver['requestFacts']>[0]) {
          const facts = driver.requestFacts(request);
          return {...facts, target: prefixed(composed, facts.target)};
        },
        async observeTargets(facts: Parameters<Driver['observeTargets']>[0]) {
          return (await driver.observeTargets(facts)).map(row =>
            ({...row, identity: prefixed(composed, row.identity)}));
        }});
    }
    if (scenario === 'outcome' || keyScenario) {
      return Object.freeze({...driver, project(facts: Parameters<Driver['project']>[0]) {
        const projected = driver.project(facts);
        if (projected?.kind !== 'typed-failure-response') return projected;
        const outcome = {...(projected as ProjectionError).outcome, error: {
          ...(projected as ProjectionError).outcome.error,
          message: `${decomposed}\r\nrejected`,
          ...(keyScenario ? {details: exactDetails} : {})}};
        projectedOutcomes.push(outcome);
        if (interruptAfterResponse) {
          interruptAfterResponse = false;
          throw Object.assign(new Error('InterruptedAfterResponse'), {code: 'InterruptedAfterResponse'});
        }
        return {...projected, outcome};
      }});
    }
    throw new Error(`Unknown scenario ${scenario}`);
  }}});
const {openSalesforceValuesHost} = await import('./installed-salesforce-effect.fixture.mjs');
const {effectProgram, installedSalesforceValues, recordEntry} = await import(
  './installed-salesforce-provider.fixture.mjs');
type Installation = Awaited<ReturnType<typeof installedSalesforceValues>>;
const writesOf = (org: Installation['org']) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const schema = {id: {type: 'string', nullable: false},
  name: {type: 'string', nullable: false}};

function journalRows(installation: Installation, namespace: string) {
  const db = new DatabaseSync(join(installation.root, 'host', 'state', 'client.sqlite3'),
    {readOnly: true});
  try {
    return db.prepare('SELECT body FROM actql_records WHERE namespace = ?')
      .all(namespace).map(row => Buffer.from(row.body as Uint8Array));
  } finally {db.close();}
}

test(`row Effect value identity: ${scenario}`, async t => {
  const orgId = '00D000000000001EAA';
  const leaseMs = 2_000;
  const installation = await installedSalesforceValues(t, {writes: [
    {resource: 'Test_Record__c', kind: 'update', fields: ['Name']}],
  ...(keyScenario ? {entries: [recordEntry(orgId, 'read'), recordEntry(orgId, 'effect', 'delegate')]} : {}),
  ...((scenario === 'outcome' || keyScenario) ? {org: {rejectWrites: [1]}} : {})});
  const host = await openSalesforceValuesHost(installation, undefined, keyScenario ? {leaseMs} : undefined);
  const [mapping] = host.installed.mappings;
  const id = scenario === 'target' ? `${decomposed}a00000000000001`
    : 'a00000000000001';
  const program = effectProgram({save: {update: {target: mapping!.target,
    mapping: mapping!.mappingRef, from: {result: 'rows'}, id: 'id',
    set: {Name: {field: 'name'}}}}}, [{id, name: `${decomposed}\r\nx`}],
  schema);
  const run = await host.start(program, `value-identity-${scenario}`);
  if (keyScenario) {
    const deadline = performance.now() + 8_000;
    let checkpoint: Awaited<ReturnType<typeof host.client.checkpoints>>['items'][number] | undefined;
    do {
      [checkpoint] = (await host.client.checkpoints()).items;
      if (checkpoint !== undefined) break;
      await delay(25);
    } while (performance.now() < deadline);
    assert.equal(checkpoint?.kind, 'effect_set', JSON.stringify(host.dispatchFailures));
    const reply = await host.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
      signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: run.ref.authorityScopeCid,
        sign: bytes => sign(null, bytes, host.keys.reviewer.privateKey)},
    });
    assert.equal(reply.results[0]?.status, 'committed');
    const original = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(original.status, 'needs_reconciliation');
    assert.equal(interruptAfterResponse, false);
    assert.equal(projectedOutcomes.length, 1);
    const [response] = journalRows(installation, 'client_effect_response_bytes');
    assert.ok(response?.length);
    assert.equal(journalRows(installation, 'client_effect_row_receipt').length, 0);
    await host.close();
    await delay(leaseMs + 100);
    const interruptObservation = scenario === 'outcome-single-key';
    const root = join(installation.root, 'host');
    const custody = interruptObservation ? observeEffectInput(root) : undefined;
    let observations = 0;
    const second = await openSalesforceValuesHost(installation, host.keys, {leaseMs,
      ...(interruptObservation ? {beforeRecoveredObservation() {
        if (++observations <= 2) throw new Error('Injected response observation I/O');
      }} : {})});
    const settled = await second.client.attach(run.ref);
    assert.deepEqual(settled.ref, run.ref);
    assert.equal((await settled.status()).status, 'needs_reconciliation');
    if (interruptObservation) {
      assert.ok(custody?.reservation && custody.generationPresent);
      const providerRequests = installation.org.seen.length;
      for (let attempt = 1; attempt <= 2; attempt++) {
        await assert.rejects(settled.reconcile({signal: AbortSignal.timeout(12_000)}), {code: 'ClientHostFailure'});
        assert.equal(observations, attempt);
        const pending = await settled.status();
        assert.equal(pending.run_id, original.run_id);
        assert.equal(pending.status, 'needs_reconciliation');
        assert.equal(installation.org.seen.length, providerRequests);
        assert.equal(projectedOutcomes.length, 1);
        assert.deepEqual(observeEffectInput(root), custody);
        assert.deepEqual(journalRows(installation, 'client_effect_response_bytes'), [response]);
        assert.equal(journalRows(installation, 'client_effect_row_receipt').length, 0);
      }
    }
    const recovered = await settled.reconcile({signal: AbortSignal.timeout(12_000)});
    if (interruptObservation) assert.equal(observations, 3);
    assert.equal(recovered.run_id, original.run_id);
    assert.equal(recovered.status, 'failed');
    assert.equal(projectedOutcomes.length, 2);
    assert.deepEqual(projectedOutcomes[1], projectedOutcomes[0]);
    assert.deepEqual(journalRows(installation, 'client_effect_response_bytes'), [response]);
    await second.close();
  }
  if (scenario === 'outcome' || keyScenario) {
    if (!keyScenario) {
      assert.equal((await run.wait({signal: AbortSignal.timeout(12_000)})).status, 'failed');
      assert.equal(projectedOutcomes.length, 1);
    }
    assert.equal(writesOf(installation.org).length, 1);
    const receipts = journalRows(installation, 'client_effect_row_receipt');
    assert.equal(receipts.length, 1);
    const receipt = receipts[0]!.toString('utf8');
    const {typed_outcome: outcome} = JSON.parse(receipt);
    assert.deepEqual(outcome, projectedOutcomes[0]);
    assert.equal(outcome.error.message, `${decomposed}\r\nrejected`);
    assert.ok(receipt.includes(JSON.stringify(`${decomposed}\r\nrejected`)));
    if (keyScenario) {
      assert.deepEqual(outcome.error.details, exactDetails);
      const reopened = await openSalesforceValuesHost(installation, host.keys, {leaseMs});
      const saved = await reopened.client.attach(run.ref);
      assert.equal((await saved.status()).status, 'failed');
      assert.deepEqual(journalRows(installation, 'client_effect_row_receipt'), receipts);
      assert.equal(projectedOutcomes.length, 2);
      assert.equal(writesOf(installation.org).length, 1);
      await reopened.close();
    }
    return;
  }
  // The request differs from the Program only by normalization: the common
  // owner refuses it as another request, before any later check or send.
  await assert.rejects(run.wait({signal: AbortSignal.timeout(12_000)}), {code: 'ClientHostFailure'});
  assert.deepEqual(host.captureFailures.map(failure => (failure as {code: string}).code),
    ['ForeignInstalledRowEffectRequest']);
  assert.equal(writesOf(installation.org).length, 0);
});
