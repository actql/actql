import assert from 'node:assert/strict';
import test from 'node:test';
import {generateKeyPairSync} from 'node:crypto';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import * as runtime from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checked} from '../host-common/runtime-result.mjs';
import {installClientEffectObservations} from './client-effect-observations.mjs';
import {createClientOwnerCursorCodec} from './client-owner-cursor.mjs';
const {clientNodeOwnerObservationControl} = runtime;
const cid = digit => `sha256:${digit.repeat(64)}`;
const ref = {namespaceId:'ns', authorityScopeCid:cid('a'), runDefinitionCid:cid('b')};
const effectOwner = {kind:'effect', scopeCid:cid('c'), streamCid:cid('d')};
const runOwner = {kind:'run', scopeCid:cid('c'), streamCid:cid('b')};
const keys = generateKeyPairSync('ed25519');
const codec = createClientOwnerCursorCodec({...keys,control:clientNodeOwnerObservationControl()});
const original = {revision:1,entryCid:cid('1'),entryJson:'{"state":"prepared"}'};
async function fixture(options = {}) {
  const {installClientOwnerObservations} = await import('./client-owner-observations.mjs');
  let allowed = true, ownerAllowed = true, reads = 0, runRevision = 7;
  const counters = {submitted:0,cancelled:0,sent:0};
  const sources = [
    {owner:runOwner, history:'not_provided', authorize:() => true,
      readSnapshot:async () => {reads++; return {revision:runRevision,value:{status:'running'}};}},
    {owner:effectOwner, history:'formal', authorize:() => ownerAllowed,
      readSnapshot:async () => {reads++; return {revision:1,value:{state:'prepared'}};},
      readPage:async ({after}) => ({kind:'page',generation:cid('1'),head:{revision:1,entryCid:cid('1')},
        previous:after === null ? null : original,entries:after === null ? [original] : []}), ...options.effect},
  ];
  const read = installClientOwnerObservations({control:clientNodeOwnerObservationControl(), authorizeRun:async () => allowed,
    sourcesFor:async () => sources, codec, maxEntries:8, maxWireBytes:8192});
  return {read:request => read({ref,...request}), counters, sources,
    get reads() {return reads;}, advanceRun() {runRevision=9;},
    denyRun() {allowed=false;}, denyOwner() {ownerAllowed=false;}};
}

test('Effect Owner projection preserves locator order and reports incomplete inventory', () => {
  const control = clientNodeOwnerObservationControl();
  const scope = cid('a'), locators = [cid('b'), cid('c')];
  assert.deepEqual(JSON.parse(control.effectSources(scope, 'page', locators, true)), {
    owners: locators.map(streamCid => ({kind:'effect', scopeCid:scope, streamCid})), problem:'limit_exceeded',
  });
  assert.deepEqual(JSON.parse(control.effectSources(scope, 'page', [], false)), {owners:[], problem:null});
  assert.deepEqual(JSON.parse(control.effectSources(scope, 'history_unrecoverable', [], false)), {
    owners:[], problem:'history_unrecoverable',
  });
  assert.deepEqual(JSON.parse(checked(control.effectState('{"state":"unknown","secret":"not disclosed"}'))), {state:'unknown'});
});

test('Effect Owner state projection rejects an entry without state as a host failure', () => {
  const control = clientNodeOwnerObservationControl();
  assert.throws(() => checked(control.effectState('{"revision":1}')),
    {code:'MoonBitHostFailure', cause:'InvalidClientEffectOwnerObservationState'});
});

test('Effect observations disclose neither an absent Store nor the details of a failed Ledger read', async t => {
  const {installClientOwnerObservations} = await import('./client-owner-observations.mjs');
  const root = await mkdtemp(join(tmpdir(), 'actql-effect-observation-inventory-'));
  let scopeReads = 0, original, allowed = true;
  const moon = {...runtime,
    clientRequestAuthorityScopeCid() {scopeReads++; return ref.authorityScopeCid;},
    clientRequestCallerId() {return 'owner-inventory-request';},
  };
  const control = clientNodeOwnerObservationControl();
  const authorize = () => allowed;
  const effect = installClientEffectObservations({moon, root, projection:control, authorize});
  t.after(async () => {
    try {await effect.close();}
    finally {await rm(root, {recursive:true, force:true});}
  });
  const observe = installClientOwnerObservations({control, codec, authorizeRun:authorize,
    sourcesFor: request => effect.sources(original, request), maxEntries:8, maxWireBytes:8192});
  const read = () => observe({ref, maxWireBytes:8192, cursors:[{owner:effectOwner, value:'unadmitted'}]});
  const unavailable = [{kind:'unavailable', owner:'effect', problem:{kind:'acquisition_failed'}}];

  const missingOriginal = await read();
  assert.deepEqual(missingOriginal.owners, unavailable);
  assert.equal(scopeReads, 0);
  original = {requestIdentity:{}};
  const missingStore = await read();
  assert.deepEqual(missingStore.owners, []);
  assert.deepEqual(missingStore.unmatchedCursors, [{index:0,kind:'unavailable'}]);
  assert.equal(scopeReads, 0);

  const privateDetail = 'BROKEN_LEDGER_PHYSICAL_DETAIL';
  await writeFile(join(root, 'effect-ledger.sqlite3'), privateDetail);
  const failedRead = await read();
  assert.deepEqual(failedRead.owners, unavailable);
  assert.deepEqual(failedRead.unmatchedCursors, missingStore.unmatchedCursors);
  assert.deepEqual(failedRead.revisionVector, []);
  assert(!JSON.stringify(failedRead).includes(privateDetail));
  assert(scopeReads > 0);
  const previousScopeReads = scopeReads;
  allowed = false;
  await assert.rejects(read(), {code:'RunObservationAccessDenied'});
  assert.equal(scopeReads, previousScopeReads);
});

test('mixed formal and current-only Owners report independent non-atomic observations', async () => {
  const f = await fixture(); const value = await f.read();
  assert.equal(value.consistency,'non_atomic');
  assert.equal(value.ordering,'owner_local');
  assert.deepEqual(value.ref,ref);
  assert.equal(value.owners[0].history.kind,'not_provided');
  assert.deepEqual(value.owners[0].snapshot,{revision:7,value:{status:'running'}});
  assert.equal(value.owners[1].history.kind,'page');
  assert.deepEqual(value.owners[1].history.entries,[{revision:1,entryCid:cid('1'),state:'prepared'}]);
  assert.equal(value.revision,undefined,'no global control revision is invented');
  assert.deepEqual(f.counters,{submitted:0,cancelled:0,sent:0});
});

for (const kind of ['retention_expired','history_unrecoverable','limit_exceeded']) {
  test(`Owner-certified ${kind} remains distinct from current snapshot and unsupported history`, async () => {
    const f = await fixture({effect:{readPage:async () => ({kind})}});
    const value = await f.read();
    assert.equal(value.owners[0].history.kind,'not_provided');
    assert.equal(value.owners[1].history.kind,kind);
    assert.equal(value.owners[1].snapshot.value.state,'prepared');
    assert.equal(value.owners[1].history.cursor,undefined);
    assert.deepEqual(f.counters,{submitted:0,cancelled:0,sent:0});
  });
}

test('one acquisition failure retains other Owner snapshots without claiming replay', async () => {
  const f = await fixture({effect:{readPage:async () => {throw new Error('PRIVATE_FAILURE');}}});
  const value = await f.read();
  assert.equal(value.owners[1].history.kind,'acquisition_failed');
  assert.equal(value.owners[0].snapshot.value.status,'running');
  assert(!JSON.stringify(value).includes('PRIVATE_FAILURE'));
});

test('current authorization precedes cursor decoding and is checked again after await', async () => {
  const f = await fixture(); const initial = await f.read();
  f.denyRun(); const before = f.reads;
  await assert.rejects(f.read({cursors:[initial.owners[1].history.cursor]}), {code:'RunObservationAccessDenied'});
  assert.equal(f.reads,before);
  const changed = await fixture({effect:{readSnapshot:async () => {
    changed.denyOwner(); return {revision:1,value:{secret:true}};
  }}});
  const value = await changed.read();
  assert.deepEqual(value.owners[1],{owner:'effect',kind:'unavailable'});
  assert(!JSON.stringify(value).includes('secret'));
});

test('foreign Run cursor gives a scoped mismatch, never a new execution or replay', async () => {
  const f = await fixture(); const first = await f.read();
  const next = await f.read({ref:{...ref,runDefinitionCid:cid('e')},cursors:[first.owners[1].history.cursor]});
  assert.equal(next.owners[1].history.kind,'cursor_mismatch');
  assert.equal(next.owners[1].history.entries,undefined);
  assert.deepEqual(f.counters,{submitted:0,cancelled:0,sent:0});
});

test('Owner observations keep currentness checks at the same physical boundaries', async () => {
  const {installClientOwnerObservations} = await import('./client-owner-observations.mjs');
  const trace = [];
  const position = {generation:original.entryCid, revision:1, entryCid:original.entryCid};
  const token = codec.issue({ref, owner:effectOwner, position});
  const read = installClientOwnerObservations({control:clientNodeOwnerObservationControl(),
    authorizeRun() {trace.push('run'); return true;}, maxEntries:8, maxWireBytes:8192,
    codec: {read(...args) {trace.push('cursor'); return codec.read(...args);},
      issue(...args) {trace.push('issue'); return codec.issue(...args);}},
    sourcesFor() {
      trace.push('sources');
      return [{owner:effectOwner, history:'formal', authorize() {trace.push('owner'); return true;},
        async readSnapshot() {trace.push('snapshot'); return {revision:1, value:{state:'prepared'}};},
        async readPage({after}) {
          trace.push('page');
          assert.deepEqual(after, position);
          return {kind:'page', generation:original.entryCid, head:{revision:1, entryCid:original.entryCid},
            previous:original, entries:[]};
        }}];
    }});
  const output = await read({ref, cursors:[{owner:effectOwner, value:token}]});
  assert.equal(output.owners[0].history.kind, 'page');
  assert.deepEqual(trace, ['run','sources','run','run','owner','snapshot','run','owner','cursor','page','issue',
    'run','owner','run','run','owner','run']);
});

test('snapshot updates do not reconstruct unavailable transitions or order independent histories', async () => {
  const f = await fixture();
  const first = await f.read();
  f.advanceRun();
  const next = await f.read({cursors:[first.owners[1].history.cursor]});
  assert.equal(next.owners[0].history.kind,'not_provided');
  assert.equal(next.owners[0].snapshot.revision,9);
  assert.equal(next.owners[0].history.entries,undefined);
  assert.equal(next.consistency,'non_atomic');
  assert.equal(next.revision,undefined);
});

test('Owner budgets reject invalid requests before reads and cap valid requests at the installation', async () => {
  const f = await fixture();
  const observed = [];
  const readPage = f.sources[1].readPage;
  f.sources[1].readPage = request => {
    observed.push({entries: request.maxEntries, bytes: request.maxWireBytes});
    return readPage(request);
  };
  for (const invalid of [{maxEntries: 0}, {maxEntries: 1.5}, {maxWireBytes: 1023}]) {
    await assert.rejects(f.read(invalid), {message: 'InvalidClientOwnerObservationRequest'});
  }
  assert.equal(f.reads, 0);
  await f.read({maxEntries: 10_000, maxWireBytes: 90_000});
  await f.read({maxEntries: 2, maxWireBytes: 4096});
  assert.deepEqual(observed.map(({entries}) => entries), [8, 2]);
  assert.equal(observed[0].bytes - observed[1].bytes, 4096);
});

test('Owner projection drops history before snapshot and keeps their revision custody in sync', async () => {
  const f = await fixture();
  f.sources[1].readSnapshot = async () => ({value:{text:'é'.repeat(250)}, revision:1});
  const full = await f.read();
  const historyLimited = await f.read({maxWireBytes: 3000});
  const snapshotLimited = await f.read({maxWireBytes: 1600});

  assert.equal(full.owners[1].history.kind, 'page');
  assert.equal(historyLimited.owners[1].history.kind, 'limit_exceeded');
  assert.deepEqual(historyLimited.owners[1].snapshot, full.owners[1].snapshot);
  assert.equal(historyLimited.revisionVector[1].historyHead, undefined);
  assert.equal(historyLimited.revisionVector[1].snapshotCid, full.revisionVector[1].snapshotCid);
  assert.equal(snapshotLimited.owners[1].history.kind, 'limit_exceeded');
  assert.deepEqual(snapshotLimited.owners[1].snapshotProblem, {kind:'limit_exceeded'});
  assert.deepEqual(snapshotLimited.revisionVector[1], {owner:effectOwner});
});

test('Owner snapshot acquisition classifies malformed revision before measuring bytes', async () => {
  const f = await fixture();
  let measured = false;
  const invalid = {revision:'1', value:{toJSON() {measured = true; return {};}}};
  f.sources[0].readSnapshot = async () => invalid;
  const output = await f.read();
  assert.deepEqual(output.owners[0].snapshotProblem, {kind:'acquisition_failed'});
  assert.equal(output.owners[0].snapshot, undefined);
  assert.equal(output.revisionVector[0].snapshotCid, undefined);
  assert.equal(measured, false);
});

test('the composite response budget includes every snapshot, vector and signed cursor', async () => {
  const {installClientOwnerObservations} = await import('./client-owner-observations.mjs');
  const sources = ['run','effect','publication','delivery','site'].map((kind,index) => ({
    owner:{kind,scopeCid:cid('c'),streamCid:cid(String(index+1))}, history:'not_provided',
    authorize:() => true,
    readSnapshot:async () => ({revision:1,value:{text:'x'.repeat(3000)}}),
  }));
  const read = installClientOwnerObservations({control:clientNodeOwnerObservationControl(), authorizeRun:() => true,sourcesFor:() => sources,
    codec,maxEntries:8,maxWireBytes:4096});
  const value = await read({ref});
  assert(Buffer.byteLength(JSON.stringify(value),'utf8') <= 4096);
  assert(value.owners.every(view => view.snapshotProblem?.kind === 'limit_exceeded'));
  assert.equal(value.consistency,'non_atomic');
});

test('Owner binding and hooks are captured before asynchronous snapshot acquisition', async () => {
  const f = await fixture();
  f.sources[1].readSnapshot = async () => {
    f.sources[1].owner = {...effectOwner,streamCid:cid('f')};
    f.sources[1].readPage = () => {throw new Error('CHANGED_HOOK');};
    return {revision:1,value:{state:'prepared'}};
  };
  const value = await f.read();
  assert.equal(value.owners[1].history.kind,'page');
  assert.deepEqual(value.owners[1].history.cursor.owner,effectOwner);
});

test('a current-only Owner cannot silently accept a purported history cursor', async () => {
  const f = await fixture();
  const value = await f.read({cursors:[{owner:runOwner,value:'not-a-cursor'}]});
  assert.equal(value.owners[0].history.kind,'cursor_mismatch');
  assert.equal(value.owners[0].snapshot.value.status,'running');
});

test('a page whose terminal entry differs from its advertised head is not replay evidence', async () => {
  const f = await fixture({effect:{readPage:async () => ({kind:'page',generation:cid('1'),
    head:{revision:1,entryCid:cid('2')},previous:null,entries:[original]})}});
  const value = await f.read();
  assert.equal(value.owners[1].history.kind,'acquisition_failed');
  assert.equal(value.owners[1].history.cursor,undefined);
});

test('snapshot identity changes independently of the Run control revision', async () => {
  const f = await fixture();
  let status = 'running';
  f.sources[0].readSnapshot = async () => ({revision:7,value:{status,control:{revision:7}}});
  const first = await f.read();
  status = 'needs_reconciliation';
  const second = await f.read();
  assert.notEqual(first.revisionVector[0].snapshotCid,second.revisionVector[0].snapshotCid);
  assert.match(second.revisionVector[0].snapshotCid,/^sha256:[a-f0-9]{64}$/u);
  assert.equal(second.revisionVector[0].snapshotRevision,undefined);
  assert.equal(second.owners[0].snapshot.value.control.revision,7);
});

test('an unmatched cursor is explicitly unavailable without certifying protected history absence', async () => {
  const f=await fixture();
  const value=await f.read({cursors:[{owner:{...effectOwner,streamCid:cid('e')},value:'foreign'}]});
  assert.deepEqual(value.unmatchedCursors,[{index:0,kind:'unavailable'}]);
  assert.equal(value.owners[0].history.kind,'not_provided');
  assert.equal(value.owners[1].history.kind,'page');
  assert.deepEqual(f.counters,{submitted:0,cancelled:0,sent:0});
});

test('undisclosable and unbound cursor positions have the same unavailable projection',async()=>{
  const f=await fixture();f.denyOwner();
  for(const owner of [effectOwner,{...effectOwner,streamCid:cid('e')}]){
    const value=await f.read({cursors:[{owner,value:'candidate'}]});
    assert.deepEqual(value.owners[1],{owner:'effect',kind:'unavailable'});
    assert.deepEqual(value.unmatchedCursors,[{index:0,kind:'unavailable'}]);
    assert.equal(value.revisionVector.length,1);
  }
});

test('generic unavailable details do not expose the number of protected streams',async()=>{
  const f=await fixture();f.denyOwner();
  f.sources.push({...f.sources[1],owner:{...effectOwner,streamCid:cid('e')}});
  const value=await f.read();
  assert.deepEqual(value.owners.filter(view=>view.owner==='effect'),[{owner:'effect',kind:'unavailable'}]);
  assert.equal(value.revisionVector.length,1);
});

test('protected stream count cannot change an independently disclosed snapshot budget',async()=>{
  const {installClientOwnerObservations}=await import('./client-owner-observations.mjs');
  const f=await fixture();f.denyOwner();
  f.sources[0].readSnapshot=async()=>({value:{text:'x'.repeat(500)}});
  const read=installClientOwnerObservations({control:clientNodeOwnerObservationControl(), authorizeRun:()=>true,sourcesFor:()=>f.sources,
    codec,maxEntries:8,maxWireBytes:3000});
  const first=await read({ref});
  f.sources.push({...f.sources[1],owner:{...effectOwner,streamCid:cid('e')}});
  const next=await read({ref});
  assert.deepEqual(next.owners[0],first.owners[0]);
  assert.deepEqual(next.revisionVector,first.revisionVector);
});

test('a later Owner await cannot retain an earlier revoked snapshot or vector',async()=>{
  const f=await fixture();let permitted=true;
  f.sources[0].authorize=()=>permitted;
  f.sources[0].readSnapshot=async()=>({value:{private:'OLDER_RICH_PROJECTION'}});
  f.sources[1].readSnapshot=async()=>{permitted=false;return {revision:1,value:{state:'prepared'}};};
  const value=await f.read();
  assert.deepEqual(value.owners.find(view=>view.owner==='run'),{owner:'run',kind:'unavailable'});
  assert.equal(value.revisionVector.length,1);
  assert.equal(value.revisionVector[0].owner.kind,'effect');
  assert(!JSON.stringify(value).includes('OLDER_RICH_PROJECTION'));
});

test('snapshot identity preserves data keys, decomposed Unicode and each newline form', async () => {
  const f=await fixture();
  let data={'e\u0301':'e\u0301\r\n'};
  f.sources[0].readSnapshot=async()=>({value:{data}});
  const first=await f.read();
  assert.deepEqual(first.owners[0].snapshot.value.data,{'e\u0301':'e\u0301\r\n'});
  const identities=[first.revisionVector[0].snapshotCid];
  for(const next of [{'é':'e\u0301\r\n'},{'e\u0301':'é\r\n'},{'e\u0301':'e\u0301\r'},{'e\u0301':'e\u0301\n'}]){
    data=next;
    identities.push((await f.read()).revisionVector[0].snapshotCid);
  }
  assert.equal(new Set(identities).size,5);
});
