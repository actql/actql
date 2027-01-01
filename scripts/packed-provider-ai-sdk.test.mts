import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {createHash} from 'node:crypto';
import {access, lstat, mkdtemp, mkdir, writeFile, readFile, copyFile, cp, rm, glob} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {parse} from 'yaml';
import {CLIENT_PACKAGES, packClientPackages} from './packed-client-packages.mjs';
import {prepareHealthPackages} from './health-monitor-adapters.mjs';
import {runPackedProviderAI, checkPackedProviderObservation, checkPackedCheckpointReplay,
  registeredAuthorityAcceptanceCases, registeredProviderAcceptanceCases} from './test-packed-provider-ai-sdk.mjs';

import {adoptedDirectModelCases, expectedDirectModelResult, isAdoptedDirectModelCase} from './fixtures/direct-model-physical.fixture.mjs';
import {observeEnteredCancellation} from './fixtures/normal-provider-diagnostics.fixture.mjs';

type Observation = Parameters<typeof checkPackedProviderObservation>[0]['observation'];
type ProviderOptions = NonNullable<Parameters<typeof runPackedProviderAI>[1]>;
type ProviderCommand = NonNullable<ProviderOptions['command']>;
type ProviderReport = Awaited<ReturnType<typeof runPackedProviderAI>>;
type FixtureProfile = {usage: string | null; timeout: string | null; missingKey?: true};
type PhaseCall = {case: string; phase: string; profile: FixtureProfile; cwd: string; raw?: string; modulesInode: number; pid: number};
type WorkflowStep = {id?: string; run?: string; uses?: string; if?: string; with?: Record<string, string>; 'continue-on-error'?: boolean};
type WorkflowJob = {steps: WorkflowStep[]; needs: string[]; strategy?: unknown; if?: string; 'timeout-minutes'?: number};
type Workflow = {jobs: Record<string, WorkflowJob>};
type FailureVariant = readonly [pid: number, observation: Observation];

test('entered Model cancellation starts the concurrent wait only after original peer entry', async () => {
  const entered = Promise.withResolvers<void>();
  const observed = Promise.withResolvers();
  const steps: string[] = [];
  const terminal = {status: 'needs_reconciliation'};
  const result = observeEnteredCancellation({
    awaitEntry: () => entered.promise,
    wait() {
      steps.push('wait');
      return observed.promise;
    },
    async cancel() {
      steps.push('cancel');
      observed.resolve(terminal);
    },
    record: stage => steps.push(stage),
  });
  assert.deepEqual(steps, ['entry_pending']);
  entered.resolve();
  assert.equal(await result, terminal);
  assert.deepEqual(steps, ['entry_pending', 'entered', 'wait', 'wait_started', 'cancel', 'wait_returned']);
});

test('missing Model peer entry does not start wait or issue cancellation', async () => {
  const failure = new Error('OriginalEnteredRequestUnavailable');
  const steps: string[] = [];
  await assert.rejects(observeEnteredCancellation({
    awaitEntry: async () => { throw failure; },
    wait: () => assert.fail('Unexpected wait'),
    cancel: () => assert.fail('Unexpected cancel'),
    record: stage => steps.push(stage),
  }), error => error === failure);
  assert.deepEqual(steps, ['entry_pending', 'entry_failed']);
});

test('entered Model cancellation retains the first failure while its other operation settles', async () => {
  const waitFailed = Object.assign(new Error('WaitTimeout'), {code: 'WaitTimeout'});
  const cancelFailed = new Error('CancelObservationFailed');
  const waitOnlySteps: string[] = [];
  await assert.rejects(observeEnteredCancellation({
    awaitEntry: async () => {},
    wait: async () => { throw waitFailed; },
    cancel: async () => {},
    record: stage => waitOnlySteps.push(stage),
  }), error => error === waitFailed);
  assert.deepEqual(waitOnlySteps, ['entry_pending', 'entered', 'wait_started', 'wait_failed']);

  for (const waitFirst of [true, false]) {
    const observed = Promise.withResolvers();
    const steps: string[] = [];
    const result = observeEnteredCancellation({
      awaitEntry: async () => {},
      wait: () => observed.promise,
      async cancel() {
        if (waitFirst) {
          observed.reject(waitFailed);
          await Promise.resolve();
        }
        throw cancelFailed;
      },
      record: stage => steps.push(stage),
    });
    await assert.rejects(result, error => error === (waitFirst ? waitFailed : cancelFailed));
    if (!waitFirst) {
      observed.reject(waitFailed);
      await Promise.resolve();
    }
    assert.deepEqual(steps, ['entry_pending', 'entered', 'wait_started',
      ...(waitFirst ? ['wait_failed', 'cancel_path_failed'] : ['cancel_path_failed', 'wait_failed'])]);
  }
});

function httpFailureObservation(status: number, pid: number, sends: number) {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const evidence = Object.fromEntries(['model_attempt_accounting', 'model_attempt_outcome',
    'model_call_attempt', 'model_capture_bundle', 'model_dispatch_authority', 'model_raw_response', 'model_slot_capture']
    .map((role, index) => [role, {cid: cid(String(index)), holdingCid: cid('a')}]));
  return {pid, httpStatus: status, terminalFailure: status === 429 ? 'rate_limit' : 'provider_error',
    originalRunDefinitionCid: cid('b'), originalModelStarts: sends, completedHttpFailures: sends,
    failureCredentialReads: sends, failureJournal: {
      state: 'SavedFailure', settled: true, settledAt: '2026-10-17T00:00:00.000Z',
      scopeCid: cid('c'), slotCid: cid('d'), attemptCid: cid('e'), providerBindingCid: cid('f'), evidence,
      raw: {cid: evidence.model_raw_response.cid, holdingCid: cid('b'), recordCid: cid('c')},
    }};
}

function enteredObservation(pid: number, starts: number, cancelled = false) {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const originalRunDefinitionCid = cid('1');
  const evidence = {model_attempt_accounting: cid('6'), model_attempt_outcome: cid('7'),
    model_call_attempt: cid('8'), model_dispatch_authority: cid('9')};
  const unknownJournal = {scopeCid: cid('2'), slotCid: cid('3'), attemptCid: cid('4'),
    providerBindingCid: cid('5'), state: 'EnteredUnknown', settled: false, evidence};
  const unknownControl = {revision: 4, cancellation_requested: cancelled, physical_stop: 'confirmed'};
  return {pid, originalRunDefinitionCid, unknownJournal, unknownControl, originalModelStarts: starts,
    interruptionCredentialReads: starts};
}

function savedUsageObservation(_mode: string, starts: number) {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  return {originalRunDefinitionCid: cid('a'), originalModelStarts: starts, registeredEvidence: [{
    providerId: 'models/http', attemptCid: cid('b'), modelTaskCid: cid('c'), slotCid: cid('d'),
    rawHoldingCid: cid('e'), invocationCid: cid('f'), accountingCid: cid('1'), state: 'SavedSuccess',
  }]};
}

async function withFixtureGitHubSource<T>(source: string, action: () => Promise<T>) {
  const original = process.env.GITHUB_SHA;
  process.env.GITHUB_SHA = source;
  try {return await action();}
  finally {
    if (original === undefined) delete process.env.GITHUB_SHA;
    else process.env.GITHUB_SHA = original;
  }
}

// Real Git/tar/inventory acquisition; installs and business processes below are
// explicit command ports, not a Common, normal Host or provider acceptance run.
const warmOriginals = [[0, 1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11]].map(values => {
  const [runDefinitionCid, attemptCid, modelTaskCid, slotCid, rawHoldingCid, invocationCid] =
    values.map(value => 'sha256:' + value.toString(16).repeat(64));
  return {runDefinitionCid, evidence: {attemptCid, modelTaskCid, slotCid, rawHoldingCid, invocationCid,
    providerId: 'models/http', accountingCid: invocationCid, state: 'SavedSuccess'}};
});

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-optional-provider-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const repository = join(root, 'source'), retained = join(root, 'original'), archives = join(root, 'archives');
  for (const dir of [repository, retained, archives]) await mkdir(dir);
  await writeFile(join(repository, 'package.json'), '{"private":true,"type":"module"}');
  for (const name of [...CLIENT_PACKAGES, 'provider-ai-sdk']) {
    const pkg = join(repository, 'packages', name); await mkdir(pkg, {recursive: true});
    const dependencies = name === 'provider-ai-sdk' ? {'eventsource-parser': '^3.0.8'} : {};
    await writeFile(join(pkg, 'package.json'), JSON.stringify({name: '@actql/' + name,
      version: '0.0.0-development', dependencies, private: true, files: ['index.mjs', 'npm-shrinkwrap.json'],
      scripts: {prepack: 'node -e "process.stderr.write(\'original lifecycle\\n\')"'}}));
    await writeFile(join(pkg, 'index.mjs'), 'export const fixture = "' + name + '";\n');
    await writeFile(join(pkg, 'npm-shrinkwrap.json'), JSON.stringify({
      name: '@actql/' + name, lockfileVersion: 3,
      packages: {'': {name: '@actql/' + name, version: '0.0.0-development', dependencies},
        ...(name === 'provider-ai-sdk' ? {'node_modules/eventsource-parser': {version: '3.1.1'}} : {})},
    }));
    const stage = join(archives, name); await mkdir(stage);
    await cp(pkg, join(stage, 'package'), {recursive: true});
    execFileSync('tar', ['-czf', join(archives, 'actql-' + name + '-0.0.0-development.tgz'), '-C', stage, 'package']);
  }
  for (const file of ['normal-openai-installed.fixture.mjs', 'normal-provider-diagnostics.fixture.mjs',
    'model-resource-cut.fixture.mjs', 'external-rest/conformance.mjs', 'direct-model-physical.fixture.mjs',
    'adopted-direct-model.fixture.mjs', 'adopted-direct-model-observation.fixture.mjs',
    'adopted-registered-model-evidence.fixture.mjs', 'adopted-registered-model-project.mjs']) {
    await mkdir(join(repository, 'scripts/fixtures', file, '..'), {recursive: true});
    await copyFile(new URL('./fixtures/' + file, import.meta.url), join(repository, 'scripts/fixtures', file));
  }
  await mkdir(join(repository, 'adapters/host-node/fixtures'), {recursive: true});
  await copyFile(new URL('../adapters/host-node/fixtures/work-observation.fixture.mjs', import.meta.url),
    join(repository, 'adapters/host-node/fixtures/work-observation.fixture.mjs'));
  const git = (args: string[]) => execFileSync('git', args, {cwd: repository, encoding: 'utf8'}).trim();
  git(['init', '-q']); git(['add', '.']);
  git(['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', 'commit', '-qm', 'fixture']);
  const source = {sha: git(['rev-parse', 'HEAD']), dirty: false};
  const pack = (destination: string) => (name: string) => copyFile(join(archives, 'actql-' + name + '-0.0.0-development.tgz'),
    join(destination, 'actql-' + name + '-0.0.0-development.tgz'));
  await packClientPackages({repository, destination: retained, pack: pack(retained)});
  const optional = join(retained, 'optional-provider');
  await packClientPackages({repository, destination: optional, names: ['provider-ai-sdk'], pack: pack(optional)});
  const phases: string[] = [], installs: (readonly string[])[] = [];
  const preparations: {cwd: string; raw?: string}[] = [], phaseCalls: PhaseCall[] = [];
  const command = (async (cmd: string, args: readonly string[], options?: Parameters<ProviderCommand>[2]) => {
    // Exercise the same exclusive output rule as execute(), so reusing one
    // install-node raw filename across preparations is an actual fixture error.
    if (options!.raw) await writeFile(join(options!.raw, options!.name! + '.stdout'), '', {flag: 'wx'});
    if (cmd === 'npm') {
      installs.push(args);
      preparations.push({cwd: options!.cwd!, raw: options!.raw});
      for (const name of [...CLIENT_PACKAGES, 'provider-ai-sdk']) {
        await cp(join(archives, name, 'package'), join(options!.cwd!, 'node_modules/@actql', name), {recursive: true});
      }
      return {stdout: '', pid: 70000};
    }
    const phase = args[1], caseId = basename(dirname(options!.cwd!)); phases.push(phase);
    assert(!Object.hasOwn(options!.env!, 'OPENAI_API_KEY'), 'Fixture must not inherit the operator credential');
    const modules = await lstat(join(options!.cwd!, 'node_modules'));
    assert(modules.isDirectory() && !modules.isSymbolicLink());
    const profilePath = join(options!.cwd!, 'case-profile.fixture.json');
    let profile: FixtureProfile;
    if (phase === 'cold') {
      await access(join(options!.cwd!, '.state'));
      profile = JSON.parse(await readFile(profilePath, 'utf8')) as FixtureProfile;
    } else {
      await assert.rejects(access(join(options!.cwd!, '.state')), {code: 'ENOENT'}); await mkdir(join(options!.cwd!, '.state'));
      profile = {usage: phase === 'project-key' ? 'reported' : phase.startsWith('usage-') ? phase.slice(6) : null,
        timeout: phase.startsWith('timeout-') ? phase.slice(8) : null,
        ...(phase === 'missing-key' ? {missingKey: true} : {})};
      await writeFile(profilePath, JSON.stringify(profile), {flag: 'wx'});
    }
    const pid = 70001 + phaseCalls.length;
    phaseCalls.push({case: caseId, phase, profile, cwd: options!.cwd!, raw: options!.raw, modulesInode: modules.ino, pid});
    const sends = ['cold', 'missing-key'].includes(phase) ? 0 : phase === 'warm' ? 2 : 1;
    return {pid, stdout: JSON.stringify({phase,
      firstCloseReturned: true, aliveScopedFD0: true,
      ...(caseId === 'rate-limit' ? httpFailureObservation(429, pid, sends) : {}),
      ...(caseId === 'warm' ? {warmOriginals} : {}),
      ...(profile.usage === 'reported' ? {maxCalls: 1} : {}),
      ...(profile.usage === null ? {} : savedUsageObservation(profile.usage, sends)),
      calls: sends, registeredSdk: true, projectCredential: true, projectTlsConnects: sends,
      ...(profile.missingKey ? {credentialRefused: true, originalRunDefinitionCid: 'sha256:' + 'a'.repeat(64),
        credentialTerminal: {status: 'failed', code: 'ACTQL_E_CREDENTIAL_UNAVAILABLE',
          physicalStop: 'confirmed', resultAvailable: false}} : {}),
      ...(phase === 'warm' ? {tasks: 2, requests: 2} : phase === 'cold'
        ? {...(profile.missingKey ? {}
          : profile.timeout === null ? {originalSavedFirst: true} : {originalUnknown: true, zeroResend: true})}
        : {tasks: 1, requests: 1, ...(profile.usage === null ? {} : {usageMode: profile.usage})}),
      ...(profile.timeout === null ? {} : {...enteredObservation(pid, sends), timeoutMode: profile.timeout, preserveOriginalState: true}),
      ...(phase === 'timeout-call' ? {continuousWrites: 3, responseClosedBeforeFirstClose: true} : {})})};
  }) as ProviderCommand;
  return {root, repository, retained, optional, source, command, phases, installs, preparations, phaseCalls};
}

test('optional normal pack reuses lifecycle producer without changing required five', async t => {
  const f = await fixture(t);
  const required = await readFile(join(f.retained, 'packed-client-packages.json'));
  // Exercise the actual default npm callback on a tiny authored package only.
  const extra = join(f.root, 'actual-optional');
  await packClientPackages({repository: f.repository, destination: extra, names: ['provider-ai-sdk']});
  const original = JSON.parse(await readFile(join(extra, 'packed-client-packages.json'), 'utf8')) as {tarballs: Record<string, string>; revision: string};
  assert.deepEqual(Object.keys(original.tarballs), ['provider-ai-sdk']);
  assert.equal(original.revision, f.source.sha);
  assert.deepEqual(Object.keys(JSON.parse(required.toString()).tarballs), CLIENT_PACKAGES);
  assert.deepEqual(await readFile(join(f.retained, 'packed-client-packages.json')), required);
});

test('optional usage consumers retain separate fresh installations and warm shares only its cold original', async t => {
  const f = await fixture(t), original = process.env.GITHUB_SHA;
  const result = await withFixtureGitHubSource(f.source.sha,
    () => runPackedProviderAI(join(f.root, 'consumer-case'), f));
  assert.equal(process.env.GITHUB_SHA, original);
  assert.equal(result.complete, true); assert(result.phases.every(row => row.status === 'passed'));
  const [warm, cold] = f.phaseCalls.filter(row => row.case === 'warm');
  const originalLock = JSON.parse(await readFile(join(warm.cwd, 'node_modules/@actql/provider-ai-sdk/npm-shrinkwrap.json'), 'utf8'));
  const consumerLock = JSON.parse(await readFile(join(warm.cwd, 'package-lock.json'), 'utf8'));
  assert.equal(consumerLock.lockfileVersion, originalLock.lockfileVersion);
  const {'': consumerRoot, ...seededDependencies} = consumerLock.packages;
  assert.deepEqual(seededDependencies, {'node_modules/eventsource-parser': {version: '3.1.1'}});
  assert.equal(consumerRoot.dependencies['@actql/provider-ai-sdk'], 'file:../packages/actql-provider-ai-sdk-0.0.0-development.tgz');
  const usage = f.phaseCalls.filter(row => row.phase.startsWith('usage-'));
  assert.equal(warm.cwd, cold.cwd); assert.notEqual(warm.pid, cold.pid);
  assert.equal(warm.modulesInode, cold.modulesInode);
  const [oneCall, savedOneCall] = f.phaseCalls.filter(row => row.case === 'usage-reported');
  assert.equal(oneCall.cwd, savedOneCall.cwd);
  assert.equal(oneCall.modulesInode, savedOneCall.modulesInode);
  assert.notEqual(oneCall.pid, savedOneCall.pid);
  for (const value of usage) {
    assert.notEqual(value.cwd, warm.cwd); assert.notEqual(value.modulesInode, warm.modulesInode);
    const mode = value.phase.slice(6), actual = result.phases.find(row => row.case === value.case && row.phase === value.phase)!.actual!;
    assert.equal(actual.usageMode, mode);
    assert.deepEqual(actual.registeredEvidence, savedUsageObservation(mode, 1).registeredEvidence);
  }
  assert.equal(new Set(usage.map(row => row.cwd)).size, 3);
  assert.equal(new Set(usage.map(row => row.modulesInode)).size, 3);
  assert.equal(new Set(f.preparations.map(row => row.raw)).size, f.preparations.length);
  for (const args of f.installs) {
    assert(args.includes('--ignore-scripts=false')); assert(!args.includes('--offline'));
    assert.equal(args.filter(x => x.endsWith('.tgz')).length, CLIENT_PACKAGES.length + 1);
  }
  assert.equal(result.preparations.length, f.preparations.length);
});

function directObservation(caseId: typeof adoptedDirectModelCases[number], phase: string) {
  const cold = phase === 'cold';
  const lost = caseId.endsWith('-response-loss');
  const partial = caseId === 'direct-partial-raw';
  const unknown = lost || partial;
  const rateLimited = caseId.endsWith('-rate-limit');
  const refusal = rateLimited || caseId.endsWith('-complete-refusal');
  const denied = caseId === 'direct-raw-denied';
  const count = cold || denied ? 0 : 1;
  const resolved = !cold && !denied && !lost ? 1 : 0;
  const originalRunDefinitionCid = 'sha256:' + createHash('sha256').update(caseId).digest('hex');
  const originalAuthorityScopeCid = 'sha256:' + '3'.repeat(64);
  const directResult = {ref: {namespaceId: 'local', authorityScopeCid: originalAuthorityScopeCid,
    runDefinitionCid: originalRunDefinitionCid}, ...expectedDirectModelResult(caseId)};
  const common = {phase, directHttp: true, adoptedProject: true,
    calls: count, peerTcpAccepts: count, peerTlsHandshakes: count,
    peerSocketCloses: count, modelCredentialReads: count, originalModelStarts: count,
    directDnsStarted: resolved, directDnsCompleted: resolved, peerServerName: resolved === 1 ? 'localhost' : null,
    firstCloseReturned: true, aliveScopedFD0: true,
    directDependencyClosure: {packages: 12, sha256: 'b'.repeat(64)},
    originalRunDefinitionCid, originalAuthorityScopeCid};
  if (denied) return {...common, directRaw: undefined, originalTerminalStatus: 'failed', directResultRefusal: 'ResultUnavailable',
    checkedWithoutPhysicalWork: !cold, egressChecks: cold ? 0 : 1, directJournal: {runId: 'sha256:' + '8'.repeat(64),
      checkpointCid: 'sha256:' + '7'.repeat(64), resolutionCid: 'sha256:' + '6'.repeat(64), revision: 8,
      code: 'ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED', physicalStop: 'confirmed', resultAvailable: false}};
  const scopeCid = 'sha256:' + '6'.repeat(64), slotCid = 'sha256:' + '7'.repeat(64);
  const attemptCid = 'sha256:' + (lost ? '8' : partial ? 'a' : '9').repeat(64);
  const storeAuthorityCid = 'sha256:' + 'b'.repeat(64);
  const holdingCid = 'sha256:' + createHash('sha256').update(JSON.stringify({
    attempt: 1, attempt_cid: attemptCid, phase: 'entered', role: 'model_raw_response',
    run_definition_cid: originalRunDefinitionCid, scope_cid: scopeCid, slot_cid: slotCid,
    store_authority_cid: storeAuthorityCid, version: 'actql-model-scoped-private-holding/0.1',
  })).digest('hex');
  return {...common,
    originalTerminalStatus: unknown ? 'needs_reconciliation' : 'succeeded',
    ...(unknown ? {directResultRefusal: 'ResultUnavailable',
      ...(!cold ? {directPeerClosedBeforeFirstClose: true} : {})} : {directResult}),
    ...(lost ? {directRawAbsent: true} : {}),
    directJournal: {runId: 'sha256:' + '8'.repeat(64), scopeCid, slotCid, attemptCid,
      state: unknown ? 'EnteredUnknown' : refusal ? 'SavedFailure' : 'SavedSuccess'},
    ...(!lost ? {directRaw: {holdingCid, storeAuthorityCid,
      ...(partial ? {} : {linkCid: 'sha256:' + '4'.repeat(64)}),
      objectCids: ['sha256:' + 'd'.repeat(64), ...(partial ? [] : ['sha256:' + 'e'.repeat(64)])],
    }} : {}),
    ...(refusal ? {usageCaptures: 0} : {}),
    ...(cold ? {egressChecks: 0, ...(unknown ? {originalUnknown: true, zeroResend: true} : {originalSavedFirst: true})}
      : {checkedWithoutPhysicalWork: true,
        ...(unknown || refusal ? {} : {usageEvidenceCid: 'sha256:' + '4'.repeat(64)})})};
}

test('direct HTTPS reuses the standard Client tarballs and pairs each cold process with its own original', async t => {
  const f = await fixture(t);
  await rm(f.optional, {recursive: true});
  const cases = adoptedDirectModelCases;
  const installed: string[] = [], child: {caseId: string; phase: string; pid: number; cwd: string}[] = [];
  let replacedScope: string | undefined, replacedAttempt: string | undefined;
  let replacedDependencyClosure: string | undefined, replacedRaw: string | undefined;
  const command = (async (cmd: string, args: readonly string[], options?: Parameters<ProviderCommand>[2]) => {
    if (cmd === 'npm') {
      assert(args.includes('--offline') && args.includes('--ignore-scripts=false'));
      assert.equal(args.filter(x => x.endsWith('.tgz')).length, CLIENT_PACKAGES.length);
      assert(!args.some(x => x.includes('provider-ai-sdk')));
      installed.push(options!.cwd!);
      for (const tar of args.filter(x => x.endsWith('.tgz'))) {
        const packageName = basename(tar).slice('actql-'.length, -'-0.0.0-development.tgz'.length);
        const destination = join(options!.cwd!, 'node_modules/@actql', packageName);
        await mkdir(destination, {recursive: true});
        execFileSync('tar', ['-xzf', tar, '--strip-components', '1', '-C', destination]);
      }
      return {stdout: '', pid: 70000};
    }
    assert.equal(cmd, process.execPath);
    assert.equal(args[0], 'fixture.mjs');
    const phase = args[1], caseId = basename(dirname(options!.cwd!)), pid = 70001 + child.length;
    assert(isAdoptedDirectModelCase(caseId));
    const observation = directObservation(caseId, phase);
    assert.deepEqual(args.slice(2),
      [join(f.repository, 'scripts/fixtures/adopted-direct-model-project.mjs'), f.source.sha, caseId]);
    if (phase === 'cold' && caseId === replacedScope) observation.originalAuthorityScopeCid = 'sha256:' + '5'.repeat(64);
    const changeAttempt = phase === 'cold' && caseId === replacedAttempt;
    if (changeAttempt) assert('attemptCid' in observation.directJournal);
    if (phase === 'cold' && caseId === replacedDependencyClosure) observation.directDependencyClosure.sha256 = 'c'.repeat(64);
    if (phase === 'cold' && caseId === replacedRaw) observation.directRaw!.linkCid = 'sha256:' + 'f'.repeat(64);
    child.push({caseId, phase, pid, cwd: options!.cwd!});
    const observed = changeAttempt ? {
      ...observation,
      directJournal: {...observation.directJournal, attemptCid: 'sha256:' + 'a'.repeat(64)},
    } : observation;
    return {pid, stdout: JSON.stringify(observed)};
  }) as ProviderCommand;
  const execute = (root: string, selected: readonly string[] = cases) => withFixtureGitHubSource(f.source.sha, () =>
    runPackedProviderAI(join(f.root, root), {...f, cases: selected, command}));
  const result = await execute('direct');
  assert.equal(result.complete, true);
  assert.equal(new Set(installed).size, cases.length);
  for (const id of cases) {
    const [warm, cold] = child.filter(row => row.caseId === id);
    assert.equal(warm.phase, id); assert.equal(cold.phase, 'cold');
    assert.equal(warm.cwd, cold.cwd); assert.notEqual(warm.pid, cold.pid);
  }
  replacedScope = 'direct-response-loss';
  await assert.rejects(execute('replaced-scope', [replacedScope]));
  const refused = JSON.parse(await readFile(join(f.root, 'replaced-scope/summary.json'), 'utf8')) as ProviderReport;
  assert.equal(refused.complete, false);
  assert.equal(refused.phases.find(row => row.case === replacedScope && row.phase === 'cold')!.status, 'failed');
  replacedScope = undefined;
  replacedAttempt = 'direct-response-loss';
  await assert.rejects(execute('replaced-attempt', [replacedAttempt]));
  const substituted = JSON.parse(await readFile(join(f.root, 'replaced-attempt/summary.json'), 'utf8')) as ProviderReport;
  assert.equal(substituted.complete, false);
  assert.equal(substituted.phases.find(row => row.case === replacedAttempt && row.phase === 'cold')!.status, 'failed');
  replacedAttempt = undefined;
  replacedDependencyClosure = 'direct-project';
  await assert.rejects(execute('replaced-dependency-closure', [replacedDependencyClosure]));
  const changed = JSON.parse(await readFile(join(f.root, 'replaced-dependency-closure/summary.json'), 'utf8')) as ProviderReport;
  assert.equal(changed.complete, false);
  assert.equal(changed.phases.find(row => row.case === replacedDependencyClosure && row.phase === 'cold')!.status, 'failed');
  replacedDependencyClosure = undefined;
  replacedRaw = 'direct-partial-raw';
  await assert.rejects(execute('replaced-raw', [replacedRaw]));
  const foreign = JSON.parse(await readFile(join(f.root, 'replaced-raw/summary.json'), 'utf8')) as ProviderReport;
  assert.equal(foreign.complete, false);
  assert.equal(foreign.phases.find(row => row.case === replacedRaw && row.phase === 'cold')!.status, 'failed');
});

test('direct HTTPS evidence refuses missing Raw or retirement, cold credentials and the wrong terminal state', () => {
  for (const [caseId, phase, change] of [
    ['direct-raw-denied', 'direct-raw-denied', {originalModelStarts: 1}],
    ['direct-raw-denied', 'cold', {calls: 1}],
    ['direct-raw-denied', 'cold', {directJournal: directObservation('direct-project', 'cold').directJournal}],
    ['direct-project', 'direct-project', {adoptedProject: false}],
    ['direct-complete-refusal', 'cold', {usageCaptures: 1}],
    ['direct-jev', 'cold', {directResult: (directObservation('direct-project', 'cold') as {directResult: object}).directResult}],
    ['direct-anthropic', 'direct-anthropic', {directRaw: directObservation('direct-gemini', 'direct-gemini').directRaw}],
    ['direct-gemini', 'cold', {directRaw: directObservation('direct-anthropic', 'cold').directRaw}],
    ['direct-response-loss', 'direct-response-loss', {adoptedProject: false}],
    ['direct-partial-raw', 'cold', {adoptedProject: false}],
    ['direct-project', 'direct-project', {usageEvidenceCid: null}],
    ['direct-project', 'direct-project', {peerSocketCloses: 0}],
    ['direct-project', 'direct-project', {checkedWithoutPhysicalWork: false}],
    ['direct-project', 'direct-project', {directDependencyClosure: undefined}],
    ['direct-project', 'direct-project', {directRaw: undefined}],
    ['direct-project', 'direct-project', {directDnsCompleted: 0}],
    ['direct-project', 'direct-project', {peerServerName: null}],
    ['direct-project', 'cold', {modelCredentialReads: 1}],
    ['direct-project', 'cold', {directDnsStarted: 1}],
    ['direct-project', 'cold', {directResult: undefined}],
    ['direct-project', 'cold', {directResult: {...(directObservation('direct-project', 'cold') as {directResult: object}).directResult,
      rows: [{id: 'original-text', outcome: 'ok', value: {answer: 'true'}}]}}],
    ['direct-project', 'cold', {directResult: {...(directObservation('direct-project', 'cold') as {directResult: object}).directResult,
      columns: (directObservation('direct-project', 'cold') as {directResult: {columns: object[]}}).directResult.columns.toReversed()}}],
    ['direct-response-loss', 'cold', {directResult: (directObservation('direct-project', 'cold') as {directResult: object}).directResult}],
    ['direct-response-loss', 'direct-response-loss', {directDnsStarted: 1}],
    ['direct-response-loss', 'cold', {calls: 1}],
    ['direct-response-loss', 'cold', {originalTerminalStatus: 'succeeded'}],
    ['direct-response-loss', 'cold', {originalSavedFirst: true}],
    ['direct-response-loss', 'cold', {firstCloseReturned: false}],
    ['direct-response-loss', 'cold', {directJournal: undefined}],
    ['direct-response-loss', 'cold', {directJournal: directObservation('direct-project', 'cold').directJournal}],
    ['direct-response-loss', 'cold', {directRaw: directObservation('direct-partial-raw', 'cold').directRaw}],
    ['direct-response-loss', 'cold', {directResultRefusal: undefined}],
    ['direct-response-loss', 'cold', {directRawAbsent: undefined}],
    ['direct-partial-raw', 'direct-partial-raw', {directPeerClosedBeforeFirstClose: undefined}],
    ['direct-partial-raw', 'cold', {directRaw: directObservation('direct-project', 'cold').directRaw}],
    ['direct-partial-raw', 'cold', {directRaw: undefined}],
  ] satisfies readonly (readonly [typeof adoptedDirectModelCases[number], string, Observation])[]) {
    const observation = directObservation(caseId, phase);
    const selected = {caseId, phase, originalPid: 1, pid: 2};
    checkPackedProviderObservation({...selected, observation});
    assert.throws(() => checkPackedProviderObservation({...selected, observation: {...observation, ...change}}));
  }
});

test('optional timeout originals retain independent installations and same-profile cold Unknown without resend', async t => {
  const f = await fixture(t), result = await withFixtureGitHubSource(f.source.sha,
    () => runPackedProviderAI(join(f.root, 'timeouts'), f));
  const required = [['warm', ['warm', 'cold']], ['missing-key', ['missing-key', 'cold']], ['project-key', ['project-key', 'cold']],
    ['rate-limit', ['rate-limit', 'cold']],
    ['usage-reported', ['usage-reported', 'cold']],
    ['usage-zero', ['usage-zero']], ['usage-absent', ['usage-absent']],
    ['timeout-headers', ['timeout-headers', 'cold']], ['timeout-body', ['timeout-body', 'cold']],
    ['timeout-call', ['timeout-call', 'cold']]] as const;
  assert.deepEqual(result.phases.map(row => `${row.case}/${row.phase}`).sort(),
    required.flatMap(([id, phases]) => phases.map(phase => `${id}/${phase}`)).sort());
  assert.equal(result.complete, true);assert(result.phases.every(row => row.status === 'passed'));
  assert.deepEqual(result.preparations.map(row => row.case).sort(), required.map(([id]) => id).sort());
  assert.equal(new Set(f.preparations.map(row => row.cwd)).size, required.length);
  assert.equal(new Set(f.preparations.map(row => row.raw)).size, required.length);
  const modules = new Set();
  for (const prepared of result.preparations) {
    assert.equal(prepared.manifest.sourceSha, f.source.sha);
    assert.deepEqual(prepared.manifest.packages.map(row => row.name).sort(),
      [...CLIENT_PACKAGES, 'provider-ai-sdk'].map(name => '@actql/' + name).sort());
    for (const pkg of prepared.manifest.packages) {
      assert.match(pkg.sha256, /^[a-f0-9]{64}$/u);assert.match(pkg.integrity, /^sha512-/u);
    }
    modules.add((await lstat(join(prepared.consumer, 'node_modules'))).ino);
  }
  assert.equal(modules.size, required.length);
  for (const mode of ['headers', 'body', 'call']) {
    const id = 'timeout-' + mode, calls = f.phaseCalls.filter(row => row.case === id);
    assert.deepEqual(calls.map(row => row.phase), [id, 'cold']);
    assert.equal(calls[0].cwd, calls[1].cwd);assert.equal(calls[0].raw, calls[1].raw);
    assert.equal(calls[0].modulesInode, calls[1].modulesInode);assert.notEqual(calls[0].pid, calls[1].pid);
    assert.deepEqual(calls[0].profile, {usage: null, timeout: mode});assert.deepEqual(calls[1].profile, calls[0].profile);
    const cold = result.phases.find(row => row.case === id && row.phase === 'cold');
    assert.equal(cold!.actual!.timeoutMode, mode);assert.equal(cold!.actual!.preserveOriginalState, true);
    assert.equal(cold!.actual!.originalUnknown, true);assert.equal(cold!.actual!.zeroResend, true);
    assert.equal(cold!.actual!.calls, 0);
    assert.equal(cold!.actual!.originalSavedFirst, undefined);
    if (mode === 'call') {
      const original = result.phases.find(row => row.case === id && row.phase === id);
      assert.equal(original!.actual!.continuousWrites, 3);
      assert.equal(original!.actual!.responseClosedBeforeFirstClose, true);
    }
  }
});

test('whole-call timeout observation requires continuous body writes and peer close before public close', () => {
  const originalPid = 70001, pid = 70002;
  const observation = {...enteredObservation(originalPid, 1), phase:'timeout-call', calls:1, tasks:1, requests:1,
    registeredSdk:true, projectCredential:true, projectTlsConnects:1,
    firstCloseReturned:true, aliveScopedFD0:true, timeoutMode:'call', preserveOriginalState:true,
    continuousWrites:3, responseClosedBeforeFirstClose:true};
  checkPackedProviderObservation({caseId:'timeout-call', phase:'timeout-call', pid:originalPid,
    observation});
  for (const change of [
    ...[undefined, 0, 1, 128, 1.5, '3'].map(continuousWrites => ({continuousWrites})),
    {responseClosedBeforeFirstClose:false}, {responseClosedBeforeFirstClose:undefined},
  ]) assert.throws(() => checkPackedProviderObservation({caseId:'timeout-call', phase:'timeout-call',
    pid:originalPid, observation:{...observation, ...change}}));
  const cold = {...enteredObservation(pid, 0), phase:'cold', calls:0, firstCloseReturned:true, aliveScopedFD0:true,
    registeredSdk:true, projectCredential:true, projectTlsConnects:0,
    timeoutMode:'call', preserveOriginalState:true, originalUnknown:true, zeroResend:true};
  checkPackedProviderObservation({caseId:'timeout-call', phase:'cold', pid, originalPid, observation:cold});
  for (const change of [{originalUnknown:false}, {zeroResend:false}, {timeoutMode:'body'},
    {calls:1}, {projectTlsConnects:1}, {registeredSdk:false}, {originalSavedFirst:true}]) {
    assert.throws(() => checkPackedProviderObservation({caseId:'timeout-call', phase:'cold', pid,
      originalPid, observation:{...cold, ...change}}));
  }
});

test('optional timeout cold completion refuses mismatched Unknown, resend, profile, process and close evidence', async t => {
  const originalPid = 70001, pid = 70002;
  const observation = (mode: string) => ({...enteredObservation(pid, 0), phase: 'cold', calls: 0, firstCloseReturned: true,
    aliveScopedFD0: true, registeredSdk: true, projectCredential: true, projectTlsConnects: 0,
    timeoutMode: mode, preserveOriginalState: true, originalUnknown: true, zeroResend: true});
  for (const mode of ['headers', 'body', 'call'])
    checkPackedProviderObservation({caseId: 'timeout-' + mode, phase: 'cold', pid, originalPid, observation: observation(mode)});
  // Reuse the actual imported DATA guard for independent invalid fields rather
  // than repacking/reinstalling every unchanged case for each assertion.
  for (const [mode, change, samePid] of [
    ['headers', {originalUnknown: false}], ['body', {zeroResend: false}],
    ['headers', {calls: 1}], ['headers', {timeoutMode: 'body'}],
    ['body', {preserveOriginalState: false}], ['headers', {firstCloseReturned: false}],
    ['body', {aliveScopedFD0: false}], ['headers', {}, true],
  ] satisfies readonly (readonly [string, Observation, boolean?])[]) {
    assert.throws(() => checkPackedProviderObservation({caseId: 'timeout-' + mode, phase: 'cold',
      pid: samePid ? originalPid : pid, originalPid, observation: {...observation(mode), ...change}}));
  }
  const f = await fixture(t), root = join(f.root, 'invalid'), id = 'timeout-body';
  await assert.rejects(withFixtureGitHubSource(f.source.sha, () => runPackedProviderAI(root, {...f, command: async (cmd, args, options) => {
    const result = await f.command(cmd, args, options);
    return args[1] === 'cold' && basename(dirname(options!.cwd!)) === id
      ? {...result, stdout: JSON.stringify({...JSON.parse(result.stdout), zeroResend: false})} : result;
  }})));
  const report = JSON.parse(await readFile(join(root, 'summary.json'), 'utf8')) as ProviderReport;
  assert.equal(report.complete, false);
  assert.equal(report.phases.find(row => row.case === id && row.phase === 'cold')!.status, 'failed');
  assert(report.phases.filter(row => row.case !== id).every(row => row.status === 'passed'));
});

test('failed timeout original retains primary and cannot start a replacement cold case', async t => {
  const f = await fixture(t), root = join(f.root, 'failed'), primary = new Error('OriginalTimeoutFixtureFailed');
  await assert.rejects(withFixtureGitHubSource(f.source.sha, () => runPackedProviderAI(root, {...f, command: async (cmd, args, options) => {
    if (cmd !== 'npm' && args[1] === 'timeout-headers') throw primary;
    return f.command(cmd, args, options);
  }})), actual => actual === primary);
  const report = JSON.parse(await readFile(join(root, 'summary.json'), 'utf8')) as ProviderReport;
  assert.equal(report.complete, false);
  assert.equal(report.phases.find(row => row.case === 'timeout-headers' && row.phase === 'timeout-headers')!.status, 'failed');
  assert.equal(report.phases.find(row => row.case === 'timeout-headers' && row.phase === 'cold')!.status, 'unexecuted');
  assert(!f.phaseCalls.some(row => row.case === 'timeout-headers' && row.phase === 'cold'));
  assert(report.phases.filter(row => row.case !== 'timeout-headers').every(row => row.status === 'passed'));
});

test('optional timeout completion rechecks every independent installed package inventory', async t => {
  const f = await fixture(t), root = join(f.root, 'changed');
  const packages = [...CLIENT_PACKAGES, 'provider-ai-sdk'], changed = new Set(), consumers = new Set();
  await assert.rejects(withFixtureGitHubSource(f.source.sha, () => runPackedProviderAI(root, {...f, command: async (cmd, args, options) => {
    const result = await f.command(cmd, args, options);
    if (args[1] === 'cold' || ['usage-zero', 'usage-absent'].includes(args[1])) {
      const index = f.preparations.findIndex(prepared => prepared.cwd === options!.cwd!);
      assert(index >= 0); assert(!consumers.has(options!.cwd!)); consumers.add(options!.cwd!);
      const name = packages[index % packages.length]; changed.add(name);
      await writeFile(join(options!.cwd!, 'node_modules/@actql', name, 'index.mjs'), 'changed original package\n');
    }
    return result;
  }})), /OptionalProviderSoftwareChanged/u);
  assert.deepEqual([...changed].sort(), packages.sort(), 'Exercise every original package type across the independent installations');
  assert.deepEqual([...consumers].sort(), f.preparations.map(value => value.cwd).sort());
  const report = JSON.parse(await readFile(join(root, 'summary.json'), 'utf8')) as ProviderReport;
  assert.equal(report.complete, false);assert(report.phases.every(row => row.status === 'passed'));
  assert.equal(report.cleanup!.length, f.preparations.length);
});

test('required-five consumers remain offline and never discover optional siblings', async t => {
  const f = await fixture(t), root = join(f.root, 'required-only'); await mkdir(root);
  await writeFile(join(f.optional, 'packed-client-packages.json'), 'invalid optional input');
  const prepared = await prepareHealthPackages({...f, root, normalLifecycle: true});
  assert.deepEqual(prepared.manifest.packages.map(row => row.name), CLIENT_PACKAGES.map(name => '@actql/' + name));
  assert(f.installs[0].includes('--offline'));
  assert.equal(f.installs[0].filter(x => x.endsWith('.tgz')).length, CLIENT_PACKAGES.length);
});

test('optional source, selection and changed archive refuse before any install', async t => {
  for (const mode of ['source', 'extra', 'bytes']) {
    const f = await fixture(t), file = join(f.optional, 'packed-client-packages.json');
    const manifest = JSON.parse(await readFile(file, 'utf8')) as {revision: string; tarballs: Record<string, string>};
    if (mode === 'source') manifest.revision = 'f'.repeat(40);
    if (mode === 'extra') manifest.tarballs.sdk = 'a'.repeat(64);
    await writeFile(file, JSON.stringify(manifest));
    if (mode === 'bytes') await writeFile(join(f.optional, 'actql-provider-ai-sdk-0.0.0-development.tgz'), 'changed');
    const root = join(f.root, 'refusal'); await mkdir(root);
    await assert.rejects(prepareHealthPackages({...f, root, optionalProvider: f.optional, normalLifecycle: true}));
    assert.deepEqual(f.installs, []);
  }
});

test('optional consumer refuses a foreign hosted SHA before output or installation and restores the caller environment', async t => {
  const f = await fixture(t), original = process.env.GITHUB_SHA, destination = join(f.root, 'foreign-source');
  const foreign = (f.source.sha[0] === '0' ? '1' : '0') + f.source.sha.slice(1);
  await withFixtureGitHubSource(foreign, () => assert.rejects(runPackedProviderAI(destination, f),
    (error): boolean => (error as assert.AssertionError).code === 'ERR_ASSERTION' &&
      (error as assert.AssertionError).actual === f.source.sha && (error as assert.AssertionError).expected === foreign));
  assert.equal(process.env.GITHUB_SHA, original);
  assert.deepEqual(f.installs, []); assert.deepEqual(f.phases, []);
  await assert.rejects(access(destination), {code: 'ENOENT'});
});

test('the ordinary warm consumer binds two separate Runs to the same saved attempts at cold read', () => {
  const saved = {phase: 'cold', firstCloseReturned: true, aliveScopedFD0: true,
    registeredSdk: true, projectCredential: true, projectTlsConnects: 0, calls: 0,
    originalSavedFirst: true, warmOriginals};
  const observe = (observation: Observation, pid = 12) =>
    checkPackedProviderObservation({caseId: 'warm', phase: 'cold', originalPid: 11, pid, observation});
  observe(saved);
  assert.throws(() => observe(saved, 11), {code: 'ERR_ASSERTION'});
  for (const warmOriginals of [saved.warmOriginals.slice(0, 1),
    [saved.warmOriginals[0], saved.warmOriginals[0]]]) {
    assert.throws(() => observe({...saved, warmOriginals}), {code: 'ERR_ASSERTION'});
  }
  assert.throws(() => observe({...saved, calls: 1}), {code: 'ERR_ASSERTION'});
});

test('warm failure preserves primary and cannot start a cold replacement port', async t => {
  const f = await fixture(t), primary = new Error('OriginalWarmFailure');
  const original = process.env.GITHUB_SHA;
  await assert.rejects(withFixtureGitHubSource(f.source.sha, () => runPackedProviderAI(join(f.root, 'failed'), {...f,
    command: async (cmd, args, options) => {
      if (cmd !== 'npm' && args[1] === 'warm') {f.phases.push(args[1]); throw primary;}
      return f.command(cmd, args, options);
    }})), actual => actual === primary);
  assert.equal(process.env.GITHUB_SHA, original);
  assert(!f.phaseCalls.some(row => row.case === 'warm' && row.phase === 'cold'));
  const report = JSON.parse(await readFile(join(f.root, 'failed/summary.json'), 'utf8')) as ProviderReport;
  assert.equal(report.complete, false);
  assert.equal(report.phases.find(row => row.case === 'warm' && row.phase === 'warm')!.status, 'failed');
  assert.equal(report.phases.find(row => row.case === 'warm' && row.phase === 'cold')!.status, 'unexecuted');
  assert(report.phases.filter(row => row.phase.startsWith('usage-')).every(row => row.status === 'passed'));
});

test('optional usage completion refuses mismatched evidence and retained close or FD failures', async t => {
  for (const change of [{registeredEvidence: []}, {calls: 0}, {usageMode: 'reported'}, {aliveScopedFD0: false}]) {
    const f = await fixture(t);
    const root = join(f.root, 'invalid');
    await assert.rejects(withFixtureGitHubSource(f.source.sha, () => runPackedProviderAI(root, {...f, command: async (cmd, args, options) => {
      const result = await f.command(cmd, args, options);
      return args[1] === 'usage-zero' ? {...result, stdout: JSON.stringify({...JSON.parse(result.stdout), ...change})} : result;
    }})));
    const report = JSON.parse(await readFile(join(root, 'summary.json'), 'utf8')) as ProviderReport;
    assert.equal(report.complete, false);
    assert.equal(report.phases.find(row => row.case === 'usage-zero' && row.phase === 'usage-zero')!.status, 'failed');
    assert.equal(report.phases.find(row => row.case === 'usage-absent' && row.phase === 'usage-absent')!.status, 'passed');
  }
});

test('Project acceptance requires the original environment credential path and no TLS on reopen', () => {
  const original = {phase: 'project-key', firstCloseReturned: true, aliveScopedFD0: true, projectCredential: true,
    calls: 1, projectTlsConnects: 1, maxCalls: 1, tasks: 1, requests: 1, usageMode: 'reported',
    registeredSdk: true, ...savedUsageObservation('reported', 1)};
  const saved = {phase: 'cold', firstCloseReturned: true, aliveScopedFD0: true, projectCredential: true,
    calls: 0, projectTlsConnects: 0, maxCalls: 1, originalSavedFirst: true, registeredSdk: true,
    ...savedUsageObservation('reported', 0)};
  checkPackedProviderObservation({caseId: 'project-key', phase: 'project-key', pid: 1, observation: original});
  checkPackedProviderObservation({caseId: 'project-key', phase: 'cold', pid: 2, originalPid: 1, observation: saved});
  for (const [observation, pid, originalPid] of [
    [{...original, projectCredential: false}, 1, undefined],
    [{...original, projectTlsConnects: 0}, 1, undefined],
    [{...original, registeredEvidence: [{...savedUsageObservation('zero', 1).registeredEvidence[0], accountingCid: 'unbound'}]}, 1, undefined],
    [{...saved, originalModelStarts: 1}, 2, 1],
    [{...saved, projectTlsConnects: 1}, 2, 1],
  ] satisfies readonly (readonly [Observation & {phase: string}, number, number?])[]) {
    assert.throws(() => checkPackedProviderObservation({
      caseId: 'project-key', phase: observation.phase, pid, originalPid, observation,
    }));
  }
});

test('a registered Responses Task over its Host ceiling must refuse before any Model work', () => {
  const phase = 'registered-openai-responses-over-limit';
  const refusedWork = {modelStarts: 0, credentialReads: 0, tlsAttempts: 0, peerConnections: 0, calls: 0,
    modelScopes: 0, modelAttempts: 0, usageCaptures: 0};
  const deniedSubmission = {kind: 'preparation_failed', submissionRef: {nonce: 'responses-over-limit'},
    intentCid: 'sha256:' + 'd'.repeat(64), problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'}};
  const observation = {phase, refusedWork, deniedSubmission, firstCloseReturned: true, aliveScopedFD0: true,
    registeredSdk: true, projectCredential: true, maxCalls: 1, calls: 1, tasks: 1, requests: 1,
    projectTlsConnects: 1, usageMode: 'reported', ...savedUsageObservation('reported', 1)};
  const verify = (value: Observation) => checkPackedProviderObservation({caseId: phase, phase, pid: 70001, observation: value});
  verify(observation);
  for (const key of Object.keys(refusedWork)) {
    assert.throws(() => verify({...observation, refusedWork: {...refusedWork, [key]: 1}}));
  }
  for (const change of [{kind: 'unknown'}, {problem: {code: 'ClientProgramRejected'}}, {admission: {}}]) {
    assert.throws(() => verify({...observation, deniedSubmission: {...deniedSubmission, ...change}}));
  }
  const cold = {...observation, phase: 'cold', calls: 0, projectTlsConnects: 0, originalSavedFirst: true,
    ...savedUsageObservation('reported', 0)};
  const reopen = (value: Observation, pid = 70002) => checkPackedProviderObservation({
    caseId: phase, phase: 'cold', pid, originalPid: 70001, observation: value});
  reopen(cold);
  assert.throws(() => reopen(cold, 70001));
  assert.throws(() => reopen({...cold, calls: 1}));
});

test('registered terminal failures require original Saved in a distinct zero-egress process', () => {
  const shared = {firstCloseReturned: true, aliveScopedFD0: true, registeredSdk: true,
    projectCredential: true, maxCalls: 1, originalRunDefinitionCid: 'sha256:' + 'd'.repeat(64)};
  for (const [caseId, terminalFailure] of [
    ['registered-length', 'truncated'], ['registered-refusal', 'refusal'],
    ['registered-malformed-complete', 'schema_invalid'], ['registered-type-invalid', 'schema_invalid'],
    ['registered-openai-filter', 'safety_rejected'], ['registered-google-recitation', 'safety_rejected'],
    ['registered-google-blocklist', 'safety_rejected'],
  ]) {
    const point = 'sha256:' + 'a'.repeat(64);
    const registeredEvidence = [{providerId: 'models/http', state: 'SavedFailure', outcomeCid: point, attemptCid: point, slotCid: point,
      modelTaskCid: point, objects: [{cid: point, byteCount: 128}]}];
    const warm = {...shared, terminalFailure, registeredEvidence, phase: caseId, tasks: 1, requests: 1,
      calls: 1, projectTlsConnects: 1, originalModelStarts: 1};
    const cold = {...shared, terminalFailure, registeredEvidence, phase: 'cold', calls: 0, projectTlsConnects: 0,
      originalModelStarts: 0, originalSavedFirst: true};
    checkPackedProviderObservation({caseId, phase: caseId, pid: 1, observation: warm});
    checkPackedProviderObservation({caseId, phase: 'cold', pid: 2, originalPid: 1, observation: cold});
    for (const [pid, observation] of [[1, cold], [2, {...cold, originalSavedFirst: false}],
      [2, {...cold, originalModelStarts: 1}],
      [2, {...cold, terminalFailure: 'unexpected_outcome'}],
      [2, {...cold, registeredEvidence: [{...registeredEvidence[0], state: 'unexpected_outcome'}]}],
      [2, {...cold, registeredEvidence: []}]] satisfies readonly FailureVariant[]) {
      assert.throws(() => checkPackedProviderObservation({caseId, phase: 'cold', pid, originalPid: 1, observation}));
    }
  }
});

test('external duplicate fetch refuses before transport and keeps the same failed Run cold', () => {
  const caseId = 'registered-external-double';
  const cid = 'sha256:' + 'd'.repeat(64);
  const shared = {firstCloseReturned: true, aliveScopedFD0: true, registeredSdk: true, calls: 0,
    projectTlsConnects: 0, externalTcp: 0, externalCredentialReads: 0, originalModelStarts: 0,
    usageCaptures: 0, usageAuthorizations: 0, externalTerminal: 'failed', externalResultIssue: 'ResultUnavailable',
    externalAdapterCid: cid, externalLockCid: cid, originalRunDefinitionCid: cid, registeredEvidence: []};
  const warm = {...shared, phase: caseId, interceptedFetches: 2, additionalIssue: 'SdkAdditionalRequestRefused'};
  const cold = {...shared, phase: 'cold', interceptedFetches: 0, originalFailureObserved: true};
  checkPackedProviderObservation({caseId, phase: caseId, pid: 1, observation: warm});
  checkPackedProviderObservation({caseId, phase: 'cold', pid: 2, originalPid: 1, observation: cold});
  for (const observation of [{...warm, interceptedFetches: 1}, {...warm, externalTcp: 1},
    {...warm, externalCredentialReads: 1}, {...warm, registeredEvidence: [{}]},
    {...warm, externalResultIssue: 'ResultAccessDenied'}, {...warm, externalResultIssue: 'ProviderError'}]) {
    assert.throws(() => checkPackedProviderObservation({caseId, phase: caseId, pid: 1, observation}));
  }
  for (const [pid, observation] of [[1, cold], [2, {...cold, originalFailureObserved: false}],
    [2, {...cold, calls: 1}], [2, {...cold, usageCaptures: 1}]] satisfies readonly FailureVariant[]) {
    assert.throws(() => checkPackedProviderObservation({caseId, phase: 'cold', pid, originalPid: 1, observation}));
  }
});

test('required Node Model consumers share one producer and retain the original authority cases', async () => {
  assert.deepEqual(registeredProviderAcceptanceCases, [
    'registered-project', 'registered-anthropic', 'registered-google', 'registered-mixed',
    'registered-mistral', 'registered-openai-responses',
    'registered-length', 'registered-refusal', 'registered-malformed-complete', 'registered-type-invalid',
    'registered-too-late', 'registered-invalid',
    'registered-credential-reference', 'registered-credential-header', 'registered-foreign-model', 'registered-missing-routes',
  ]);
  assert.deepEqual(registeredAuthorityAcceptanceCases, [
    'registered-capabilities', 'registered-openai-responses-over-limit', 'registered-checkpoint', 'registered-checkpoint-https',
    'registered-checkpoint-raw-denied', 'registered-checkpoint-changed-route-revoked-https',
    'registered-checkpoint-changed-route-https',
    'registered-checkpoint-changed-route', 'registered-checkpoint-missing-binding',
    'registered-checkpoint-provider-unavailable', 'registered-checkpoint-stale-lease',
    'registered-checkpoint-link-ack-lost', 'registered-checkpoint-invalidation-ack-lost',
    'registered-checkpoint-reported-response-recovery',
    'registered-response-loss', 'registered-entered-cancel', 'registered-http-401', 'registered-http-503',
  ]);
  const ci = parse(await readFile(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as Workflow;
  const producer = ci.jobs['client-packages'];
  const optional = producer.steps.filter(step => step.run?.includes("names: ['provider-ai-sdk']"));
  const upload = producer.steps.find(step => step.id === 'packages');
  const model = ci.jobs['client-model-packed'];
  const setup = model.steps.find(step => step.uses?.startsWith('actions/setup-node@'));
  const input = model.steps.find(step => step.id === 'client-inputs');
  const cases = model.steps.filter(step => step.run?.includes('node scripts/test-packed-provider-ai-sdk.mjs '));
  for (const step of cases) {
    assert.equal(step.if, "${{ !cancelled() && steps.client-inputs.outcome == 'success' }}");
    assert.equal(step['continue-on-error'], undefined);
  }
  const diagnostics = model.steps.find(step => step.uses?.startsWith('actions/upload-artifact@'));
  const guard = ci.jobs.lint.steps.filter(step => step.run?.includes('scripts/packed-provider-ai-sdk.test.mjs'));
  const direct = ci.jobs['client-direct-model'];
  const downloader = direct.steps.filter(step => step.uses === './.github/actions/download-client-packages');
  const directStep = direct.steps.find(step => step.run?.includes('--direct-only'));
  assert(directStep);
  const receipt = direct.steps.find(step => step.uses?.startsWith('actions/upload-artifact@'));
  assert(typeof receipt?.with?.path === "string");

  for (const original of ['/summary.json', '/raw/*/*', '/consumer/terminal-0.json',
    '/direct-project/consumer/accounting-reference.json']) {
    assert(receipt.with.path.includes(original));
  }
});

test('registered Checkpoint faults distinguish the committed claim, Entry and prior stop', () => {
  const cid = 'sha256:' + '1'.repeat(64);
  const checkpointIdentity = {checkpointId: 'checkpoint-a', checkpointCid: cid, runId: 'run-a', runDefinitionCid: cid};
  for (const [suffix, fault] of [['stale-lease', 'expiry'], ['link-ack-lost', 'claim'], ['invalidation-ack-lost', 'entry']]) {
    const caseId = 'registered-checkpoint-' + suffix;
    const entry = fault === 'entry';
    const state = {sameRun: true, revision: 7, dispatchReserved: true, physicalStartClaimed: true,
      signedResolution: true, resuming: true, publishedStatus: 'running', publishedRevision: 6,
      publishedStop: 'confirmed', scopePresent: true, ordinalPresent: entry, attemptMatches: entry,
      settlementPresent: false, enteredEvidenceMatches: null};
    const boundary = {pendingRevision: 6, claimRevision: 7, generation: 1, expiredAtClaimDeadline: fault === 'expiry',
      lostAck: fault === 'expiry' ? undefined : fault, state};
    const observation = {caseId, phase: 'approve', pid: 42, reference: {runDefinitionCid: cid, authorityScopeCid: cid},
      taskCid: cid, checkpointIdentity, approval: checkpointIdentity, invalidSignatureReason: 'ResolutionAuthenticationFailed',
      firstClose: entry ? 'ClientCleanupPending' : 'closed', scopedStateFd0: entry ? undefined : true,
      attempts: [], credentialReads: 0, tlsAttempts: 0, peerConnections: 0, posts: 0, legacyDatabaseOpens: 0,
      enteredBeforeSend: false, usageCounts: {authorize: 0, capture: 0, record: 0}, boundary};
    const check = (change: Observation) => checkPackedProviderObservation({caseId, phase: 'approve',
      pid: 42, originalPid: 41, observation: {...observation, ...change}});
    check({});
    for (const change of [{boundary: undefined}, {credentialReads: 1}, {tlsAttempts: 1}, {posts: 1},
      {boundary: {...boundary, lostAck: entry ? 'claim' : 'entry'}},
      {boundary: {...boundary, expiredAtClaimDeadline: fault !== 'expiry'}},
      ...[{publishedRevision: 7}, {signedResolution: false}, {ordinalPresent: !entry}, {attemptMatches: !entry},
        {settlementPresent: true}].map(delta => ({boundary: {...boundary, state: {...state, ...delta}}}))]) {
      assert.throws(() => check(change), {code: 'ERR_ASSERTION'});
    }
  }
});

for (const caseId of ['registered-checkpoint', 'registered-checkpoint-https'])
test(`${caseId} acceptance binds one approval send and requires a fresh process to read Saved`, () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const reference = {runDefinitionCid: cid('1'), authorityScopeCid: cid('4')};
  const settlement = {slotCid: cid('2'), attemptCid: cid('3')};
  const taskCid = cid('5');
  const checkpointIdentity = {checkpointId: 'checkpoint-a', checkpointCid: cid('6'),
    runId: 'run-a', runDefinitionCid: reference.runDefinitionCid};
  const registeredEvidence = [{providerId: 'models/http', modelTaskCid: taskCid, ...settlement,
    rawHoldingCid: cid('7'), invocationCid: cid('8'), accountingCid: cid('a'), state: 'SavedSuccess',
    objects: [{cid: cid('8'), byteCount: 100}, {cid: cid('9'), byteCount: 50}]}];
  const approved = {caseId, phase: 'approve', pid: 42, reference, settlement, taskCid, registeredEvidence,
    usageCounts: {authorize: 0, capture: 0, record: 0},
    checkpointIdentity, approval: checkpointIdentity, firstClose: 'closed', scopedStateFd0: true,
    invalidSignatureReason: 'ResolutionAuthenticationFailed',
    tlsAttempts: 1, peerConnections: 1, posts: 1, credentialReads: 1, enteredBeforeSend: true, legacyDatabaseOpens: 0,
    attempts: [{attempt_cid: settlement.attemptCid, state: 'SavedSuccess'}],
    typedResult: [{id: 'original-text', outcome: 'ok', value: {answer: true}}]};
  const check = (phase: string, pid: number, observation: Observation) =>
    checkPackedProviderObservation({caseId, phase, pid, originalPid: 41, observation});
  check('approve', 42, approved);
  assert.throws(() => check('approve', 42, {...approved, enteredBeforeSend: false}), {code: 'ERR_ASSERTION'});
  assert.throws(() => check('approve', 42, {...approved, invalidSignatureReason: undefined}), {code: 'ERR_ASSERTION'});
  const saved = {...approved, phase: 'cold', pid: 43, approval: undefined, enteredBeforeSend: false,
    invalidSignatureReason: undefined, reviewRetired: true,
    tlsAttempts: 0, peerConnections: 0, posts: 0, credentialReads: 0};
  check('cold', 43, saved);
  for (const wrong of [{posts: 1}, {credentialReads: 1}, {enteredBeforeSend: true}, {legacyDatabaseOpens: 1}, {firstClose: 'ClientCleanupPending'},
    {settlement: {...settlement, attemptCid: cid('4')}}, {typedResult: []}, {reviewRetired: false},
    {registeredEvidence: [{...registeredEvidence[0], rawHoldingCid: 'unbound'}]},
    {registeredEvidence: [{...registeredEvidence[0], slotCid: cid('9')}]},
    {registeredEvidence: [{...registeredEvidence[0], objects: []}]},
    {registeredEvidence: [{...registeredEvidence[0], objects: [{cid: cid('2'), byteCount: 16385},
      registeredEvidence[0].objects[1]]}]}]) {
    assert.throws(() => check('cold', 43, {...saved, ...wrong}), {code: 'ERR_ASSERTION'});
  }
  assert.throws(() => check('cold', 41, {...saved, pid: 41}), {code: 'ERR_ASSERTION'});
});

test('registered interruptions distinguish response loss from accepted cancellation and require the original cold Unknown', () => {
  for (const [caseId, interruption] of [['registered-response-loss', 'response-loss'],
    ['registered-entered-cancel', 'entered-cancel']]) {
    const cancelled = interruption === 'entered-cancel';
    const {originalRunDefinitionCid, unknownJournal, unknownControl} = enteredObservation(15, 1, cancelled);
    const {evidence} = unknownJournal;
    const cancellation = cancelled ? {kind: 'accepted', revision: 3,
      cancelRef: {runDefinitionCid: originalRunDefinitionCid, expectedRevision: 2}} : undefined;
    const warm = {phase: caseId, pid: 15, interruption, originalRunDefinitionCid, unknownJournal, unknownControl, cancellation,
      firstCloseReturned: true, aliveScopedFD0: true, registeredSdk: true, projectCredential: true,
      calls: 1, projectTlsConnects: 1, originalModelStarts: 1, interruptionCredentialReads: 1,
      tasks: 1, requests: 1, responseClosedBeforeFirstClose: true};
    checkPackedProviderObservation({caseId, phase: caseId, pid: 15, observation: warm});
    const cold = {...warm, phase: 'cold', pid: 16, calls: 0, projectTlsConnects: 0, originalModelStarts: 0,
      interruptionCredentialReads: 0, originalUnknown: true, zeroResend: true,
      responseClosedBeforeFirstClose: undefined};
    const checkCold = (observation: Observation) => checkPackedProviderObservation({caseId, phase: 'cold', pid: 16,
      originalPid: 15, observation});
    checkCold(cold);
    for (const altered of [{projectTlsConnects: 1}, {interruptionCredentialReads: 1}, {originalSavedFirst: true},
      {registeredEvidence: [{}]}, {unknownJournal: {...unknownJournal, settled: true}},
      {unknownJournal: {...unknownJournal, evidence: undefined}},
      {unknownJournal: {...unknownJournal, evidence: {...evidence, model_call_attempt: 'missing'}}},
      {unknownControl: {...unknownControl, physical_stop: 'unconfirmed'}},
      {unknownControl: {...unknownControl, cancellation_requested: !cancelled}}]) {
      assert.throws(() => checkCold({...cold, ...altered}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('registered startup refusals leave the adopted Journal and the rejected path untouched', () => {
  for (const [phase, rejected] of [['registered-invalid', 'InvalidInstalledModelSdkInstallation'],
    ['registered-too-late', 'InitialControlSdkImageUnavailable']]) {
    const observation = {phase, rejected, startupRefused: true, registrations: 0, calls: 0,
      peerTcpAccepts: 0, peerTlsHandshakes: 0, adoptedStateIntact: true, rejectedStateAbsent: true, aliveScopedFD0: true,
      ...(phase === 'registered-invalid' ? {defaultOpened: true, firstCloseReturned: true} : {})};
    const check = (value: Observation) => checkPackedProviderObservation({caseId: phase, phase, pid: 21, observation: value});
    check(observation);
    for (const wrong of [{registrations: 1}, {rejected: 'UnrelatedRefusal'}, {adoptedStateIntact: false},
      {rejectedStateAbsent: false}, {aliveScopedFD0: false}, {peerTcpAccepts: 1}, {peerTlsHandshakes: 1}]) {
      assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('adopted registered credential mismatches refuse before any credential or Model entry', () => {
  for (const phase of ['registered-credential-reference', 'registered-credential-header']) {
    const observation = {phase, rejected: 'RegisteredSdkCredentialMismatch', credentialReads: 0,
      tlsAttempts: 0, peerConnections: 0, calls: 0, modelStarts: 0, modelScopes: 0, modelAttempts: 0,
      aliveScopedFD0: true, usageCaptures: 0};
    const check = (value: Observation) => checkPackedProviderObservation({caseId: phase, phase, pid: 21, observation: value});
    check(observation);
    for (const unexpected of [{credentialReads: 1}, {tlsAttempts: 1}, {modelAttempts: 1}, {aliveScopedFD0: false}]) {
      assert.throws(() => check({...observation, ...unexpected}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('registered binding startup refuses before credentials, original entry or transport and retires state', () => {
  const evidence = {pid: 21, credentialReads: 0, tlsAttempts: 0, peerConnections: 0, calls: 0,
    modelStarts: 0, modelScopes: 0, modelAttempts: 0, aliveScopedFD0: true, usageCaptures: 0,
    usageAuthorizations: 0};
  for (const phase of ['registered-foreign-model', 'registered-missing-routes']) {
    const observation = {...evidence, phase, rejected: 'InvalidInstalledModelSdkInstallation', registrationCalls: 0};
    const check = (value: Observation) => checkPackedProviderObservation({caseId: phase, phase, pid: 21, observation: value});
    check(observation);
    for (const wrong of [{pid: 22}, {registrationCalls: 1}, {credentialReads: 1}, {modelAttempts: 1},
      {peerConnections: 1}, {calls: 1}, {aliveScopedFD0: false}, {rejected: 'UnrelatedRefusal'}]) {
      assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('a registered checkpoint without its original rejects approval and can exit by cancellation or expiry', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const caseId = 'registered-checkpoint-missing-binding';
  const reference = {runDefinitionCid: cid('1'), authorityScopeCid: cid('2')};
  const missingBindingEvidence = {originalSha256: cid('3'), admittedSha256: cid('4')};
  const shared = {caseId, pid: 22, firstClose: 'closed', scopedStateFd0: true, reference, taskCid: cid('5'),
    enteredBeforeSend: false, tlsAttempts: 0, peerConnections: 0, posts: 0, credentialReads: 0, attempts: [], legacyDatabaseOpens: 0,
    usageCounts: {authorize: 0, capture: 0, record: 0}, missingBindingEvidence};
  for (const [phase, trigger, terminalCause] of [['approve', 'cancel', 'InvalidResolution'],
    ['expire', 'expire', undefined]] as const) {
    const missingOriginalExit = {trigger, status: 'cancelled', checkpointListed: false};
    const observation = {...shared, phase, terminalCause, missingOriginalExit,
      invalidSignatureReason: phase === 'approve' ? 'ResolutionAuthenticationFailed' : undefined};
    const check = (value: Observation) => checkPackedProviderObservation({caseId, phase, pid: 22, originalPid: 21, observation: value});
    check(observation);
    for (const wrong of [{missingBindingEvidence: undefined}, {enteredBeforeSend: true},
      {missingBindingEvidence: {...missingBindingEvidence, admittedSha256: missingBindingEvidence.originalSha256}},
      {terminalCause: 'ClientModelProviderSelectionChanged'}, {invalidSignatureReason: 'InvalidResolution'},
      {posts: 1}, {credentialReads: 1}, {attempts: [{state: 'EnteredUnknown'}]}, {approval: {runDefinitionCid: reference.runDefinitionCid}},
      {missingOriginalExit: {...missingOriginalExit, checkpointListed: true}},
      {missingOriginalExit: {...missingOriginalExit, trigger: phase === 'approve' ? 'expire' : 'cancel'}}]) {
      assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('missing binding keeps cancellation and the intact signature and expiry control distinct', () => {
  const control = (name: string) => ({
    reference: {runDefinitionCid: name},
    checkpointIdentity: {runDefinitionCid: name, checkpointId: name, checkpointCid: name, runId: name},
  });
  const original = control('original'), expiry = control('expiry');
  const first = {caseId: 'registered-checkpoint-missing-binding', ...original, expiryControl: expiry};
  const approval = {...original, invalidSignatureTarget: expiry.checkpointIdentity,
    invalidSignatureReason: 'ResolutionAuthenticationFailed'};
  checkPackedCheckpointReplay(first, 'approve', approval);
  checkPackedCheckpointReplay(first, 'expire', expiry);
  for (const change of [{invalidSignatureTarget: original.checkpointIdentity},
    {invalidSignatureReason: 'InvalidResolution'}, expiry]) {
    assert.throws(() => checkPackedCheckpointReplay(first, 'approve', {...approval, ...change}), {code: 'ERR_ASSERTION'});
  }
  for (const change of [{reference: original.reference}, {checkpointIdentity: original.checkpointIdentity},
    {checkpointIdentity: {...expiry.checkpointIdentity, checkpointCid: 'other'}}]) {
    assert.throws(() => checkPackedCheckpointReplay(first, 'expire', {...expiry, ...change}), {code: 'ERR_ASSERTION'});
  }
});

test('approval commits with an intact original before an unavailable registered route fails the Run', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const caseId = 'registered-checkpoint-provider-unavailable';
  const reference = {runDefinitionCid: cid('1'), authorityScopeCid: cid('2')};
  const checkpointIdentity = {checkpointId: 'c', checkpointCid: cid('5'), runId: 'run', runDefinitionCid: reference.runDefinitionCid};
  const observation = {caseId, phase: 'approve', pid: 22, firstClose: 'closed', scopedStateFd0: true, reference,
    taskCid: cid('3'), terminalCause: 'ACTQL_E_RESUME_REVALIDATION_FAILED', originalInputFingerprint: cid('4'),
    invalidSignatureReason: 'ResolutionAuthenticationFailed', checkpointIdentity, registeredEvidence: [], resolvedModel: 'replacement-chat',
    activeSelector: 'replacement-selector', unavailableProviderTerminal: 'failed', approval: checkpointIdentity,
    journal: {runId: 'run', revision: 5, status: 'failed', physicalStop: 'confirmed', resultAvailable: false},
    enteredBeforeSend: false, tlsAttempts: 0, peerConnections: 0, posts: 0, credentialReads: 0, attempts: [],
    legacyDatabaseOpens: 0, usageCounts: {authorize: 0, capture: 0, record: 0}};
  const check = (value: Observation) => checkPackedProviderObservation({
    caseId, phase: 'approve', pid: 22, originalPid: 21, observation: value,
  });
  check(observation);
  const changed = {...observation, caseId: 'registered-checkpoint-changed-route', activeSelector: 'fixture-selector',
    unavailableProviderTerminal: undefined};
  const checkChanged = (value: Observation) => checkPackedProviderObservation({
    caseId: changed.caseId, phase: 'approve', pid: 22, originalPid: 21, observation: value,
  });
  checkChanged(changed);
  const https = {...changed, caseId: 'registered-checkpoint-changed-route-https', intentConflict: 'intent'};
  const checkHttps = (value: Observation) => checkPackedProviderObservation({
    caseId: https.caseId, phase: 'approve', pid: 22, originalPid: 21, observation: value,
  });
  checkHttps(https);
  const revoked = {...https, caseId: 'registered-checkpoint-changed-route-revoked-https', readRevokedInfer: true};
  const checkRevoked = (value: Observation) => checkPackedProviderObservation({
    caseId: revoked.caseId, phase: 'approve', pid: 22, originalPid: 21, observation: value,
  });
  checkRevoked(revoked);
  assert.throws(() => checkRevoked({...revoked, readRevokedInfer: false}), {code: 'ERR_ASSERTION'});
  const cold = {...https, phase: 'cold', reviewRetired: true, pid: 23, approval: undefined, invalidSignatureReason: undefined, intentConflict: undefined};
  const checkCold = (value: Observation) => checkPackedProviderObservation({
    caseId: https.caseId, phase: 'cold', pid: 23, originalPid: 21, observation: value,
  });
  checkCold(cold);
  for (const wrong of [{reviewRetired: undefined}, {journal: undefined}, {credentialReads: 1}, {posts: 1}, {settlement: {}}, {resolvedModel: 'fixture-chat'}]) {
    assert.throws(() => checkCold({...cold, ...wrong}), {code: 'ERR_ASSERTION'});
  }
  for (const wrong of [{intentConflict: undefined}, {journal: {...https.journal, physicalStop: 'unknown'}}, {approval: undefined}, {posts: 1}, {attempts: 1}]) {
    assert.throws(() => checkHttps({...https, ...wrong}), {code: 'ERR_ASSERTION'});
  }
  for (const wrong of [{resolvedModel: 'fixture-chat'}, {registeredEvidence: [{}]}, {activeSelector: 'replacement-selector'},
    {checkpointIdentity: {...checkpointIdentity, runId: 'other'}}, {posts: 1}, {credentialReads: 1}]) {
    assert.throws(() => checkChanged({...changed, ...wrong}), {code: 'ERR_ASSERTION'});
  }
  for (const wrong of [{approval: undefined}, {originalInputFingerprint: undefined}, {activeSelector: 'fixture-selector'},
    {terminalCause: 'InvalidResolution'}, {unavailableProviderTerminal: 'resuming'}, {posts: 1}, {credentialReads: 1}]) {
    assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
  }
});

test('unsupported registered model has one saved refusal and no second admission', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const caseId = 'registered-capabilities';
  const deniedSubmission = {kind: 'preparation_failed', intentCid: cid('4'), submissionRef: {nonce: 'installed-1'},
    problem: {code: 'InstalledModelStructuredModelUnsupported'}};
  const common = {firstCloseReturned: true, aliveScopedFD0: true, registeredSdk: true, projectCredential: true,
    capabilityRoutes: ['fixture-chat', 'fixture-unsupported'], originalRunDefinitionCid: cid('1'),
    capabilityJournal: {supported: {providerBindingCid: cid('2'), savedAttempts: 1, attemptCid: cid('3')}},
    registeredEvidence: [{attemptCid: cid('3'), state: 'SavedSuccess', accountingCid: cid('4')}], deniedCredentialReads: 0, deniedSubmission};
  for (const phase of [caseId, 'cold']) {
    const count = phase === caseId ? 1 : 0;
    const registeredCapabilityCheck = {
      verdict: 'verified',
      runnable: phase === caseId ? {verdict: 'yes', reasons: []}
        : {verdict: 'no', reasons: [{code: 'implementation_limit'}]},
      addedRuns: 0, physicalStarts: 0, credentialReads: 0, tlsConnects: 0, calls: 0, registrations: 0,
    };
    const unsupportedCapabilityCheck = phase === caseId ? {...registeredCapabilityCheck,
      runnable: {verdict: 'no', reasons: [{code: 'implementation_limit'}]}} : undefined;
    const check = (change: Observation) => checkPackedProviderObservation({caseId, phase, pid: phase === caseId ? 21 : 22,
      originalPid: 21, observation: {...common, phase, calls: count, projectTlsConnects: count, originalModelStarts: count,
        capabilityCredentialReads: count, tasks: 2, requests: 1, originalSavedFirst: true, registeredCapabilityCheck,
        unsupportedCapabilityCheck, ...change}});
    check({});
    assert.throws(() => check({registeredCapabilityCheck: undefined}), {code: 'ERR_ASSERTION'});
    for (const counter of ['addedRuns', 'physicalStarts', 'credentialReads', 'tlsConnects', 'calls', 'registrations']) {
      assert.throws(() => check({registeredCapabilityCheck: {...registeredCapabilityCheck, [counter]: 1}}),
        {code: 'ERR_ASSERTION'});
      if (unsupportedCapabilityCheck) {
        assert.throws(() => check({unsupportedCapabilityCheck: {...unsupportedCapabilityCheck, [counter]: 1}}),
          {code: 'ERR_ASSERTION'});
      }
    }
    if (unsupportedCapabilityCheck) {
      assert.throws(() => check({unsupportedCapabilityCheck: undefined}), {code: 'ERR_ASSERTION'});
      assert.throws(() => check({unsupportedCapabilityCheck: registeredCapabilityCheck}), {code: 'ERR_ASSERTION'});
    }
    assert.throws(() => check({registeredCapabilityCheck: {...registeredCapabilityCheck,
      runnable: {...registeredCapabilityCheck.runnable, verdict: phase === caseId ? 'no' : 'yes'}}}),
    {code: 'ERR_ASSERTION'});
    for (const change of [{calls: count + 1}, {deniedCredentialReads: 1}, {originalModelStarts: count + 1},
      {deniedSubmission: {...deniedSubmission, admission: {}}}, {deniedSubmission: {...deniedSubmission, kind: 'preparing'}},
      {deniedSubmission: {...deniedSubmission, problem: {code: 'InvalidProvider'}}}]) {
      assert.throws(() => check(change), {code: 'ERR_ASSERTION'});
    }
  }
  const phase = 'changed-route';
  const supported = {...common.capabilityJournal.supported, entrySha256: cid('5'), settlementSha256: cid('6')};
  const changed = (change: Observation) => checkPackedProviderObservation({caseId, phase, pid: 23, originalPid: 21,
    observation: {...common, phase, calls: 0, projectTlsConnects: 0, originalModelStarts: 0, capabilityCredentialReads: 0,
      capabilityJournal: {supported}, historicalSavedAfterChange: true, replayedSubmissionRef: {nonce: 'installed-0'},
      changedIssue: 'SubmissionPreparationFailed', changedReason: deniedSubmission.problem.code, ...change}});
  changed({});
  for (const wrong of [{calls: 1}, {projectTlsConnects: 1}, {capabilityCredentialReads: 1}, {originalModelStarts: 1},
    {replayedSubmissionRef: deniedSubmission.submissionRef}, {historicalSavedAfterChange: false},
    {changedIssue: 'SubmissionConflict'}, {changedReason: 'model_provider_selection'},
    {capabilityJournal: {supported: {...supported, entrySha256: 'missing'}}}]) {
    assert.throws(() => changed(wrong), {code: 'ERR_ASSERTION'});
  }
});

test('published original without a retained input replays the same intent and rejects a different one', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const observation = {phase: 'retained-unbound', firstCloseReturned: true, aliveScopedFD0: true,
    projectCredential: true, registeredSdk: true, capabilityRoutes: ['fixture-chat', 'fixture-unsupported'],
    originalRunDefinitionCid: cid('1'), capabilityJournal: {supported: {
      providerBindingCid: cid('2'), savedAttempts: 1, attemptCid: cid('3'), entrySha256: cid('4'), settlementSha256: cid('5'),
    }}, calls: 0, projectTlsConnects: 0, originalModelStarts: 0, capabilityCredentialReads: 0,
    deniedCredentialReads: 0, historicalSavedAfterChange: true, replayedSubmissionRef: {id: 'first'}, changedIssue: 'SubmissionConflict',
    changedReason: 'intent',
    missingBindingEvidence: {originalSha256: cid('6'), admittedSha256: cid('7')}};
  const check = (value: Observation, pid = 22) => checkPackedProviderObservation({caseId: 'registered-capabilities',
    phase: 'retained-unbound', pid, originalPid: 21, observation: value});
  check(observation);
  for (const wrong of [{historicalSavedAfterChange: false}, {replayedSubmissionRef: undefined}, {changedIssue: 'SubmissionRefused'}, {changedReason: 'model_provider_selection'},
    {calls: 1}, {originalModelStarts: 1}, {capabilityCredentialReads: 1}, {missingBindingEvidence: undefined},
    {capabilityJournal: {supported: {...observation.capabilityJournal.supported, settlementSha256: 'missing'}}}]) {
    assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
  }
  assert.throws(() => check(observation, 21), {code: 'ERR_ASSERTION'});
});

test('registered HTTP failures preserve the selected status and settled original in a separate Saved process', () => {
  for (const [caseId, status] of [['registered-http-401', 401], ['rate-limit', 429], ['registered-http-503', 503]] as const) {
    const common = {firstCloseReturned: true, aliveScopedFD0: true, registeredSdk: true, projectCredential: true};
    const warm = {...common, ...httpFailureObservation(status, 21, 1),
      phase: caseId, calls: 1, projectTlsConnects: 1, tasks: 1, requests: 1};
    checkPackedProviderObservation({caseId, phase: caseId, pid: 21, observation: warm});
    const cold = {...common, ...httpFailureObservation(status, 22, 0),
      phase: 'cold', calls: 0, projectTlsConnects: 0, originalSavedFirst: true};
    const checkCold = (observation: Observation) => checkPackedProviderObservation({
      caseId, phase: 'cold', pid: 22, originalPid: 21, observation,
    });
    checkCold(cold);
    for (const altered of [{failureCredentialReads: 1}, {httpStatus: 400}, {originalUnknown: true},
      {failureJournal: {...cold.failureJournal, settled: false}},
      {failureJournal: {...cold.failureJournal, settledAt: undefined}},
      {failureJournal: {...cold.failureJournal, raw: {...cold.failureJournal.raw, recordCid: 'foreign'}}},
      {failureJournal: {...cold.failureJournal, raw: {...cold.failureJournal.raw, cid: 'foreign'}}},
      {failureJournal: {...cold.failureJournal, evidence: {}}}]) {
      assert.throws(() => checkCold({...cold, ...altered}), {code: 'ERR_ASSERTION'});
    }
  }
});

test('adopted registered providers require the saved original accounting and a separate cold process', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  for (const caseId of ['registered-project', 'registered-anthropic', 'registered-google', 'registered-mixed',
    'registered-mistral', 'registered-openai-responses', 'registered-external']) {
    const mixed = caseId === 'registered-mixed', count = mixed ? 2 : 1;
    const providers = ['models/http', 'models/messages'];
    const evidence = Array.from({length: count}, (_, index) =>
      ({attemptCid: cid(String(index + 1)), modelTaskCid: cid(String(index + 6)), providerId: providers[index],
        rawHoldingCid: cid('3'), invocationCid: cid('4'), accountingCid: cid('5'), state: 'SavedSuccess'}));
    const shared = {registeredSdk: true, projectCredential: true, registeredEvidence: evidence,
      firstCloseReturned: true, aliveScopedFD0: true, originalRunDefinitionCid: cid('5'),
      ...(mixed ? {mixedProviders: providers} : {maxCalls: 1, usageMode: 'reported'})};
    const fresh = {...shared, phase: caseId, calls: count, tasks: count, requests: count, projectTlsConnects: count,
      originalModelStarts: count, ...(mixed ? {dispatchedProviders: providers} : {})};
    const cold = {...shared, phase: 'cold', calls: 0, projectTlsConnects: 0, originalModelStarts: 0,
      originalSavedFirst: true, ...(mixed ? {dispatchedProviders: []} : {})};
    checkPackedProviderObservation({caseId, phase: caseId, pid: 11, observation: fresh});
    const observeCold = (observation: typeof cold, pid = 12) =>
      checkPackedProviderObservation({caseId, phase: 'cold', originalPid: 11, pid, observation});
    observeCold(cold);
    assert.throws(() => observeCold(cold, 11));
    assert.throws(() => observeCold({...cold, registeredEvidence: evidence.map(held =>
      ({...held, providerId: mixed ? 'models/http' : 'models/messages'}))}));
    assert.throws(() => observeCold({...cold, calls: 1}));
    assert.throws(() => observeCold({...cold, registeredEvidence: []}));
    assert.throws(() => observeCold({...cold, registeredEvidence: evidence.map(held => ({...held, accountingCid: 'unbound'}))}));
  }
});

test('raw capture Deny requires a stopped failed Run without Entry on approval and cold read', () => {
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const caseId = 'registered-checkpoint-raw-denied';
  const reference = {runDefinitionCid: cid('1'), authorityScopeCid: cid('2')};
  const checkpointIdentity = {checkpointId: 'c', checkpointCid: cid('5'), runId: 'run', runDefinitionCid: reference.runDefinitionCid};
  const journal = {runId: 'run', revision: 8, status: 'failed', physicalStop: 'confirmed', resultAvailable: false};
  for (const phase of ['approve', 'cold'] as const) {
    const observation = {caseId, phase, pid: 22, firstClose: 'closed', scopedStateFd0: true, reference,
      taskCid: cid('3'), terminalCause: 'ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED', checkpointIdentity, registeredEvidence: [],
      ...(phase === 'approve' ? {invalidSignatureReason: 'ResolutionAuthenticationFailed', approval: checkpointIdentity} : {}),
      enteredBeforeSend: false, tlsAttempts: 0, peerConnections: 0, posts: 0, credentialReads: 0, attempts: [],
      legacyDatabaseOpens: 0, usageCounts: {authorize: 0, capture: 0, record: 0}, journal};
    const check = (value: Observation) => checkPackedProviderObservation({caseId, phase, pid: 22, originalPid: 21, observation: value});
    check(observation);
    for (const wrong of [{terminalCause: 'MoonBitHostFailure'}, {registeredEvidence: [{}]}, {settlement: {}},
      {enteredBeforeSend: true}, {posts: 1}, {tlsAttempts: 1}, {credentialReads: 1}, {attempts: [{}]},
      {journal: {...journal, runId: 'other'}}, {journal: {...journal, physicalStop: 'unknown'}},
      {journal: {...journal, status: 'resuming'}}, {journal: {...journal, resultAvailable: true}}]) {
      assert.throws(() => check({...observation, ...wrong}), {code: 'ERR_ASSERTION'});
    }
  }
});
