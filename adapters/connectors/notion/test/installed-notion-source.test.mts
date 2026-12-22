import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile,rename,writeFile} from 'node:fs/promises';
import {basename,join} from 'node:path';
import {createPublicKey} from 'node:crypto';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import {configuredHttpsSite} from '../../../host-node/configured-https-site.mjs';
import {ledgerUsageSpentFields} from '../../../host-common/ledger-contract.generated.mjs';
import {AcquisitionOpenError} from '../../../host-common/acquisition-outcome.mjs';
import {NotionUserListReadFailure} from '../site/user-list-read.mjs';
import {loadInstalledSource} from '../../../host-node/installed-source.mjs';
import {checkInstalledNotionSourceProfile,installedNotionSourceIdentityParts,loadInstalledNotionSource} from '../host/installed-notion-source.mjs';
import {installedNotionFixture} from './installed-notion.fixture.mjs';
import {openSqliteCredentialJournal} from '../../../site-node/sqlite-credential-journal.mjs';
import {installedFailureCode} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';

import type {ledgerUsageHasPendingResources as hasPendingResources,ledgerUsageSnapshot as snapshotUsage} from '../../../host-common/ledger-usage.mjs';
import type {NotionFixtureCause} from './property-item-read.fixture.mjs';

type IdentityPart = Awaited<ReturnType<typeof installedNotionSourceIdentityParts>>[number];
type IdentityParts = [IdentityPart,Extract<IdentityPart,{siteGeneration:number}>,
  Extract<IdentityPart,{originalStringsCid:string}>];
type CapturedRow = Readonly<{id:string;name:string}>;
type LedgerKey = keyof ReturnType<typeof snapshotUsage>;
type NotionOpenFailure = AcquisitionOpenError & {cause:NotionUserListReadFailure & {cause:NotionFixtureCause}};
const {ledgerUsageHasPendingResources,ledgerUsageSnapshot}:{
  ledgerUsageHasPendingResources:typeof hasPendingResources;ledgerUsageSnapshot:typeof snapshotUsage;
}=await import(new URL('../../../host-common/runtime-core.mjs',import.meta.url).href);

test('installed Notion users refuses missing original initialization or material without legacy fallback or I/O',async t=>{
  const f=await installedNotionFixture(t);
  await assert.rejects(loadInstalledNotionSource(f.profile,{...f.options,readerCapacity:{}} as Parameters<typeof loadInstalledNotionSource>[1]),
    {code:'NotionSourceInitializationUnavailable'});
  await assert.rejects(f.load({resolveSecret:undefined}),{code:'NotionCredentialMaterialUnavailable'});
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion closed profile rejects scope shortcuts undeclared resources and limit gaps',async t=>{
  const f=await installedNotionFixture(t);assert(Object.isFrozen(checkInstalledNotionSourceProfile(f.profile).limits));
  for(const profile of [{...f.profile,resources:['pages']},{...f.profile,readerCapacity:{retained:1,execution:1}},
    {...f.profile,siteProfilePath:'relative'},{...f.profile,limits:{...f.profile.limits,pageSize:101}},
    {...f.profile,limits:{...f.profile.limits,maxPages:0}},{...f.profile,limits:{maxRows:2}}])
    assert.throws(()=>checkInstalledNotionSourceProfile(profile),{code:'InvalidInstalledNotionSourceProfile'});
  for(const limit of ['maxRows','pageSize','maxIdentityBytes','maxValueNodes','maxValueTextBytes'])
    assert.throws(()=>checkInstalledNotionSourceProfile({...f.profile,limits:{...f.profile.limits,[limit]:0}}),
      {code:'InvalidInstalledNotionSourceProfile'});
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion original strings Site generation and selected TLS remain distinct at metadata loading',async t=>{
  const f=await installedNotionFixture(t),a=await installedNotionSourceIdentityParts(f.profile,{...f.profile,connectorId:'é'}) as IdentityParts,
    b=await installedNotionSourceIdentityParts(f.profile,{...f.profile,connectorId:'é'}) as IdentityParts;
  assert.notEqual(a[2].originalStringsCid,b[2].originalStringsCid);
  await writeFile(f.profile.siteProfilePath,JSON.stringify({...f.site,siteGeneration:2}));
  const next=await installedNotionSourceIdentityParts(f.profile,f.profile) as IdentityParts;assert.equal(next[1].siteGeneration,2);
  assert.equal(a[1].siteGeneration,1);assert.equal(typeof next[2].caSha256,'string');assert.equal(f.state.requests.length,0);
});

test('adopted Notion Source uses the lent Site document for the existing credential reader',async t=>{
  const f=await installedNotionFixture(t);
  const site=await readFile(f.profile.siteProfilePath);
  await rename(f.profile.siteProfilePath,f.profile.siteProfilePath+'.withheld');
  const source=await loadInstalledSource({profile:JSON.stringify(f.profile),
    siteFile:basename(f.profile.siteProfilePath),site,registration:'notion',current(){}},
  {...f.options,runtimeUrl:new URL(f.commonUrl),installationServices:f.initial.installationServices});
  const owner=source as unknown as Awaited<ReturnType<typeof loadInstalledNotionSource>>;
  try{
    assert.equal(f.state.requests.length,0);
    const preparation=await f.prepare(owner);
    const opened=await owner.openCapture(preparation);
    try{
      const original=opened.capture.originalCapture(),captured=opened.capture.source();
      assert.strictEqual(checked(f.common.clientProgramRowSourceCaptureSource(original)),captured);
      const exported=checked(f.common.clientProgramExportSourceCapture(captured,
        (opened as typeof opened & {requirement:unknown}).requirement,'adopted-notion-users'));
      assert.deepEqual(f.common.clientProgramSourceCaptureExportRows(exported).map(JSON.parse as (row:string)=>CapturedRow),
        [{id:'U1',name:'one'},{id:'U2',name:'two'}]);
      assert.equal(f.state.requests.length,2);
      assert.equal(f.state.resolutions,2);
    }finally{await opened.close();}
    assert.equal(ledgerUsageHasPendingResources(f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger)),false);
  }finally{await owner.close();}
});

test('configured HTTPS initializes and returns its adopted Notion Site from the borrowed capacity',async t=>{
  const f=await installedNotionFixture(t);
  const original=await f.load();
  const environment=original.environmentOriginal;
  assert.ok(environment);
  await original.close();

  const principal=f.options.principalId;
  const input={principal,sources:[{profile:JSON.stringify(f.profile),
    site_file:basename(f.profile.siteProfilePath),site:await readFile(f.profile.siteProfilePath),
    principal,registration:'notion'}]};
  await rename(f.profile.siteProfilePath,f.profile.siteProfilePath+'.withheld');
  const {openHostInitializationPreparation,closeHostInitializationPreparation}:
    typeof import('../../../local-node/request-preparation-adapter.mjs')=await import(
      process.env.ACTQL_TEST_PREPARATION_ADAPTER_URL ??
      new URL('../../../local-node/request-preparation-adapter.mjs',import.meta.url).href);
  const runtime:Parameters<typeof configuredHttpsSite>[0] &
    Parameters<typeof openHostInitializationPreparation>[1] & {
      clientProgramTakeHostInitializationSourceCapacity(owner:unknown):unknown;
      clientProgramCheckingEnvironmentCid(owner:unknown):string;
      clientProgramPreparePublicSourceEnvironment(owner:unknown,wire:string):unknown;
    }=await import(f.commonUrl);
  const environmentCid=JSON.parse(environment.wire).evidence_bundle_cid;
  const prepare_publication=(admitted:unknown)=>{
    assert.equal(runtime.clientProgramCheckingEnvironmentCid(admitted),environmentCid);
    const publication=runtime.clientProgramPreparePublicSourceEnvironment(admitted,
      JSON.stringify({environmentCid,aliases:[]}));
    assert.ok(publication);
    return {$tag:1,_0:publication} as const;
  };
  for(const failBeforeConstruction of [false,true]){
    const state={};
    let siteHeld=true;
    const parent=openHostInitializationPreparation(state,runtime,input,()=>{},()=>siteHeld);
    const capacity=runtimeField(checked(runtime.clientProgramTakeHostInitializationSourceCapacity(parent)),1);
    const selected=failBeforeConstruction ? {...runtime,clientProgramContinueInstalledSourceMaterial:undefined} : runtime;
    const site=configuredHttpsSite(selected,{runtimeUrl:new URL(f.commonUrl),resolveSecret:f.options.resolveSecret});
    let cleanupHandoffs=0;
    try{
      const initialized=site.load({input,effect:undefined,capacity,
        root:f.root,prepare_publication,
        accept_cleanup(){cleanupHandoffs++;},
        base_environment_wire:f.options.baseEnvironmentWire,
        effect_base_environment_wire:undefined},f.options.runtimeBundleCid);
      if(failBeforeConstruction) await assert.rejects(initialized,{code:'InstalledSourceInitializationRuntimeUnavailable'});
      else {
        assert.equal(await initialized,true);
        const operation=site.request(undefined);
        const declared=operation.describe(original.sourceReadAccesses[0].sourceRef);
        assert.ok(declared?.declaration && declared.provider && declared.input_limits);
        assert.equal(declared.connection,original.sourceReadAccesses[0].connection);
        assert.equal(operation.describe('connector://foreign/site/users'),undefined);
      }
      assert.equal(cleanupHandoffs,1);
      assert.equal(f.state.requests.length,0);
      assert.equal(f.state.resolutions,0);
    }finally{
      await site.close();
      siteHeld=false;
      closeHostInitializationPreparation(state);
    }
  }
});

test('adopted Notion Source refuses a profile pointing at another Site document',async t=>{
  const f=await installedNotionFixture(t);
  const site=await readFile(f.profile.siteProfilePath);
  await assert.rejects(loadInstalledSource({profile:JSON.stringify(f.profile),
    siteFile:'another-site.json',site,registration:'notion',current(){}},
  {...f.options,runtimeUrl:new URL(f.commonUrl),installationServices:f.initial.installationServices}),
  {code:'ForeignAdoptedSourceSite'});
  assert.equal(f.state.requests.length,0);
  assert.equal(f.state.resolutions,0);
});

test('installed Notion actual SQL and AQL retain original multi-page users and close the same Host reader',async t=>{
  for(const format of ['sql','aql'] as const){
    const f=await installedNotionFixture(t),source=await f.load(),preparation=await f.prepare(source,{format});
    const opened=await source.openCapture(preparation);await f.retain(opened,preparation.ledger);
    const original = opened.capture.originalCapture();
    const captured = opened.capture.source();
    assert.strictEqual(checked(f.common.clientProgramRowSourceCaptureSource(original)), captured);
    const exported=checked(f.common.clientProgramExportSourceCapture(captured,
      (opened as typeof opened & {requirement:unknown}).requirement,'installed-notion-user-test'));
    // AcquisitionSelect retains only these query-required original columns.
    // The complete Source schema and provider-row admission remain unchanged.
    assert.deepEqual(f.common.clientProgramSourceCaptureExportRows(exported).map(JSON.parse as (row:string)=>CapturedRow),[
      {id:'U1',name:'one'},
      {id:'U2',name:'two'}]);
    assert.equal(f.state.requests.length,2);assert.equal(f.state.resolutions,2);
    assert.equal(ledgerUsageHasPendingResources(f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger)),true);
    await opened.close();
    assert.equal(ledgerUsageHasPendingResources(f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger)),false);
    assert.equal(f.state.requests.length,2);
    await source.close();
    const verifier = createPublicKey(await readFile(join(f.root, 'credential-authority.pub')));
    const journal = openSqliteCredentialJournal(f.site.journalRoot, {credentialAuthorities: new Map([
      [f.site.credentialAuthorityId, new Map([[f.site.credentialKeyId, verifier]])],
    ])});
    try {
      const uses = [...journal.recover()].sort((left, right) => left.useOrdinal - right.useOrdinal);
      assert.deepEqual(uses.map(use => [use.useOrdinal, use.outcome]), [[1, 'succeeded'], [2, 'succeeded']]);
      assert.equal(uses[1].grantCid, uses[0].grantCid);
      assert.notEqual(uses[1].useCid, uses[0].useCid);
    } finally {
      journal.close();
    }
  }
});

test('ordinary installed Notion entrance selects the real factory and refuses missing normal supply',async t=>{
  const f=await installedNotionFixture(t),path=join(f.root,'source.json');await writeFile(path,JSON.stringify(f.profile));
  await assert.rejects(loadInstalledSource(path,{...f.options,runtimeUrl:new URL(
    '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url)}),
  installedFailureCode('NotionSourceInitializationUnavailable'));assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion copied preparation or absent original Ledger cannot dispatch users',async t=>{
  const f=await installedNotionFixture(t),source=await f.load(),p=await f.prepare(source);
  assert.throws(()=>source.ledgerCapacity({...p.preparedSource}),{code:'InstalledSourcePreparationMismatch'});
  await assert.rejects(source.openCapture({...p,ledger:undefined}),{code:'InstalledProviderSourceLedgerRequired'});
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion same Site and runtime retain the original connector identity',async t=>{
  const f=await installedNotionFixture(t),first=await f.load();
  f.profile.connectorId='other-workspace';const other=await f.load();
  f.profile.connectorId='workspace';const original=await f.load();
  assert.notEqual(first.connectorBindings[0].bindingCid,other.connectorBindings[0].bindingCid);
  assert.equal(first.connectorBindings[0].bindingCid,original.connectorBindings[0].bindingCid);
  assert.notEqual(first.sourceReadAccesses[0].sourceRef,other.sourceReadAccesses[0].sourceRef);
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion actual Account denial refuses preparation before a Credential use or HTTP',async t=>{
  const f=await installedNotionFixture(t,{account:'deny'}),source=await f.load();
  await assert.rejects(f.prepare(source),{code:'ACTQL_E_ACCOUNT_DENIED'});
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});

test('installed Notion lost original reply keeps Journal Unknown after original reader retirement without resend',async t=>{
  const f=await installedNotionFixture(t),source=await f.load(),preparation=await f.prepare(source);
  const before=ledgerUsageSnapshot(f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger));
  f.state.beforeResponse=request=>request.socket.destroy();let original:NotionOpenFailure|undefined;
  await assert.rejects(source.openCapture(preparation),(error:NotionOpenFailure)=>{
    original=error;return error instanceof AcquisitionOpenError&&error.outcome==='stopped'&&
      error.recovery===undefined&&error.cause instanceof NotionUserListReadFailure;
  });
  // Physical acquisition end and the original durable attempt outcome are
  // separate. The SAME acknowledged reader may retire; it cannot turn the
  // lost reply into success, failed business evidence, or an unspent attempt.
  assert.equal(original!.code,'NotionUserListReadFailed');
  assert.ok(original!.cause.cause);assert.deepEqual(f.state.rows,[]);
  const retired=f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger);
  assert.equal(ledgerUsageHasPendingResources(retired),false);
  const spent=ledgerUsageSnapshot(retired);
  for(const field of ledgerUsageSpentFields){
    const key=field.replace(/_([a-z])/gu,(_match,letter)=>letter.toUpperCase()) as LedgerKey;
    assert(spent[key]>=before[key]);
  }
  await source.close();
  assert.deepEqual(f.common.clientProgramMultiCapturedLedgerUsage(preparation.ledger),retired);
  const publicKey=createPublicKey(await readFile(join(f.root,'credential-authority.pub')));
  const journal=openSqliteCredentialJournal(f.site.journalRoot,{credentialAuthorities:new Map([
    [f.site.credentialAuthorityId,new Map([[f.site.credentialKeyId,publicKey]])]])});
  try{const recovered=journal.recover();assert.equal(recovered.length,1);assert.equal(recovered[0].outcome,'unknown');}
  finally{journal.close();}
  assert.equal(f.state.requests.length,1);assert.equal(f.state.resolutions,1);
});

test('installed Notion optional TLS authority is bounded original PEM before native transport',async t=>{
  const f=await installedNotionFixture(t);
  await assert.rejects(installedNotionSourceIdentityParts(f.profile,{...f.profile,limits:{...f.profile.limits,maxCaBytes:1}}));
  const path=join(f.root,'untrusted.pem');await writeFile(path,Buffer.from([0xff,0x80,0x01]));
  await writeFile(f.profile.siteProfilePath,JSON.stringify({...f.site,caPath:path}));
  await assert.rejects(installedNotionSourceIdentityParts(f.profile,f.profile),{code:'InvalidInstalledNotionTlsAuthority'});
  assert.equal(f.state.requests.length,0);assert.equal(f.state.resolutions,0);
});
