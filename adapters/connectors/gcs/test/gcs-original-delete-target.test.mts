// Actual portable request and original preparation child. Credential/transport
// controls below are explicit: not installed funding, authority or dispatch.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import * as moon from '../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js';
import * as common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {fixtureCommonRuntime} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import {registerCredentialHttpAdmission} from '../../../host-common/remote-credential-control.mjs';
import {prepareInstalledRowCaptureChild} from '../../../host-node/installed-row-capture-cleanup.mjs';
import {captureInstalledEffectPlanRecipe, installedEffectRegisteredCatalogRecipe, selectInstalledEffectCredentialOperation}
  from '../../../host-node/installed-effect-recipe.mjs';
import {createInstalledMappedRequestMatch} from '../../../host-node/installed-row-effect-commit.mjs';
import {createInstalledRowEffectRequests} from '../../../host-node/installed-row-effect-members.mjs';
import {installedRowEffectConstructionLimits} from '../../../host-node/installed-row-effect.mjs';
import {createGcsDeleteDriver, gcsDeleteOperation, gcsDeleteTargetRead} from '../host/gcs-delete-driver.mjs';
import {gcsDeleteRecipe} from '../host/gcs-delete-recipe.mjs';
import {prepareGcsObjectBinding, createGcsMutationRequestChild,
  borrowOwnedGcsObjectDeleteTarget, ownedGcsObjectRequestCid, prepareRegisteredGcsDeleteFromTarget,
  projectOwnedGcsDeleteRecovery, registeredGcsDeleteHttp, restoreRegisteredGcsDelete}
  from '../site/gcs-owned-object-request.mjs';

type ChildOptions = Parameters<typeof createGcsMutationRequestChild>[0];
const {clientEffectMappedRowMatches, clientEffectRequestFactsAdmit} = common;

const cid = (c: string) => `sha256:${c.repeat(64)}`;
const hash = (bytes: Buffer) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
const raw = Buffer.from('{"bucket":"bucket","name":"in/é%2F.csv","generation":"9007199254740993","metageneration":"2","size":"7","metadata":{"keep":"=é\\r\\n","actql-request":"old"}}');
function fixture(overrides: Partial<ChildOptions> = {}) {
  const kind = overrides.kind ?? 'delete';
  const binding = prepareGcsObjectBinding(moon, {kind, bucket:'bucket',prefix:'in/',
    catalogCid:cid('a'),installationCid:cid('b'),contractCid:cid('c'),
    permissions:['storage.objects.get',kind === 'delete' ? 'storage.objects.delete':'storage.objects.update'],
    metadata:{maxBytes:8192,maxNodes:1000,maxDepth:12,maxEntries:16},
    maxPathBytes:4096,maxBodyBytes:8192,maxIdentityBytes:16384});
  const scope = {issuerAuthority:'fixture',principal:'operator',namespaceId:'fixture',environment:'test',
    siteKey:'site',siteGeneration:1,runtimeBundleCid:cid('a'),connectorRegistration:'gcs',
    connectorRevision:'gcs/0.1',resourceOrigin:'https://storage.googleapis.com',operation:'gcs:file:read',
    runInvocationCid:cid('b'),taskAttempt:1,dispatchRequestCid:cid('c'),
    expiresUnixMilliseconds:BigInt(Date.now()+60000),maxUses:1};
  let reads=0,fences=0,authorizations=0,current=true;
  const child=createGcsMutationRequestChild({moon,binding,kind,name:'in/é%2F.csv',
    value:kind==='delete'?{}:{content_type:'text/csv'},marker:cid('d'),
    maxProjectionBytes:8192,maxRequestBytes:4096,maxSecretBytes:128,
    credential:{control:registerCredentialHttpAdmission({identity:()=>cid('a')},fixtureCommonRuntime),journal:{claim(){},authorize(){},finish(){}},
      resolveSecret:async()=>'fixture-only'} as unknown as ChildOptions['credential'],
    authorizationForRow:async()=>{authorizations++;return {scope,grant:{},useId:'original-read'};},
    assertCurrent(){fences++;if(!current)throw new Error('OriginalSiteRetired');},
    callResource:async()=>{reads++;return{accepted:true,statusCode:200,useCid:cid('e'),body:raw,headers:[]};},
    ...overrides});
  return{child,binding,reads:()=>reads,fences:()=>fences,authorizations:()=>authorizations,
    revoke:()=>{current=false;}};
}

test('registered DELETE projects the same funded target response and conditional empty-body request', () => {
  const {binding} = fixture();
  const name = 'in/é%2F.csv';
  const target = {useCid: cid('e'), statusCode: 200, body: raw};
  const headers = [['content-encoding', 'identity'], ['x-goog-generation', '9007199254740993'],
    ['x-goog-metageneration', '2']] as const;
  let originalCurrent = true;
  const current = () => { if (!originalCurrent) throw new Error('OriginalTargetRetired'); };
  const http = registeredGcsDeleteHttp({moon, binding, secretPath: 'GCS_TOKEN'});
  const capture = http.targetForName(name);
  assert.deepEqual(capture.responseHeaders, headers.map(([key]) => key));
  assert.equal(capture.path, '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv');
  const request = prepareRegisteredGcsDeleteFromTarget({moon, binding, name,
    response: {observation: target, headers}, maxProjectionBytes: 8192, current});
  assert.deepEqual(http.write(request), {method: 'DELETE',
    path: capture.path + '?generation=9007199254740993&ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2',
    body: ''});
  assert.deepEqual(http.target(request).project(target, headers), {versionCid: hash(raw)});
  assert.deepEqual(http.target(request).project(target, []), {versionCid: hash(raw)});
  assert.throws(() => http.target(request).project(target, [['x-goog-metageneration', '3']]),
    {code: 'GcsInvalidObjectTargetObservation'});
  const changed = Buffer.from(raw.toString().replace('"metageneration":"2"', '"metageneration":"3"'));
  assert.deepEqual(http.target(request).project({...target, body: changed}, [['x-goog-metageneration', '3']]),
    {versionCid: hash(changed)});
  assert.throws(() => http.target(request).project({...target, statusCode: 404}, []),
    {code: 'GcsInvalidObjectTargetObservation'});
  assert.throws(() => http.write({...request}), {code: 'ForeignGcsObjectRequest'});
  const recovery = projectOwnedGcsDeleteRecovery(request, binding, 8192);
  assert.equal(recovery.observationCid, hash(raw));
  const saved = JSON.parse(recovery.wire);
  assert.deepEqual(saved.responseHeaders, headers);
  assert.equal(saved.responseBase64, raw.toString('base64'));
  const restore = (wire: string) => restoreRegisteredGcsDelete({moon, binding, wire,
    maxBytes: 8192, maxProjectionBytes: 8192});
  const restored = restore(recovery.wire);
  assert.deepEqual(http.write(restored), http.write(request));
  assert.equal(ownedGcsObjectRequestCid(restored, binding), ownedGcsObjectRequestCid(request, binding));
  assert.throws(() => restore(JSON.stringify({...saved, responseBase64: Buffer.concat([Buffer.from(' '), raw]).toString('base64')})),
    {code: 'GcsStaleObjectObservation'});
  assert.throws(() => restore(JSON.stringify({...saved, responseHeaders: [['x-goog-generation', '5']]})),
    {code: 'GcsInvalidObjectChanges'});
  assert.throws(() => restore(JSON.stringify({...saved, body: '{}'})), {code: 'GcsInvalidObjectChanges'});
  assert.throws(() => restore(JSON.stringify({...saved, requestCid: cid('f')})), {code: 'GcsInvalidObjectChanges'});
  originalCurrent = false;
  assert.throws(() => projectOwnedGcsDeleteRecovery(request, binding, 8192), /OriginalTargetRetired/u);
  assert.throws(() => http.write(request), /OriginalTargetRetired/u);
  assert.equal(http.write(restored).body, '');
});

test('registered GCS recipe admits only its declared funded target slot', () => {
  const recipe = gcsDeleteRecipe({moon: common, providerMoon: moon, limits: installedRowEffectConstructionLimits(),
    maxSecretBytes: 128, identityUnits: 500n});
  const operations = {target: gcsDeleteTargetRead.operation, write: gcsDeleteOperation};
  assert.equal(installedEffectRegisteredCatalogRecipe(common, recipe, {...operations, targetSlot: gcsDeleteTargetRead.slot}), true);
  assert.equal(installedEffectRegisteredCatalogRecipe(common, recipe, operations), false);
  assert.equal(installedEffectRegisteredCatalogRecipe(common, recipe, {...operations, targetSlot: 'other'}), false);
  const capture = selectInstalledEffectCredentialOperation(common, recipe, 'capture-target', gcsDeleteTargetRead.slot);
  const resume = selectInstalledEffectCredentialOperation(common, recipe, 'resume-target', gcsDeleteTargetRead.slot);
  const write = selectInstalledEffectCredentialOperation(common, recipe, 'write');
  assert.ok(capture?.responseExtent);
  assert.ok(resume?.responseExtent);
  assert.notEqual(capture.operationIndex, resume.operationIndex);
  const withoutResponse = Object.freeze({...recipe,
    credentialOperations: Object.freeze(recipe.credentialOperations!.map(slot =>
      slot === resume ? Object.freeze({...slot, responseExtent: undefined}) : slot))});
  const admitted = captureInstalledEffectPlanRecipe(common, withoutResponse,
    recipe.memberOperations.length + recipe.rowOperations.length);
  assert.equal(installedEffectRegisteredCatalogRecipe(common, admitted,
    {...operations, targetSlot: gcsDeleteTargetRead.slot}), false);
  assert.ok(write);
  assert.equal(write.maxRequestBytes, 4096);
  assert.equal(write.maxTargetBytes, 4096);
});

test('registered GCS driver consumes one managed before GET and restores the original saved dispatch tag', async () => {
  const {binding} = fixture();
  const mapping = {resource: 'objects', mappingRef: 'fixture/delete', mappingCid: cid('c')};
  const member = {kind: 'delete', effectId: 'delete', memberIndex: 0, resource: mapping.resource, mapping};
  const driver = createGcsDeleteDriver({moon, binding, mapping, catalogCid: cid('a'), secretPath: 'GCS_TOKEN',
    siteCurrent() {}, limits: {maxRows: 1, maxRequestBytes: 4096, maxResponseBytes: 8192,
      maxProjectionBytes: 8192, maxRecoveryBytes: 8192}});
  const selector = 'in/é%2F.csv';
  const logical = driver.prepareRequest({member, selector});
  let gets = 0;
  const authorization = {grant: Object.freeze({}), useId: 'original-row'};
  const rows = await driver.observeTargets({member, entries: [logical],
    authorizationForRow: async () => authorization,
    readChild(original, _input, row, slot, project, prepareOperations) {
      assert.equal(original, authorization);
      assert.equal(row, 0);
      assert.equal(slot, driver.targetRead.slot);
      assert.deepEqual([...prepareOperations()], [['gcs:file:read', {method: 'GET',
        path: '/storage/v1/b/bucket/o/in%2Fe%CC%81%252F.csv',
        headers: [['accept', 'application/json'], ['accept-encoding', 'identity']],
        responseHeaders: ['content-encoding', 'x-goog-generation', 'x-goog-metageneration'],
      }]]);
      gets++;
      return project({useCid: cid('e'), statusCode: 200, accepted: true, body: raw,
        headers: [['x-goog-generation', '9007199254740993']]});
    }});
  assert.equal(gets, 1);
  assert.deepEqual(rows.map(row => (row as {versionCid: string}).versionCid), [hash(raw)]);
  const tag = cid('a');
  const final = driver.finalizeRequest({request: logical.request, requestTag: tag});
  driver.assertRequestFinalized(final.request, tag);
  assert.equal(driver.capabilityRequestCid(final.request), logical.requestCid);
  const recovery = {memberIndex: 0, ...driver.recoveryEntry({member, entries: [final], registeredRequestTags: [tag]})};
  const input = {member, rows: [{dispatchKeyCid: tag}], recovery, reserveRecoveryInput: (index: number) => index === 0};
  const restored = driver.recoverRegisteredCatalog(input).requestRows[0];
  assert.equal(driver.requestCid(restored), final.requestCid);
  assert.deepEqual(driver.registeredCatalogHttp.write(restored), driver.registeredCatalogHttp.write(final.request));
  assert.throws(() => driver.recoverRegisteredCatalog({...input, rows: [{dispatchKeyCid: cid('b')}]}),
    {code: 'InvalidGcsDeleteRecovery'});
  assert.throws(() => driver.recoverRegisteredCatalog({...input, reserveRecoveryInput: () => false}),
    {code: 'InvalidGcsDeleteRecovery'});
  assert.equal(gets, 1);
});

test('original DELETE child projects its one before read with exact guard and no after/value',async t=>{
  const f=fixture();t.after(()=>f.child.release());
  const{request}=await f.child.prepare();
  const view=borrowOwnedGcsObjectDeleteTarget(request,8192,f.binding);
  const fences=f.fences(),row=view.readFor(request) as {
    before: {metadata: {$json: unknown}};
  };
  assert.equal(f.fences(),fences+2);
  assert.deepEqual(row,{identity:'in/é%2F.csv',versionCid:hash(raw),
    before:{name:'in/é%2F.csv',content_type:null,metadata:{$json:{keep:'=é\r\n'}}},
    requestCid:ownedGcsObjectRequestCid(request,f.binding)});
  assert.equal(request.method,'DELETE');assert.equal(request.body,'');
  assert(request.path.endsWith('ifGenerationMatch=9007199254740993&ifMetagenerationMatch=2'));
  assert.equal(f.reads(),1);assert.equal(f.child.status().pending,true);
  assert(Object.isFrozen(row.before.metadata.$json));
  view.retire();
  assert.throws(()=>view.readFor(request),{code:'ForeignGcsObjectPreview'});
  assert.equal(f.child.status().pending,true,'view retirement is not child/physical ACK');
  assert.equal(await f.child.release(),true);
});

test('DELETE target rejects copied receiver/request, foreign purpose and retired original child',async t=>{
  const f=fixture(),patch=fixture({kind:'patch_metadata'});
  t.after(async()=>{await f.child.release();await patch.child.release();});
  const{request}=await f.child.prepare();
  const view=borrowOwnedGcsObjectDeleteTarget(request,8192,f.binding);
  assert.throws(()=>({...view}).readFor(request),{code:'ForeignGcsObjectPreview'});
  assert.throws(()=>view.readFor({...request}),{code:'ForeignGcsObjectPreview'});
  const patchRequest=(await patch.child.prepare()).request;
  assert.throws(()=>borrowOwnedGcsObjectDeleteTarget(patchRequest,8192),{code:'GcsInvalidObjectBinding'});
  f.revoke();assert.throws(()=>view.readFor(request),/OriginalSiteRetired/u);
  assert.equal(f.reads(),1);
  assert.equal(await f.child.release(),true);
  assert.throws(()=>view.readFor(request),{code:'ForeignGcsObjectRequest'});
});

test('DELETE target does not escape after projection callback retires the original child',async t=>{
  let child: ReturnType<typeof createGcsMutationRequestChild>, retireOnProjection=false;
  const selected={...moon,gcsObjectDeleteEffectTarget(...args: Parameters<typeof moon.gcsObjectDeleteEffectTarget>){
    const row=moon.gcsObjectDeleteEffectTarget(...args);
    if(retireOnProjection)void child.release();
    return row;
  }};
  const f=fixture({moon:selected});child=f.child;t.after(()=>child.release());
  const{request}=await child.prepare();
  const view=borrowOwnedGcsObjectDeleteTarget(request,8192,f.binding);
  retireOnProjection=true;
  assert.throws(()=>view.readFor(request),{code:'ForeignGcsObjectRequest'});
  assert.equal(f.reads(),1);
  await child.release();
  assert.equal(child.status().pending,false);
});

test('Common row admission refuses a foreign target on the original GCS DELETE child', async t => {
  const f = fixture();
  t.after(() => f.child.release());
  const children: Parameters<typeof prepareInstalledRowCaptureChild>[0]['children'] = [];
  const original = await prepareInstalledRowCaptureChild({children, create: () => f.child});
  const {request} = original;
  const view = borrowOwnedGcsObjectDeleteTarget(request, 8192, f.binding);
  assert.equal(children.length, 1);
  const facts = view.readFor(request);
  assert.ok(facts && typeof facts === 'object' && 'identity' in facts && typeof facts.identity === 'string');
  const {identity: selector} = facts;
  let reportedTarget = selector;
  const fail = (code: string): never => { throw Object.assign(new Error(code), {code}); };
  const {requestEntry} = createInstalledRowEffectRequests({
    ownerOf: () => ({owned: {
      requestFacts(candidate) {
        assert.equal(candidate, request);
        return {target: reportedTarget};
      },
      prepareRequest: () => assert.fail('The original request child already prepared these bytes'),
    }}),
    cidPattern: /^sha256:[0-9a-f]{64}$/u,
    admitRequestFacts(kind, candidate): candidate is {target?: unknown; value?: unknown} {
      return clientEffectRequestFactsAdmit(kind, candidate);
    },
    matchesMappedRequest: createInstalledMappedRequestMatch({clientEffectMappedRowMatches}),
    resourceFields: () => ({}),
    commandContentRow: () => assert.fail('DELETE has no command content'),
    fail,
  });
  const member = {kind: 'delete', effectId: 'remove', memberIndex: 0, resource: 'objects',
    mapping: {resource: 'objects', target: 'connector://exports/objects', mappingCid: cid('c'),
      mappingRef: 'mapping:exports.gcs.delete.v1', primaryIdentity: 'name', approval: 'required',
      rules: [{effect_kind: 'delete'}]}} as const;
  assert.equal(requestEntry(member, {selector}, original).request, request);
  reportedTarget = 'in/foreign';
  assert.throws(() => requestEntry(member, {selector}, original),
    {code: 'ForeignInstalledRowEffectRequest'});
  assert.equal(f.authorizations(), 1);
  assert.equal(f.reads(), 1);
  assert.equal(f.child.status().pending, true);
  await children[0].prepared?.release?.();
  assert.equal(f.child.status().pending, false);
  assert.throws(() => view.readFor(request), {code: 'ForeignGcsObjectRequest'});
});
