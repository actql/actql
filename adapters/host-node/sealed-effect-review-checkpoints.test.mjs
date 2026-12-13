// Actual Common projection, SQLite Checkpoint and encrypted Evidence Owners.
// The Preview preimage is independently authored test DATA, not a physical
// captured Program or an installed-package qualification.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {installRemoteCheckpoints} from './fixtures/checkpoint-evidence.fixture.mjs';
import {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import {createPrivateEvidenceKey, loadPrivateEvidenceKey} from './fixtures/raw-private-evidence-key.fixture.mjs';
import {readContinuationLedgerBounded} from './bounded-continuation-metadata.mjs';
import {reviewBytesMatchCid, signedAnswer} from '../../packages/sdk/checkpoints.mjs';
import {vectors, canonicalText, hash, C, originalRun} from '../../scripts/fixtures/effect-review-projection-vectors.mjs';

const control=runtimeCore(moon).publicationControl;
const tuple={connection:'reference',resource:'records',operation:'effect'};
const pem=key=>key.export({type:key.type==='private'?'pkcs8':'spki',format:'pem'});
const clock=Date.parse('2026-10-18T00:00:00Z');
const policy=hash({version:'actql-remote-review-redaction/0.1',redacted:[]});
const limits={maxWireBytes:65536,maxNodes:10000,maxDepth:64};

function projector(vector){
  const original=checked(moon.strategyAdmitEffectComputationPreview(vector.previewWire,
    originalRun,vector.preview.authoring_context.authoring_context_cid,
    limits.maxWireBytes,limits.maxNodes,limits.maxDepth));
  return (policy,bounds)=>{
    const review=checked(moon.clientProgramProjectEffectReview(original,vector.previewWire,
      policy.authorityScopeCid,policy.approvalClaims,policy.redactionPolicyCid,
      bounds.maxWireBytes,bounds.maxNodes,bounds.maxDepth));
    return control.admitRunEvidence('review_projection', moon.strategyRunEvidenceJson(review), bounds);
  };
}

async function fixture(t){
  const root=await mkdtemp(join(tmpdir(),'actql-a-sealed-review-'));
  const reviewer=generateKeyPairSync('ed25519'),host=generateKeyPairSync('ed25519');
  const opened=new Set(),gates=new Set();
  const open=async()=>{
    const installed=await installRemoteCheckpoints({root,namespaceId:'local',authorityScopeCid:C('7'),
      ownerPrincipal:'owner',siteKey:'local',realizationKey:'source-free-values',environmentCid:C('4'),
      contractControl:control,now:()=>clock,authorization:{
        accountConfiguration:canonicalText({version:'actql-execution-account-config/0.1',account_id:'local',
          entries:[{entry_id:'write',outcome:'delegate',principal:{all:true},
            connection:{any_of:['reference']},resource:{any_of:['records']},
            operation:{any_of:['effect']},exclusions:[]}]}),resumeAfterAnswer:false,
        reviewers:[{keyId:'reviewer-key',reviewerId:'reviewer',principalId:'reviewer',publicKey:pem(reviewer.publicKey)}],
        reviewReaders:['reviewer'],hostKey:{keyId:'host-key',privateKey:pem(host.privateKey)}}});
    opened.add(installed);return installed;
  };
  const close=async installed=>{await installed.close();opened.delete(installed);};
  t.after(async()=>{
    for(const gate of gates)gate.close();
    for(const installed of opened)await close(installed);
    if(process.env.ACTQL_TEST_PRESERVE_SCRATCH==='1')t.diagnostic('Sealed review original custody retained: '+root);
    else await rm(root,{recursive:true,force:true});
  });
  const authorization=async(installed,vector,changed={})=>{
    const gate=await installed.effectAuthorization({runId:'review-run',runDefinitionCid:originalRun,
      unitId:'effect',declaredResults:['answer'],reviewWire:vector.previewWire,
      continuationWire:'{"request":"original"}',projectReview:projector(vector),
      async beforeDefer(){},...changed});gates.add(gate);return gate;
  };
  return {root,open,close,authorization,reviewer};
}

test('same original sealed Effect review survives encrypted storage and signed Checkpoint reopen',async t=>{
  const f=await fixture(t),vector=vectors.at(-1);
  let installed=await f.open();const gate=await f.authorization(installed,vector);
  const waiting=await gate.authorize('effect_commit',tuple,{subjectCid:vector.preview.effect_preview_cid});
  assert.equal(waiting.action,'waiting',JSON.stringify(waiting));
  const summary=(await installed.listCheckpoints({principalId:'reviewer',after:'',limit:10})).items[0];
  assert.ok(summary);assert.equal(summary.requiredArtifact.cid,vector.preview.effect_preview_cid);
  const expectedBody={...vector.body,redaction_policy_cid:policy};
  const expected={...expectedBody,review_projection_cid:hash(expectedBody)};
  assert.equal(summary.reviewProjectionCid,expected.review_projection_cid);
  gate.close();await f.close(installed);installed=await f.open();
  const view=installed.journal.inspect(summary.checkpointCid);
  assert.deepEqual(await installed.effectContinuation(view),{request:'original'});
  const review=await installed.reviewCheckpoint({principalId:'reviewer',checkpointCid:summary.checkpointCid,maxBytes:65536});
  const bytes=Buffer.from(review.contentBase64,'base64');
  assert.equal(bytes.toString('utf8'),canonicalText(expected));
  assert.equal(review.artifactCid,expected.review_projection_cid);
  assert.notEqual('sha256:'+createHash('sha256').update(bytes).digest('hex'),review.artifactCid);
  assert.equal(await reviewBytesMatchCid(bytes,review.artifactCid),true);
  await assert.rejects(installed.reviewCheckpoint({principalId:'foreign',checkpointCid:summary.checkpointCid,maxBytes:65536}),{code:'CheckpointReviewDenied'});
  await assert.rejects(installed.reviewCheckpoint({principalId:'reviewer',checkpointCid:summary.checkpointCid,maxBytes:bytes.length-1}),{code:'CheckpointReviewTooLarge'});
  const decidedAt = new Date(clock).toISOString();
  const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
    authorityScopeCid: C('7'), sign: bytes => sign(null, bytes, f.reviewer.privateKey)};
  const foreignKey = generateKeyPairSync('ed25519').privateKey;
  const foreign = await signedAnswer(summary, 'approved', {...signer,
    keyId: 'foreign-key', sign: bytes => sign(null, bytes, foreignKey)}, decidedAt);
  let signatures = 0;
  const wrongApproval = await signedAnswer(summary, 'approved', {...signer,
    sign(bytes) {
      const key = signatures++ === 0 ? foreignKey : f.reviewer.privateKey;
      return sign(null, bytes, key);
    }}, decidedAt);
  assert.equal(signatures, 2);
  const refused = await installed.resolve({principalId: 'reviewer', items: [foreign, wrongApproval]});
  assert.deepEqual(refused.results.map(({status, reason}) => ({status, reason})), [
    {status: 'invalid', reason: 'AnswerPrincipalMismatch'},
    {status: 'invalid', reason: 'ResolutionAuthenticationFailed'},
  ]);
  assert.equal((await installed.listCheckpoints({principalId: 'reviewer', after: '', limit: 10}))
    .items[0]?.checkpointCid, summary.checkpointCid);
  const answer = await signedAnswer(summary, 'approved', signer, decidedAt);
  const result=await installed.resolve({principalId:'reviewer',items:[answer]});
  assert.equal(result.results[0].status,'committed',JSON.stringify(result));
});

test('same review holding keeps byte and artifact identities separate through retirement',async t=>{
  const root=await mkdtemp(join(tmpdir(),'actql-a-review-holding-'));
  await createPrivateEvidenceKey(root);const key=await loadPrivateEvidenceKey(root);
  let ended=false,evidence;
  const open=()=>openContinuationEvidence({stateDirectory:root,...key,contractControl:control,
    preparation:()=>ended?{status:'ended'}:undefined,isTerminalRunOutcome:()=>false});
  evidence=open();t.after(async()=>{
    await evidence.close();
    if(process.env.ACTQL_TEST_PRESERVE_SCRATCH==='1')t.diagnostic('Original review holding retained: '+root);
    else await rm(root,{recursive:true,force:true});
  });
  const vector=vectors[0],item={name:'review_projection',wire:vector.reviewWire,artifactCid:vector.cid};
  const [storageCid]=await evidence.hold('same-original',originalRun,[item]);
  assert.notEqual(storageCid,vector.cid);
  const ledgerPath=join(root,'attempts/same-original.json');
  const metadata=await readFile(ledgerPath);
  const admitted=await readContinuationLedgerBounded(ledgerPath,'same-original',
    {maxWireBytes:metadata.length,maxLedgerEntries:1},undefined,control);
  assert.equal(admitted.holdings[0].artifact_cid,vector.cid);
  await assert.rejects(readContinuationLedgerBounded(ledgerPath,'same-original',
    {maxWireBytes:metadata.length,maxLedgerEntries:0},undefined,control),{code:'ContinuationLedgerEntriesLimit'});
  await assert.rejects(evidence.hold('same-original',originalRun,[{...item,artifactCid:C('9')}]),{code:'PrivateEvidenceConflict'});
  await assert.rejects(evidence.hold('same-original',originalRun,[{...item,name:'captured_input'}]),{code:'InvalidContinuationEvidence'});
  await evidence.close();evidence=open();const opened=await evidence.open('same-original');
  assert.equal(opened.requestCid,originalRun);
  assert.equal((await opened.artifactBytes('review_projection',vector.cid,{maxBytes:65536})).toString('utf8'),vector.reviewWire);
  assert.equal((await opened.bytes('review_projection',storageCid)).toString('utf8'),vector.reviewWire);
  await assert.rejects(opened.bytes('review_projection',vector.cid),{code:'ContinuationEvidenceNotHeld'});
  await assert.rejects(opened.artifactBytes('review_projection',C('9')),{code:'ContinuationEvidenceNotHeld'});
  ended=true;await evidence.settle();
  await assert.rejects(opened.artifactBytes('review_projection',vector.cid),{code:'ContinuationEvidenceRetired'});
});

test('copied and foreign Preview DATA cannot reach the Common projection issuer',()=>{
  let calls=0;
  const foreign=runtimeCore({...moon,clientProgramProjectEffectReview(){calls++;assert.fail('MustNotIssue');}}).publicationControl;
  const policy={authorityScopeCid:C('7'),approvalClaims:['effect_scope_approved'],redactionPolicyCid:C('8')};
  for(const candidate of [{},Object.freeze({kind:'effect-computation-preview'}),
    structuredClone(vectors[0].preview)]){
    assert.throws(()=>control.projectEffectComputationReview(candidate,policy,limits),/Foreign Effect computation Preview/);
    assert.throws(()=>foreign.projectEffectComputationReview(candidate,policy,limits),/Foreign Effect computation Preview/);
  }
  assert.equal(calls,0);
});

test('missing or foreign original projection refuses before a sealed Effect wait is persisted',async t=>{
  const f=await fixture(t),installed=await f.open(),vector=vectors[0];
  const original=projector(vector);
  for(const projectReview of [undefined,projector(vectors[2]),()=>({identity:C('9'),wire:vector.reviewWire}),
    (subject,bounds)=>({...original(subject,bounds)})]){
    const gate=await f.authorization(installed,vector,{projectReview});
    const result=await gate.authorize('effect_commit',tuple,{subjectCid:vector.preview.effect_preview_cid});
    assert.notEqual(result.action,'waiting',JSON.stringify(result));
    assert.notEqual(result.action,'dispatch',JSON.stringify(result));
    gate.close();
    assert.equal((await installed.listCheckpoints({principalId:'reviewer',after:'',limit:10})).items.length,0);
  }
});

test('the original sealed Review must fit the current Checkpoint bounds',()=>{
  const vector=vectors[0];
  const subject={authorityScopeCid:C('7'),approvalClaims:['effect_scope_approved'],redactionPolicyCid:C('8')};
  const review=projector(vector)(subject,limits);
  const maxWireBytes=Buffer.byteLength(review.wire);
  for(const extra of [0,-1]){
    assert.equal(control.effectCheckpointReviewMatches(review,vector.preview.effect_preview_cid,
      subject.authorityScopeCid,subject.approvalClaims,subject.redactionPolicyCid,{...limits,maxWireBytes:maxWireBytes+extra}),
    extra===0);
  }
});

test('a sealed review bound to another authority or redaction policy cannot create a Checkpoint', async t => {
  const f = await fixture(t), installed = await f.open(), vector = vectors[0];
  const project = projector(vector);
  for (const changed of [{authorityScopeCid: C('8')}, {redactionPolicyCid: C('9')}]) {
    const gate = await f.authorization(installed, vector, {
      projectReview: (subject, bounds) => project({...subject, ...changed}, bounds),
    });
    const outcome = await gate.authorize('effect_commit', tuple, {subjectCid: vector.preview.effect_preview_cid});
    assert.equal(outcome.action, 'failure');
    assert.equal(outcome.error?.code, 'EffectReviewProjectionMismatch');
    gate.close();
  }
  assert.deepEqual((await installed.listCheckpoints({principalId: 'reviewer', after: '', limit: 10})).items, []);
});


test('a sealed review bound to another authority or redaction policy cannot create a Checkpoint', async t => {
  const f = await fixture(t), installed = await f.open(), vector = vectors[0];
  const project = projector(vector);
  for (const changed of [{authorityScopeCid: C('8')}, {redactionPolicyCid: C('9')}]) {
    const gate = await f.authorization(installed, vector, {
      projectReview: (subject, bounds) => project({...subject, ...changed}, bounds),
    });
    const outcome = await gate.authorize('effect_commit', tuple, {subjectCid: vector.preview.effect_preview_cid});
    assert.equal(outcome.action, 'failure');
    assert.equal(outcome.error?.code, 'EffectReviewProjectionMismatch');
    gate.close();
  }
  assert.deepEqual((await installed.listCheckpoints({principalId: 'reviewer', after: '', limit: 10})).items, []);
});

test('review output limits do not reselect the admitted private Preview policy', async t => {
  const inputLimits={maxWireBytes:1_000_000,maxNodes:100_000,maxDepth:64};
  const outputLimits={maxWireBytes:65536,maxNodes:10000,maxDepth:64};
  const run=control.seal('run_definition',canonicalText({
    version:'actql-run-definition/0.1',scope_id:'namespace-a-scope',run_id:'review-run',
    compiled_plan_cid:C('1'),invocation_template_cid:C('2'),
    authorization_context_cid:C('3'),input_artifact_set_cid:C('4'),
    created_at:'2026-09-24T00:00:00.000Z',valid_until:'2098-01-01T00:00:00.000Z',
  }),inputLimits);
  const preview=structuredClone(vectors[3].preview);
  // These private provenance identities are omitted from the public review.
  // All expected identities use the independent canonical preimage oracle.
  preview.barrier_provenance_cids=Array.from({length:1000},(_,i)=>hash({index:i})).sort();
  preview.run_identity_cid=run.identity;
  const {effect_preview_cid:ignored,run_identity_cid:runCid,authoring_context:authoring,...semantic}=preview;
  void ignored;void runCid;
  const member={...semantic.effects[0]};
  member.changes=member.changes.map(({row_idempotency_key:excluded,...row})=>{void excluded;return row;});
  semantic.effects=[member];
  preview.effect_preview_cid=hash(semantic);
  const wire=canonicalText(preview);
  assert.ok(Buffer.byteLength(wire)>outputLimits.maxWireBytes);
  const context=control.admitRunEvidence('authoring_context',canonicalText(authoring),inputLimits);
  const original=control.admitEffectComputationPreview(wire,run,context,inputLimits);
  const selectedPolicy={authorityScopeCid:C('7'),approvalClaims:['effect_scope_approved'],redactionPolicyCid:policy};
  assert.throws(()=>control.projectEffectComputationReview(original,selectedPolicy,outputLimits),{code:'MoonBitHostFailure'});
  const expectedBody={...vectors[3].body,effect_preview_cid:preview.effect_preview_cid,
    redaction_policy_cid:policy};
  const expected={...expectedBody,review_projection_cid:hash(expectedBody)};
  const quote=moon.clientProgramEffectReviewConstructionCapacity(wire,
    inputLimits.maxWireBytes,inputLimits.maxNodes,inputLimits.maxDepth,
    outputLimits.maxWireBytes,outputLimits.maxNodes,outputLimits.maxDepth);
  assert.notEqual(control.effectComputationReviewConstructionCapacity(
    original,outputLimits,inputLimits),undefined);
  assert.throws(()=>control.effectComputationReviewConstructionCapacity(
    {...original},outputLimits,inputLimits),/Foreign Effect computation Preview/);
  assert.notEqual(quote,undefined);
  assert.equal(moon.clientProgramEffectReviewConstructionCapacity(wire,0,
    inputLimits.maxNodes,inputLimits.maxDepth,outputLimits.maxWireBytes,
    outputLimits.maxNodes,outputLimits.maxDepth),undefined);
  const review=control.projectEffectComputationReview(original,selectedPolicy,outputLimits,inputLimits);
  assert.equal(review.wire,canonicalText(expected));
  assert.equal(review.identity,expected.review_projection_cid);
  assert.throws(()=>control.projectEffectComputationReview(original,selectedPolicy,
    {...outputLimits,maxWireBytes:Buffer.byteLength(review.wire)-1},inputLimits),{code:'MoonBitHostFailure'});
  assert.throws(()=>control.projectEffectComputationReview(original,selectedPolicy,outputLimits,
    {...inputLimits,maxNodes:2}),{code:'MoonBitHostFailure'});
  assert.throws(()=>control.projectEffectComputationReview({...original},selectedPolicy,outputLimits,inputLimits),/Foreign Effect computation Preview/);
  assert.throws(()=>control.admitEffectComputationPreview(wire.replace('private','changed'),run,context,inputLimits),{code:'MoonBitHostFailure'});
  assert.throws(()=>control.projectEffectComputationReview(original,selectedPolicy,outputLimits,
    {...inputLimits,maxWireBytes:-1}),/Invalid Effect review Preview/);
  // Saved/read/retirement admission uses the original Run policy, independently
  // of the smaller output policy. No projection upgrades execution authority.
  const restored=control.admitEffectComputationPreview(wire,run,context,inputLimits);
  assert.equal(control.effectComputationPreviewSemanticCid(restored),preview.effect_preview_cid);
  const f=await fixture(t),installed=await f.open();
  const gate=await f.authorization(installed,vectors[3],{
    reviewWire:wire,runDefinition:run,runDefinitionCid:run.identity,
    projectReview:(selection,bounds)=>control.projectEffectComputationReview(original,selection,bounds,inputLimits),
  });
  const waiting=await gate.authorize('effect_commit',tuple,{subjectCid:preview.effect_preview_cid});
  assert.equal(waiting.action,'waiting',JSON.stringify(waiting));
  const checkpoint=(await installed.listCheckpoints({principalId:'reviewer',after:'',limit:10})).items[0];
  assert.equal(checkpoint.reviewProjectionCid,expected.review_projection_cid);
  gate.close();await f.close(installed);
  const reopened=await f.open();
  const stored=await reopened.reviewCheckpoint({principalId:'reviewer',checkpointCid:checkpoint.checkpointCid,maxBytes:outputLimits.maxWireBytes});
  assert.equal(Buffer.from(stored.contentBase64,'base64').toString('utf8'),review.wire);
});
