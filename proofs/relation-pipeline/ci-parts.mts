// Independently owned fresh producers. Original report/receipt bytes are
// immutable; only the complete, audited union is a scientific success claim.
import assert from 'node:assert/strict';
import {existsSync, mkdirSync, readFileSync, writeFileSync, chmodSync, lstatSync, linkSync, unlinkSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {hash, snapshot} from './inventory.mjs';
import {auditFixture, fixturePath, type ExecutionTarget} from './fixture.mjs';
import {validate} from './evidence.mjs';
import {fixedCorpus} from './corpus.mjs';
import {baseRegistry, registry} from './registry.mjs';
import {registrations} from './obligations.mjs';
import {canonicalJson, canonicalExecutionReceipt, safePath, noLinks, inventory, fileDigest, sourceState, packArchive, verifyArchive, outputs} from './ci-artifacts.mjs';
import {partIds, capacityPartIds, mutationPartIds, partJobs, partStages, planDigest, partFamily, partRole} from './proof-parts.mjs';
import {validateCapacityPart, unionCapacityParts, type CapacityPart, type NativeParent} from './capacity/parts.mjs';
import {inspectMutationPart, joinMutationParts, type MutationPartReport, type MutationResult} from './mutation-parts.mjs';
import {pipelineEvidenceReader as reader} from './evidence-reader.mjs';

import type {PipelineExecution, PipelineReceipt} from './execute.mjs';

type PartState = ReturnType<typeof sourceState> & {workflow: {ref: string; sha: string}; planDigest: string};
type File = ReturnType<typeof inventory>[number];
type ParentTransport = Pick<CapacityPart, 'part' | 'parentStartup'> & {source?: CapacityPart['source']};
type ReportHead = {revision: string | null; source: ReturnType<typeof snapshot>; toolchain: Record<string, unknown>};
type NormalReport = Parameters<typeof validate>[0] & ReportHead & {executions: readonly PipelineExecution[]};
type MutationReport = MutationPartReport<MutationResult<PipelineExecution>> & ReportHead;
type InspectedPart = {
  reports: {path: string; sha256: string}[]; owners: string[];
  receipts: {path: string; sha256: string; target: ExecutionTarget; boundary: PipelineReceipt['boundary']; buildIdentity: string}[];
  observations: {id: string; receipt: string; target: ExecutionTarget; owner: string; caseDigest: string}[];
};
type PartEnvelope = PartState & {schema: typeof partSchema; partId: string; completedStages: readonly string[];
  restoration: {sourceRestored: boolean; fixtureClosed: boolean; workspacesClosed: boolean};
  files: File[]; evidence: InspectedPart};
type PartInput = {partId: string; result: string; artifactId: string; artifactDigest: string;
  archiveDigest: string; manifestDigest: string};
type Job = {result: string; outputs: Record<string, string>};
type Union = PartState & {schema: string; parts: Omit<PartInput, 'result'>[]; fileCount: number;
  expandedBytes: number; ownerCount: number; observationCount: number; manifests: PartEnvelope[]; verificationMs?: number};

export const partSchema = 'actql-pipeline-ci-part/0.1';
export {partJobs, partStages};
const targets: readonly ExecutionTarget[] = ['js','wasm','native'], prefix = '.artifacts/relation-pipeline/';
const encode = (value: unknown) => `${JSON.stringify(value, null, 2)}\n`;
const hex = /^[0-9a-f]{64}$/u;
const receiptPattern = new RegExp(`^(${partIds.join('|')})-[0-9a-z]+-[0-9a-z]+-[0-9]{4,5}-[A-Za-z0-9_-]+\\.json$`, 'u');

export function partState(root: string, env: NodeJS.ProcessEnv = process.env): PartState {
  const state = sourceState(root);
  assert(typeof env.GITHUB_WORKFLOW_REF === 'string' && env.GITHUB_WORKFLOW_REF.length > 0, 'Missing workflow identity');
  assert(/^[0-9a-f]{40}$/u.test(env.GITHUB_WORKFLOW_SHA!), 'Missing workflow source');
  return {...state, workflow: {ref:env.GITHUB_WORKFLOW_REF, sha:env.GITHUB_WORKFLOW_SHA!}, planDigest};
}
export function capacityPartExecutions<Execution>(report: ParentTransport & {executions: readonly Execution[]}): Execution[] {
  assert(capacityPartIds.includes(report.part));
  assert(Array.isArray(report.executions));
  if(partRole(report.part)==='capacity-support') {
    currentNativeParent(report);
    assert.equal(report.executions.length,0,'Support cannot manufacture generic executions');
  }
  // The independent Native diagnostic has its own audited schema, not a
  // generic fixture/workspace receipt. Never manufacture a second execution.
  return [...report.executions];
}
function currentNativeParent(report: ParentTransport): NativeParent {
  const parent=report.parentStartup!;
  assert.equal(parent?.version,'actql-current-chain-native-diagnostic/0.1','Missing current native parent execution');
  assert.equal(parent.target,'native','Foreign native parent target');
  assert.equal(parent.exit,0,'Failed native parent execution');
  assert.deepEqual(parent.source,report.source,'Foreign native parent source');
  assert.deepEqual(parent.command,['moon','test','--target','native',
    'src/connectors/local/current_chain_capacity_wbtest.mbt','--deny-warn'],'Foreign native parent command');
  return parent;
}
// Production calls this only after validateCapacityPart has performed the
// existing full Native audit (one actual case, log/binary/platform, original
// Source and ledger/custody facts). This binds its distinct transport files;
// it is not another scientific validator or a generic receipt adapter.
export function capacityNativeParentInputs(report: ParentTransport, read: (path: string) => Buffer): string[] {
  assert.equal(partRole(report.part),'capacity-support');
  const parent=currentNativeParent(report),directory=prefix+'current-chain-native/';
  const paths=new Set<string>();
  const input=(path: string)=>{safePath(path.slice(prefix.length));paths.add(path);return read(path);};
  const json=(path: string, value: unknown, message: string)=>assert.deepEqual(input(path),Buffer.from(encode(value)),message);
  json(prefix+'capacity/parent-control-probe/all.json',parent,'Changed native parent report');
  assert(hex.test(parent.logDigest),'Invalid native parent log identity');
  assert.equal(parent.logPath,directory+'logs/'+parent.logDigest+'.log','Foreign native parent log path');
  const log=input(parent.logPath);
  assert.equal(hash(log),parent.logDigest,'Changed native parent log');
  assert.deepEqual(input(directory+'native.log'),log,'Changed native parent original log');
  json(directory+'source.json',parent.executedSource,'Changed native parent executed source');
  assert(Object.hasOwn(parent,'providerConstruction'),'Missing native parent construction audit');
  const {providerConstruction:ignored,...original}=parent;void ignored;
  for(const value of [original,parent]) json(directory+'originals/'+hash(JSON.stringify(value))+'.json',
    value,'Changed native parent sealed original');
  assert(Object.keys(parent.artifacts).length>0,'Missing native parent binary');
  assert.deepEqual(Object.keys(parent.archives).sort(),Object.keys(parent.artifacts).sort(),'Foreign native parent archive');
  for(const [artifact,digest] of Object.entries(parent.artifacts)) {
    assert(hex.test(digest),'Invalid native parent binary identity');
    const path=directory+'binaries/'+digest;
    assert.equal(parent.archives[artifact],path,'Foreign native parent binary path');
    assert.equal(hash(input(path)),digest,'Changed native parent binary');
  }
  // The caller's mandatory Native audit already regenerates and checks these
  // observations against the same executed object/executable and tools.
  // Claim only those exact original inputs, never the whole code directory.
  const scalar=parent.providerCallbackCode!,references=parent.parentReferenceCode!;
  assert.equal(scalar?.status,'established','Missing native parent scalar code');
  assert.equal(references?.status,'established','Missing native parent reference code');
  assert.equal(references.objectDigest,scalar.objectDigest,'Different native parent code object');
  assert.equal(references.archive,scalar.archive,'Different native parent code object');
  const code=directory+'code/';
  for(const [proof,keys,extension] of [
    [scalar,['symbols','disassembly','linkedDisassembly'],''],
    [references,['symbols','object','linked'],'parent-ref-'],
  ] as const) {
    assert.equal(proof.platform,parent.runtime.platform,'Foreign native parent code platform');
    assert(hex.test(proof.objectDigest),'Invalid native parent code object identity');
    assert.equal(proof.archive,code+proof.objectDigest+'.o','Foreign native parent code object path');
    assert.equal(hash(input(proof.archive)),proof.objectDigest,'Changed native parent code object');
    for(const key of keys) {
      const entry=proof.logs[key];
      assert(hex.test(entry.digest),'Invalid native parent code log identity');
      assert.equal(entry.path,code+entry.digest+'.'+extension+key,'Foreign native parent code log path');
      assert.equal(hash(input(entry.path)),entry.digest,'Changed native parent code log');
    }
  }
  return [...paths].sort();
}
export function inspectPart(directory: string, partId: string, expected: PartState): InspectedPart {
  assert(partIds.includes(partId));
  const {local, read, report} = reader(directory);
  const reports: InspectedPart['reports'] = [];
  const refs: PipelineExecution[] = [];
  const nativeParentPaths = new Set<string>();
  const acceptReport = <Value extends ReportHead>(path: string, value = report(path) as Value): Value => {
    assert.equal(value.revision, expected.context.testedSha, 'Report from another checkout');
    assert.equal(value.source.digest, expected.source.digest, 'Report from another source');
    assert.equal(hash(JSON.stringify(value.source.sources)), expected.source.digest, 'Invalid source inventory');
    assert.deepEqual(value.toolchain, expected.toolchain.moonbit, 'Report toolchain differs');
    reports.push({path, sha256:fileDigest(join(directory,path))});
    return value;
  };
  const normal = (path: string, selected: typeof registry, target: ExecutionTarget) => {
    const value = acceptReport<NormalReport>(path);
    assert.equal(value.target,target); validate(value,value.source,selected);
    for(const execution of value.executions) assert.equal(execution.receipt.boundary.role,'normal','Baseline/final corpus has foreign owner role');
    assert.deepEqual(value.executions.flatMap(e=>e.receipt.cases.map(c=>c.testCase)),fixedCorpus(selected,registrations), 'Incomplete normal corpus');
    refs.push(...value.executions);
  };
  if (partFamily(partId) === 'capacity') {
    const value = acceptReport<CapacityPart>(`capacity/parts/${partId}.json`);
    validateCapacityPart(value,value.source,targets,read);
    refs.push(...capacityPartExecutions(value));
    if (partRole(partId) === 'capacity-support') {
      assert.equal(value.parentStartup!.revision,value.revision,'Foreign native parent revision');
      const path='capacity/parent-control-probe/all.json';
      assert.deepEqual(report(path),value.parentStartup,'Changed native parent report');
      for(const path of capacityNativeParentInputs(value,read)) nativeParentPaths.add(path.slice(prefix.length));
      reports.push({path,sha256:fileDigest(join(directory,path))});
      // Keep the independently audited Native report and exact payloads in
      // their original schema, separate from these final corpus receipts.
    }
    if (partRole(partId) === 'capacity-normal')
      for (const target of targets) normal(`${target}.json`,registry,target);
  } else {
    normal(`base-js-${partId}.json`,baseRegistry,'js');
    assert.deepEqual(report('exploration-decision.json'),expected.exploration);
    let owners: Pick<MutationReport, 'workspaces' | 'restorationOwner'> | undefined;
    for (const mode of expected.exploration.required ? ['fixed','explore'] : ['fixed']) {
      const value = acceptReport<MutationReport>(`${mode === 'fixed' ? 'fixed-mutations' : 'mutations'}-${partId}.json`);
      const currentOwners={workspaces:value.workspaces,restorationOwner:value.restorationOwner};
      if(owners) assert.deepEqual(currentOwners,owners,'Fixed/fresh mutation owners differ');
      else owners=currentOwners;
      refs.push(...inspectMutationPart(value,{partId,mode,source:value.source,decision:expected.exploration}));
    }
  }
  const paths = new Set<string>(), ids = new Set<string>(), owners = new Set<string>();
  const receipts: InspectedPart['receipts'] = [], observations: InspectedPart['observations'] = [];
  for (const execution of refs) {
    assert(execution.path.startsWith(prefix)); const path = safePath(execution.path.slice(prefix.length));
    assert(receiptPattern.test(path) && path.startsWith(`${partId}-`), 'Foreign part receipt namespace');
    assert(!paths.has(path),'Repeated receipt obligation'); paths.add(path);
    const receipt = canonicalExecutionReceipt(join(directory, path));
    assert.deepEqual(receipt,execution.receipt,'Receipt bytes differ from report');
    assert.equal(hash(JSON.stringify(receipt)),execution.digest);
    assert(targets.includes(receipt.target)); assert.equal(receipt.boundary.target,receipt.target);
    assert.equal(receipt.compiler,expected.toolchain.moonbit.moonc);
    assert.equal(receipt.buildIdentity,hash(JSON.stringify(receipt.boundary)));
    assert.equal(typeof receipt.boundary.workspace,'string'); owners.add(receipt.boundary.workspace);
    auditFixture(receipt,readFileSync(local(receipt.fixturePath)),readFileSync(local(receipt.logPath),'utf8'),receipt.target);
    assert(receipt.cases.length > 0);
    for (const entry of receipt.cases) {
      assert(entry.id.startsWith(`${partId}-`),'Foreign part observation namespace');
      assert(!ids.has(entry.id),'Repeated observation obligation'); ids.add(entry.id);
      observations.push({id:entry.id,receipt:path,target:receipt.target,owner:receipt.boundary.workspace,caseDigest:entry.caseDigest});
    }
    receipts.push({path,sha256:fileDigest(join(directory,path)),target:receipt.target,boundary:receipt.boundary,buildIdentity:receipt.buildIdentity});
  }
  // No hidden unclaimed execution may ride alongside a valid subset.
  for (const file of inventory(directory,{excludeManifest:true})) {
    if (receiptPattern.test(file.path)) assert(paths.has(file.path),'Unclaimed extra execution receipt');
    assert(!/^L-[CM][0-9][a-z]*-/u.test(file.path) || file.path.startsWith(`${partId}-`),'Foreign part payload');
    const common=['session-model.log','chain-model.log'].includes(file.path)
      || /^sources\/[0-9a-f]{64}\.json$/u.test(file.path)
      || new RegExp(`^${partId}-[0-9a-z]+-[0-9a-z]+-[0-9]{4,5}-[A-Za-z0-9_-]+\\.(json|inputs\\.json|fixture\\.mbt|log)$`,'u').test(file.path);
    const owned=partFamily(partId)==='capacity'
      ? (partRole(partId)==='capacity-support' ? file.path.startsWith('capacity/') || nativeParentPaths.has(file.path) : file.path.startsWith('capacity/binaries/') || file.path===`capacity/parts/${partId}.json`) || (partRole(partId)==='capacity-normal' && (targets.some(t=>file.path===`${t}.json`) || file.path.startsWith('final-artifacts/')))
      : ['exploration-decision.json',`base-js-${partId}.json`,`fixed-mutations-${partId}.json`,...(expected.exploration.required?[`mutations-${partId}.json`]:[])].includes(file.path);
    assert(common||owned,'Unexpected part evidence file');
    if(file.path.startsWith('capacity/parts/')) assert.equal(file.path,`capacity/parts/${partId}.json`,'Foreign capacity part report');
  }
  if (partRole(partId)==='capacity-support') assert.equal(refs.length,0,'Support cannot manufacture generic executions');
  else assert(receipts.length>0 && owners.size>0);
  return {reports:reports.sort((a,b)=>a.path.localeCompare(b.path)),owners:[...owners].sort(),
    receipts:receipts.sort((a,b)=>a.path.localeCompare(b.path)),observations:observations.sort((a,b)=>a.id.localeCompare(b.id))};
}
export function validatePartEnvelope(manifest: PartEnvelope, expected: PartState, partId: string): PartEnvelope {
  assert.deepEqual(Object.keys(manifest).sort(),['schema','partId','context','source','exploration','toolchain','workflow','planDigest','completedStages','restoration','files','evidence'].sort());
  assert.equal(manifest.schema,partSchema); assert.equal(manifest.partId,partId); assert(partIds.includes(partId));
  for (const key of ['context','source','exploration','toolchain','workflow','planDigest'] as const) assert.deepEqual(manifest[key],expected[key],`Different ${key}`);
  assert.equal(manifest.planDigest,planDigest,'Unknown partition plan');
  assert.deepEqual(manifest.completedStages,partStages[partId],'Incomplete part stages');
  assert.deepEqual(manifest.restoration,{sourceRestored:true,fixtureClosed:true,workspacesClosed:true},'Unclosed part');
  assert(Array.isArray(manifest.files)&&manifest.files.length>0&&manifest.files.length<=50000);
  const paths = new Set(); let total=0;
  for (const file of manifest.files) {
    assert.deepEqual(Object.keys(file).sort(),['path','kind','size','sha256'].sort()); safePath(file.path);
    assert.equal(file.kind,'file'); assert(hex.test(file.sha256)); assert(Number.isSafeInteger(file.size)&&file.size>=0&&file.size<=4*1024**3);
    total+=file.size;assert(total<=16*1024**3,'Oversized part evidence');
    assert(file.path!=='ci-seal.json'&&!paths.has(file.path),'Repeated inventory path'); paths.add(file.path);
  }
  assert.deepEqual(manifest.files.map(f=>f.path),[...paths].sort());
  assert.deepEqual(Object.keys(manifest.evidence).sort(),['reports','owners','receipts','observations'].sort());
  for (const key of ['reports','owners','receipts','observations'] as const) {
    assert(Array.isArray(manifest.evidence[key]));
    if(partRole(partId)==='capacity-support' && key!=='reports') assert.equal(manifest.evidence[key].length,0,'Support cannot manufacture generic evidence');
    else assert(manifest.evidence[key].length>0);
  }
  assert.equal(new Set(manifest.evidence.owners).size,manifest.evidence.owners.length,'Duplicate owner');
  assert.equal(new Set(manifest.evidence.receipts.map(e=>e.path)).size,manifest.evidence.receipts.length,'Duplicate receipt');
  assert.equal(new Set(manifest.evidence.observations.map(e=>e.id)).size,manifest.evidence.observations.length,'Duplicate observation');
  for (const report of manifest.evidence.reports) {
    assert.deepEqual(Object.keys(report).sort(),['path','sha256']);
    assert(paths.has(report.path)); assert.equal(manifest.files.find(f=>f.path===report.path)!.sha256,report.sha256);
  }
  for (const receipt of manifest.evidence.receipts) {
    assert(paths.has(receipt.path)&&receipt.path.startsWith(`${partId}-`),'Missing/foreign receipt');
    assert(manifest.evidence.owners.includes(receipt.boundary.workspace),'Foreign owner');
    assert(targets.includes(receipt.target)); assert.equal(receipt.boundary.target,receipt.target);
    assert.equal(receipt.buildIdentity,hash(JSON.stringify(receipt.boundary)),'Changed compiled owner');
    assert.equal(manifest.files.find(f=>f.path===receipt.path)!.sha256,receipt.sha256);
  }
  for (const observation of manifest.evidence.observations) {
    assert.deepEqual(Object.keys(observation).sort(),['id','receipt','target','owner','caseDigest'].sort());
    assert(observation.id.startsWith(`${partId}-`),'Foreign observation');
    const receipt=manifest.evidence.receipts.find(r=>r.path===observation.receipt);
    assert(receipt,'Observation has no receipt');
    assert.equal(observation.owner,receipt.boundary.workspace,'Foreign observation owner');
    assert.equal(observation.target,receipt.target,'Foreign observation target');
    assert(hex.test(observation.caseDigest),'Invalid case identity');
  }
  return manifest;
}
export function sealPart({root,directory,partId,expected,stages}:
  {root: string; directory: string; partId: string; expected: PartState; stages: readonly string[]}): PartEnvelope {
  assert(!existsSync(join(root,fixturePath)),'Executor fixture not closed');
  assert.equal(snapshot(root).digest,expected.source.digest,'Source not restored');
  const evidence = inspectPart(directory,partId,expected);
  const manifest: PartEnvelope={schema:partSchema,partId,...expected,completedStages:stages,
    restoration:{sourceRestored:true,fixtureClosed:true,workspacesClosed:true},files:inventory(directory,{excludeManifest:true}),evidence};
  validatePartEnvelope(manifest,expected,partId);
  writeFileSync(join(directory,'ci-seal.json'),encode(manifest),{flag:'wx'}); return manifest;
}
export function validatePartInputs(inputs: readonly PartInput[]): void {
  assert.deepEqual(inputs.map(i=>i.partId),partIds,'Missing, duplicate or extra part');
  const ids=new Set();
  for (const input of inputs) {
    assert.equal(input.result,'success','Part failed/cancelled/skipped');
    assert(/^[1-9][0-9]*$/u.test(input.artifactId),'Invalid artifact ID');
    assert(!ids.has(input.artifactId),'Repeated artifact ID');ids.add(input.artifactId);
    for (const key of ['artifactDigest','archiveDigest','manifestDigest'] as const) assert(hex.test(input[key]),`Invalid ${key}`);
  }
}
export function materializeVerifiedMember(from: string, to: string, sha256: string): void {
  // All part seals and scientific bindings are checked before this transfer.
  // Consume only the private extraction name; the original TAR stays exact.
  const before=lstatSync(from,{bigint:true});
  assert(before.isFile()&&before.nlink===1n,'Evidence must be an unlinked regular file');
  assert.equal(fileDigest(from),sha256,'Verified member bytes changed');
  noLinks(dirname(to));
  linkSync(from,to); // Exclusive, same-volume name creation; never copy on error.
  try {
    const source=lstatSync(from,{bigint:true}),target=lstatSync(to,{bigint:true});
    for(const key of ['dev','ino','mode','size','mtimeNs'] as const) {
      assert.equal(source[key],before[key],'Verified source identity changed');
      assert.equal(target[key],before[key],'Verified target identity changed');
    }
    assert.equal(source.nlink,2n);assert.equal(target.nlink,2n);
    unlinkSync(from);
  } catch(cause) {
    // Remove our new link only while the original source name still owns the
    // SAME inode. An uncertain removal retains the canonical bytes for failure.
    let source,target;
    try {source=lstatSync(from,{bigint:true});target=lstatSync(to,{bigint:true});} catch {}
    if(source?.dev===before.dev&&source.ino===before.ino&&
        target?.dev===before.dev&&target.ino===before.ino) {
      try {unlinkSync(to);}
      catch(cleanup) {throw new AggregateError([cause,cleanup],'Verified member link cleanup failed',{cause});}
    }
    throw cause;
  }
  chmodSync(to,0o444);
  assert.equal(fileDigest(to),sha256,'Materialized member bytes changed');
}
export function joinParts({inputs,expected,destination}:
  {inputs: readonly (PartInput & {directory: string})[]; expected: PartState; destination: string}): Union {
  validatePartInputs(inputs); assert(!existsSync(destination),'Union destination exists');
  const files=new Map<string, {file: File; directory: string}>(), owners=new Set<string>(), observations=new Set<string>();
  const manifests: PartEnvelope[]=[];
  const shared=(path: string)=>['session-model.log','chain-model.log','exploration-decision.json'].includes(path)
    || /^sources\/[0-9a-f]{64}\.json$/u.test(path) || /^capacity\/binaries\/(js|wasm|native)\/[0-9a-f]{64}$/u.test(path);
  for (const input of inputs) {
    const seal=join(input.directory,'ci-seal.json'); assert.equal(fileDigest(seal),input.manifestDigest);
    const manifest=canonicalJson<PartEnvelope>(seal); validatePartEnvelope(manifest,expected,input.partId);
    assert.deepEqual(inventory(input.directory,{excludeManifest:true}),manifest.files,'Transferred inventory differs');
    assert.deepEqual(inspectPart(input.directory,input.partId,expected),manifest.evidence,'Transferred obligations differ');
    for (const owner of manifest.evidence.owners) {assert(!owners.has(owner),'Foreign/reused part owner');owners.add(owner);}
    for (const observation of manifest.evidence.observations) {assert(!observations.has(observation.id),'Duplicate observation');observations.add(observation.id);}
    for (const file of manifest.files) {
      if (files.has(file.path)) {assert(shared(file.path),`Part path collision ${file.path}`);assert.deepEqual(files.get(file.path)!.file,file,'Shared bytes differ');}
      else files.set(file.path,{file,directory:input.directory});
    }
    manifests.push(manifest);
  }
  mkdirSync(dirname(destination),{recursive:true});noLinks(dirname(destination));mkdirSync(destination);
  for (const {file,directory} of files.values()) {
    const to=join(destination,file.path);mkdirSync(dirname(to),{recursive:true});
    materializeVerifiedMember(join(directory,file.path),to,file.sha256);
  }
  const {read,report}=reader(destination);
  const capacity=unionCapacityParts(capacityPartIds.map(id=>({path:`${prefix}capacity/parts/${id}.json`,report:report(`capacity/parts/${id}.json`) as CapacityPart})),read);
  writeFileSync(join(destination,'capacity/all.json'),encode(capacity),{flag:'wx'});
  for (const mode of expected.exploration.required?['fixed','explore']:['fixed']) {
    const name=mode==='fixed'?'fixed-mutations':'mutations';
    const value=joinMutationParts(mutationPartIds.map(id=>({path:`${prefix}${name}-${id}.json`,report:report(`${name}-${id}.json`) as MutationReport})),
      {mode,source:(report(`${name}-${mutationPartIds[0]}.json`) as MutationReport).source,decision:expected.exploration});
    writeFileSync(join(destination,`${name}.json`),encode(value),{flag:'wx'});
  }
  // Derived provenance only. No original report or receipt is altered.
  const result={schema:'actql-pipeline-ci-part-union/0.1',...expected,
    parts:inputs.map(({partId,artifactId,artifactDigest,archiveDigest,manifestDigest})=>({partId,artifactId,artifactDigest,archiveDigest,manifestDigest})),
    fileCount:files.size,expandedBytes:[...files.values()].reduce((sum,{file})=>sum+file.size,0),
    ownerCount:owners.size,observationCount:observations.size,manifests};
  return result;
}
export function requireValidation(job: Job | null | undefined, expected: PartState): void {
  assert.equal(job?.result,'success','Synthetic validation failed/cancelled/skipped');
  assert.deepEqual(job!.outputs,{'tested-sha':expected.context.testedSha,'source-digest':expected.source.digest,'plan-digest':planDigest},'Synthetic validation from another source/plan');
}
async function main() {
  const root=fileURLToPath(new URL('../../',import.meta.url));
  const [command,partId,stage]=process.argv.slice(2), directory=join(root,prefix), stateRoot=join(root,'.artifacts/pipeline-ci');
  if(command==='validation') {
    const state=partState(root);outputs({'tested-sha':state.context.testedSha,'source-digest':state.source.digest,'plan-digest':planDigest});return;
  }
  if(command==='join') {
    const expected=partState(root), needs: Record<string, Job>=JSON.parse(process.env.PIPELINE_NEEDS??'{}');
    assert.deepEqual(Object.keys(needs).sort(),[...Object.values(partJobs),'pipeline-validation'].sort());
    requireValidation(needs['pipeline-validation'],expected);
    const staging=process.env.PIPELINE_STAGING;assert(staging);
    const inputs=partIds.map(partId=>{const job=needs[partJobs[partId]], out=job.outputs;return {partId,result:job.result,
      artifactId:out['artifact-id'],artifactDigest:out['artifact-digest'],archiveDigest:out['archive-digest'],manifestDigest:out['manifest-digest'],directory:join(staging,`${partId}-verified`)};});
    validatePartInputs(inputs);const began=performance.now();
    for(const input of inputs) verifyArchive(join(staging,input.partId),input.directory,input.archiveDigest);
    const result=joinParts({inputs,expected,destination:directory});result.verificationMs=performance.now()-began;
    mkdirSync(stateRoot,{recursive:true});writeFileSync(join(stateRoot,'join.json'),encode(result));
    console.log(`Verified ${partIds.length} fresh parts: ${result.fileCount} files, ${result.expandedBytes} bytes, ${Math.round(result.verificationMs)}ms`);return;
  }
  assert(partIds.includes(partId));assert.equal(process.env.ACTQL_PIPELINE_PART,partId,'Part environment differs');
  const output=join(stateRoot,partId);
  if(command==='begin') {
    const state=partState(root); assert(!existsSync(join(root,fixturePath)));
    mkdirSync(output,{recursive:true});writeFileSync(join(output,'start.json'),encode(state),{flag:'wx'});writeFileSync(join(output,'stages.json'),encode(['source']),{flag:'wx'});
  } else if(command==='stage') {
    const path=join(output,'stages.json'), stages=canonicalJson<string[]>(path);assert.equal(stage,partStages[partId][stages.length],'Wrong stage ordering');stages.push(stage);writeFileSync(path,encode(stages));
  } else if(command==='seal') {
    const expected=canonicalJson<PartState>(join(output,'start.json'));assert.deepEqual(partState(root),expected,'Source/toolchain changed');
    sealPart({root,directory,partId,expected,stages:canonicalJson<string[]>(join(output,'stages.json'))});
    outputs({'archive-digest':packArchive(directory,join(output,'evidence.tar')),'manifest-digest':fileDigest(join(directory,'ci-seal.json'))});
  } else assert.fail('Use begin|stage|seal PART, validation, or join');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)) await main();
