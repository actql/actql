// Existing full wheel/fixed/review owners with inert wheel containers. Every
// HTTP/upload/signing result below is injected, never actual PyPI or approval.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {chmod, cp, lstat, mkdir, mkdtemp, readFile, readdir, rm, symlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test, {before, after, type TestContext} from 'node:test';
import {inspect} from 'node:util';
import {writeInertSdkCandidate} from './fixtures/release-python-wheels.mjs';
import {freezeReleaseSet, prepareReleaseReview} from './release-set.mjs';
import {pythonPublishPlan, publishPythonReleaseProject} from './publish-package-release.mjs';
import {runRelease} from './release.mjs';
import type {ReleasePolicy} from './release-policy.mjs';

type PublisherOptions = Parameters<typeof publishPythonReleaseProject>[0];
type JobRunner = PublisherOptions['runProjectJob'];
type Context = Parameters<JobRunner>[1];
type Terminal = NonNullable<Awaited<ReturnType<JobRunner>>>;
type Publication = Awaited<ReturnType<typeof publishPythonReleaseProject>>;
type ProjectPublication = Extract<Publication, {attestation: unknown}>;
type Preparation = Awaited<ReturnType<typeof prepareReleaseReview>>;
type PublishFailure = NodeJS.ErrnoException & {originalPublisherFailure?: Error};
type Control = {
  race?: string | null; unavailable?: string; foreign?: string; afterUnavailable?: boolean;
  noPublic?: boolean; throwReply?: boolean; malformed?: boolean; changeWheel?: boolean;
  changeFixed?: boolean; extraPayload?: boolean; linkedAttestation?: boolean;
  oversizedAttestation?: boolean; noAttestation?: boolean; failedCode?: boolean;
};

const sha = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const actionRevision = 'dc37677b2e1c63e2034f94d8a5b11f265b73ba33'; // Source DATA only, not an executed image/tool.
let root: string, python: string,
  reviewed: Preparation, noRecovery: Preparation, unaccepted: Preparation;
before(async () => {
  root = await mkdtemp(join(tmpdir(), 'actql-python-publish-'));
  python = execFileSync('python3', ['-c', 'import os,sys;print(os.path.realpath(sys.executable))'], {encoding: 'utf8'}).trim();
  const {descriptor, fetchPythonCandidateMetadata} = await writeInertSdkCandidate(join(root, 'original'), python);
  const request = {schemaVersion: 'actql-release-request/0.1', releaseId: 'inert-python-publish-only', version: '0.0.7-rc.1',
    source: {repository: 'https://github.com/actql/actql', commit: 'a'.repeat(40), branch: 'main'},
    targets: [{id: 'python', ecosystem: 'pypi', packages: ['actql-sdk'],
      platforms: ['linux-x64', 'darwin-arm64'], profiles: ['remote'], destination: 'https://upload.pypi.org/legacy/', channels: []}],
    notes: {summary: 'Inert protocol test, no candidate or publisher', breakingChanges: [], migration: [], knownLimitations: ['No engine, public runtime or trust']}};
  const policy: ReleasePolicy = {schemaVersion: 'actql-release-policy/0.1', allowedLines: ['0.0'], publicationAuthority: 'external-owner-approval-required'};
  const directory = join(root, 'preparation');
  const fixed = await freezeReleaseSet({request, policy, cohorts: [descriptor], destination: directory, python, fetchPythonCandidateMetadata});
  const inputs = join(root, 'review-inputs'); await mkdir(inputs); const evidence = [];
  for (const kind of ['recipe', 'toolchain', 'build', 'acceptance']) {
    const file = `${kind}.txt`, bytes = Buffer.from(`INERT supplied ${kind}, never accepted evidence\n`); await writeFile(join(inputs, file), bytes);
    evidence.push({id: kind, kind, file, bytes: bytes.length, sha256: sha(bytes)});
  }
  const review = {schemaVersion: 'actql-release-review-request/0.1', manifestSha256: fixed.sha256, evidence,
    provenance: [{targetId: 'python', recipeEvidence: 'recipe', toolchainEvidence: 'toolchain', build: {kind: 'local', run: 'inert', artifactId: null, evidence: 'build'}}],
    environments: [{targetId: 'python', platforms: ['linux-x64', 'darwin-arm64'], profiles: ['remote'], node: null, python: 'inert metadata only', abi: 'inert', limitations: ['No runtime']}],
    acceptance: [{targetId: 'python', phase: 'prepublication-install', status: 'passed', evidence: ['acceptance'], limitations: ['Supplied label only; not real acceptance']},
      {targetId: 'python', phase: 'public-install', status: 'not-run', evidence: [], limitations: ['No public candidate']}],
    changes: {previousSource: null, diffEvidence: null}, executionScope: {publish: ['python'], promote: [], resumeIdenticalMissing: ['python']}};
  const file = join(inputs, 'review.json'); await writeFile(file, JSON.stringify(review));
  reviewed = await prepareReleaseReview({directory, expectedSha256: fixed.sha256, reviewFile: file, destination: join(root, 'reviewed')});
  review.executionScope.resumeIdenticalMissing = []; await writeFile(file, JSON.stringify(review));
  noRecovery = await prepareReleaseReview({directory, expectedSha256: fixed.sha256, reviewFile: file, destination: join(root, 'no-recovery')});
  review.executionScope.resumeIdenticalMissing = ['python'];
  review.acceptance[0].status = 'not-run'; review.acceptance[0].evidence = []; await writeFile(file, JSON.stringify(review));
  unaccepted = await prepareReleaseReview({directory, expectedSha256: fixed.sha256, reviewFile: file, destination: join(root, 'unaccepted')});

});
after(async () => {if (root) await rm(root, {recursive: true});});

async function fixture(t: TestContext, recovery = true, variant: string | null = null) {
  const own = await mkdtemp(join(root, 'case-')); t.after(() => rm(own, {recursive: true}));
  const selected = variant === 'unaccepted' ? unaccepted : recovery ? reviewed : noRecovery;
  const original = variant ?? (recovery ? 'reviewed' : 'no-recovery'), directory = join(own, 'fixed');
  await cp(join(root, original), directory, {recursive: true});
  const artifacts = selected.manifest.artifacts,
    originals = new Map<string, Buffer<ArrayBuffer>>(), published = new Map<string, Buffer<ArrayBuffer>>(),
    calls: string[] = [], jobs: {project: string; action: Parameters<JobRunner>[0]; payload: string; intent: unknown}[] = [];
  for (const item of artifacts) originals.set(item.name, await readFile(join(directory, item.path)));
  const control: Control = {}, count = new Map<string, number>();
  const fetchResponse = (async (url: string, options: RequestInit) => {
    calls.push(url); assert.equal(options.method, 'GET'); assert.equal(options.credentials, 'omit'); assert.equal(options.redirect, 'error');
    assert.equal((options.headers as Record<string, string>).authorization, undefined); assert.equal(options.body, undefined);
    const item = artifacts.find(value => url === `https://pypi.org/pypi/${value.name}/${value.version}/json`);
    if (item) {
      count.set(item.name, (count.get(item.name) ?? 0) + 1);
      if (control.race === item.name && count.get(item.name)! >= 2) published.set(item.name, originals.get(item.name)!);
      if (control.unavailable === item.name || control.afterUnavailable && jobs.length) return new Response('', {status: 403});
      if (!published.has(item.name)) return new Response('', {status: 404});
      const urls = [{filename: item.file, digests: {sha256: item.sha256}, size: item.bytes, packagetype: 'bdist_wheel', yanked: false,
        url: `https://files.pythonhosted.org/packages/aa/${item.file}`}];
      if (control.foreign === item.name) urls.push({...urls[0], filename: 'old_foreign-0.0.7rc1-py3-none-any.whl'});
      return Response.json({info: {name: item.name, version: item.version}, urls});
    }
    const body = artifacts.find(value => url === `https://files.pythonhosted.org/packages/aa/${value.file}`); assert(body, url);
    return new Response(published.get(body.name));
  }) as typeof fetch;
  const options: Omit<PublisherOptions, 'project'> = {directory, expectedSha256: selected.sha256, targetId: 'python', python, actionRevision,
    publisherWorkspace: own, receiptsDirectory: join(own, 'receipts'), fetchResponse,
    runProjectJob: async (action, context) => {
      assert.equal(action.uses, `pypa/gh-action-pypi-publish@${actionRevision}`); assert(Object.isFrozen(action) && Object.isFrozen(action.with));
      assert.deepEqual(Object.keys(action.with).sort(), ['packages-dir', 'repository-url', 'verify-metadata', 'skip-existing', 'attestations'].sort());
      assert.equal(action.with['repository-url'], 'https://upload.pypi.org/legacy/'); assert.equal(action.with['skip-existing'], 'false');
      assert.equal(action.with['verify-metadata'], 'true'); assert.equal(action.with.attestations, 'true');
      const payload = action.with['packages-dir'], item = artifacts.find(value => value.name === context.project);
      assert.equal(context.manifestSha256, selected.sha256); assert.equal(context.targetId, 'python');
      const intent = JSON.parse(await readFile(join(dirname(payload), 'intent.json'), 'utf8')); assert.deepEqual(intent.artifact, item); assert.deepEqual(intent.action, action);
      assert.deepEqual(await readdir(payload), [item!.file]); const path = join(payload, item!.file);
      assert.deepEqual(await readFile(path), originals.get(item!.name)!); assert.equal((await lstat(path)).mode & 0o777, 0o400);
      jobs.push({project: context.project, action, payload, intent});
      if (!control.noPublic) published.set(item!.name, originals.get(item!.name)!);
      if (control.throwReply) throw Error('Original fake terminal job response lost');
      if (control.malformed) return {code: 0, signal: null, stdout: 1, stderr: ''} as unknown as Terminal;
      if (control.changeWheel) {
        await chmod(path, 0o600); await writeFile(path, 'Changed original private wheel'); await chmod(path, 0o400);
      }
      if (control.changeFixed) await writeFile(join(directory, item!.path), 'Changed original frozen wheel');
      if (control.extraPayload) await writeFile(join(payload, 'unselected.whl'), 'Not approved');
      if (control.linkedAttestation) await symlink('/unselected-must-not-be-followed', `${path}.publish.attestation`);
      else if (control.oversizedAttestation) await writeFile(`${path}.publish.attestation`, Buffer.alloc(4 * 1024 * 1024 + 1));
      else if (!control.noAttestation) await writeFile(`${path}.publish.attestation`, '{"inert":"NOT a signature or real publisher"}\n');
      return {code: control.failedCode ? 1 : 0, signal: null, stdout: 'INERT terminal project job\n', stderr: ''};
    }};
  return {own, options, selected, artifacts, originals, published, calls, jobs, control,
    publish: (project: string) => publishPythonReleaseProject({...options, project}),
    attempts: async (project: string) => {
      const dir = join(own, 'receipts', selected.sha256, 'python', project);
      return (await readdir(dir)).map(value => join(dir, value));
    }};
}

test('Python publish: read-only exact plan has one SDK job and no credential or executable CLI route', async t => {
  const f = await fixture(t), before = await readFile(join(f.options.directory, 'release-set.json'));
  const plan = await runRelease(['python-publish-plan', f.options.directory, f.selected.sha256, 'python', python, actionRevision]) as
    Awaited<ReturnType<typeof pythonPublishPlan>>;
  assert.equal(plan.execution, 'unavailable'); assert.equal(plan.uses, `pypa/gh-action-pypi-publish@${actionRevision}`);
  assert.deepEqual(plan.jobs.map(value => [value.project, value.after, value.actionInvocationsPerJob]),
    [['actql-sdk', [], 1]]);
  assert(plan.jobs.every(value => value.inputs['skip-existing'] === 'false' && value.inputs.attestations === 'true'));
  await assert.rejects(pythonPublishPlan(f.options.directory, f.selected.sha256, 'python', python, 'release/v1'),
    /Select the protected full PyPA action revision/u);
  await assert.rejects(pythonPublishPlan(f.options.directory, f.selected.sha256, 'python', 'python3', actionRevision),
    /Select one absolute verifier Python/u);
  await assert.rejects(runRelease(['python-publish', f.options.directory]), /publication authority/u);
  await assert.rejects(publishPythonReleaseProject({...f.options, project: 'actql-sdk', approved: true} as PublisherOptions), /Unexpected/u);
  await assert.rejects(publishPythonReleaseProject({...f.options, project: 'actql-sdk', runProjectJob: undefined} as unknown as PublisherOptions), /No protected/u);
  assert.equal(f.jobs.length, 0); assert.equal(f.calls.length, 0); assert.deepEqual(await readFile(join(f.options.directory, 'release-set.json')), before);
});

test('Python publish: one immutable SDK job retains original bytes and refuses old projects', async t => {
  const f = await fixture(t);
  for (const project of ['actql', 'actql-local-runtime']) {
    await assert.rejects(f.publish(project), /Only the actql-sdk project is eligible/u);
  }
  assert.equal(f.jobs.length, 0);
  assert.equal(f.calls.length, 0);
  const result = await f.publish('actql-sdk');
  assert.equal(result.state, 'command-and-public-bytes-confirmed');
  assert.match(result.attestation!.qualification, /cryptographic.*not established/u);
  const intent = JSON.parse(await readFile(join(result.receiptDirectory!, 'intent.json'), 'utf8'));
  assert.equal(intent.project, 'actql-sdk');
  assert.equal(intent.manifestSha256, f.selected.sha256);
  assert.equal(JSON.parse(await readFile(join(result.receiptDirectory!, 'command.json'), 'utf8')).commandSucceeded, true);
  assert.deepEqual(f.jobs.map(value => value.project), ['actql-sdk']);
  assert.equal(f.published.size, 1);
});

test('Python publish: whole-target unknown conflict and foreign placeholder stop before any project send', async t => {
  for (const kind of ['unavailable', 'corrupt', 'foreign']) {
    const f = await fixture(t);
    if (kind === 'unavailable') f.control.unavailable = 'actql-sdk';
    else {f.published.set('actql-sdk', kind === 'corrupt' ? Buffer.from('different') : f.originals.get('actql-sdk')!);
      if (kind === 'foreign') f.control.foreign = 'actql-sdk';}
    await assert.rejects(f.publish('actql-sdk'), /unknown or conflicting/u); assert.equal(f.jobs.length, 0);
  }
});

test('Python publish: lost original terminal response keeps Unknown intent and same-byte resume does not resend', async t => {
  const f = await fixture(t); f.control.throwReply = true;
  await assert.rejects(f.publish('actql-sdk'), /outcome unknown/u); assert.equal(f.jobs.length, 1);
  const [original] = await f.attempts('actql-sdk'); assert.equal(JSON.parse(await readFile(join(original, 'unknown.json'), 'utf8')).state, 'unknown');
  await assert.rejects(readFile(join(original, 'summary.json')), {code: 'ENOENT'});
  f.control.throwReply = false; const resumed = await f.publish('actql-sdk') as ProjectPublication;
  assert.equal(resumed.state, 'already-identical'); assert.equal(resumed.attestation, null); assert.equal(f.jobs.length, 1);
  assert.notEqual(resumed.receiptDirectory, original); assert.equal(JSON.parse(await readFile(join(original, 'unknown.json'), 'utf8')).state, 'unknown');
});

test('Python publish: same-byte recovery scope remains required even after a lost successful reply', async t => {
  const f = await fixture(t, false); f.control.throwReply = true;
  await assert.rejects(f.publish('actql-sdk'), /outcome unknown/u);
  f.control.throwReply = false; await assert.rejects(f.publish('actql-sdk'), /recovery was not/u);
  assert.equal(f.jobs.length, 1);
});

test('Python publish: command success and public confirmation are distinct; denial retains original command and attestation', async t => {
  const f = await fixture(t); f.control.afterUnavailable = true;
  await assert.rejects(f.publish('actql-sdk'), /unknown or conflicting/u);
  const [original] = await f.attempts('actql-sdk');
  assert.equal(JSON.parse(await readFile(join(original, 'command.json'), 'utf8')).commandSucceeded, true);
  assert.equal(JSON.parse(await readFile(join(original, 'after.json'), 'utf8')).observations[0].state, 'unknown');
  await assert.rejects(readFile(join(original, 'summary.json')), {code: 'ENOENT'});
  f.control.afterUnavailable = false; assert.equal((await f.publish('actql-sdk')).state, 'already-identical'); assert.equal(f.jobs.length, 1);
});

test('Python publish: malformed failed and unconfirmed original job results never make a successful attempt', async t => {
  for (const [kind, refusal] of [
    ['malformed', /Original PyPI outcome unknown/u],
    ['failedCode', /Original PyPI outcome unconfirmed/u],
    ['noPublic', /Original job returned but public bytes remain unconfirmed/u],
    ['noAttestation', /Original action attestation missing or unselected payload appeared/u],
  ] as const) {
    const f = await fixture(t); f.control[kind] = true;
    await assert.rejects(f.publish('actql-sdk'), refusal);
    assert.equal(f.jobs.length, 1); const [original] = await f.attempts('actql-sdk');
    assert.equal(JSON.parse(await readFile(join(original, 'intent.json'), 'utf8')).outcome, 'unknown-until-original-job-terminal-and-public-byte-readback');
    await assert.rejects(readFile(join(original, 'summary.json')), {code: 'ENOENT'});
  }
});

test('Python publish: changed wheel fixed source or unselected extra payload cannot inherit original intent', async t => {
  for (const kind of ['changeWheel', 'changeFixed', 'extraPayload'] as const) {
    const f = await fixture(t); f.control[kind] = true;
    const refusal = kind === 'changeWheel' ? /Publisher changed original wheel bytes/u
      : kind === 'changeFixed' ? {message: /Expected values to be strictly equal/u,
        actual: Buffer.byteLength('Changed original frozen wheel'), expected: f.artifacts[0].bytes}
        : /Original action attestation missing or unselected payload appeared/u;
    await assert.rejects(f.publish('actql-sdk'), refusal); assert.equal(f.jobs.length, 1);
    const [original] = await f.attempts('actql-sdk'); await assert.rejects(readFile(join(original, 'summary.json')), {code: 'ENOENT'});
  }
});

test('Python publish: freshly present original wheel is reused without a project job and occupied changed bytes never resend', async t => {
  const f = await fixture(t); f.control.race = 'actql-sdk';
  assert.equal((await f.publish('actql-sdk')).state, 'already-identical'); assert.equal(f.jobs.length, 0);
  f.control.race = null; f.published.set('actql-sdk', Buffer.from('occupied different bytes'));
  await assert.rejects(f.publish('actql-sdk'), /unknown or conflicting/u); assert.equal(f.jobs.length, 0);
});

test('Python publish: outside normalized and shell-unsafe action payload paths refuse before public read or job', async t => {
  const f = await fixture(t);
  for (const [path, refusal] of [[join(f.own, '..', 'outside'), /Publisher payload must be in its original mounted workspace/u],
    [join(f.own, 'unsafe payload'), /Selected action needs a literal Unix payload path/u],
    [join(f.own, 'glob*'), /Selected action needs a literal Unix payload path/u]] as const) {
    await assert.rejects(publishPythonReleaseProject({...f.options, project: 'actql-sdk', receiptsDirectory: path}), refusal);
  }
  assert.equal(f.calls.length, 0); assert.equal(f.jobs.length, 0);
});

test('Python publish: explicit unaccepted evidence never enters a project job', async t => {
  const f = await fixture(t, true, 'unaccepted');
  await assert.rejects(f.publish('actql-sdk'), /not even supplied as passed/u);
  assert.equal(f.jobs.length, 0);
  assert.equal(f.calls.length, 0);
});

test('Python publish: preflight requires the fixed wheel, both original ZIPs and the retained digest', async t => {
  for (const [change, message] of [
    ['wheel tamper', /Expected values to be strictly equal/u],
    ['missing wheel', /must contain exactly its original acceptance ZIPs and SDK wheel/u],
    ['Darwin ZIP tamper', /Invalid artifact ZIP: SHA-256 mismatch/u],
    ['missing Darwin ZIP', {code: 'ENOENT'}],
    ['wrong retained digest', /differs from the externally retained digest/u],
  ] as const) {
    const f = await fixture(t), wheel = join(f.options.directory, f.artifacts[0].path);
    const archive = join(f.options.directory, 'python/darwin-arm64.zip');
    if (change === 'wheel tamper') await writeFile(wheel, 'Changed frozen input before preflight');
    else if (change === 'missing wheel') await rm(wheel);
    else if (change === 'Darwin ZIP tamper') await writeFile(archive, Buffer.alloc(128));
    else if (change === 'missing Darwin ZIP') await rm(archive);
    else f.options.expectedSha256 = 'f'.repeat(64);
    await assert.rejects(f.publish('actql-sdk'), message);
    assert.equal(f.jobs.length, 0); assert.equal(f.calls.length, 0);
  }
});

test('Python publish: publisher sidecar bounds and links are checked as raw output without claiming signature verification', async t => {
  for (const kind of ['linkedAttestation', 'oversizedAttestation'] as const) {
    const f = await fixture(t); f.control[kind] = true;
    await assert.rejects(f.publish('actql-sdk'), /Original publisher attestation must be a regular file within the byte bound/u);
    assert.equal(f.jobs.length, 1);
    const [original] = await f.attempts('actql-sdk');
    assert.equal(JSON.parse(await readFile(join(original, 'command.json'), 'utf8')).commandSucceeded, true);
    await assert.rejects(readFile(join(original, 'summary.json')), {code: 'ENOENT'});
  }
});

test('Python publish failure custody: SAME private job failure reaches caller without receipt or normal error-output leakage',async t=>{
  const f=await fixture(t),original=f.options.runProjectJob;
  const failure=Object.assign(Error('PRIVATE-INERT-PYTHON-JOB-MARKER'),{originalCleanup:{inertIdentityOnly:true}});
  f.options.runProjectJob=async(action,context)=>{await original(action,context);throw failure;};
  let caught: PublishFailure | undefined;try{await f.publish('actql-sdk');}catch(error){caught=error as PublishFailure;}
  assert(caught);assert.equal(caught.originalPublisherFailure,failure);
  assert.equal(Object.getOwnPropertyDescriptor(caught,'originalPublisherFailure')!.enumerable,false);
  assert(!String(caught).includes('PRIVATE-INERT'));assert(!inspect(caught).includes('PRIVATE-INERT'));
  assert.equal(f.jobs.length,1);assert.equal(f.published.size,1);
  const [attempt]=await f.attempts('actql-sdk');
  assert.equal(JSON.parse(await readFile(join(attempt,'unknown.json'), 'utf8')).reason,'original-job-response-lost');
  for(const file of await readdir(attempt))if((await lstat(join(attempt,file))).isFile())
    assert(!(await readFile(join(attempt,file),'utf8')).includes('PRIVATE-INERT'));
});

test('Python publish failure custody: Unknown receipt write refusal retains BOTH original job failure and physical write error',async t=>{
  const f=await fixture(t),original=f.options.runProjectJob;
  const failure=Object.assign(Error('PRIVATE-INERT-PYTHON-WRITE-MARKER'),{originalCleanup:{inertIdentityOnly:true}});
  let attempt: string | undefined, caught: PublishFailure | undefined;
  f.options.runProjectJob=async(action,context)=>{
    await original(action,context);attempt=dirname(action.with['packages-dir']);await chmod(attempt,0o500);throw failure;
  };
  try{await f.publish('actql-sdk');}catch(error){caught=error as PublishFailure;}
  finally{if(attempt)await chmod(attempt,0o700);}
  assert(caught);assert.equal(caught.code,'EACCES');assert.notEqual(caught,failure);
  assert.equal(caught.originalPublisherFailure,failure);
  assert.equal(Object.getOwnPropertyDescriptor(caught,'originalPublisherFailure')!.enumerable,false);
  assert(!inspect(caught).includes('PRIVATE-INERT'));assert.equal(f.jobs.length,1);
  assert.equal(JSON.parse(await readFile(join(attempt!,'intent.json'), 'utf8')).outcome,'unknown-until-original-job-terminal-and-public-byte-readback');
  await assert.rejects(readFile(join(attempt!,'unknown.json')),{code:'ENOENT'});
});

// Own returned DATA only. The first output read schedules mutation at the
// consumer's next await; no job, clock, filesystem or product port is patched.
function terminalReplyMutation(initial: Partial<Terminal>, later: Partial<Terminal>) {
  const current={...initial},reads={stdout:0,stderr:0,code:0,signal:0},reply={};let mutated=false;
  for(const field of Object.keys(reads) as (keyof Terminal)[])Object.defineProperty(reply,field,{get(){
    reads[field]++;
    if(field==='stdout'&&reads[field]===1)queueMicrotask(()=>{Object.assign(current,later);mutated=true;});
    return current[field];
  }});
  return {reply: reply as Terminal,reads,mutated:()=>mutated};
}

for(const [name,code,signal]of [['nonzero',1,null],['signalled',0,'SIGTERM'],['unreported',undefined,undefined]] as const)
test(`Python terminal snapshot: original ${name} cannot become success during receipt IO`,async t=>{
  const f=await fixture(t),original=f.options.runProjectJob;
  const initial={code,signal,stdout:'ORIGINAL inert terminal stdout\n',stderr:'ORIGINAL inert terminal stderr\n'};
  const captured=terminalReplyMutation(initial,{code:0,signal:null,stdout:'LATER stdout\n',stderr:'LATER stderr\n'});
  await assert.rejects(publishPythonReleaseProject({...f.options,project:'actql-sdk',runProjectJob:async(action,context)=>{
    await original(action,context);return captured.reply;
  }}),/outcome unconfirmed/u);
  assert(captured.mutated());assert.deepEqual(captured.reads,{stdout:1,stderr:1,code:1,signal:1});
  assert.equal(f.jobs.length,1);const [attempt]=await f.attempts('actql-sdk');
  const command=JSON.parse(await readFile(join(attempt,'command.json'), 'utf8'));
  assert.equal(command.code,code);assert.equal(command.signal,signal);assert.equal(command.commandSucceeded,false);
  assert.equal(await readFile(join(attempt,'stdout.txt'),'utf8'),initial.stdout);
  assert.equal(await readFile(join(attempt,'stderr.txt'),'utf8'),initial.stderr);
  await assert.rejects(lstat(join(attempt,'after.json')),{code:'ENOENT'});
  await assert.rejects(lstat(join(attempt,'summary.json')),{code:'ENOENT'});
});

test('Python terminal snapshot: original success and output survive later returned-object mutation',async t=>{
  const f=await fixture(t),original=f.options.runProjectJob;
  const initial={code:0,signal:null,stdout:'ORIGINAL success stdout\n',stderr:'ORIGINAL success stderr\n'};
  const captured=terminalReplyMutation(initial,{code:1,signal:'SIGTERM',stdout:'LATER stdout\n',stderr:'LATER stderr\n'});
  const result=await publishPythonReleaseProject({...f.options,project:'actql-sdk',runProjectJob:async(action,context)=>{
    await original(action,context);return captured.reply;
  }});
  assert(captured.mutated());assert.deepEqual(captured.reads,{stdout:1,stderr:1,code:1,signal:1});
  assert.equal(f.jobs.length,1);assert.equal(result.state,'command-and-public-bytes-confirmed');
  const command=JSON.parse(await readFile(join(result.receiptDirectory!,'command.json'), 'utf8'));
  assert.equal(command.code,0);assert.equal(command.signal,null);assert.equal(command.commandSucceeded,true);
  assert.equal(await readFile(join(result.receiptDirectory!,'stdout.txt'),'utf8'),initial.stdout);
  assert.equal(await readFile(join(result.receiptDirectory!,'stderr.txt'),'utf8'),initial.stderr);
});
