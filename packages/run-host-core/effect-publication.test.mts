import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

const abiUrl = new URL('./effect-publication.fixture.mjs', import.meta.url).href;
const source = new URL('./index.mjs', import.meta.url);
const hooks = registerHooks({resolve(specifier, context, next) {
  if (specifier === './dist/client_values_host_abi.js' &&
      context.parentURL !== undefined &&
      new URL(context.parentURL).pathname === source.pathname) {
    return {url: abiUrl, shortCircuit: true};
  }
  return next(specifier, context);
}});
const {control} = await import(abiUrl) as typeof import('./effect-publication.fixture.mjs');
const owner = await import(source.href) as typeof import('./index.mjs');
const foreign = await import(source.href + '?foreign-publication-namespace') as typeof owner;
hooks.deregister();
type RecordedCall = (typeof control.calls)[number];
function recordedArgs(call: RecordedCall | undefined) {
  assert(call?.args);
  return call.args;
}
function evidenceField(value: unknown, name: string) {
  assert(value && typeof value === 'object' && Object.hasOwn(value, name));
  return (value as Record<string, unknown>)[name];
}
const wire = (value: unknown) => evidenceField(value, 'wire');

const limits = Object.freeze({maxWireBytes: 65536, maxNodes: 4096, maxDepth: 32});
function originals() {
  control.fail = undefined;
  const contract = <Name extends Parameters<typeof owner.admitPublicationContract>[0],>(name: Name) => owner.admitPublicationContract(name, `fixture:${name}`, limits);
  const runDefinition = contract('run_definition'), invocation = contract('run_invocation');
  const definition = contract('result_definition'), artifact = contract('result_artifact');
  const derivation = contract('derivation_evidence'), ordering = contract('ordering_evidence');
  const retention = contract('result_retention_policy'), binding = contract('durable_result_binding');
  const manifest = contract('result_manifest'), computationReceipt = contract('run_receipt');
  const capturedRun = contract('captured_run'), request = contract('publication_request');
  const attempt = contract('publication_attempt'), index = contract('public_index_entry');
  control.calls.length = 0;
  const preview = owner.admitEffectPreviewIdentity('original preview wire',
    'independent original Run identity', 'independent original context', limits);
  const previewOriginal = control.calls[0];
  const setReceiptWire = 'original set receipt', memberReceiptWires = Object.freeze(['member one', 'member two']);
  const finalReceipt = owner.issueEffectfulFinalRunReceipt(runDefinition, computationReceipt,
    capturedRun, preview, setReceiptWire, memberReceiptWires, limits);
  const receiptOriginal = control.calls[1];
  const evidence = {runDefinition, invocation, definitions: [definition], artifacts: [artifact],
    derivations: [derivation], orderings: [ordering], retentions: [retention],
    durableBindings: [binding], manifest, computationReceipt, capturedRun,
    preview, setReceiptWire, memberReceiptWires, finalReceipt};
  return {evidence, request, attempt, index, previewOriginal, receiptOriginal};
}

test('original Checkpoint Preview forwards nominal roots and refuses copied or foreign tuples', () => {
  control.fail = undefined;
  const materials = (api: typeof owner) => api.admitEffectRunMaterials('saved material wire',
    'original Definition CID', {});
  const f = materials(owner), other = materials(foreign);
  const checkpointWire = 'original sealed Checkpoint wire';
  const binding = owner.effectReviewCheckpointBinding(f.allowed, f.definition, checkpointWire);
  const bindingCall = control.calls.findLast(call => call.name === 'checkpoint-binding');
  const original = recordedArgs(control.calls.findLast(call => call.name === 'checkpoint-fields'))[0];
  const foreignBinding = foreign.effectReviewCheckpointBinding(other.allowed,
    other.definition, checkpointWire);
  control.calls.length = 0;
  const storedWire = 'exact stored Checkpoint bytes\n', previewWire = 'original Preview α';
  const preview = owner.effectReviewCheckpointPreview(binding, f.allowed,
    f.definition, storedWire, previewWire, limits);
  assert.deepEqual(control.calls.map(call => call.name), ['checkpoint-preview']);
  const args = recordedArgs(control.calls[0]);
  assert.strictEqual(args[0], original);
  assert.strictEqual(args[1], recordedArgs(bindingCall)[0]);
  assert.strictEqual(args[2], recordedArgs(bindingCall)[1]);
  assert.deepEqual(args.slice(3), [storedWire, previewWire, 65536, 4096, 32]);
  assert(Object.isFrozen(preview));
  const previewSerial = control.serial;
  assert.equal(owner.effectPreviewIdentityCid(preview), `fixture:preview-semantic:${previewSerial}`);

  const contract = <Name extends Parameters<typeof owner.admitPublicationContract>[0],>(kind: Name) => owner.admitPublicationContract(kind, 'fixture:' + kind, limits);
  const receiptArgs = [contract('run_definition'), contract('run_receipt'),
    contract('captured_run'), preview, 'set receipt'] as const;
  control.calls.length = 0;
  assert.throws(() => owner.issueEffectfulFinalRunReceipt(...receiptArgs,
    ['one'], limits), /InvalidRunHostEffectReceipts/u);
  assert.equal(control.calls.length, 0, 'The returned Preview retains its two-member inventory');
  owner.issueEffectfulFinalRunReceipt(...receiptArgs, ['one', 'two'], limits);
  assert.strictEqual(evidenceField(recordedArgs(control.calls[0])[3], 'fixturePreview'), previewSerial);

  control.calls.length = 0;
  for (const [selected, allowed, definition] of [
    [{...binding}, f.allowed, f.definition], [foreignBinding, f.allowed, f.definition],
    [binding, {...f.allowed}, f.definition], [binding, other.allowed, f.definition],
    [binding, f.allowed, {...f.definition}], [binding, f.allowed, other.definition],
  ] as const) {
    assert.throws(() => owner.effectReviewCheckpointPreview(selected, allowed,
      definition, storedWire, previewWire, limits), /ForeignRunHostCheckpointBinding/u);
  }
  assert.throws(() => owner.effectPreviewIdentityCid({...preview}), /ForeignRunHostHandle/u);
  assert.throws(() => foreign.effectPreviewIdentityCid(preview), /ForeignRunHostHandle/u);
  assert.equal(control.calls.length, 0, 'Copies and foreign tuples must refuse before the Common port');
});

test('Preview admission forwards the independent original tuple and exact limits once', () => {
  const f = originals();
  assert.deepEqual(recordedArgs(f.previewOriginal), ['original preview wire',
    'independent original Run identity', 'independent original context', 65536, 4096, 32]);
  assert.equal(control.calls.filter(call => call.name === 'preview').length, 1);
});

test('Preview semantic identity observes the original without admission or scalar substitution', () => {
  const f = originals();
  const original = recordedArgs(f.receiptOriginal)[3];
  const before = control.calls.length;
  assert.equal(owner.effectPreviewIdentityCid(f.evidence.preview),
    `fixture:preview-semantic:${evidenceField(original, 'fixturePreview')}`);
  assert.equal(control.calls.length, before, 'A pure identity getter must not re-admit evidence');
  assert.throws(() => owner.effectPreviewIdentityCid({...f.evidence.preview}), /ForeignRunHostHandle/u);
  assert.throws(() => owner.effectPreviewIdentityCid('fixture:preview-semantic' as unknown as typeof f.evidence.preview), /ForeignRunHostHandle/u);
  const other = foreign.admitEffectPreviewIdentity('foreign', 'run', 'context', limits);
  assert.throws(() => owner.effectPreviewIdentityCid(other), /ForeignRunHostHandle/u);
});

test('final receipt forwarding retains the complete original member inventory', () => {
  const f = originals(), args = recordedArgs(f.receiptOriginal);
  assert.equal(wire(args[0]), 'fixture:run_definition');
  assert.equal(wire(args[1]), 'fixture:run_receipt');
  assert.equal(wire(args[2]), 'fixture:captured_run');
  assert.equal(args[4], f.evidence.setReceiptWire);
  assert.deepEqual(args[5], ['member one', 'member two']);
  assert.deepEqual(args.slice(6), [65536, 4096, 32]);
  assert.equal(f.evidence.finalReceipt.wire, 'fixture final receipt');
});

test('publication forwarding includes every Result dependency and exact commit tuple', () => {
  const f = originals();
  owner.validateEffectfulPublicationCommit(f.evidence, f.request, f.attempt, f.index, limits);
  const args = recordedArgs(control.calls.at(-1));
  assert.equal(args.length, 21);
  assert.deepEqual(args.slice(0, 2).map(wire),
    ['fixture:run_definition', 'fixture:run_invocation']);
  assert.deepEqual(args.slice(2, 8).map(values => {
    assert(Array.isArray(values));
    return values.map(wire);
  }),
    [['fixture:result_definition'], ['fixture:result_artifact'], ['fixture:derivation_evidence'],
      ['fixture:ordering_evidence'], ['fixture:result_retention_policy'], ['fixture:durable_result_binding']]);
  assert.deepEqual(args.slice(8, 11).map(wire),
    ['fixture:result_manifest', 'fixture:run_receipt', 'fixture:captured_run']);
  assert.equal(args[11], recordedArgs(f.receiptOriginal)[3]);
  assert.equal(args[12], 'original set receipt');
  assert.deepEqual(args[13], ['member one', 'member two']);
  assert.deepEqual(args.slice(14, 18).map(wire),
    ['fixture final receipt', 'fixture:publication_request', 'fixture:publication_attempt', 'fixture:public_index_entry']);
  assert.deepEqual(args.slice(18), [65536, 4096, 32]);
  assert.equal(control.calls.filter(call => call.name === 'preview').length, 1,
    'The facade must retain its original Preview; Common internal work is not counted here');
});

test('copied Preview and foreign namespace originals refuse before publication ABI use', () => {
  const f = originals();
  const otherPreview = foreign.admitEffectPreviewIdentity('foreign', 'run', 'context', limits);
  const otherContract = foreign.admitPublicationContract('run_definition', 'foreign', limits);
  control.calls.length = 0;
  for (const preview of [{...f.evidence.preview}, otherPreview, 'scalar wire']) {
    assert.throws(() => owner.issueEffectfulFinalRunReceipt(f.evidence.runDefinition,
      f.evidence.computationReceipt, f.evidence.capturedRun, preview as typeof f.evidence.preview,
      f.evidence.setReceiptWire, f.evidence.memberReceiptWires, limits), /ForeignRunHostHandle/u);
  }
  assert.throws(() => owner.validateEffectfulPublicationCommit({...f.evidence,
    runDefinition: otherContract}, f.request, f.attempt, f.index, limits), /ForeignRunHostHandle/u);
  assert.equal(control.calls.length, 0);
});

test('visible contract fields cannot replace the retained nominal contract', () => {
  const f = originals();
  owner.validateEffectfulPublicationCommit({...f.evidence,
    finalReceipt: {...f.evidence.finalReceipt, cid: 'replacement', wire: 'replacement'}},
  f.request, f.attempt, f.index, limits);
  assert.equal(wire(recordedArgs(control.calls.at(-1))[14]), 'fixture final receipt');
});

test('Common port refusal propagates without a successful receipt or commit fallback', () => {
  const f = originals();
  control.fail = 'preview';
  assert.throws(() => owner.admitEffectPreviewIdentity('wire', 'run', 'context', limits),
    /RunHostEffectPreviewRejected/u);
  control.fail = 'receipt';
  assert.throws(() => owner.issueEffectfulFinalRunReceipt(f.evidence.runDefinition,
    f.evidence.computationReceipt, f.evidence.capturedRun, f.evidence.preview,
    f.evidence.setReceiptWire, f.evidence.memberReceiptWires, limits), /RunHostEffectfulFinalReceiptRejected/u);
  control.fail = 'commit';
  assert.throws(() => owner.validateEffectfulPublicationCommit(f.evidence,
    f.request, f.attempt, f.index, limits), /RunHostEffectfulPublicationCommitRejected/u);
  control.fail = undefined;
});

test('invalid inventories and bounds do not reach the publication ABI', () => {
  const f = originals(); control.calls.length = 0;
  assert.throws(() => owner.admitEffectPreviewIdentity(1 as unknown as string, 'run', 'context', limits), TypeError);
  assert.throws(() => owner.issueEffectfulFinalRunReceipt(f.evidence.runDefinition,
    f.evidence.computationReceipt, f.evidence.capturedRun, f.evidence.preview,
    'set', [undefined as unknown as string], limits), TypeError);
  const oversized = new Array(3);
  Object.defineProperty(oversized, 0, {get() { throw new Error('InventoryReadBeforeBound'); }});
  assert.throws(() => owner.issueEffectfulFinalRunReceipt(f.evidence.runDefinition,
    f.evidence.computationReceipt, f.evidence.capturedRun, f.evidence.preview,
    'set', oversized, limits), /InvalidRunHostEffectReceipts/u);
  assert.throws(() => owner.issueEffectfulFinalRunReceipt(f.evidence.runDefinition,
    f.evidence.computationReceipt, f.evidence.capturedRun, f.evidence.preview,
    'set', ['valid', undefined as unknown as string], limits), TypeError);
  assert.throws(() => owner.validateEffectfulPublicationCommit({...f.evidence, artifacts: undefined as unknown as typeof f.evidence.artifacts},
    f.request, f.attempt, f.index, limits), TypeError);
  assert.throws(() => owner.validateEffectfulPublicationCommit(f.evidence,
    f.request, f.attempt, f.index, {...limits, maxNodes: 0}), TypeError);
  assert.equal(control.calls.length, 0);
});


test('retained public full-chain evidence performs one full admission across pure getters and publication checks',()=>{
  control.status='succeeded';const f=originals();control.calls.length=0;
  const receipt=owner.admitEffectfulFinalRunEvidence(f.evidence,limits);
  const input={...f.evidence,finalReceipt:receipt};
  for(let index=0;index<20;index++)assert.deepEqual(owner.effectfulFinalRunOutcome(receipt),{status:'succeeded',allUnattempted:false});
  owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits);
  owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits);
  assert.equal(control.calls.filter(call=>call.name==='admit-full').length,1);
  assert.equal(control.calls.filter(call=>call.name==='commit-retained').length,2);
  assert.equal(control.calls.filter(call=>call.name==='commit').length,0);
  const full=control.calls.find(call=>call.name==='admit-full');
  assert.deepEqual(recordedArgs(full).slice(-3),[65536,4096,32]);
  assert.equal(receipt.wire,f.evidence.finalReceipt.wire);assert.equal(receipt.cid,f.evidence.finalReceipt.cid);
});

test('retained public evidence refuses copied originals changed vectors and stale failed publication facts',()=>{
  control.status='succeeded';const f=originals();const receipt=owner.admitEffectfulFinalRunEvidence(f.evidence,limits);
  const input={...f.evidence,finalReceipt:receipt};
  owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits);
  control.calls.length=0;
  assert.throws(()=>owner.effectfulFinalRunOutcome({...receipt}),/ForeignRunHostEffectFinalEvidence/u);
  assert.throws(()=>foreign.effectfulFinalRunOutcome(receipt),/ForeignRunHostEffectFinalEvidence/u);
  const changed={...input,definitions:[f.evidence.artifacts[0]]};
  assert.throws(()=>owner.validateEffectfulPublicationCommit(changed,f.request,f.attempt,f.index,limits),/ForeignRunHostEffectFinalEvidence/u);
  assert.equal(control.calls.length,0);
  const materials=owner.admitEffectRunMaterials('saved material wire','original Definition CID',{});
  assert.throws(()=>owner.issueSucceededRunStateWire(materials.prepared,materials.compilation,materials.allowed,
    materials.definition,'2026-09-18T00:00:00.000Z',[],receipt),/RunHostEffectPublicationEvidenceRequired/u);
  owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits);
  control.fail='commit-retained';
  assert.throws(()=>owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits),{code:'RunHostEffectfulPublicationCommitRejected'});
  assert.throws(()=>owner.issueSucceededRunStateWire(materials.prepared,materials.compilation,materials.allowed,
    materials.definition,'2026-09-18T00:00:00.000Z',[],receipt),/RunHostEffectPublicationEvidenceRequired/u);
  control.fail=undefined;
  owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,limits);
  assert.throws(()=>owner.validateEffectfulPublicationCommit(input,f.request,f.attempt,f.index,{...limits,maxNodes:0}),
    /InvalidRunHostPublicationLimits/u);
  assert.throws(()=>owner.issueSucceededRunStateWire(materials.prepared,materials.compilation,materials.allowed,
    materials.definition,'2026-09-18T00:00:00.000Z',[],receipt),/RunHostEffectPublicationEvidenceRequired/u);
});

test('retained public original Result occurrence preserves derivation ordering and independently observed facts',()=>{
  const f=originals(),e=f.evidence;control.calls.length=0;
  const facts={logicalValueCid:'observed-value',resultSchemaCid:'observed-schema',effectiveDataPolicyCid:'observed-policy'};
  const result=owner.admitOriginalResultOccurrenceEvidence(e.definitions[0],e.artifacts[0],e.derivations[0],e.orderings[0],e.retentions[0],facts);
  assert.equal(result.derivation.cid,e.derivations[0].cid);assert.equal(result.derivation.wire,e.derivations[0].wire);
  assert.equal(result.ordering.cid,e.orderings[0].cid);assert.equal(result.ordering.wire,e.orderings[0].wire);
  assert.deepEqual(control.calls.map(call=>call.name),['original-occurrence']);
  assert.deepEqual(recordedArgs(control.calls[0]).slice(-3),['observed-value','observed-schema','observed-policy']);
  let calls=0;const accessor={...facts};Object.defineProperty(accessor,'logicalValueCid',{enumerable:true,get(){calls++;return'changed';}});
  assert.throws(()=>owner.admitOriginalResultOccurrenceEvidence(e.definitions[0],e.artifacts[0],e.derivations[0],e.orderings[0],e.retentions[0],accessor),/InvalidRunHostOriginalResultEvidence/u);
  assert.equal(calls,0);assert.equal(control.calls.length,1);
});

test('retained public Effect succeeded state requires original checked publication and actual admitted success',()=>{
  for(const status of ['succeeded','needs_reconciliation','failed']){
    control.status=status;const f=originals();const receipt=owner.admitEffectfulFinalRunEvidence(f.evidence,limits);
    const materials=owner.admitEffectRunMaterials('saved material wire','original Definition CID',{});
    const issue=()=>owner.issueSucceededRunStateWire(materials.prepared,materials.compilation,materials.allowed,
      materials.definition,'2026-09-18T00:00:00.000Z',[],receipt);
    assert.throws(issue,/RunHostEffectPublicationEvidenceRequired/u);
    owner.validateEffectfulPublicationCommit({...f.evidence,finalReceipt:receipt},f.request,f.attempt,f.index,limits);
    if(status==='succeeded')assert.equal(issue(),'fixture succeeded state');
    else assert.throws(issue,{code:'RunHostStateProjectionRejected'});
    if(status==='needs_reconciliation')assert.equal(owner.effectfulFinalRunReconciliationState(receipt,'2026-09-18T00:00:00.000Z',limits),'fixture reconciliation wire');
    else assert.throws(()=>owner.effectfulFinalRunReconciliationState(receipt,'2026-09-18T00:00:00.000Z',limits),{code:'RunHostEffectReconciliationStateRejected'});
    const other=owner.admitEffectRunMaterials('other saved material','other Definition CID',{});
    assert.throws(()=>owner.issueSucceededRunStateWire(other.prepared,materials.compilation,materials.allowed,
      materials.definition,'2026-09-18T00:00:00.000Z',[],receipt),/ForeignRunHostCompilation/u);
  }
  control.status='succeeded';
});


test('known failed state forwards only the same admitted original without another chain admission',()=>{
  control.status='failed';const f=originals();
  const receipt=owner.admitEffectfulFinalRunEvidence(f.evidence,limits);
  const at='2026-09-18T00:00:00.000Z';control.calls.length=0;
  assert.equal(owner.effectfulFinalRunFailedState(receipt,at,limits),'fixture failed wire');
  assert.deepEqual(control.calls.map(call=>call.name),['failed-retained']);
  const original=recordedArgs(control.calls[0])[0];
  assert.deepEqual(recordedArgs(control.calls[0]).slice(1),[at,65536,4096,32]);
  assert.equal(evidenceField(original, 'status'),'failed');
  control.calls.length=0;
  for(const copy of [{...receipt},f.evidence.finalReceipt]){
    assert.throws(()=>owner.effectfulFinalRunFailedState(copy,at,limits),/ForeignRunHostEffectFinalEvidence/u);
  }
  assert.throws(()=>foreign.effectfulFinalRunFailedState(receipt,at,limits),/ForeignRunHostEffectFinalEvidence/u);
  assert.throws(()=>owner.effectfulFinalRunFailedState(receipt,1 as unknown as string,limits),/InvalidRunHostStateObservation/u);
  assert.throws(()=>owner.effectfulFinalRunFailedState(receipt,at,{...limits,maxWireBytes:0}),/InvalidRunHostPublicationLimits/u);
  assert.equal(control.calls.length,0);
  for(const status of ['succeeded','needs_reconciliation']){
    control.status=status;const other=originals(),value=owner.admitEffectfulFinalRunEvidence(other.evidence,limits);
    control.calls.length=0;
    assert.throws(()=>owner.effectfulFinalRunFailedState(value,at,limits),{code:'RunHostEffectFailedStateRejected'});
    assert.equal(control.calls.filter(call=>call.name==='admit-full').length,0);
  }
  control.status='succeeded';
});
