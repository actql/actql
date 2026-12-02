// Reusable protocol for a separately protected owner-approved executor.
// Direct CLI publication stays disabled; bytes never establish authority.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, randomUUID} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import {lstat, mkdir, mkdtemp, open, readFile, readdir, realpath, rm, writeFile} from 'node:fs/promises';
import type {FileHandle} from 'node:fs/promises';
import {basename, dirname, isAbsolute, join, relative, resolve, sep} from 'node:path';
import {tmpdir} from 'node:os';
import {fileURLToPath} from 'node:url';
import {inventory, publishPackageRelease, unpack, verifyPackageRelease} from './package-release.mjs';
import {refuseUnconfiguredPublication} from './release-authority.mjs';
import {nativeReleaseDraftRequest, readFrozenReleaseArtifact, verifyReleaseSet, verifyReleasePromotionReview,
  releaseSetSummary} from './release-set.mjs';
import {observeNativePublicationTarget, observeNpmStageTarget, observePythonReleaseTarget,
  observeReleaseSet, observeReleaseChannels, observeNativeLatestTarget} from './release-registry.mjs';
import {requireNativeCohortPackageVersions} from './native-cli-artifact-reader.mjs';

type Fixed = Awaited<ReturnType<typeof verifyReleaseSet>>;
type Artifact = Fixed['manifest']['artifacts'][number];
type TargetSelection = {directory: string; expectedSha256: string; targetId: string};
type PromotionSelection = Omit<TargetSelection, 'targetId'> & {reviewDirectory: string; expectedReviewSha256: string;
  receiptsDirectory: string};
type StageSelection = Awaited<ReturnType<typeof stageSelection>>;
type StageReader = NonNullable<Parameters<typeof observeNpmStageTarget>[3]>;
type RegistryReader = NonNullable<Parameters<typeof observeReleaseChannels>[2]>;
type NativeReaders = Parameters<typeof observeNativePublicationTarget>[3];
type MaybeAsync<Value> = Value | Promise<Value>;
type Terminal = {code: number | null; signal: string | null};
type OutputTerminal = Terminal & {stdout: string; stderr?: string};
type GitHubTerminal = OutputTerminal & {status: number; stderr: string};
type StageContext = {manifestSha256: string; targetId: string; artifact: Artifact; namespace: string};
type StageRunner = (args: readonly string[], context?: StageContext) => MaybeAsync<OutputTerminal | null | undefined>;
type StageOptions = TargetSelection & Omit<StageReader, 'file'> & {receiptsDirectory: string; npmVersion: string;
  runNpm: StageRunner; executeInitialStage?: StageRunner};
type StageApprovalOptions = TargetSelection & Omit<StageReader, 'file'> & {stages: {file: string; stageId: string | null}[]};
type StageOwnerContext = {manifestSha256: string; targetId: string} & (
  {phase: 'tool-version'} | {phase: 'owner-approval'; package: Readonly<Artifact & {stageId: string | null; tag: string}>;
    review: Readonly<{json: string; markdown: string}>});
type ApproveStageOptions = StageApprovalOptions & {receiptsDirectory: string; npmVersion: string;
  runNpmOwner: (args: readonly string[], context: Readonly<StageOwnerContext>) => MaybeAsync<OutputTerminal | null | undefined>};

type PackageManifest = Awaited<ReturnType<typeof verifyPackageRelease>>;
type NativeManifest = Awaited<ReturnType<typeof import('./native-cli-release.mjs').verifyNativeCliRelease>>;
type PythonPayload = {artifact: Artifact} | {artifacts: Artifact[]};
type PythonContext = {manifestSha256: string; targetId: string; project: string} & PythonPayload;
type PythonAction = Readonly<{uses: string; with: Readonly<Record<string, string>>}>;
type PythonPublisherOptions = TargetSelection & RegistryReader & {project: string; python: string; actionRevision: string;
  publisherWorkspace: string; receiptsDirectory: string; runProjectJob: (action: PythonAction, context: PythonContext) =>
    MaybeAsync<OutputTerminal | null | undefined>};
type GitHubRequest = {method: 'PATCH' | 'POST'; url: string; body?: Record<string, unknown>;
  headers?: Record<string, string>; file?: string};
type GitHubContext = {manifestSha256: string; targetId: string; kind: 'create' | 'upload' | 'publish' | 'native-latest';
  promotionReviewSha256?: string};
type GitHubRunner = (request: Readonly<GitHubRequest>, context: Readonly<GitHubContext>) =>
  MaybeAsync<GitHubTerminal | null | undefined>;
type NativePublisherOptions = TargetSelection & NativeReaders & {receiptsDirectory: string; runGitHub: GitHubRunner};
type NpmTransition = ReturnType<typeof import('./release-channels.mjs').promotionPlan>['transitions'][number];
type NpmPromotionContext = {manifestSha256: string; promotionReviewSha256: string} & (
  {phase: 'tool-version'} | {phase: 'dist-tag'; transition: Readonly<NpmTransition>});
type NpmPromotionOptions = PromotionSelection & RegistryReader & {npmVersion: string;
  runNpm: (args: readonly string[], context: Readonly<NpmPromotionContext>) => MaybeAsync<OutputTerminal | null | undefined>};
type NativePromotionOptions = PromotionSelection & NativeReaders & RegistryReader & {runGitHub: GitHubRunner};

const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
// Preserve the SAME original exception and its cleanup duty for the caller,
// without exposing authentication or child output in receipts/normal inspect.
function retainOriginalPublisherFailure<Original>(error: Original, failure: unknown, property = 'originalPublisherFailure') {
  return Object.defineProperty(error as object, property, {value: failure, enumerable: false}) as Original;
}

const stageUuid = (value: unknown): value is string => typeof value === 'string' && value.length === 36 && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu.test(value);
const stableTool = (value: unknown) => {
  assert(typeof value === 'string' && value.length <= 64 && value === value.trim());
  assert.match(value, /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/u);
  return value.split('.').map(BigInt);
};
const atLeast = (actual: string, required: string) => {
  const a = stableTool(actual), b = stableTool(required);
  for (let i = 0; i < 3; i++) if (a[i] !== b[i]) return a[i] > b[i];
  return true;
};

function stageArguments(path: string, target: {registry: string; tag: string}) {
  return ['stage', 'publish', path, '--ignore-scripts', '--json', '--registry', target.registry,
    '--access', 'public', '--tag', target.tag, '--provenance'];
}

async function stageSelection(directory: string, expectedSha256: string, targetId: string) {
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert(target?.ecosystem === 'npm', 'Select one complete original npm target');
  assert(fixed.review?.executionScope.publish.includes(targetId), 'Staging needs the bound proposed publication scope and evidence');
  const child = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert(['node-npm', 'native-npm'].includes(child!.kind));
  const manifest: NativeManifest | PackageManifest = JSON.parse(await readFile(join(directory, child!.path), 'utf8'));
  if (child!.kind === 'native-npm') requireNativeCohortPackageVersions(manifest as NativeManifest);
  assert.equal(manifest.cohort.registry, 'https://registry.npmjs.org/');
  assert.equal(manifest.cohort.access, 'public'); assert(target.channels.includes(manifest.cohort.tag));
  assert(manifest.cohort.tag !== 'latest' && !/^release-[0-9]+\.[0-9]+$/u.test(manifest.cohort.tag) &&
    !fixed.review!.executionScope.promote.some(value => value.targetId === targetId && value.channel === manifest.cohort.tag),
  'Use a separate staging tag; final channels require the protected promotion boundary');
  return {fixed, target, child: manifest, registry: manifest.cohort.registry, tag: manifest.cohort.tag,
    artifacts: fixed.manifest.artifacts.filter(value => value.targetId === targetId)};
}

export async function npmStagePlan(directory: string, expectedSha256: string, targetId: string) {
  const selected = await stageSelection(directory, expectedSha256, targetId);
  return {schemaVersion: 'actql-npm-stage-plan/0.1', manifestSha256: selected.fixed.sha256, targetId,
    execution: 'unavailable', tools: {minimumNode: '22.14.0', minimumNpm: '11.15.0', exactNpmPin: 'required-by-protected-runner'},
    packages: selected.artifacts.map(item => ({name: item.name, version: item.version, file: item.file,
      bytes: item.bytes, sha256: item.sha256, integrity: item.integrity, tag: selected.tag,
      proposedArguments: stageArguments(resolve(directory, item.path), selected)})),
    pending: ['Independent owner approval of exact upper set and permitted recovery scope',
      'Protected immutable validator/workflow, one exclusive executor and actual stage-only registry trust',
      'Separate owner read port for complete pending-stage inventory and actual tarball bytes',
      'Separate owner-authorized initial-name operation when a stage would create a public placeholder',
      'Verified pinned runner/provenance source and actual npm 2FA owner approval; no approval/reject/channel command is executed here']};
}

async function privateDirectory(path: string) {
  let created = false;
  try {await mkdir(path, {mode: 0o700}); created = true;} catch (failure) {if ((failure as NodeJS.ErrnoException).code !== 'EEXIST') throw failure;}
  const st = await lstat(path);
  assert(st.isDirectory() && !st.isSymbolicLink() && (st.mode & 0o077) === 0, 'Select an original private receipt directory');
  if (created) await syncDirectory(dirname(path));
}

async function syncDirectory(path: string) {
  const handle = await open(path, 'r');
  let primary;
  try {await handle.sync();} catch (failure) {primary = failure;}
  await closeOriginal(handle, primary);
}

async function closeOriginal(handle: FileHandle, primary: unknown) {
  try {await handle.close();} catch (cleanup) {
    const pending = Error('Original release receipt descriptor cleanup pending');
    Object.assign(pending, {originalHandle: handle, originalError: primary, cleanupError: cleanup});
    throw pending;
  }
  if (primary) throw primary;
}

async function writePrivateOriginal(path: string, bytes: Buffer, mode = 0o600) {
  const handle = await open(path, 'wx', mode);
  let primary;
  try {await handle.writeFile(bytes); await handle.chmod(mode); await handle.sync();} catch (failure) {primary = failure;}
  await closeOriginal(handle, primary);
  await syncDirectory(dirname(path));
}

async function inspectStagePayload(directory: string, expectedSha256: string, targetId: string, item: Artifact,
                                   selected: StageSelection) {
  const captured = await readFrozenReleaseArtifact(directory, expectedSha256, targetId, item.file);
  const scratch = await mkdtemp(join(tmpdir(), 'actql-stage-inspect-'));
  try {
    const file = join(scratch, item.file); await writeFile(file, captured.bytes, {flag: 'wx', mode: 0o600});
    const payload = await unpack(file, join(scratch, 'content'));
    const original = selected.child.packages.find(value => value.name === item.name);
    assert.deepEqual(await inventory(payload), original!.files, 'Stage payload differs from its complete original inventory');
    const metadata: {name: string; version: string; private?: boolean; publishConfig: unknown;
      scripts?: Record<string, unknown>; dependencies?: Record<string, string>;
      peerDependencies?: Record<string, string>; optionalDependencies?: Record<string, string>} =
      JSON.parse(await readFile(join(payload, 'package.json'), 'utf8'));
    assert.equal(metadata.name, item.name); assert.equal(metadata.version, item.version);
    // Preserve each existing producer's metadata contract: Native intentionally
    // omits private; Node projects it explicitly to false. Neither accepts true.
    assert.equal(metadata.private, selected.child.version === 'actql-native-cli-release/0.1' ? undefined : false);
    assert.deepEqual(metadata.publishConfig, {registry: selected.registry, access: 'public'}, 'Unexpected publisher configuration in artifact');
    for (const name of ['preinstall', 'install', 'postinstall', 'prepublish', 'prepublishOnly', 'prepare', 'prepack', 'postpack', 'publish', 'postpublish'])
      assert.equal(metadata.scripts?.[name], undefined, 'Publication jobs never run or prepare artifact lifecycle scripts');
    const names = selected.artifacts.map(value => value.name);
    for (const kind of ['dependencies', 'peerDependencies', 'optionalDependencies'] as const)
      for (const [name, version] of Object.entries(metadata[kind] ?? {}))
        if (name.startsWith('@actql/') || names.includes(name)) {
          assert(names.includes(name), 'Incomplete staged cohort dependency'); assert.equal(version, item.version);
        }
  } finally {await rm(scratch, {recursive: true});}
}

function stageResponse(stdout: Buffer, item: Artifact) {
  const value: Record<string, {id: string; name: string; version: string; size: number; integrity: string; stageId: unknown}> =
    JSON.parse(new TextDecoder('utf8', {fatal: true}).decode(stdout));
  assert.deepEqual(Object.keys(value), [item.name], 'Stage stdout is not the one selected package');
  const body = value[item.name];
  assert.equal(body.id, `${item.name}@${item.version}`); assert.equal(body.name, item.name); assert.equal(body.version, item.version);
  assert.equal(body.size, item.bytes); assert.equal(body.integrity, item.integrity); assert(stageUuid(body.stageId), 'Missing original stage id');
  return body.stageId;
}

// Reusable protocol inside the existing publisher Owner, NOT an authority
// boundary. No default runner/read credentials/CLI route exists. The external
// protected executor must supply owner approval, isolation, exclusive current
// execution and verified pinned tools. Callback presence or local JSON proves
// none of those duties. Initial-name execution uses a separate owner port.
// A runner must settle only after its original child has terminated. Lost
// observation keeps that SAME child/handle with the protected executor; it
// cannot be converted into a second invocation while execution is live.
export async function stagePackageRelease(options: StageOptions) {
  const allowed = ['directory', 'expectedSha256', 'targetId', 'receiptsDirectory', 'npmVersion', 'runNpm', 'fetchStage', 'fetchResponse', 'executeInitialStage'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected stage execution fields');
  const {directory, expectedSha256, targetId, receiptsDirectory, npmVersion, runNpm,
    fetchStage, fetchResponse = fetch, executeInitialStage} = options;
  assert.equal(typeof runNpm, 'function', 'No protected npm runner supplied');
  assert.equal(typeof fetchStage, 'function', 'No separate owner stage read port supplied');
  if (executeInitialStage !== undefined) assert.equal(typeof executeInitialStage, 'function');
  const selected = await stageSelection(directory, expectedSha256, targetId);
  assert(atLeast(process.versions.node, '22.14.0'), 'Selected stage runner needs Node22.14 or newer');
  assert(atLeast(npmVersion, '11.15.0'), 'Selected stage runner needs npm11.15 or newer');
  const tool = await runNpm(['--version']);
  assert(tool?.code === 0 && tool.signal === null && typeof tool.stdout === 'string' && tool.stdout === `${npmVersion}\n`, 'Actual npm differs from the explicit protected pin');
  const observe = (file: string | null) => observeNpmStageTarget(directory, expectedSha256, targetId, {fetchStage, fetchResponse, file});
  const initial = await observe(null);
  assert(initial.observations.every(value => ['published', 'pending', 'missing'].includes(value.state)), 'Stage preflight is unknown or conflicting');
  for (const item of selected.artifacts) await inspectStagePayload(directory, expectedSha256, targetId, item, selected);
  if (initial.observations.some(value => value.state === 'missing' && value.namespace === 'absent')) {
    assert.equal(typeof executeInitialStage, 'function', 'Initial name would create a public placeholder; separate owner operation required');
  }
  const root = resolve(receiptsDirectory); await privateDirectory(root);
  const releaseRoot = join(root, expectedSha256); await privateDirectory(releaseRoot);
  const targetRoot = join(releaseRoot, targetId); await privateDirectory(targetRoot);
  const prior = await readdir(targetRoot);
  assert(prior.every(value => value.startsWith('attempt-') && stageUuid(value.slice(8))), 'Unrecognized original stage receipt entry');
  for (const name of prior) {const st = await lstat(join(targetRoot, name)); assert(st.isDirectory() && !st.isSymbolicLink(), 'Original receipt directory cannot be a link');}
  if (prior.length) assert(selected.fixed.review!.executionScope.resumeIdenticalMissing.includes(targetId), 'Original proposed scope did not include same-bytes recovery');
  const attemptId = randomUUID(), attempt = join(targetRoot, `attempt-${attemptId}`);
  await mkdir(attempt, {mode: 0o700}); await syncDirectory(targetRoot);
  const record = async (name: string, value: unknown) => {
    const bytes = Buffer.isBuffer(value) ? value : Buffer.from(`${JSON.stringify(value, null, 2)}\n`);
    await writePrivateOriginal(join(attempt, name), bytes);
    return {file: name, bytes: bytes.length, sha256: digest(bytes)};
  };
  await record('preflight.json', initial);
  const results = [];
  for (const [index, item] of selected.artifacts.entries()) {
    const fresh = await observe(item.file); await record(`${index}-before.json`, fresh);
    const current = fresh.observations[0];
    assert(['published', 'pending', 'missing'].includes(current.state), 'Original stage boundary became unavailable');
    if (current.state !== 'missing') {results.push(current); continue;}
    const execute = current.namespace === 'absent' ? executeInitialStage : runNpm;
    assert.equal(typeof execute, 'function', 'Initial-name owner operation unavailable at the actual boundary');
    if (current.namespace === 'absent') {
      const initialTool = await execute!(['--version']);
      assert(initialTool?.code === 0 && initialTool.signal === null && initialTool.stdout === `${npmVersion}\n`, 'Initial-name owner tool differs from the explicit pin');
    }
    const captured = await readFrozenReleaseArtifact(directory, expectedSha256, targetId, item.file);
    const payloadRoot = join(attempt, `payload-${index}`); await mkdir(payloadRoot, {mode: 0o700}); await syncDirectory(attempt);
    const path = join(payloadRoot, item.file); await writePrivateOriginal(path, captured.bytes, 0o400);
    const args = Object.freeze(stageArguments(path, selected));
    await record(`${index}-intent.json`, {schemaVersion: 'actql-npm-stage-intent/0.1', at: new Date().toISOString(),
      manifestSha256: expectedSha256, targetId, attemptId, artifact: item, namespace: current.namespace,
      npmVersion, args, outcome: 'unknown-until-original-response-and-owner-readback'});
    let reply;
    try {reply = await execute!(args, {manifestSha256: expectedSha256, targetId, artifact: structuredClone(item), namespace: current.namespace});}
    catch (failure) {
      try {await record(`${index}-unknown.json`, {state: 'unknown', reason: 'runner-threw', originalIntent: `${index}-intent.json`});}
      catch (cleanup) {throw retainOriginalPublisherFailure(cleanup, failure);}
      throw retainOriginalPublisherFailure(Error(`Original stage outcome unknown; preserve ${attempt} and reobserve with the original owner reader`), failure);
    }
    if (!reply || typeof reply.stdout !== 'string' || Buffer.byteLength(reply.stdout) > 1024 * 1024) {
      await record(`${index}-unknown.json`, {state: 'unknown', reason: 'invalid-or-oversized-runner-response'});
      throw Error(`Original stage outcome unknown; preserve ${attempt}`);
    }
    const output = Buffer.from(reply.stdout), code = reply.code, signal = reply.signal;
    const raw = await record(`${index}-stdout.json`, output);
    const terminal: Partial<Terminal> & {unreportedOrInvalidCode?: true; unreportedOrInvalidSignal?: true} = {};
    if (code === null || Number.isInteger(code)) terminal.code = code;
    else terminal.unreportedOrInvalidCode = true;
    if (signal === null || (typeof signal === 'string' && Buffer.byteLength(signal) <= 64)) terminal.signal = signal;
    else terminal.unreportedOrInvalidSignal = true;
    // Keep original bounded terminal DATA separately from success and remote
    // readback. A receipt/descriptor failure retains its original cleanup duty.
    await record(`${index}-terminal.json`, terminal);
    let id;
    try {assert.equal(code, 0); assert.equal(signal, null); id = stageResponse(output, item);}
    catch {await record(`${index}-unknown.json`, {state: 'unknown', reason: 'command-or-original-response-unconfirmed', raw}); throw Error(`Original stage outcome unknown; preserve ${attempt}`);}
    await record(`${index}-command.json`, {schemaVersion: 'actql-npm-stage-command/0.1', manifestSha256: expectedSha256,
      targetId, code, signal, commandSucceeded: true, stageId: id, raw, confirmation: 'unobserved'});
    const after = await observe(item.file); await record(`${index}-after.json`, after);
    const confirmed = after.observations[0];
    assert(confirmed.state === 'published' || (confirmed.state === 'pending' && confirmed.stageId === id),
      `Stage command returned but original owner confirmation is unavailable; preserve ${attempt}`);
    results.push(confirmed);
  }
  await verifyReleaseSet(directory, {expectedSha256});
  const summary = {schemaVersion: 'actql-npm-stage-attempt/0.1', manifestSha256: expectedSha256, targetId, attemptId,
    at: new Date().toISOString(), results, qualification: 'same-byte staging protocol outcome only; owner 2FA publication, public install, trust isolation and exclusive execution remain independent'};
  await record('summary.json', summary); return {...summary, receiptDirectory: attempt};
}

async function stageApprovalSelection(options: StageApprovalOptions) {
  const {directory, expectedSha256, targetId, stages, fetchStage, fetchResponse = fetch} = options;
  assert.equal(typeof fetchStage, 'function', 'No protected owner stage reader supplied');
  const selected = await stageSelection(directory, expectedSha256, targetId), ids = new Set();
  assert(Array.isArray(stages) && stages.length === selected.artifacts.length, 'Select every original stage explicitly');
  for (const [index, item] of stages.entries()) {
    assert(item && Object.keys(item).length === 2 && Object.hasOwn(item, 'file') && Object.hasOwn(item, 'stageId'));
    assert.equal(item.file, selected.artifacts[index].file, 'Original dependency order or file changed');
    assert(item.stageId === null || stageUuid(item.stageId), 'Select the exact original stage id');
    if (item.stageId !== null) {assert(!ids.has(item.stageId), 'Duplicate original stage id'); ids.add(item.stageId);}
  }
  const observe = async () => ({...await observeNpmStageTarget(directory, expectedSha256, targetId, {fetchStage, fetchResponse}),
    channelObservation: await observeReleaseChannels(directory, expectedSha256, {fetchResponse})});
  const snapshot = (value: Awaited<ReturnType<typeof observe>>) => value.observations.map((item, index) => {
    assert.equal(item.file, selected.artifacts[index].file);
    assert(['published', 'pending'].includes(item.state), 'Complete original public or pending bytes are unavailable');
    if (item.state === 'pending') assert.equal(item.stageId, stages[index].stageId, 'Original stage identity was replaced');
    const tags=value.channelObservation.observations.filter(channel=>channel.targetId===targetId&&
      channel.name===item.name&&channel.channel===selected.tag);
    assert(tags.length===1&&tags[0].state!=='unknown','Original staging tag is unavailable');
    assert(item.state==='pending'?tags[0].state==='absent':tags[0].state==='present'&&tags[0].version===item.version,
      'Original staging tag is occupied or differs from the published version');
    return {file: item.file, state: item.state, stageId: item.state === 'pending' ? item.stageId : null};
  });
  const initial = await observe(); snapshot(initial);
  return {selected, observe, snapshot, initial};
}

export async function npmStageApprovalPlan(options: StageApprovalOptions) {
  const allowed = ['directory', 'expectedSha256', 'targetId', 'stages', 'fetchStage', 'fetchResponse'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected owner stage review fields');
  const {selected, initial} = await stageApprovalSelection(options), candidate = releaseSetSummary(selected.fixed);
  const packages = selected.artifacts.map((item, index) => ({...item, tag: selected.tag,
    stageId: options.stages[index].stageId, action: initial.observations[index].state === 'published'
      ? 'already-original-public' : 'owner-interactive-approval',
    arguments: initial.observations[index].state === 'published' ? null
      : ['stage', 'approve', options.stages[index].stageId, '--registry', selected.registry]}));
  const escape = (value: unknown) => String(value).replace(/[\\`*_[\]<>|]/gu,'\\$&');
  const lines = [candidate.markdown, '## Original staged cohort for owner review', '', 'Acceptance: unaccepted', '',
    'Each approval is a separate publication. Only the owner terminal handles authentication; no OTP or authentication output belongs in this plan.', '',
    '| Package | Version | Tag | Original stage id | Bytes | SHA256 | Action |', '| --- | --- | --- | --- | ---: | --- | --- |'];
  for (const item of packages) lines.push(`| ${escape(item.name)} | ${item.version} | ${escape(item.tag)} | ${item.stageId ?? '(none: original already public)'} | ${item.bytes} | ${item.sha256} | ${item.action} |`);
  return {schemaVersion: 'actql-npm-stage-owner-review/0.1', manifestSha256: selected.fixed.sha256,
    targetId: options.targetId, source: selected.fixed.manifest.request.source, version: selected.fixed.manifest.release.version,
    packages, observation: initial, candidate, acceptance: 'unaccepted', markdown: `${lines.join('\n')}\n`,
    qualification: 'actual reader correspondence DATA only; not owner identity, approval, credential, 2FA, exclusive lease or public-install acceptance'};
}

// Owner-terminal helper under the SAME publisher/receipt Owner, not a new
// authority boundary. The externally protected owner process must display the
// complete review, hold exclusive execution and retain its own session/2FA.
// Its port receives only explicit stage approve commands in dependency order.
// Approval terminal I/O stays with that owner; only code/signal may return.
// No OTP argument, authentication output capture, default runner or CLI route.
export async function approveStagedPackageRelease(options: ApproveStageOptions) {
  const allowed = ['directory', 'expectedSha256', 'targetId', 'stages', 'fetchStage', 'fetchResponse',
    'receiptsDirectory', 'npmVersion', 'runNpmOwner'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected owner approval fields');
  const {directory, expectedSha256, targetId, receiptsDirectory, npmVersion, runNpmOwner} = options;
  assert.equal(typeof runNpmOwner, 'function', 'No separate protected owner terminal supplied');
  assert(atLeast(process.versions.node, '22.14.0') && atLeast(npmVersion, '11.15.0'), 'Owner stage tool is below the existing supported minimum');
  const selectionOptions = Object.fromEntries((['directory','expectedSha256','targetId','stages','fetchStage','fetchResponse'] as const)
    .filter(key => Object.hasOwn(options,key)).map(key => [key,options[key]])) as StageApprovalOptions;
  selectionOptions.stages=structuredClone(options.stages);
  for(const item of selectionOptions.stages)Object.freeze(item);Object.freeze(selectionOptions.stages);Object.freeze(selectionOptions);
  const review = await npmStageApprovalPlan(selectionOptions), {selected, observe, snapshot, initial} = await stageApprovalSelection(selectionOptions);
  const ownerPresentation=Object.freeze({json:JSON.stringify(review),markdown:review.markdown});
  assert.deepEqual(snapshot(initial), snapshot(review.observation), 'Original stages changed during owner review');
  for (const item of selected.artifacts) await inspectStagePayload(directory, expectedSha256, targetId, item, selected);
  const version = await runNpmOwner(Object.freeze(['--version']), Object.freeze({phase:'tool-version',manifestSha256:expectedSha256,targetId}));
  assert(version?.code === 0 && version.signal === null && version.stdout === `${npmVersion}\n` && version.stderr === '',
    'Owner npm differs from the explicit protected pin');
  assert(isAbsolute(receiptsDirectory));
  const root = join(await realpath(dirname(receiptsDirectory)), basename(receiptsDirectory)), original = await realpath(directory);
  assert(root !== original && !root.startsWith(`${original}${sep}`), 'Owner receipts must be outside the frozen inputs');
  await privateDirectory(root); const releaseRoot = join(root, expectedSha256); await privateDirectory(releaseRoot);
  const approvalRoot = join(releaseRoot, 'owner-approval'); await privateDirectory(approvalRoot);
  const targetRoot = join(approvalRoot, targetId); await privateDirectory(targetRoot);
  for (const name of await readdir(targetRoot)) {
    assert(name.startsWith('attempt-') && stageUuid(name.slice(8)), 'Unrecognized original owner approval attempt');
    const st = await lstat(join(targetRoot,name)); assert(st.isDirectory() && !st.isSymbolicLink());
  }
  const attemptId = randomUUID(), attempt = join(targetRoot,`attempt-${attemptId}`);
  await mkdir(attempt,{mode:0o700}); await syncDirectory(targetRoot);
  const record = (name: string,value: unknown) => writePrivateOriginal(join(attempt,name),Buffer.from(`${JSON.stringify(value,null,2)}\n`));
  await record('owner-review.json',review);
  let current = snapshot(initial), operationCount = 0;
  const fence = async (label: string) => {
    const fresh = await observe(); await record(`${label}.json`,fresh);
    assert.deepEqual(snapshot(fresh),current,'Original staged cohort changed across the owner boundary');
  };
  const results=[];
  for (const [index,item] of review.packages.entries()) {
    await fence(`${index}-before`);
    if(current[index].state === 'published') {results.push({file:item.file,state:'already-original-public'});continue;}
    const args=Object.freeze([...(item.arguments as string[])]);
    await record(`${index}-intent.json`,{schemaVersion:'actql-npm-stage-approval-intent/0.1',manifestSha256:expectedSha256,
      targetId,attemptId,artifact:selected.artifacts[index],stageId:item.stageId,tag:item.tag,args,state:'outcome-unknown'});
    operationCount++;
    let reply;
    try {reply=await runNpmOwner(args,Object.freeze({phase:'owner-approval',manifestSha256:expectedSha256,targetId,
      package:Object.freeze({...selected.artifacts[index],stageId:item.stageId,tag:item.tag}),review:ownerPresentation}));}
    catch (failure) {
      // Never serialize an owner authentication exception or prompt into a
      // receipt or normal Error inspection. Preserve its SAME private object
      // for the original owner caller, including any child/cleanup duty.
      try {await record(`${index}-unknown.json`,{state:'unknown',reason:'owner-terminal-unobserved',originalIntent:`${index}-intent.json`});}
      catch(cleanup){throw retainOriginalPublisherFailure(cleanup,failure,'originalOwnerFailure');}
      throw retainOriginalPublisherFailure(Error(`Original owner approval outcome unknown; preserve ${attempt} and reobserve without resubmission`),failure,'originalOwnerFailure');
    }
    try {
      assert(reply && Object.keys(reply).length === 2 && Object.hasOwn(reply,'code') && Object.hasOwn(reply,'signal'),
        'Owner terminal must return only nonsecret code/signal');
      const terminal = {code:reply.code,signal:reply.signal};
      assert((terminal.code === null || (Number.isSafeInteger(terminal.code) && terminal.code >= 0)) &&
        (terminal.signal === null || (typeof terminal.signal === 'string' && /^SIG[A-Z0-9]{1,12}$/u.test(terminal.signal))), 'Original owner terminal unavailable');
      await record(`${index}-terminal.json`,terminal);
      assert(terminal.code === 0 && terminal.signal === null,'Owner approval command did not confirm completion');
      current=current.map((value,position)=>position===index?{file:value.file,state:'published',stageId:null}:value);
      await fence(`${index}-after`);
      await record(`${index}-confirmed.json`,{file:item.file,stageId:item.stageId,state:'original-public-bytes-observed'});
      results.push({file:item.file,stageId:item.stageId,state:'original-public-bytes-observed'});
    } catch(failure) {
      try {await record(`${index}-unknown.json`,{state:'unknown',reason:'terminal-or-public-readback-unconfirmed',originalIntent:`${index}-intent.json`});}
      catch(cleanup){Object.assign(cleanup as object,{originalAttempt:attempt});throw retainOriginalPublisherFailure(cleanup,failure,'originalApprovalError');}
      throw retainOriginalPublisherFailure(Error(`Original owner approval outcome unknown; preserve ${attempt} and explicitly reobserve`),failure,'originalApprovalError');
    }
  }
  await fence('final'); await verifyReleaseSet(directory,{expectedSha256});
  const summary={schemaVersion:'actql-npm-stage-owner-attempt/0.1',manifestSha256:expectedSha256,targetId,attemptId,
    operationCount,results,state:'original-cohort-public-bytes-observed',
    qualification:'protocol/public-byte observation only; not proof of owner identity, independent approval, actual 2FA, settings, exclusive execution or installed acceptance'};
  await record('summary.json',summary);return {...summary,receiptDirectory:attempt};
}

const pythonProjects = ['actql-sdk', 'actql-local-runtime', 'actql'];
const pythonDependencies = (project: string) => project === 'actql' ? pythonProjects.slice(0, 2) : [];
const actionUses = (revision: string) => {
  assert.match(revision, /^[a-f0-9]{40}$/u, 'Select the protected full PyPA action revision, never a moving ref');
  return `pypa/gh-action-pypi-publish@${revision}`;
};

async function pythonPublishSelection(directory: string, expectedSha256: string, targetId: string, python: string, actionRevision: string) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u); assert(isAbsolute(python), 'Select one absolute verifier Python');
  const uses = actionUses(actionRevision), fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert.equal(target?.ecosystem, 'pypi'); assert.equal(target.destination, 'https://upload.pypi.org/legacy/');
  assert.deepEqual(target.packages, pythonProjects, 'Use the complete original three-project Python cohort');
  assert(fixed.review?.executionScope.publish.includes(targetId), 'Python publication needs its bound proposed scope and evidence');
  const child = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert(child!.kind === 'python-wheels' || child!.kind === 'python-wheel-pair');
  const paired = child!.kind === 'python-wheel-pair';
  const wheelDirectory = dirname(join(resolve(directory), child!.path));
  const manifests = paired ? child!.originalManifests! : [child!];
  const platforms = [];
  // The same cold wheel owner reads each original manifest and the actual fixed
  // wheel bytes. It runs from the protected immutable validator checkout.
  for (const original of manifests) {
    const output: {manifest_sha256: string; cohort: {platform: string}} = JSON.parse(execFileSync(python, [fileURLToPath(new URL('./python_release_cohort.py', import.meta.url)),
      '--verify-directory', dirname(join(resolve(directory), original.path)), '--source', fixed.manifest.request.source.commit,
      '--version', fixed.manifest.release.pythonVersion, '--frozen-layout',
      ...(paired ? ['--frozen-wheels', wheelDirectory] : [])],
    {encoding: 'utf8', timeout: 60_000, maxBuffer: 4 * 1024 * 1024}));
    assert.equal(output.manifest_sha256, original.sha256, 'Cold verifier did not read the selected original Python cohort');
    platforms.push(output.cohort.platform);
  }
  assert.deepEqual(platforms.sort(), [...target.platforms].sort(), 'Cold verification must cover every selected Python platform');
  await verifyReleaseSet(directory, {expectedSha256});
  return {fixed, target, uses, paired, artifacts: fixed.manifest.artifacts.filter(value => value.targetId === targetId)};
}

export async function pythonPublishPlan(directory: string, expectedSha256: string, targetId: string, python: string, actionRevision: string) {
  const selected = await pythonPublishSelection(directory, expectedSha256, targetId, python, actionRevision);
  return {schemaVersion: 'actql-python-publish-plan/0.1', manifestSha256: expectedSha256, targetId,
    execution: 'unavailable', uses: selected.uses,
    jobs: pythonProjects.map(project => ({project, after: pythonDependencies(project),
      artifacts: selected.artifacts.filter(value => value.name === project),
      actionInvocationsPerJob: 1, inputs: {'repository-url': selected.target.destination,
        'verify-metadata': 'true', 'skip-existing': 'false', attestations: 'true'}})),
    pending: ['Independent owner approval and actual accepted build/install evidence for this exact fixed set',
      'One protected exclusive executor, credential-free build and immutable trusted validator/workflow',
      'Separate top-level Linux job/Environment and PyPI project trust for each action invocation',
      'Actual action/container/tool correspondence; a commit-named image tag is not a measured immutable image digest',
      'No default runner/credentials; proposed scope, labels and function ports are not permission']};
}

// Same existing publisher/receipt Owner. This protocol is NOT an authority
// verifier. runProjectJob must be supplied only by the independent protected
// executor: exactly one action in one separately approved top-level Linux job,
// using this immutable validator and the original mounted workspace. It must
// settle only after that ORIGINAL job is terminal. A lost live observation
// retains the same job handle; never invoke another job on that basis.
export async function publishPythonReleaseProject(options: PythonPublisherOptions) {
  const allowed = ['directory', 'expectedSha256', 'targetId', 'project', 'python', 'actionRevision',
    'publisherWorkspace', 'receiptsDirectory', 'runProjectJob', 'fetchResponse'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected Python publication fields');
  const {directory, expectedSha256, targetId, project, python, actionRevision, publisherWorkspace,
    receiptsDirectory, runProjectJob, fetchResponse = fetch} = options;
  assert(pythonProjects.includes(project)); assert.equal(typeof runProjectJob, 'function', 'No protected project job supplied');
  const selected = await pythonPublishSelection(directory, expectedSha256, targetId, python, actionRevision);
  const acceptance = selected.fixed.review!.acceptance.find(value => value.targetId === targetId && value.phase === 'prepublication-install');
  assert.equal(acceptance!.status, 'passed', 'Prepublication evidence is not even supplied as passed');
  // This label is eligibility DATA only; the protected owner must independently
  // validate its actual evidence. It cannot be treated as approval or authority.
  assert(isAbsolute(publisherWorkspace) && isAbsolute(receiptsDirectory));
  const workspace = await realpath(publisherWorkspace), normalized = resolve(receiptsDirectory);
  const parent = await realpath(dirname(normalized)), root = join(parent, basename(normalized));
  const delta = relative(workspace, parent);
  assert(delta !== '..' && !delta.startsWith(`..${sep}`) && !isAbsolute(delta), 'Publisher payload must be in its original mounted workspace');
  assert.match(root, /^\/[A-Za-z0-9_./-]+$/u,
    'Selected action needs a literal Unix payload path without shell whitespace or glob syntax');
  const observe = () => observePythonReleaseTarget(directory, expectedSha256, targetId, {fetchResponse});
  const valid = (observation: Awaited<ReturnType<typeof observe>>) => assert(observation.observations.every(value => ['present', 'absent'].includes(value.state)),
    'Original Python publication preflight is unknown or conflicting');
  const initial = await observe(); valid(initial);
  await privateDirectory(root);
  const releaseRoot = join(root, expectedSha256); await privateDirectory(releaseRoot);
  const targetRoot = join(releaseRoot, targetId); await privateDirectory(targetRoot);
  const projectRoot = join(targetRoot, project); await privateDirectory(projectRoot);
  const prior = await readdir(projectRoot);
  assert(prior.every(value => value.startsWith('attempt-') && stageUuid(value.slice(8))), 'Unrecognized original Python attempt');
  for (const value of prior) {const st = await lstat(join(projectRoot, value)); assert(st.isDirectory() && !st.isSymbolicLink());}
  if (prior.length) assert(selected.fixed.review!.executionScope.resumeIdenticalMissing.includes(targetId), 'Same-bytes recovery was not in the original scope');
  const attemptId = randomUUID(), attempt = join(projectRoot, `attempt-${attemptId}`);
  await mkdir(attempt, {mode: 0o700}); await syncDirectory(projectRoot);
  const record = async (name: string, value: unknown) => {
    const bytes = Buffer.isBuffer(value) ? value : Buffer.from(`${JSON.stringify(value, null, 2)}\n`);
    await writePrivateOriginal(join(attempt, name), bytes); return {file: name, bytes: bytes.length, sha256: digest(bytes)};
  };
  await record('preflight.json', initial);
  const fresh = await observe(); await record('before.json', fresh); valid(fresh);
  const states = new Map(fresh.observations.map(value => [value.file, value.state]));
  const projectWheels = selected.artifacts.filter(value => value.name === project);
  assert(projectWheels.length && projectWheels.every(item => states.has(item.file)), 'Missing original project observation');
  const missing = projectWheels.filter(item => states.get(item.file) === 'absent');
  let actionState = 'already-identical';
  const attestations = [];
  if (missing.length) {
    const dependencies = selected.artifacts.filter(value => pythonDependencies(project).includes(value.name));
    assert(dependencies.every(item => states.get(item.file) === 'present'),
      'Facade publication waits for exact original SDK and runtime public bytes');
    const payload = join(attempt, 'payload'); await mkdir(payload, {mode: 0o700}); await syncDirectory(attempt);
    for (const item of missing) {
      const captured = await readFrozenReleaseArtifact(directory, expectedSha256, targetId, item.file);
      await writePrivateOriginal(join(payload, item.file), captured.bytes, 0o400);
    }
    assert.deepEqual((await readdir(payload)).sort(), missing.map(item => item.file).sort());
    const inputs = Object.freeze({'packages-dir': payload, 'repository-url': selected.target.destination,
      'verify-metadata': 'true', 'skip-existing': 'false', attestations: 'true'});
    const action = Object.freeze({uses: selected.uses, with: inputs});
    const payloadIdentity = selected.paired ? {artifacts: missing} : {artifact: missing[0]};
    await record('intent.json', {schemaVersion: 'actql-python-publish-intent/0.1', at: new Date().toISOString(),
      manifestSha256: expectedSha256, targetId, project, attemptId, ...payloadIdentity, action,
      outcome: 'unknown-until-original-job-terminal-and-public-byte-readback'});
    let reply;
    try {reply = await runProjectJob(action, {manifestSha256: expectedSha256, targetId, project, ...structuredClone(payloadIdentity)});}
    catch (failure) {
      try {await record('unknown.json', {state: 'unknown', reason: 'original-job-response-lost'});}
      catch (cleanup) {throw retainOriginalPublisherFailure(cleanup, failure);}
      throw retainOriginalPublisherFailure(Error(`Original PyPI outcome unknown; preserve ${attempt}`), failure);
    }
    const stdoutText = reply?.stdout, stderrText = typeof stdoutText === 'string' ? reply!.stderr : undefined;
    if (!reply || typeof stdoutText !== 'string' || typeof stderrText !== 'string' ||
        Buffer.byteLength(stdoutText) + Buffer.byteLength(stderrText) > 1024 * 1024) {
      await record('unknown.json', {state: 'unknown', reason: 'invalid-or-oversized-original-job-response'});
      throw Error(`Original PyPI outcome unknown; preserve ${attempt}`);
    }
    const code = reply.code, signal = reply.signal, stdoutBytes = Buffer.from(stdoutText), stderrBytes = Buffer.from(stderrText);
    const stdout = await record('stdout.txt', stdoutBytes), stderr = await record('stderr.txt', stderrBytes);
    await record('command.json', {schemaVersion: 'actql-python-publish-command/0.1', manifestSha256: expectedSha256,
      targetId, project, code, signal, stdout, stderr,
      commandSucceeded: code === 0 && signal === null, confirmation: 'unobserved'});
    assert(code === 0 && signal === null, `Original PyPI outcome unconfirmed; preserve ${attempt}`);
    assert.deepEqual((await readdir(payload)).sort(), missing.flatMap(item =>
      [item.file, `${item.file}.publish.attestation`]).sort(),
    'Original action attestation missing or unselected payload appeared');
    for (const item of missing) {
      const path = join(payload, item.file), original = await lstat(path);
      assert(original.isFile() && !original.isSymbolicLink() && (original.mode & 0o777) === 0o400);
      const {bytes: captured} = await readFrozenReleaseArtifact(directory, expectedSha256, targetId, item.file);
      assert.deepEqual(await readFile(path), captured, 'Publisher changed original wheel bytes');
      const sidecar = `${item.file}.publish.attestation`, sidecarPath = join(payload, sidecar), stat = await lstat(sidecarPath);
      assert(stat.isFile() && !stat.isSymbolicLink() && stat.size > 0 && stat.size <= 4 * 1024 * 1024);
      const bytes = await readFile(sidecarPath); assert.equal(bytes.length, stat.size);
      attestations.push({file: sidecar, bytes: bytes.length, sha256: digest(bytes),
        qualification: 'raw original publisher output; cryptographic identity, PyPI provenance and owner acceptance not established by this receipt'});
    }
    await record('attestation.json', selected.paired ? attestations : attestations[0]);
    const after = await observe(); await record('after.json', after); valid(after);
    const present = new Set(after.observations.filter(value => value.state === 'present').map(value => value.file));
    assert(projectWheels.every(item => present.has(item.file)) &&
      selected.artifacts.filter(value => pythonDependencies(project).includes(value.name)).every(item => present.has(item.file)),
    `Original job returned but public bytes remain unconfirmed; preserve ${attempt}`);
    actionState = 'command-and-public-bytes-confirmed';
  }
  await verifyReleaseSet(directory, {expectedSha256});
  const summary = {schemaVersion: 'actql-python-publish-attempt/0.1', manifestSha256: expectedSha256,
    targetId, project, attemptId, at: new Date().toISOString(), state: actionState,
    ...(selected.paired ? {attestations} : {attestation: attestations[0] ?? null}),
    qualification: 'one-project same-byte protocol only; not owner approval, trust/image isolation, signature verification, public install or complete release acceptance'};
  await record('summary.json', summary); return {...summary, receiptDirectory: attempt};
}

async function nativePublishSelection(directory: string, expectedSha256: string, targetId: string) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u);
  const fixed = await verifyReleaseSet(directory, {expectedSha256}), draft = nativeReleaseDraftRequest(fixed, targetId);
  assert(fixed.review?.executionScope.publish.includes(targetId), 'Native publication needs its bound proposed scope/evidence');
  const cohort = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert.equal(cohort!.kind, 'native-standalone');
  const {verifyNativeStandalone} = await import('./native-standalone-release.mjs');
  const original = await verifyNativeStandalone(dirname(join(resolve(directory), cohort!.path)));
  requireNativeCohortPackageVersions(JSON.parse(original.origin.manifest));
  await verifyReleaseSet(directory, {expectedSha256});
  return {fixed, draft, artifacts: fixed.manifest.artifacts.filter(value => value.targetId === targetId)};
}

export async function nativePublishPlan(directory: string, expectedSha256: string, targetId: string) {
  const selected = await nativePublishSelection(directory, expectedSha256, targetId);
  return {schemaVersion: 'actql-native-publish-plan/0.1', manifestSha256: expectedSha256, targetId,
    execution: 'unavailable', draft: selected.draft, artifacts: selected.artifacts,
    pending: ['Independent owner approval of this exact set and permitted same-bytes recovery',
      'Protected immutable validator, full actual install evidence, separate read/mutation trust and one exclusive executor',
      'Administration-read immutable setting and complete authenticated draft visibility; anonymous 404 is unknown',
      'Actual signing/provenance and immutable-release verification; this protocol does not verify attestations',
      'No default runner, credentials or CLI; final channel promotion/public-install acceptance is separate']};
}

// Protocol only, under the SAME existing publisher/receipt Owner. Neither the
// ports nor proposed scope/passed labels prove owner authority. The protected
// executor must hold exclusive current execution across the entire sequence.
// runGitHub settles only after its ORIGINAL request/job is terminal. A lost
// observation retains that handle externally, never another invocation here.
export async function publishNativeRelease(options: NativePublisherOptions) {
  const allowed = ['directory', 'expectedSha256', 'targetId', 'receiptsDirectory', 'fetchOwner', 'fetchCdn', 'runGitHub'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected Native publication fields');
  const {directory, expectedSha256, targetId, receiptsDirectory, fetchOwner, fetchCdn = fetch, runGitHub} = options;
  assert.equal(typeof fetchOwner, 'function', 'No protected Native owner read port supplied');
  assert.equal(typeof runGitHub, 'function', 'No protected Native mutation runner supplied');
  const selected = await nativePublishSelection(directory, expectedSha256, targetId);
  const acceptance = selected.fixed.review!.acceptance.find(value => value.targetId === targetId && value.phase === 'prepublication-install');
  assert.equal(acceptance!.status, 'passed', 'Prepublication evidence is not even supplied as passed');
  const observe = () => observeNativePublicationTarget(directory, expectedSha256, targetId, {fetchOwner, fetchCdn});
  const valid = (value: Awaited<ReturnType<typeof observe>>) => assert(['absent', 'draft', 'published'].includes(value.state),
    `Original Native boundary is ${value.state}: ${value.reason ?? 'unavailable'}`);
  const initial = await observe(); valid(initial);
  assert(isAbsolute(receiptsDirectory)); const root = resolve(receiptsDirectory); await privateDirectory(root);
  const releaseRoot = join(root, expectedSha256); await privateDirectory(releaseRoot);
  const targetRoot = join(releaseRoot, targetId); await privateDirectory(targetRoot);
  const prior = await readdir(targetRoot);
  assert(prior.every(name => name.startsWith('attempt-') && stageUuid(name.slice(8))), 'Unrecognized original Native attempt');
  for (const name of prior) {const status = await lstat(join(targetRoot, name)); assert(status.isDirectory() && !status.isSymbolicLink());}
  if (prior.length) assert(selected.fixed.review!.executionScope.resumeIdenticalMissing.includes(targetId), 'Original scope did not permit Native same-bytes recovery');
  const attemptId = randomUUID(), attempt = join(targetRoot, `attempt-${attemptId}`);
  await mkdir(attempt, {mode: 0o700}); await syncDirectory(targetRoot);
  const record = async (name: string, value: unknown) => writePrivateOriginal(join(attempt, name),
    Buffer.isBuffer(value) ? value : Buffer.from(`${JSON.stringify(value, null, 2)}\n`));
  await record('preflight.json', initial);
  let operationIndex = 0;
  const execute = async (kind: GitHubContext['kind'], request: GitHubRequest, expectedStatus: number,
                         artifact: Artifact | null = null) => {
    const index = operationIndex++;
    if (request.body) Object.freeze(request.body);
    if (request.headers) Object.freeze(request.headers);
    Object.freeze(request);
    const intent = {schemaVersion: 'actql-native-publish-intent/0.1', manifestSha256: expectedSha256,
      targetId, attemptId, kind, at: new Date().toISOString(), state: 'outcome-unknown', request, artifact};
    await record(`${index}-${kind}-intent.json`, intent);
    let response;
    try {response = await runGitHub(request, Object.freeze({manifestSha256: expectedSha256, targetId, kind}));}
    catch (failure) {
      try {await record(`${index}-${kind}-unobserved.json`, {state: 'unknown', reason: 'original-mutation-unobserved'});}
      catch (cleanup) {throw retainOriginalPublisherFailure(cleanup, failure);}
      throw retainOriginalPublisherFailure(Error(`Native ${kind} outcome unknown; preserve ${attempt}`), failure);
    }
    const terminal = response && ['code', 'signal', 'status', 'stdout', 'stderr'].every(field => Object.hasOwn(response, field));
    const stdout = terminal ? response!.stdout : undefined, stderr = typeof stdout === 'string' ? response!.stderr : undefined;
    const bounded = terminal && typeof stdout === 'string' && typeof stderr === 'string' &&
      Buffer.byteLength(stdout) + Buffer.byteLength(stderr) <= 8 * 1024 * 1024;
    if (!bounded) {await record(`${index}-${kind}-unobserved.json`, {state: 'unknown', reason: 'Original terminal response unavailable'});
      throw Error(`Native ${kind} outcome unknown; preserve ${attempt}`);}
    const snapshot = {code: response!.code, signal: response!.signal, status: response!.status, stdout, stderr};
    await record(`${index}-${kind}-terminal.json`, snapshot);
    assert(snapshot.code === 0 && snapshot.signal === null && snapshot.status === expectedStatus,
      `Native ${kind} returned without confirmation; preserve ${attempt}`);
    let body;
    try {body = JSON.parse(snapshot.stdout);} catch {throw Error(`Native ${kind} original JSON unavailable; preserve ${attempt}`);}
    assert(Number.isSafeInteger(body?.id) && body.id > 0, 'Original GitHub response identity unavailable');
    return body.id;
  };
  const api = 'https://api.github.com/repos/actql/actql';
  let current = await observe(); await record('before-create.json', current); valid(current);
  if (current.state === 'absent') {
    const createdId = await execute('create', {method: 'POST', url: `${api}/releases`, body: {...selected.draft}}, 201);
    current = await observe(); await record('after-create.json', current); valid(current);
    assert.equal(current.state, 'draft'); assert.equal(current.releaseId, createdId, 'Original created Draft identity changed');
  }
  const releaseId = current.releaseId;
  for (const [index, item] of selected.artifacts.entries()) {
    current = await observe(); await record(`asset-${index}-before.json`, current); valid(current);
    assert.equal(current.releaseId, releaseId, 'Original Native release was replaced');
    const existing = current.observations.find(value => value.file === item.file);
    if (existing!.state === 'present') continue;
    assert.equal(current.state, 'draft', 'Never append to an already published release');
    const captured = await readFrozenReleaseArtifact(directory, expectedSha256, targetId, item.file);
    const payload = join(attempt, `payload-${index}`); await mkdir(payload, {mode: 0o700}); await syncDirectory(attempt);
    const path = join(payload, item.file); await writePrivateOriginal(path, captured.bytes, 0o400);
    const assetId = await execute('upload', {method: 'POST',
      url: current.uploadUrl!.replace('{?name,label}', `?name=${encodeURIComponent(item.file)}`),
      headers: {'content-type': item.file.endsWith('.tar.gz') ? 'application/gzip' : 'text/plain', 'content-length': String(item.bytes)},
      file: path}, 201, item);
    const status = await lstat(path);
    assert(status.isFile() && !status.isSymbolicLink() && (status.mode & 0o777) === 0o400);
    assert.deepEqual(await readFile(path), captured.bytes, 'Native uploader changed original private payload');
    assert.deepEqual(await readdir(payload), [item.file]);
    current = await observe(); await record(`asset-${index}-after.json`, current); valid(current);
    assert.equal(current.releaseId, releaseId);
    const confirmed = current.observations.find(value => value.file === item.file);
    assert.equal(confirmed!.state, 'present'); assert.equal(confirmed!.assetId, assetId, 'Original uploaded asset identity changed');
  }
  current = await observe(); await record('before-publish.json', current); valid(current);
  assert.equal(current.releaseId, releaseId); assert(current.observations.every(value => value.state === 'present'));
  if (current.state === 'draft') {
    const {generate_release_notes, ...body} = selected.draft;
    const publishedId = await execute('publish', {method: 'PATCH', url: `${api}/releases/${releaseId}`,
      body: {...body, draft: false, make_latest: 'false'}}, 200);
    assert.equal(publishedId, releaseId);
    current = await observe(); await record('after-publish.json', current); valid(current);
  }
  assert.equal(current.state, 'published'); assert.equal(current.releaseId, releaseId);
  await verifyReleaseSet(directory, {expectedSha256});
  const summary = {schemaVersion: 'actql-native-publish-attempt/0.1', manifestSha256: expectedSha256, targetId,
    attemptId, releaseId, operationCount: operationIndex, state: 'immutable-release-and-original-assets-confirmed',
    qualification: 'same-byte protocol/owner-port readback only; not approval, permission separation, attestation verification, public install, final channel or complete release acceptance'};
  await record('summary.json', summary); return {...summary, receiptDirectory: attempt};
}

function promotionChannelSnapshot(report: Awaited<ReturnType<typeof observeReleaseChannels>>) {
  const result = new Map();
  for (const item of report.observations) {
    assert(item.state !== 'unknown', 'Original selected channel value is unknown');
    const key = JSON.stringify([item.targetId, item.name, item.channel]);
    assert(!result.has(key)); result.set(key, item.state === 'absent' ? null : item.version);
  }
  return result;
}

// SAME publisher/receipt Owner, protocol only. The protected executor must
// independently validate actual public acceptance and owner approval of BOTH
// digests, then hold exclusive execution across all reads/commands/readbacks.
// A callback, receipt label or GET is not that authority or registry CAS.
// Runner settlement means its SAME original child is terminal; an unobserved
// live child remains with that executor and must never cause a second send.
// No default runner, credential, CLI command or settings operation is supplied.
export async function promoteNpmReleaseChannels(options: NpmPromotionOptions) {
  const allowed = ['directory', 'expectedSha256', 'reviewDirectory', 'expectedReviewSha256',
    'receiptsDirectory', 'npmVersion', 'runNpm', 'fetchResponse'];
  assert(options && Object.keys(options).every(key => allowed.includes(key)), 'Unexpected promotion execution fields');
  const {directory, expectedSha256, reviewDirectory, expectedReviewSha256, receiptsDirectory,
    npmVersion, runNpm, fetchResponse = fetch} = options;
  assert.equal(typeof runNpm, 'function', 'No protected npm promotion runner supplied');
  const [major, minor] = stableTool(npmVersion);
  assert((major === 11n && minor >= 21n) || (major === 12n && minor >= 2n),
    'Select a verified npm11.21+ or npm12.2+ OIDC dist-tag tool pin');
  assert(atLeast(process.versions.node, '22.14.0'));
  const verify = () => verifyReleasePromotionReview({directory, expectedSha256, reviewDirectory, expectedReviewSha256});
  const checked = await verify(), transitions = checked.plan.transitions;
  assert.equal(checked.plan.schemaVersion,'actql-release-promotion-plan/0.1','This runner accepts only the original npm channel plan');
  const ordered = checked.fixed.manifest.artifacts.flatMap(artifact => transitions.filter(value =>
    value.targetId === artifact.targetId && value.name === artifact.name));
  assert.equal(ordered.length, transitions.length);
  const versionReply = await runNpm(Object.freeze(['--version']), Object.freeze({manifestSha256: expectedSha256,
    promotionReviewSha256: expectedReviewSha256, phase: 'tool-version'}));
  assert(versionReply?.code === 0 && versionReply.signal === null && versionReply.stdout === `${npmVersion}\n` &&
    versionReply.stderr === '', 'Promotion tool differs from the explicit protected pin');
  const bytes = async () => {
    const report = await observeReleaseSet(directory, expectedSha256, {fetchResponse});
    assert(report.observations.every(value => value.state === 'present'), 'Complete original public bytes are unavailable or different');
    return report;
  };
  const channels = () => observeReleaseChannels(directory, expectedSha256, {fetchResponse});
  const initialBytes = await bytes(), initialChannels = await channels(), current = promotionChannelSnapshot(initialChannels);
  for (const move of ordered) {
    const value = current.get(JSON.stringify([move.targetId, move.name, move.channel]));
    assert(value === move.expectedVersion || value === move.toVersion, 'Channel changed outside the original approved transition');
  }
  assert(isAbsolute(receiptsDirectory));
  const root = join(await realpath(dirname(receiptsDirectory)), basename(receiptsDirectory));
  for (const original of [await realpath(directory), await realpath(reviewDirectory)])
    assert(root !== original && !root.startsWith(`${original}${sep}`), 'Promotion receipts must be outside the frozen inputs');
  await privateDirectory(root);
  const releaseRoot = join(root, expectedSha256); await privateDirectory(releaseRoot);
  const reviewRoot = join(releaseRoot, expectedReviewSha256); await privateDirectory(reviewRoot);
  for (const name of await readdir(reviewRoot)) {
    assert(name.startsWith('attempt-') && stageUuid(name.slice(8)), 'Unrecognized original promotion attempt');
    const st = await lstat(join(reviewRoot, name)); assert(st.isDirectory() && !st.isSymbolicLink());
  }
  const attemptId = randomUUID(), attempt = join(reviewRoot, `attempt-${attemptId}`);
  await mkdir(attempt, {mode: 0o700}); await syncDirectory(reviewRoot);
  const record = (name: string, value: unknown) => writePrivateOriginal(join(attempt, name), Buffer.from(`${JSON.stringify(value, null, 2)}\n`));
  await record('public-preflight.json', initialBytes); await record('channels-preflight.json', initialChannels);
  const fence = async (label: string) => {
    await verify(); const publicBytes = await bytes(), channelReport = await channels();
    await record(`${label}-public.json`, publicBytes); await record(`${label}-channels.json`, channelReport);
    assert.deepEqual(promotionChannelSnapshot(channelReport), current, 'Selected channel changed across the original execution fence');
    await verify();
  };
  let operationCount = 0;
  const results = [];
  for (const [index, move] of ordered.entries()) {
    await fence(`${index}-before`);
    const key = JSON.stringify([move.targetId, move.name, move.channel]);
    if (current.get(key) === move.toVersion) {
      results.push({...move, outcome: 'already-identical-observed'}); continue;
    }
    assert.equal(current.get(key), move.expectedVersion);
    const args = Object.freeze(['dist-tag', 'add', `${move.name}@${move.toVersion}`, move.channel,
      '--registry', 'https://registry.npmjs.org/', '--ignore-scripts', '--workspaces=false']);
    await record(`${index}-intent.json`, {schemaVersion: 'actql-npm-promotion-intent/0.1', manifestSha256: expectedSha256,
      promotionReviewSha256: expectedReviewSha256, attemptId, at: new Date().toISOString(), move, args, state: 'outcome-unknown'});
    operationCount++;
    try {
      const response = await runNpm(args, Object.freeze({manifestSha256: expectedSha256,
        promotionReviewSha256: expectedReviewSha256, phase: 'dist-tag', transition: Object.freeze({...move})}));
      const snapshot = response && {code: response.code, signal: response.signal, stdout: response.stdout, stderr: response.stderr};
      assert(snapshot && typeof snapshot.stdout === 'string' && typeof snapshot.stderr === 'string' &&
        Buffer.byteLength(snapshot.stdout) + Buffer.byteLength(snapshot.stderr) <= 1024 * 1024,
      'Original bounded npm terminal response unavailable');
      await record(`${index}-terminal.json`, snapshot);
      assert(snapshot.code === 0 && snapshot.signal === null, 'Original npm promotion command did not confirm completion');
      // Command success is not a current channel or public-byte proof.
      current.set(key, move.toVersion); await fence(`${index}-after`);
      await record(`${index}-confirmed.json`, {move, state: 'exact-original-current-readback'});
      results.push({...move, outcome: 'exact-original-current-readback'});
    } catch (failure) {
      try {await record(`${index}-unknown.json`, {state: 'unknown', reason: 'original-mutation-or-readback-unconfirmed',
        originalIntent: `${index}-intent.json`});}
      catch (cleanup) {
        Object.assign(cleanup as object, {originalAttempt: attempt});
        throw retainOriginalPublisherFailure(cleanup, failure, 'originalPromotionError');
      }
      throw retainOriginalPublisherFailure(Error(`Original channel outcome unknown; preserve ${attempt} and use explicit same-digest owner reobservation`), failure, 'originalPromotionError');
    }
  }
  await fence('final');
  const summary = {schemaVersion: 'actql-npm-promotion-attempt/0.1', manifestSha256: expectedSha256,
    promotionReviewSha256: expectedReviewSha256, attemptId, operationCount, results, state: 'selected-current-channels-observed',
    qualification: 'same-original protocol/readback only; not owner approval, trusted public acceptance, permission isolation, exclusive lease/CAS or complete release acceptance'};
  await record('summary.json', summary); return {...summary, receiptDirectory: attempt};
}

// SAME protected publisher protocol; Native Latest changes only that pointer.
// Conditional initialization never turns 404 into absence: fresh complete
// owner inventory must confine it to unassigned or the SAME immutable target.
// After a send, confirmation ALWAYS requires a positive exact Latest id/tag.
// Independent approval/public acceptance, trusted validator/credentials and
// exclusive cross-repository execution remain the external executor's duties.
export async function promoteNativeReleaseLatest(options: NativePromotionOptions) {
  const allowed=['directory','expectedSha256','reviewDirectory','expectedReviewSha256','receiptsDirectory',
    'fetchOwner','fetchCdn','fetchResponse','runGitHub'];
  assert(options&&Object.keys(options).every(key=>allowed.includes(key)),'Unexpected Native Latest execution fields');
  const {directory,expectedSha256,reviewDirectory,expectedReviewSha256,receiptsDirectory,
    fetchOwner,fetchCdn=fetch,fetchResponse=fetch,runGitHub}=options;
  assert.equal(typeof fetchOwner,'function','No protected complete owner reader supplied');
  assert.equal(typeof runGitHub,'function','No protected Native Latest mutation port supplied');
  const verify=()=>verifyReleasePromotionReview({directory,expectedSha256,reviewDirectory,expectedReviewSha256});
  const checked=await verify();assert.equal(checked.plan.schemaVersion,'actql-native-latest-promotion-plan/0.1');
  assert.equal(checked.plan.transitions.length,1);const move=checked.plan.transitions[0],targetId=move.targetId;
  const cohort=checked.fixed.manifest.cohorts.find(value=>value.targetId===targetId);assert.equal(cohort!.kind,'native-standalone');
  const {verifyNativeStandalone}=await import('./native-standalone-release.mjs');
  const standalone=await verifyNativeStandalone(dirname(join(directory,cohort!.path)));
  requireNativeCohortPackageVersions(JSON.parse(standalone.origin.manifest));
  const observe=()=>observeNativeLatestTarget(directory,expectedSha256,targetId,{fetchOwner,fetchCdn});
  const publicBytes=async()=>{
    const report=await observeReleaseSet(directory,expectedSha256,{fetchResponse});
    assert(report.observations.every(value=>value.state==='present'),'Complete original public fixed-set bytes unavailable');return report;
  };
  const valid=(value: Awaited<ReturnType<typeof observe>>)=>{
    assert.equal(value.state,'observed','Original Native Latest boundary is unknown or conflicting');
    assert.equal(value.candidate!.releaseId,move.releaseId);assert.equal(value.candidate!.tag,move.tag);
    const identical=value.current!.state==='present'&&value.current!.releaseId===move.releaseId&&value.current!.tag===move.tag;
    if(!identical)assert.deepEqual(value.current,move.before,'Native Latest changed outside the original approved transition');
    return identical;
  };
  const initialPublic=await publicBytes(),initial=await observe();valid(initial);
  assert(isAbsolute(receiptsDirectory));const root=join(await realpath(dirname(receiptsDirectory)),basename(receiptsDirectory));
  for(const input of [await realpath(directory),await realpath(reviewDirectory)])
    assert(root!==input&&!root.startsWith(`${input}${sep}`),'Native Latest receipts must be outside frozen inputs');
  await privateDirectory(root);const releaseRoot=join(root,expectedSha256);await privateDirectory(releaseRoot);
  const reviewRoot=join(releaseRoot,expectedReviewSha256);await privateDirectory(reviewRoot);
  const targetRoot=join(reviewRoot,'native-latest');await privateDirectory(targetRoot);
  for(const name of await readdir(targetRoot)){
    assert(name.startsWith('attempt-')&&stageUuid(name.slice(8)),'Unrecognized original Native Latest attempt');
    const st=await lstat(join(targetRoot,name));assert(st.isDirectory()&&!st.isSymbolicLink());
  }
  const attemptId=randomUUID(),attempt=join(targetRoot,`attempt-${attemptId}`);await mkdir(attempt,{mode:0o700});await syncDirectory(targetRoot);
  const record=(name: string,value: unknown)=>writePrivateOriginal(join(attempt,name),Buffer.from(`${JSON.stringify(value,null,2)}\n`));
  await record('public-preflight.json',initialPublic);await record('latest-preflight.json',initial);
  await verify();await record('public-before.json',await publicBytes());const before=await observe();await record('latest-before.json',before);
  const identical=valid(before);let operationCount=0;
  if(!identical){
    const request=Object.freeze({method:'PATCH',url:`https://api.github.com/repos/actql/actql/releases/${move.releaseId}`,
      body:Object.freeze({make_latest:'true'})});
    await record('intent.json',{schemaVersion:'actql-native-latest-intent/0.1',manifestSha256:expectedSha256,
      promotionReviewSha256:expectedReviewSha256,targetId,attemptId,move,request,state:'outcome-unknown'});
    operationCount=1;
    try{
      const reply=await runGitHub(request,Object.freeze({manifestSha256:expectedSha256,promotionReviewSha256:expectedReviewSha256,targetId,kind:'native-latest'}));
      const terminal=reply&&{code:reply.code,signal:reply.signal,status:reply.status,stdout:reply.stdout,stderr:reply.stderr};
      assert(terminal&&typeof terminal.stdout==='string'&&typeof terminal.stderr==='string'&&
        Buffer.byteLength(terminal.stdout)+Buffer.byteLength(terminal.stderr)<=4*1024*1024,'Original Native Latest terminal response unavailable');
      await record('terminal.json',terminal);assert(terminal.code===0&&terminal.signal===null&&terminal.status===200,'Native Latest command did not confirm completion');
      const body=JSON.parse(terminal.stdout);assert(body.id===move.releaseId&&body.tag_name===move.tag&&body.draft===false&&
        body.prerelease===false&&body.immutable===true,'Original Native Latest response identity differs');
    }catch(failure){
      try{await record('unknown.json',{state:'unknown',reason:'original-mutation-unconfirmed',originalIntent:'intent.json'});}catch(cleanup){throw retainOriginalPublisherFailure(cleanup,failure,'originalMutationFailure');}
      throw retainOriginalPublisherFailure(Error(`Original Native Latest outcome unknown; preserve ${attempt} and explicitly reobserve the same digests`),failure,'originalMutationFailure');
    }
  }
  try{
    await record('public-after.json',await publicBytes());const after=await observe();await record('latest-after.json',after);
    valid(after);assert(after.current!.state==='present'&&after.current!.releaseId===move.releaseId&&after.current!.tag===move.tag,
      'Native Latest needs positive exact id/tag readback; conditional initialization is not confirmation');
    await verify();
  }catch(failure){
    try{await record('readback-unknown.json',{state:'unknown',reason:'original-public-or-current-readback-unconfirmed'});}
    catch(cleanup){Object.assign(cleanup as object,{originalAttempt:attempt});throw retainOriginalPublisherFailure(cleanup,failure,'originalLatestError');}
    throw retainOriginalPublisherFailure(Error(`Original Native Latest readback unknown; preserve ${attempt}`),failure,'originalLatestError');
  }
  const summary={schemaVersion:'actql-native-latest-attempt/0.1',manifestSha256:expectedSha256,promotionReviewSha256:expectedReviewSha256,
    targetId,attemptId,operationCount,releaseId:move.releaseId,tag:move.tag,state:'exact-original-latest-observed',
    qualification:'protocol/current-byte readback only; no owner identity, permission separation, accepted install, exclusive lease/CAS or complete release acceptance'};
  await record('summary.json',summary);return {...summary,receiptDirectory:attempt};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [permission, input] = process.argv.slice(2);
  assert(permission === '--publish' && input, 'usage after release GO: publish-package-release.mjs --publish <RC-directory>');
  refuseUnconfiguredPublication();
  const directory = resolve(input);
  const manifest = await verifyPackageRelease(directory);
  const identity = execFileSync('npm', ['whoami', '--registry', manifest.cohort.registry,
    '--fetch-timeout=15000', '--fetch-retries=0'], {encoding: 'utf8', timeout: 20_000}).trim();
  assert(identity, 'Authenticated npm identity required');
  console.log(`Authenticated npm operator: ${identity}`);
  console.log(JSON.stringify(await publishPackageRelease({directory, executePublish({file, registry, access, tag}) {
    execFileSync('npm', ['publish', file, '--ignore-scripts', '--registry', registry, '--access', access, '--tag', tag],
      {stdio: 'inherit', timeout: 180_000});
  }}), null, 2));
}
