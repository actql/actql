// Actual continuation installation order and reference checks; the deliberately
// interrupted prepared-facts port is a double, not Core park or public startup.
import assert from 'node:assert/strict';
import test from 'node:test';
import {installNodeModelContinuation} from './installed-model-continuation.mjs';

type Controller = Awaited<ReturnType<typeof installNodeModelContinuation>>;
type Open = Parameters<Controller['open']>[0];
type Installation = Parameters<typeof installNodeModelContinuation>[0];
type Checkpoint = {journal: object};

async function fixture() {
  let selected: Checkpoint | undefined, reads = 0;
  const control = {}, scope = {}, compiled = {}, runDefinition = {};
  const probe = new Error('PreparedFactsDiagnosticBoundary');
  let factsCalls = 0;
  const operation = {originalResourceScope: () => scope,
    preparedFacts() {factsCalls++; throw probe;}};
  // The diagnostic ports stop before evaluating the missing implementation fields.
  const installation = {control, getCheckpoints() {reads++; return selected;}};
  const controller = await installNodeModelContinuation(installation as unknown as Installation);
  const originalPreparation = {scope, control, compiled, runDefinition};
  return {controller, probe, operation, originalPreparation,
    reads: () => reads, factsCalls: () => factsCalls,
    select: (value: Checkpoint) => {selected = value;},
    open: () => controller.open({operation, originalPreparation,
      preparedCallSet: {}, plan: {compiled, runDefinition}, selected: {}} as unknown as Open)};
}

test('original journal installation never treats initial undefined as a successful selection', async () => {
  const f = await fixture();
  await assert.rejects(f.open(), {code: 'InstalledModelJournalRequired'});
  assert.equal(f.factsCalls(), 0);
  const cp = {journal: {}};
  f.select(cp);
  await assert.rejects(f.open(), error => error === f.probe);
  assert.equal(f.factsCalls(), 1);
  assert.equal(f.reads(), 2);
});

test('original journal installation rejects replacement checkpoints and journal identity before preparation', async () => {
  for (const replace of [(cp: Checkpoint) => ({...cp}), (cp: Checkpoint) => {cp.journal = {}; return cp;}]) {
    const f = await fixture();
    const cp = {journal: {}};
    f.select(cp);
    await assert.rejects(f.open(), error => error === f.probe);
    f.select(replace(cp));
    await assert.rejects(f.open(), {code: 'InstalledModelJournalChanged'});
    assert.equal(f.factsCalls(), 1);
  }
});

test('original journal installation uses the scope retained by the original operation', async () => {
  const f = await fixture();
  f.originalPreparation.scope = {};
  f.select({journal: {}});
  await assert.rejects(f.open(), {code: 'InstalledModelOriginalScopeMismatch'});
  assert.equal(f.reads(), 0);
  assert.equal(f.factsCalls(), 0);
});

test('missing installed raw Store refuses before Approval, original journal or Entry creation',async()=>{
  let prepared=0,journals=0;
  const controller=await installNodeModelContinuation({control:{},store:{},
    getCheckpoints(){journals++;assert.fail('No raw Store installation');}} as unknown as Installation);
  const rawCaptureSelection={profile:{},installation:{sdk:undefined},probability:undefined,
    retention:{},metadata:{},clock:{},data:{},selectedAt:'selected',availableUntil:'until',
    deleteBy:'delete',extensionCeilingAt:'ceiling',metadataDeleteBy:'metadata',
    selectionAvailable:()=>true};
  await assert.rejects(controller.open({operation:{ioNotification:{notify(){}},
    preparedFacts(){prepared++;assert.fail('Before original preparation');}},
    selected:{rawCaptureSelection},plan:{},preparedCallSet:{}} as unknown as Open),
  {code:'InstalledModelRawStoreUnavailable'});
  assert.equal(prepared,0);assert.equal(journals,0);
});
