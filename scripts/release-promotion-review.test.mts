// Inert cold bytes and supplied receipt DATA. No archive producer, public
// install, trusted job/approval, registry/current channel or mutation is tested.
import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {chmod, lstat, mkdir, mkdtemp, readFile, readdir, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {inspect} from 'node:util';
import {releaseVersion} from './release-version.mjs';
import {promotionPlan} from './release-channels.mjs';
import {prepareReleaseReview, prepareReleasePromotionReview, verifyReleasePromotionReview,
  releasePromotionReviewSummary, verifyReleaseSet} from './release-set.mjs';
import {runRelease} from './release.mjs';
import {promoteNpmReleaseChannels} from './publish-package-release.mjs';

type Review = Awaited<ReturnType<typeof prepareReleasePromotionReview>>;
type NodeEvidence = Extract<Review['publicEvidence'][number], {declaredApprovalAcceptance: unknown}>;
type PromotionInput = Parameters<typeof promoteNpmReleaseChannels>[0];
type RunNpm = PromotionInput['runNpm'];
type HarnessRunNpm = (...args: Parameters<RunNpm>) => unknown;
type HarnessPromotionInput = Omit<Partial<PromotionInput>, 'runNpm'> & {runNpm?: HarnessRunNpm} & Record<string, unknown>;
type SyntheticInstalled = {
  entry: string; version: string; lockfileVersion: number; lockBytes: number; lockSha256: string;
  payloads: {name: string; version: string; integrity: string; originalArchiveSha256: string}[];
};
type SyntheticProvider = {
  entry: string; installed: SyntheticInstalled;
  phases: {case: string; phase: string; status: string; pid: number; actual: {
    phase: string; maxCalls: number; calls: number; projectTlsConnects: number;
    registeredSdk?: boolean; projectCredential: boolean; firstCloseReturned: boolean; aliveScopedFD0: boolean;
    usageMode?: string; tasks?: number; requests?: number;
    originalModelStarts: number; originalRunDefinitionCid: string;
    registeredEvidence: {providerId: string; attemptCid: string; modelTaskCid: string; slotCid: string;
      rawHoldingCid: string; invocationCid: string; accountingCid: string; state: string}[];
    originalSavedFirst?: boolean;
  }}[];
};
type PromotionFailure = Error & {code?: string; originalPromotionError: Error};

const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const wire = (body: unknown) => Buffer.from(`${JSON.stringify(body, null, 2)}\n`);

async function fixture(t: TestContext, {scope = true, provider = false} = {}) {
  const root = await mkdtemp(join(tmpdir(), 'actql-promotion-review-')); t.after(() => rm(root, {recursive: true}));
  const preparation = join(root, 'preparation'), oldInput = join(root, 'original-review-input'), inputs = join(root, 'post-input');
  for (const path of [join(preparation, 'node'), oldInput, inputs]) await mkdir(path, {recursive: true});
  const version = '0.0.7', source = 'a'.repeat(40), artifacts = [];
  for (const name of ['client-wire', 'sdk', 'local-node', 'node', ...(provider ? ['provider-ai-sdk'] : [])]) {
    const bytes = Buffer.from(`Independent inert ${name}; not an archive or runtime\n`), file = `actql-${name}-${version}.tgz`;
    await writeFile(join(preparation, 'node', file), bytes);
    artifacts.push({targetId: 'node', ecosystem: 'npm', name: `@actql/${name}`, version, file, bytes: bytes.length,
      sha256: sha(bytes), integrity: `sha512-${createHash('sha512').update(bytes).digest('base64')}`, path: `node/${file}`});
  }
  const target = {id: 'node', ecosystem: 'npm', packages: artifacts.map(value => value.name), platforms: ['darwin-arm64'],
    profiles: ['local', 'remote'], destination: 'https://registry.npmjs.org/', channels: ['candidate-fixture', 'latest']};
  const child = wire({version: 'actql-package-release/0.1', sourceSha: source,
    cohort: {packageVersion: version, registry: target.destination, tag: 'candidate-fixture'}, packages: artifacts});
  await writeFile(join(preparation, 'node/release.json'), child);
  const manifest = {schemaVersion: 'actql-release-set/0.1', release: releaseVersion(version),
    request: {schemaVersion: 'actql-release-request/0.1', releaseId: 'inert-post-freeze-review', version,
      source: {repository: 'https://github.com/actql/actql', commit: source, branch: 'main'}, targets: [target],
      notes: {summary: 'Independent cold review only', breakingChanges: [], migration: [], knownLimitations: ['Not a real archive/runtime']}},
    policy: {schemaVersion: 'actql-release-policy/0.1', allowedLines: ['0.0'], publicationAuthority: 'external-owner-approval-required'},
    cohorts: [{targetId: 'node', kind: 'node-npm', path: 'node/release.json', bytes: child.length, sha256: sha(child),
      verification: 'Independent inert cold bytes only'}], artifacts, acceptance: 'unaccepted', qualification: 'Inert metadata review only'};
  const original = wire(manifest); await writeFile(join(preparation, 'release-set.json'), original);
  await writeFile(join(preparation, 'release-set.sha256'), `${sha(original)}  release-set.json\n`);
  const oldEvidence = [];
  for (const kind of ['recipe','toolchain','build']) {const bytes = Buffer.from(`INERT ${kind}`), file = `${kind}.txt`;
    await writeFile(join(oldInput, file), bytes); oldEvidence.push({id:kind,kind,file,bytes:bytes.length,sha256:sha(bytes)});}
  const oldRequest = {schemaVersion:'actql-release-review-request/0.1',manifestSha256:sha(original),evidence:oldEvidence,
    provenance:[{targetId:'node',recipeEvidence:'recipe',toolchainEvidence:'toolchain',build:{kind:'local',run:'inert',artifactId:null,evidence:'build'}}],
    environments:[{targetId:'node',platforms:target.platforms,profiles:target.profiles,node:'inert declaration only',python:null,abi:'inert',limitations:['No product']}],
    acceptance:['prepublication-install','public-install'].map(phase=>({targetId:'node',phase,status:'not-run',evidence:[],limitations:['No product']})),
    changes:{previousSource:null,diffEvidence:null},executionScope:{publish:['node'],promote:scope?[{targetId:'node',channel:'latest'}]:[],resumeIdenticalMissing:[]}};
  const oldFile = join(oldInput,'request.json'); await writeFile(oldFile,wire(oldRequest)); const directory = join(root,'fixed');
  const fixed = await prepareReleaseReview({directory:preparation,expectedSha256:sha(original),reviewFile:oldFile,destination:directory});
  const report = {schemaVersion:'actql-release-channels/0.1',manifestSha256:fixed.sha256,
    startedAt:'2000-01-01T00:00:00Z',endedAt:'2000-01-01T00:00:01Z',
    observations:artifacts.flatMap(value=>target.channels.map(channel=>({targetId:'node',name:value.name,channel,state:'present' as const,version:channel==='latest'?'0.0.6':version}))),
    issues:[],requests:[],qualification:'INERT historical DATA only'};
  const moves = artifacts.map(value=>({targetId:'node',name:value.name,channel:'latest',expectedVersion:'0.0.6'}));
  let plan = promotionPlan(fixed,moves,report,sha(wire(report)));
  const planFile = join(inputs,'plan.json'), channelReportFile = join(inputs,'channels.json');
  await writeFile(planFile,wire(plan)); await writeFile(channelReportFile,wire(report));
  const body = {version:'actql-release-install-acceptance/0.1',sourceSha:source,
    artifacts:artifacts.map(({name,version,sha256,integrity})=>({name,version,sha256,integrity})),
    consumer:'/inert/no-real-consumer',node:'v22.22.0',platform:'darwin',arch:'arm64',registry:target.destination,
    publicRegistryPublication:'exact-original-bytes-observed-anonymously',cohortManifestSha256:sha(child),
    releaseSetBinding:{manifestSha256:fixed.sha256,targetId:'node',cohortManifestSha256:sha(child),sourceSha:source,version,
      requestedPlatforms:target.platforms,requestedProfiles:target.profiles,
      artifacts:artifacts.map(({name,version,file,bytes,sha256,integrity})=>({name,version,file,bytes,sha256,integrity}))},
    publicObservationFile:'inert-before.json',publicObservationAfterFile:'inert-after.json' as string | undefined,publicRuntimeScope:'INERT claims only; no runtime',
    approvalAcceptance:{status:'incomplete',reason:'INERT supplied scope, never accepted'},results:[]};
  const publicFile = join(inputs,'public.json'), reviewFile = join(inputs,'request.json'), destination = join(root,'promotion');
  const request = {schemaVersion:'actql-release-promotion-review-request/0.1',manifestSha256:fixed.sha256,
    publicInstallEvidence:[{id:'public-node',targetId:'node',kind:'node-public-install',file:'public.json',bytes:1,sha256:'b'.repeat(64)}],
    limitations:['All synthetic receipt claims; no actual public job or install']};
  const save = async () => {const bytes=wire(body);await writeFile(publicFile,bytes);Object.assign(request.publicInstallEvidence[0],{bytes:bytes.length,sha256:sha(bytes)});await writeFile(reviewFile,wire(request));};
  await save();
  const options={directory,expectedSha256:fixed.sha256,planFile,channelReportFile,reviewFile,destination};
  return {root,inputs,directory,destination,fixed,manifest,artifacts,target,report,moves,body,request,publicFile,reviewFile,planFile,channelReportFile,options,save,
    prepare:()=>prepareReleasePromotionReview(options),
    verify:(review: Pick<Review, 'sha256'>)=>verifyReleasePromotionReview({directory,expectedSha256:fixed.sha256,reviewDirectory:destination,expectedReviewSha256:review.sha256})};
}

test('promotion review: separate acyclic bundle binds original upper plan and receipt without changing artifact or earlier acceptance',async t=>{
  const f=await fixture(t),before=await readFile(join(f.directory,'release-set.json')),files=await readdir(f.directory);
  const checked=await f.prepare();assert.notEqual(checked.sha256,f.fixed.sha256);assert.equal(checked.acceptance,'unaccepted');
  assert.deepEqual(await readFile(join(f.directory,'release-set.json')),before);assert.deepEqual(await readdir(f.directory),files);
  assert.equal(checked.fixed.review!.acceptance.find(value=>value.phase==='public-install')!.status,'not-run');
  assert.equal((checked.publicEvidence[0] as NodeEvidence).declaredApprovalAcceptance.status,'incomplete');
  assert.deepEqual((await readdir(f.destination)).sort(),['channel-report.json','evidence','plan.json','promotion-review.json','promotion-review.sha256','request.json']);
  assert.deepEqual(await f.verify(checked),checked);
  const summary=releasePromotionReviewSummary(checked);assert.equal(summary.manifestSha256,f.fixed.sha256);
  assert.equal(summary.promotionReviewSha256,checked.sha256);assert(summary.markdown.includes('Acceptance: unaccepted'));
  assert(summary.markdown.includes('not promoted'));assert(summary.markdown.includes('0.0.6'));assert(summary.markdown.includes('0.0.7'));
});

test('promotion review: the optional Provider target requires both ordinary installs and distinct cold Saved evidence', async t => {
  const f = await fixture(t, {provider: true});
  await assert.rejects(f.prepare(), /explicit five-package target/u);
  const entry = '@actql/provider-ai-sdk';
  const registered = {registeredSdk: true, projectCredential: true, firstCloseReturned: true, aliveScopedFD0: true};
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const original = {
    originalRunDefinitionCid: cid('1'),
    registeredEvidence: [{providerId: 'models/http', attemptCid: cid('2'), modelTaskCid: cid('3'),
      slotCid: cid('4'), rawHoldingCid: cid('5'), invocationCid: cid('6'), accountingCid: cid('7'),
      state: 'SavedSuccess'}],
  };
  const installed = (entry: string, artifacts: (typeof f.artifacts)): SyntheticInstalled => ({entry, version: f.body.releaseSetBinding.version,
    lockfileVersion: 3, lockBytes: 80, lockSha256: 'd'.repeat(64),
    payloads: artifacts.map(({name, version, integrity, sha256}) => ({name, version, integrity, originalArchiveSha256: sha256}))});
  const acceptance: SyntheticProvider = {entry, installed: installed(entry, f.artifacts),
    phases: [
      {case: 'usage-reported', phase: 'usage-reported', status: 'passed', pid: 23,
        actual: {phase: 'usage-reported', maxCalls: 1, usageMode: 'reported', tasks: 1, requests: 1, calls: 1,
          originalModelStarts: 1, projectTlsConnects: 1, ...registered, ...structuredClone(original)}},
      {case: 'usage-reported', phase: 'cold', status: 'passed', pid: 24,
        actual: {phase: 'cold', maxCalls: 1, calls: 0, originalSavedFirst: true,
          originalModelStarts: 0, projectTlsConnects: 0, ...registered, ...structuredClone(original)}},
    ]};
  (f.body as typeof f.body & {providerAcceptance: SyntheticProvider}).providerAcceptance = acceptance;
  await f.save();
  await assert.rejects(f.prepare(), /both original Node and SDK installations/u);
  const ordinary = [installed('@actql/node', f.artifacts.slice(0, 4)), installed('@actql/sdk', f.artifacts.slice(0, 2))];
  (f.body as typeof f.body & {publicPayloads: SyntheticInstalled[]}).publicPayloads = [ordinary[0], installed('@actql/sdk', f.artifacts.slice(0, 4))];
  await f.save();
  await assert.rejects(f.prepare(), /exact installed archives/u);
  (f.body as typeof f.body & {publicPayloads: SyntheticInstalled[]}).publicPayloads = ordinary;
  for (const change of [
    value => {value.installed.payloads.pop();},
    value => {value.installed.payloads.at(-1)!.originalArchiveSha256 = 'f'.repeat(64);},
    value => {value.phases.pop();},
    value => {value.phases[1].pid = value.phases[0].pid;},
    value => {delete value.phases[0].actual.registeredSdk;},
    value => {value.phases[1].actual.projectCredential = false;},
    value => {value.phases[1].actual.projectTlsConnects = 1;},
    value => {value.phases[1].actual.originalModelStarts = 1;},
    value => {value.phases[0].actual.registeredEvidence[0].accountingCid = 'unavailable';},
    value => {value.phases[1].actual.registeredEvidence[0].state = 'EnteredUnknown';},
    value => {value.phases[1].actual.originalSavedFirst = false;},
    value => {value.phases[1].actual.firstCloseReturned = false;},
  ] satisfies ((value: SyntheticProvider) => void)[]) {
    (f.body as typeof f.body & {providerAcceptance: SyntheticProvider}).providerAcceptance = structuredClone(acceptance);
    change((f.body as typeof f.body & {providerAcceptance: SyntheticProvider}).providerAcceptance);
    await f.save();
    await assert.rejects(f.prepare());
  }
  (f.body as typeof f.body & {providerAcceptance: SyntheticProvider}).providerAcceptance = acceptance;
  await f.save();
  const checked = await f.prepare();
  assert.equal(checked.acceptance, 'unaccepted');
  assert.equal((checked.publicEvidence[0] as NodeEvidence).declaredProviderAcceptance!.entry, entry);
  assert.equal((checked.publicEvidence[0] as NodeEvidence).declaredProviderAcceptance!.lockSha256, 'd'.repeat(64));
  assert.deepEqual((checked.publicEvidence[0] as NodeEvidence).declaredNodeSdkInstallations!.map(row => row.entry), ['@actql/node', '@actql/sdk']);
  assert.match(releasePromotionReviewSummary(checked).markdown, /Declared Provider scope/u);
  assert.deepEqual(await f.verify(checked), checked);
  const legacy = await fixture(t);
  (legacy.body as typeof legacy.body & {providerAcceptance: SyntheticProvider}).providerAcceptance = acceptance;
  await legacy.save();
  await assert.rejects(legacy.prepare(), /explicit five-package target/u);
});

test('promotion review: existing CLI prepares and cold verifies summaries but never promotes',async t=>{
  const f=await fixture(t),o=f.options;
  const checked=await runRelease(['promotion-review',o.directory,o.expectedSha256,o.planFile,o.channelReportFile,o.reviewFile,o.destination]) as Review;
  const summary=await runRelease(['promotion-summary',o.directory,o.expectedSha256,o.destination,checked.sha256]) as ReturnType<typeof releasePromotionReviewSummary>;
  assert.equal(summary.acceptance,'unaccepted');assert.equal(summary.plan.execution,'unavailable');
  await assert.rejects(runRelease(['promote',o.destination]),/unavailable/u);
});

test('promotion review: legacy foreign or changed receipt identity cannot be bound to the selected upper and target',async t=>{
  for(const kind of ['legacy','upper','target','child','source','version','sri','origin','after']) {
    const f=await fixture(t);
    if(kind==='legacy')(f.body as Omit<typeof f.body, 'releaseSetBinding'> & {releaseSetBinding: typeof f.body.releaseSetBinding | null}).releaseSetBinding=null;
    else if(kind==='upper')f.body.releaseSetBinding.manifestSha256='f'.repeat(64);
    else if(kind==='target')f.body.releaseSetBinding.targetId='other';
    else if(kind==='child')f.body.cohortManifestSha256='f'.repeat(64);
    else if(kind==='source')f.body.sourceSha='b'.repeat(40);
    else if(kind==='version')f.body.releaseSetBinding.version='0.0.8';
    else if(kind==='sri')f.body.artifacts[0].integrity='sha512-other';
    else if(kind==='origin')f.body.registry='http://127.0.0.1:9/';
    else delete (f.body as Partial<typeof f.body>).publicObservationAfterFile;
    await f.save();await assert.rejects(f.prepare());await assert.rejects(lstat(f.destination),{code:'ENOENT'});
  }
});

test('promotion review: exact original plan report and bound proposed channel scope are required',async t=>{
  const outside=await fixture(t,{scope:false});await assert.rejects(outside.prepare(),/exceeds/u);
  for(const kind of ['plan','report','unknown-plan-field']) {
    const f=await fixture(t),plan=JSON.parse(await readFile(f.planFile) as unknown as string);
    if(kind==='plan')plan.transitions[0].toVersion='0.0.8';
    else if(kind==='report'){f.report.observations[0].version='0.0.5';await writeFile(f.channelReportFile,wire(f.report));}
    else plan.approved=true;
    await writeFile(f.planFile,wire(plan));await assert.rejects(f.prepare());await assert.rejects(lstat(f.destination),{code:'ENOENT'});
  }
});

test('promotion review: missing changed linked or traversing raw evidence refuses before output',async t=>{
  for(const kind of ['missing','changed','link','traversal','unknown-kind','actor']) {
    const f=await fixture(t);
    if(kind==='missing')await rm(f.publicFile);
    else if(kind==='changed')await writeFile(f.publicFile,'Changed actual bytes');
    else if(kind==='link'){const target=join(f.inputs,'keeper.json');await writeFile(target,await readFile(f.publicFile));await rm(f.publicFile);await symlink(target,f.publicFile);}
    else {if(kind==='traversal')f.request.publicInstallEvidence[0].file='../public.json';
      else if(kind==='unknown-kind')f.request.publicInstallEvidence[0].kind='native-public-install';else (f.request as typeof f.request & {approved: boolean}).approved=true;
      await writeFile(f.reviewFile,wire(f.request));}
    await assert.rejects(f.prepare());await assert.rejects(lstat(f.destination),{code:'ENOENT'});
  }
});

test('promotion review: cold original receipt plan or original artifact mutation cannot retain the bundle identity',async t=>{
  for(const kind of ['evidence','plan','artifact']) {
    const f=await fixture(t),checked=await f.prepare();
    const path=kind==='evidence'?join(f.destination,'evidence/public-node'):kind==='plan'?join(f.destination,'plan.json'):join(f.directory,f.artifacts[0].path);
    const bytes=await readFile(path);await writeFile(path,Buffer.alloc(bytes.length,65));await assert.rejects(f.verify(checked));
  }
});

test('promotion review: self-written passed header is refused even with a new supplied digest',async t=>{
  const f=await fixture(t),checked=await f.prepare(),header={...checked.header,acceptance:'passed'},bytes=wire(header),digest=sha(bytes);
  await writeFile(join(f.destination,'promotion-review.json'),bytes);await writeFile(join(f.destination,'promotion-review.sha256'),`${digest}  promotion-review.json\n`);
  await assert.rejects(verifyReleasePromotionReview({directory:f.directory,expectedSha256:f.fixed.sha256,reviewDirectory:f.destination,expectedReviewSha256:digest}),/unaccepted/u);
});

test('promotion review: new historical expected values need a distinct bundle while the fixed artifact digest stays original',async t=>{
  const f=await fixture(t),first=await f.prepare();
  for(const value of f.report.observations)if(value.channel==='latest')value.version='0.0.5';
  const moves=f.moves.map(value=>({...value,expectedVersion:'0.0.5'}));
  await writeFile(f.channelReportFile,wire(f.report));await writeFile(f.planFile,wire(promotionPlan(f.fixed,moves,f.report,sha(wire(f.report)))));
  const second=await prepareReleasePromotionReview({...f.options,destination:join(f.root,'promotion-two')});
  assert.notEqual(second.sha256,first.sha256);assert.equal(second.fixed.sha256,first.fixed.sha256);
  assert.equal((await verifyReleaseSet(f.directory,{expectedSha256:f.fixed.sha256})).sha256,f.fixed.sha256);
  assert.equal((await f.verify(first)).sha256,first.sha256); // Historical DATA, never current CAS.
  await assert.rejects(f.prepare(),{code:'EEXIST'});
});

test('promotion review: destination cannot mutate the original fixed directory through a parent alias',async t=>{
  const f=await fixture(t),alias=join(f.root,'fixed-alias');await symlink(f.directory,alias);
  await assert.rejects(prepareReleasePromotionReview({...f.options,destination:join(alias,'new-review')}),/outside the original/u);
  await assert.rejects(lstat(join(f.directory,'new-review')),{code:'ENOENT'});
});

test('promotion review: duplicate absent unselected or oversized evidence declarations cannot create output',async t=>{
  for(const kind of ['duplicate','missing-target','foreign-target','oversized']) {
    const f=await fixture(t);
    if(kind==='duplicate')f.request.publicInstallEvidence.push({...f.request.publicInstallEvidence[0]});
    else if(kind==='missing-target')f.request.publicInstallEvidence=[];
    else if(kind==='foreign-target')f.request.publicInstallEvidence[0].targetId='other';
    else f.request.publicInstallEvidence[0].bytes=64*1024*1024+1;
    await writeFile(f.reviewFile,wire(f.request));await assert.rejects(f.prepare());await assert.rejects(lstat(f.destination),{code:'ENOENT'});
  }
});

test('promotion review: summaries retain every post-freeze digest and limitation while escaping untrusted receipt claims',async t=>{
  const f=await fixture(t);f.body.publicRuntimeScope='UNTRUSTED <b>claim</b>';
  f.request.limitations=['post-scope-marker <owner-control>'];await f.save();
  const checked=await f.prepare(),summary=releasePromotionReviewSummary(checked);
  assert(summary.markdown.includes(f.request.publicInstallEvidence[0].sha256),'Public receipt digest must be visible for owner review');
  assert(summary.markdown.includes(checked.header.plan.sha256));assert(summary.markdown.includes(checked.header.channelReport.sha256));
  assert(summary.markdown.includes('post-scope-marker'));assert(!summary.markdown.includes('<b>claim</b>'));
  assert(!summary.markdown.includes('<owner-control>'));assert.equal(summary.header.plan.sha256,checked.header.plan.sha256);
  assert.equal(summary.acceptance,'unaccepted');
});

// SAME inert cold fixture, actual public-byte/channel reader, injected terminal
// npm port only. No real npm command, credentials, authority or public install.
async function promotionFixture(t: TestContext, {reversePlan = false} = {}) {
  const f = await fixture(t);
  if (reversePlan) await writeFile(f.planFile, wire(promotionPlan(f.fixed, [...f.moves].reverse(), f.report, sha(wire(f.report)))));
  const review = await f.prepare(), published = new Map<string, Buffer<ArrayBuffer>>(),
    tags = new Map<string, {latest: string; 'candidate-fixture': string}>(), commands: string[] = [], requests: string[] = [];
  for (const artifact of f.artifacts) {
    published.set(artifact.name, await readFile(join(f.directory, artifact.path)));
    tags.set(artifact.name, {'candidate-fixture': artifact.version, latest: '0.0.6'});
  }
  const control = {wrongTool: false, missing: null as string | null, corrupt: null as string | null, unknownChannels: false, channelRound: 0,
    beforeChannelRound: null as ((round: number) => void | Promise<void>) | null, throwAfterSend: false, badTerminal: false, nonzero: false, noChange: false, unrelatedChange: false};
  const fetchResponse: NonNullable<PromotionInput['fetchResponse']> = async (url, options) => {
    requests.push(url as string); assert.equal(options!.method, 'GET'); assert.equal(options!.credentials, 'omit'); assert.equal(options!.redirect, 'error');
    const channel = f.artifacts.find(item => url === `https://registry.npmjs.org/-/package/${encodeURIComponent(item.name)}/dist-tags`);
    if (channel) {
      if (channel === f.artifacts[0]) {control.channelRound++; await control.beforeChannelRound?.(control.channelRound);}
      return control.unknownChannels ? new Response('', {status: 503}) : Response.json(tags.get(channel.name));
    }
    const metadata = f.artifacts.find(item => url === `https://registry.npmjs.org/${encodeURIComponent(item.name)}/${item.version}`);
    if (metadata) return metadata.name === control.missing ? new Response('', {status: 404}) : Response.json({name: metadata.name,
      version: metadata.version, dist: {integrity: metadata.integrity, tarball: `https://registry.npmjs.org/${metadata.name}/-/${metadata.file}`}});
    const artifact = f.artifacts.find(item => url === `https://registry.npmjs.org/${item.name}/-/${item.file}`);
    assert(artifact, `Unexpected public read ${url}`);
    const bytes = published.get(artifact.name)!;
    return new Response(artifact.name === control.corrupt ? Buffer.alloc(bytes.length, 88) : bytes);
  };
  const receiptsDirectory = join(f.root, 'receipts');
  const runNpm: HarnessRunNpm = async (args, context) => {
    assert(Object.isFrozen(args)); assert(Object.isFrozen(context));
    assert.equal(context.manifestSha256, f.fixed.sha256); assert.equal(context.promotionReviewSha256, review.sha256);
    if (args[0] === '--version') return {code: 0, signal: null, stdout: control.wrongTool ? '10.9.4\n' : `${options.npmVersion}\n`, stderr: ''};
    assert.equal(context.phase, 'dist-tag'); assert(Object.isFrozen(context.transition));
    const item = f.artifacts.find(value => `${value.name}@${value.version}` === args[2]); assert(item);
    assert.deepEqual(args, ['dist-tag','add',`${item.name}@${item.version}`,'latest','--registry','https://registry.npmjs.org/','--ignore-scripts','--workspaces=false']);
    const index = f.artifacts.indexOf(item), originalRoot = join(receiptsDirectory, f.fixed.sha256, review.sha256);
    const attempts = await readdir(originalRoot); let originalIntent;
    for (const attempt of attempts) {
      const path = join(originalRoot, attempt, `${index}-intent.json`);
      try {
        const body = JSON.parse(await readFile(path) as unknown as string);
        try {await lstat(join(originalRoot, attempt, `${index}-unknown.json`)); continue;} catch (failure) {if ((failure as NodeJS.ErrnoException).code !== 'ENOENT') throw failure;}
        assert.equal((await lstat(path)).mode & 0o777, 0o600); originalIntent = body;
      } catch (failure) {if ((failure as NodeJS.ErrnoException).code !== 'ENOENT') throw failure;}
    }
    assert(originalIntent, 'Original durable intent must exist before the command');
    assert.deepEqual(originalIntent.args, args); assert.equal(originalIntent.state, 'outcome-unknown');
    assert.equal(originalIntent.manifestSha256, f.fixed.sha256); assert.equal(originalIntent.promotionReviewSha256, review.sha256);
    commands.push(item.name);
    if (!control.noChange) tags.get(item.name)!.latest = item.version;
    if (control.unrelatedChange) tags.get(item.name)!['candidate-fixture'] = '0.0.8';
    if (control.throwAfterSend) {control.throwAfterSend = false; throw Error('Original command completed but response lost');}
    if (control.badTerminal) return {};
    return {code: control.nonzero ? 1 : 0, signal: null, stdout: '+latest:0.0.7\n', stderr: ''};
  };
  const options = {directory: f.directory, expectedSha256: f.fixed.sha256, reviewDirectory: f.destination,
    expectedReviewSha256: review.sha256, receiptsDirectory, npmVersion: '11.21.0', runNpm, fetchResponse};
  return {...f, review, published, tags, commands, requests, control, options, run: (extra?: HarnessPromotionInput) => promoteNpmReleaseChannels({...options, ...extra} as PromotionInput)};
}

test('npm promotion: exact bundle, full public bytes, synced intents, original order and current readback', async t => {
  const f = await promotionFixture(t, {reversePlan: true}), original = await readFile(join(f.directory, 'release-set.json'));
  const result = await f.run();
  assert.deepEqual(f.commands, f.artifacts.map(item => item.name)); assert.equal(result.operationCount, 4);
  assert.equal(result.manifestSha256, f.fixed.sha256); assert.equal(result.promotionReviewSha256, f.review.sha256);
  assert.equal(result.state, 'selected-current-channels-observed'); assert(result.results.every(item => item.outcome === 'exact-original-current-readback'));
  assert.deepEqual(await readFile(join(f.directory, 'release-set.json')), original);
  const summary = JSON.parse((await readFile(join(result.receiptDirectory, 'summary.json'))) as unknown as string); assert.equal(summary.operationCount, 4);
  assert.equal((await lstat(result.receiptDirectory)).mode & 0o777, 0o700);
  assert(f.requests.some(url => url.endsWith('/dist-tags'))); assert(f.requests.some(url => url.endsWith('.tgz')));
});

test('npm promotion: no runner, forged authority, wrong digest and unsupported or mismatched pins refuse before mutation', async t => {
  const f = await promotionFixture(t);
  await assert.rejects(f.run({runNpm: undefined}), /runner/u);
  await assert.rejects(f.run({approved: true}), /Unexpected/u);
  for (const npmVersion of ['11.20.0','12.0.0','12.1.9','13.0.0','11.21.0-rc.1','11.21.0\n']) await assert.rejects(f.run({npmVersion}));
  await assert.rejects(f.run({expectedReviewSha256:'f'.repeat(64)}));
  f.control.wrongTool = true; await assert.rejects(f.run(), /protected pin/u);
  assert.deepEqual(f.commands, []); assert.deepEqual(f.requests, []);
  await assert.rejects(runRelease(['promote', f.directory]), /unavailable/u);
});

test('npm promotion: missing different public bytes or unknown/stale selected values stop the entire set before command', async t => {
  for (const kind of ['missing','corrupt','unknown','stale']) {
    const f = await promotionFixture(t);
    if (kind === 'missing') f.control.missing = f.artifacts[3].name;
    if (kind === 'corrupt') f.control.corrupt = f.artifacts[3].name;
    if (kind === 'unknown') f.control.unknownChannels = true;
    if (kind === 'stale') f.tags.get(f.artifacts[3].name)!.latest = '0.0.9';
    await assert.rejects(f.run()); assert.deepEqual(f.commands, []);
    await assert.rejects(lstat(f.options.receiptsDirectory), {code:'ENOENT'});
  }
});

test('npm promotion: fresh execution fence detects change after historical plan and initial read', async t => {
  const f = await promotionFixture(t);
  f.control.beforeChannelRound = round => {if (round === 2) f.tags.get(f.artifacts[2].name)!.latest = '0.0.8';};
  await assert.rejects(f.run(), /execution fence/u); assert.deepEqual(f.commands, []);
});

test('npm promotion: lost real mutation response stops once, explicit same-digest recovery reobserves and skips confirmed channel', async t => {
  const f = await promotionFixture(t); f.control.throwAfterSend = true;
  await assert.rejects(f.run(), /outcome unknown/u); assert.equal(f.commands.length, 1);
  const originalRoot = join(f.options.receiptsDirectory, f.fixed.sha256, f.review.sha256), attempts = await readdir(originalRoot);
  assert.equal(attempts.length, 1); const path = join(originalRoot, attempts[0]);
  assert.equal(JSON.parse((await readFile(join(path,'0-unknown.json'))) as unknown as string).state, 'unknown');
  await assert.rejects(lstat(join(path,'summary.json')), {code:'ENOENT'});
  const recovered = await f.run(); assert.equal(recovered.operationCount, 3);
  assert.equal(recovered.results[0].outcome, 'already-identical-observed');
  assert.deepEqual(f.commands, f.artifacts.map(item => item.name));
  const finished = await f.run(); assert.equal(finished.operationCount, 0); assert.equal(f.commands.length, 4);
});

test('npm promotion: no command success, reply shape or unrelated selected-tag drift substitutes for full readback', async t => {
  for (const flag of ['badTerminal','nonzero','noChange','unrelatedChange'] as const) {
    const f = await promotionFixture(t); f.control[flag] = true;
    await assert.rejects(f.run(), /outcome unknown/u); assert.equal(f.commands.length, 1);
    const originalRoot = join(f.options.receiptsDirectory, f.fixed.sha256, f.review.sha256), [attempt] = await readdir(originalRoot);
    assert.equal(JSON.parse((await readFile(join(originalRoot,attempt,'0-unknown.json'))) as unknown as string).state, 'unknown');
    await assert.rejects(lstat(join(originalRoot,attempt,'summary.json')), {code:'ENOENT'});
  }
});

test('npm promotion: original byte mutation at the actual runner boundary is caught and does not advance the next package', async t => {
  const f = await promotionFixture(t), runner = f.options.runNpm;
  await assert.rejects(f.run({runNpm:async (args,context)=>{
    const response = await runner(args,context);
    if (context.phase === 'dist-tag') await writeFile(join(f.directory,f.artifacts[3].path),'changed original');
    return response;
  }}), /outcome unknown/u);
  assert.equal(f.commands.length, 1);
});

test('npm promotion: receipt output cannot alias either frozen input and supported npm12 pin retains the same protocol', async t => {
  const f = await promotionFixture(t), alias = join(f.root,'fixed-alias'); await symlink(f.directory,alias,'dir');
  for (const receiptsDirectory of [join(alias,'new-receipts'),join(f.destination,'new-receipts')]) {
    await assert.rejects(f.run({receiptsDirectory}), /outside the frozen inputs/u);
    await assert.rejects(lstat(receiptsDirectory), {code:'ENOENT'});
  }
  const value = await f.run({npmVersion:'12.2.0',runNpm:async (args,context)=>args[0]==='--version'
    ? {code:0,signal:null,stdout:'12.2.0\n',stderr:''} : f.options.runNpm(args,context)});
  assert.equal(value.operationCount, 4);
});

test('npm promotion failure custody: private original survives without exception text in Unknown or cause output',async t=>{
  const f=await promotionFixture(t),original=f.options.runNpm;
  const failure=Object.assign(Error('PRIVATE-INERT-PROMOTION-MUTATION'),{originalCleanup:{inertIdentityOnly:true}});
  let caught: PromotionFailure | undefined;
  try{await f.run({runNpm:async(args,context)=>{
    const reply=await original(args,context);if(context.phase==='dist-tag')throw failure;return reply;
  }});}catch(error){caught=error as PromotionFailure;}
  const target=join(f.options.receiptsDirectory,f.fixed.sha256,f.review.sha256),[name]=await readdir(target),attempt=join(target,name);
  const unknown=await readFile(join(attempt!,'0-unknown.json'),'utf8');
  assert(!unknown.includes('PRIVATE-INERT'),'Unknown receipt must not disclose original runner exception');
  assert.equal(JSON.parse(unknown).reason,'original-mutation-or-readback-unconfirmed');
  assert.equal(caught!.originalPromotionError,failure);
  assert.equal(Object.getOwnPropertyDescriptor(caught!,'originalPromotionError')!.enumerable,false);
  assert.equal(caught!.cause,undefined);assert(!String(caught).includes('PRIVATE-INERT'));assert(!inspect(caught).includes('PRIVATE-INERT'));
  assert.equal(f.commands.length,1);assert.equal(f.tags.get(f.artifacts[0].name)!.latest,f.artifacts[0].version);
  await assert.rejects(lstat(join(attempt,'summary.json')),{code:'ENOENT'});
});

test('npm promotion failure custody: refused Unknown write keeps its physical error and SAME private original',async t=>{
  const f=await promotionFixture(t),original=f.options.runNpm;
  const failure=Object.assign(Error('PRIVATE-INERT-PROMOTION-WRITE'),{originalCleanup:{inertIdentityOnly:true}});
  let attempt: string | undefined, caught: PromotionFailure | undefined;
  try{await f.run({runNpm:async(args,context)=>{
    const reply=await original(args,context);
    if(context.phase==='dist-tag'){
      const target=join(f.options.receiptsDirectory,f.fixed.sha256,f.review.sha256),[name]=await readdir(target);attempt=join(target,name);
      await chmod(attempt,0o500);throw failure;
    }
    return reply;
  }});}catch(error){caught=error as PromotionFailure;}finally{if(attempt)await chmod(attempt,0o700);}
  assert.equal(caught!.code,'EACCES');assert.notEqual(caught,failure);assert.equal(caught!.originalPromotionError,failure);
  assert.equal(Object.getOwnPropertyDescriptor(caught!,'originalPromotionError')!.enumerable,false);
  assert(!inspect(caught).includes('PRIVATE-INERT'));assert.equal(f.commands.length,1);
  assert.equal(JSON.parse((await readFile(join(attempt!,'0-intent.json'))) as unknown as string).state,'outcome-unknown');
  await assert.rejects(lstat(join(attempt!,'0-unknown.json')),{code:'ENOENT'});
});

// Own returned DATA only; the first output read schedules mutation at the
// consumer's next await. The original pinned runner/current ports stay intact.
type SyntheticTerminal = {code: number | undefined; signal: string | null | undefined; stdout: string; stderr: string};
function promotionTerminalMutation(initial: SyntheticTerminal, later: SyntheticTerminal) {
  const current={...initial},reads={code:0,signal:0,stdout:0,stderr:0},response={};let mutated=false;
  for(const field of Object.keys(reads) as (keyof SyntheticTerminal)[])Object.defineProperty(response,field,{enumerable:true,get(){
    reads[field]++;
    if(field==='stdout'&&reads[field]===1)queueMicrotask(()=>{Object.assign(current,later);mutated=true;});
    return current[field];
  }});
  return {response,reads,mutated:()=>mutated};
}

for(const [name,code,signal]of [['nonzero',1,null],['signalled',0,'SIGTERM'],['unreported',undefined,undefined]] as const)
test(`npm promotion terminal snapshot: original ${name} cannot become confirmed during receipt IO`,async t=>{
  const f=await promotionFixture(t),original=f.options.runNpm;
  const initial={code,signal,stdout:'ORIGINAL promotion stdout\n',stderr:'ORIGINAL promotion stderr\n'};
  const captured=promotionTerminalMutation(initial,{code:0,signal:null,stdout:'LATER stdout\n',stderr:'LATER stderr\n'});
  await assert.rejects(f.run({runNpm:async(args,context)=>{
    const reply=await original(args,context);return context.phase==='dist-tag'&&f.commands.length===1?captured.response:reply;
  }}),failure=>{
    assert.match((failure as PromotionFailure).message,/outcome unknown/u);
    assert.match((failure as PromotionFailure).originalPromotionError.message,/command did not confirm completion/u);
    assert.equal(Object.getOwnPropertyDescriptor(failure,'originalPromotionError')!.enumerable,false);return true;
  });
  assert(captured.mutated());assert.deepEqual(captured.reads,{code:1,signal:1,stdout:1,stderr:1});
  const target=join(f.options.receiptsDirectory,f.fixed.sha256,f.review.sha256),[name]=await readdir(target),attempt=join(target,name);
  assert.deepEqual(JSON.parse((await readFile(join(attempt,'0-terminal.json'))) as unknown as string),JSON.parse(JSON.stringify(initial)));
  assert.equal(JSON.parse((await readFile(join(attempt!,'0-unknown.json'))) as unknown as string).originalIntent,'0-intent.json');
  assert.equal(f.commands.length,1);assert.equal(f.tags.get(f.artifacts[0].name)!.latest,f.artifacts[0].version);
  await assert.rejects(lstat(join(attempt,'0-confirmed.json')),{code:'ENOENT'});
  await assert.rejects(lstat(join(attempt,'summary.json')),{code:'ENOENT'});
});

test('npm promotion terminal snapshot: original success and output survive later returned-object mutation',async t=>{
  const f=await promotionFixture(t),original=f.options.runNpm;
  const initial={code:0,signal:null,stdout:'ORIGINAL promotion stdout\n',stderr:'ORIGINAL promotion stderr\n'};
  const captured=promotionTerminalMutation(initial,{code:1,signal:'SIGTERM',stdout:'LATER stdout\n',stderr:'LATER stderr\n'});
  const result=await f.run({runNpm:async(args,context)=>{
    const reply=await original(args,context);return context.phase==='dist-tag'&&f.commands.length===1?captured.response:reply;
  }});
  assert(captured.mutated());assert.deepEqual(captured.reads,{code:1,signal:1,stdout:1,stderr:1});
  assert.equal(result.operationCount,4);assert.equal(result.state,'selected-current-channels-observed');
  assert.deepEqual(JSON.parse((await readFile(join(result.receiptDirectory,'0-terminal.json'))) as unknown as string),initial);
  assert.deepEqual(f.commands,f.artifacts.map(item=>item.name));
});
