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
//   CRLF, which the Ledger must keep exactly.
import assert from 'node:assert/strict';
import {join} from 'node:path';
import test, {mock} from 'node:test';
import type * as DriverModule from '../host/salesforce-write-driver.mjs';
import type * as LedgerModule from '../../../host-node/effect-ledger.mjs';

const scenario = process.env.ACTQL_ROW_VALUE_SCENARIO;
const decomposed = 'é';
const composed = 'é';
const driverUrl = new URL('../host/salesforce-write-driver.mjs',
  import.meta.url).href;
const ledgerUrl = new URL('../../../host-node/effect-ledger.mjs',
  import.meta.url).href;
const realDriver = await import(`${driverUrl}?unwrapped`) as typeof DriverModule;
const realLedger = await import(`${ledgerUrl}?unwrapped`) as typeof LedgerModule;
type Driver = ReturnType<typeof realDriver.salesforceWriteDriver>;
type Ledger = ReturnType<typeof realLedger.openEffectLedger>;
type ProjectionError = {outcome: {error: Record<string, unknown>}};
const outcomeWires: string[] = [];
const keyScenario = scenario === 'outcome-keys' ||
  scenario === 'outcome-single-key';
const exactDetails = scenario === 'outcome-single-key'
  ? {[`${decomposed}\r\n`]: `${decomposed}\r\nvalue`}
  : {[composed]: 'composed', [decomposed]: 'decomposed',
    '\r': 'CR', '\n': 'LF', '\r\n': 'CRLF',
    nested: [{$json: {[composed]: `${composed}\n`,
      [decomposed]: `${decomposed}\r\n`}}]};
let interruptAfterOutcome = keyScenario;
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
        return {...projected, outcome: {...(projected as ProjectionError).outcome, error: {
          ...(projected as ProjectionError).outcome.error,
          message: `${decomposed}\r\nrejected`,
          ...(keyScenario ? {details: exactDetails} : {})}}};
      }});
    }
    throw new Error(`Unknown scenario ${scenario}`);
  }}});
mock.module(ledgerUrl, {namedExports: {...realLedger,
  openEffectLedger(options: Parameters<typeof realLedger.openEffectLedger>[0]) {
    const ledger = realLedger.openEffectLedger(options);
    return Object.freeze({...ledger, recordAdmittedRowOutcome(facts: Parameters<Ledger['recordAdmittedRowOutcome']>[0]) {
      outcomeWires.push(facts.outcomeWire);
      const recorded = ledger.recordAdmittedRowOutcome(facts);
      if (interruptAfterOutcome) {
        interruptAfterOutcome = false;
        throw Object.assign(new Error('InterruptedAfterOutcome'),
          {code: 'InterruptedAfterOutcome'});
      }
      return recorded;
    }});
  }}});

const {effectHost, effectProgram, installedEffect} = await import(
  './installed-salesforce-effect.fixture.mjs');
type Host = Awaited<ReturnType<typeof effectHost>>;
type Accepted = Awaited<ReturnType<Host['run']>>['accepted'];
type RunError = Error & {code?: string; accepted: Accepted};
type Captured = Extract<Host['outcomes'][number]['stage'], {continuationWire: string}>;
const writesOf = (org: Awaited<ReturnType<typeof installedEffect>>['org']) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const schema = {id: {type: 'string', nullable: false},
  name: {type: 'string', nullable: false}};

test(`row Effect value identity: ${scenario}`, async t => {
  const installation = await installedEffect(t, {writes: [
    {resource: 'Test_Record__c', kind: 'update', fields: ['Name']}],
  ...((scenario === 'outcome' || keyScenario) ? {org: {rejectWrites: [1]}} : {})});
  const host = await effectHost(t, installation,
    join(installation.root, 'host'));
  const [mapping] = host.installed.mappings;
  const id = scenario === 'target' ? `${decomposed}a00000000000001`
    : 'a00000000000001';
  const program = effectProgram({save: {update: {target: mapping!.target,
    mapping: mapping!.mappingRef, from: {result: 'rows'}, id: 'id',
    set: {Name: {field: 'name'}}}}}, [{id, name: `${decomposed}\r\nx`}],
  schema);
  const run: Partial<Awaited<ReturnType<Host['run']>>> & {error?: RunError} = await host.run(program, `value-identity-${scenario}`).then(
    value => value, error => ({error}));
  if (scenario === 'outcome' || keyScenario) {
    // The rejected write settles with exactly the provider's outcome text.
    assert.equal(writesOf(installation.org).length, 1, String(run.error?.stack));
    assert.equal(outcomeWires.length, 1, String(run.error?.stack));
    assert.equal(JSON.parse(outcomeWires[0]!).error.message,
      `${decomposed}\r\nrejected`);
    assert.ok(outcomeWires[0]!.includes(JSON.stringify(
      `${decomposed}\r\nrejected`)), outcomeWires[0]!);
    if (keyScenario) {
      assert.deepEqual(JSON.parse(outcomeWires[0]!).error.details, exactDetails);
      assert.equal(run.error?.code, 'InterruptedAfterOutcome',
        String(run.error?.stack));
      const {stage} = host.outcomes[0]! as {stage: Captured};
      const capturedLedger = stage.apply.ledger;
      assert.ok('readClaimedOutcome' in capturedLedger);
      const stored = capturedLedger.readClaimedOutcome(stage.receipt.members[0]!.rowOwners[0]!.claim);
      assert.deepEqual(JSON.parse(stored!.outcomeJson).typed_outcome.error.details,
        exactDetails);
      const continuation = JSON.parse(stage.continuationWire);
      const accepted = run.error!.accepted;
      await host.close();
      const second = await effectHost(t, installation,
        join(installation.root, 'host'));
      const resumed = await second.resume(`value-identity-${scenario}`,
        accepted.ref.runDefinitionCid, continuation);
      assert.equal(resumed.result.status, 'failed');
      const ledger = resumed.stage.apply.ledger;
      assert.ok('readClaimedOutcome' in ledger);
      const recovered = ledger.readClaimedOutcome(
        resumed.stage.receipt.members[0]!.rowOwners[0]!.claim);
      assert.equal(recovered!.outcomeJson, stored!.outcomeJson);
      assert.deepEqual(JSON.parse(recovered!.outcomeJson).typed_outcome.error.details,
        exactDetails);
      assert.equal(writesOf(installation.org).length, 1);
    }
    return;
  }
  // The request differs from the Program only by normalization: the common
  // owner refuses it as another request, before any later check or send.
  assert.equal(run.error?.code, 'ForeignInstalledRowEffectRequest',
    String(run.error?.stack));
  assert.equal(writesOf(installation.org).length, 0);
});
