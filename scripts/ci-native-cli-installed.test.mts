// Scheduling/input guards only. Real package acceptance runs in its own job.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {mkdtemp, readFile, writeFile, mkdir, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {EventEmitter} from 'node:events';
import test from 'node:test';
import {parse} from 'yaml';
import {parse as parseJavaScript} from 'acorn';
import {createHash} from 'node:crypto';
import {nativeCliTestCohort, requireNativeCliCiInputs, requireNativeHostAuthorizationReceipt}
  from './ci-native-cli-installed.mjs';
import {runNativeInstallCommand} from './release-install-child.mjs';
import {admitNativeReleaseCohort} from './native-cli-release.mjs';
import {readSharedHostConnectorPack, runSharedHostSourceAcceptance} from './fixtures/shared-host-source-acceptance.mjs';
import {runSharedHostSourceFixture, type SharedSourceFixtureListener} from './fixtures/shared-host-source-cancel.mjs';
import {gateJobs, gateJobRequired, selectTargets} from './ci-targets.mjs';

type JobStep = {uses?: string; run?: string; if?: string; 'continue-on-error'?: boolean;
  with: Record<string, string | number>};
type Jobs = Record<string, {needs: string[]; 'runs-on': string; if: string;
  'continue-on-error'?: boolean; steps: JobStep[]}>;
type ExportedDeclaration = Extract<ReturnType<typeof parseJavaScript>['body'][number], {type: 'ExportNamedDeclaration'}>;
type FunctionDeclaration = Extract<ExportedDeclaration['declaration'], {type: 'FunctionDeclaration'}>;
type Identifier = {name: string};
type AsyncOriginal = (...inputs: unknown[]) => Promise<unknown>;
type Command = Awaited<ReturnType<typeof runNativeInstallCommand>>;
type CommandFailure = Error & {commandRecord: Command};
type Report = {status: string; records: Command[]};
type Server = SharedSourceFixtureListener;

const {jobs}: {jobs: Jobs} = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
test('shared Source fault selection refuses an unsupported case before software or state acquisition', async () => {
  await assert.rejects(runSharedHostSourceAcceptance({scenario: 'replay-after-crash'} as Parameters<typeof runSharedHostSourceAcceptance>[0]),
    /Unsupported shared Source acceptance scenario/u);
});

test('normal shared Source requires the parent locked transport before state acquisition', async () => {
  for (const scenario of ['client-crash', 'owner-crash'] as const) {
    await assert.rejects(runSharedHostSourceAcceptance({scenario}),
      /Normal Client packages require the locked Local transport archive/u);
    await assert.rejects(runSharedHostSourceAcceptance({scenario, transportArchive: '/foreign.tgz'}),
      /Expected the locked Local transport archive path/u);
  }
});

test('shared Source connector pack requires exactly one original package in either npm JSON shape', () => {
  const connector = {name: '@actql-connectors/acme', filename: 'actql-connectors-acme-0.0.1.tgz'};
  for (const output of [[connector], {[connector.name]: connector}]) {
    assert.deepEqual(readSharedHostConnectorPack(JSON.stringify(output)), connector);
  }
  assert.throws(() => readSharedHostConnectorPack(JSON.stringify([connector, connector])));
  assert.throws(() => readSharedHostConnectorPack(JSON.stringify([{
    ...connector, name: '@actql-connectors/foreign',
  }])));
});

// Actual imported fixture lifetime with inert constructor/listener ports.
// No Client, TLS socket, Core, normal package or provider operation is run.
test('shared Source lifecycle closes the acquired Host when certificate setup fails', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-shared-source-setup-'));
  let closes = 0, listeners = 0;
  try {
    await assert.rejects(runSharedHostSourceFixture({outputRoot: root,
      certificate: join(root, 'absent-certificate'), privateKey: join(root, 'absent-key')}, {
      openHost: async () => ({handler() {}, async close() {closes++; return {
        storeCleanupPending: false, pendingRetention: [], authorizationCleanupPending: false,
        diagnosticDeliveryPending: false};}}),
      serverFactory() {listeners++; assert.fail('No listener may precede certificate read');},
    }), (error: NodeJS.ErrnoException) => error.code === 'ENOENT');
    assert.equal(closes, 1); assert.equal(listeners, 0);
    const report = JSON.parse(await readFile(join(root, 'shared-source-cancel-result.json'), 'utf8'));
    assert.equal(report.passed, false); assert.equal(report.failure.code, 'ENOENT');
    assert.equal(report.hostCloseReturned, true); assert.equal(report.hostCloseReturn.pendingRetentionCount, 0);
  } finally {await rm(root, {recursive: true, force: true});}
});

test('shared Source lifecycle evidence failures cannot skip drains or remaining closes or replace primary', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-shared-source-cleanup-'));
  const events: string[] = [], drains: number[] = [], listenerFailure = {code: 'fixture-listener-close'};
  let created = 0, closes = 0;
  const allSettled = Promise.allSettled;
  t.mock.method(Promise, 'allSettled', function(this: PromiseConstructor, values: readonly unknown[]) {
    drains.push(values.length); return Reflect.apply(allSettled, this, [values]);
  });
  try {
    // Inert bytes, not a TLS identity/key or an installed state directory.
    await writeFile(join(root, 'certificate'), 'inert-certificate');
    await writeFile(join(root, 'key'), 'inert-key');
    await mkdir(join(root, 'connection.json'));
    await mkdir(join(root, 'fixture-release-all.json'));
    await assert.rejects(runSharedHostSourceFixture({outputRoot: root,
      certificate: join(root, 'certificate'), privateKey: join(root, 'key')}, {
      openHost: async () => ({handler() {}, async close() {events.push('host'); closes++; throw undefined;}}),
      serverFactory() {
        const index = created++;
        const server: Server = Object.assign(new EventEmitter(), {
          listen(_port: number, _address: string, callback: () => void) {
            events.push('listen' + index); callback();
          },
          address() { return null; },
          close(callback: (error?: unknown) => void) {
            events.push('close' + index); callback(index === 1 ? listenerFailure : undefined);
          },
        });
        return server;
      },
    }), error => {
      assert(error instanceof AggregateError);
      assert.equal(error.errors[0].code, 'EEXIST'); // Original connection save.
      assert.equal(error.errors[1].code, 'EEXIST'); // Release/evidence save.
      assert.equal(error.errors[2], listenerFailure);
      assert.equal(error.errors[3], undefined); // Preserve rejection presence.
      assert.equal(error.errors.length, 4);
      return true;
    });
    assert.deepEqual(drains, [2, 0]); // Actual setup then existing flight drain.
    assert.deepEqual(events, ['listen0', 'listen1', 'close1', 'close0', 'host']);
    assert.equal(closes, 1);
    const report = JSON.parse(await readFile(join(root, 'shared-source-cancel-result.json'), 'utf8'));
    assert.equal(report.passed, false); assert.equal(report.failure.code, 'EEXIST');
    assert.equal(report.hostCloseReturned, false);
  } finally {await rm(root, {recursive: true, force: true});}
});

test('ordinary Native CLI installed acceptance is required by the final full CI gate', () => {
  const job = jobs['native-cli-installed'];
  assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
  assert.equal(job['runs-on'], 'ubuntu-24.04');
  assert.match(job.if, /outputs\.profile == 'full'/u);
  assert.doesNotMatch(job.if, /always\(|failure\(|cancelled\(/u);
  assert.equal(job['continue-on-error'], undefined);
  assert.equal(job.steps.find(step => step.uses?.startsWith('actions/checkout@'))!.with['fetch-depth'], 0);
  assert(gateJobs.includes('native-cli-installed'));
  assert(jobs.check.needs.includes('native-cli-installed'));
  const full = selectTargets(['packages/native-cli/bin/actql.mjs']);
  assert.equal(gateJobRequired(full, 'native-cli-installed'), true);
  assert.equal(gateJobRequired(selectTargets(['packages/native-cli/bin/actql.mjs'], {draft: true}),
    'native-cli-installed'), false);
  const download = job.steps.find(step => step.uses === './.github/actions/download-client-packages');
  assert.equal(download!.with['artifact-id'], '${{ needs.client-packages.outputs.artifact-id }}');
  const execution = job.steps.find(step => step.run?.startsWith('node scripts/ci-native-cli-installed.mjs'));
  assert(execution); assert.equal(execution.if, undefined);
  assert.equal(execution['continue-on-error'], undefined);
  assert.match(execution.run!, /runner\.temp/u);
});

test('the Client gate requires the installed Remote transport owner and retires only its duplicate compiler', () => {
  const obligation = JSON.parse(readFileSync(new URL('./fixtures/ci-native-obligations.json', import.meta.url), 'utf8')).remoteClientTransport;
  assert.equal(jobs[obligation.previousJob], undefined);
  assert(jobs.client.needs.includes(obligation.owner));
  assert(jobs.check.needs.includes(obligation.owner));
  assert.equal(obligation.owner, 'native-cli-installed');
  const source = readFileSync(new URL('./test-native-client.mjs', import.meta.url));
  assert.equal(createHash('sha256').update(source).digest('hex'), obligation.scriptSha256);
  const local = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts['check:distribution-client'];
  assert(local.includes(obligation.retiredCiBuild));
  assert(local.includes('node ' + obligation.script));
  const owner = readFileSync(new URL('./ci-native-cli-installed.mjs', import.meta.url), 'utf8');
  assert(owner.indexOf('assert.equal(artifact.localRuntime, undefined)') < owner.indexOf("await run(process.execPath, [join(repository, 'scripts/test-native-client.mjs')]"));
  const run = owner.indexOf("await run(process.execPath, [join(repository, 'scripts/test-native-client.mjs')]");
  assert(owner.indexOf('assert.equal(hash(await readFile(binary)), artifact.binarySha256)') < run);
  assert(owner.indexOf('assert.equal(hash(await readFile(binary)), artifact.binarySha256)', run) > run);
  assert(run < owner.indexOf('await registry.close()'));
});

test('same installed Remote transport uses the original bounded runner and records success failure and signal', async () => {
  const source = readFileSync(new URL('./ci-native-cli-installed.mjs', import.meta.url), 'utf8');
  const syntax = parseJavaScript(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const owner = syntax.body.find((node): node is ExportedDeclaration => node.type === 'ExportNamedDeclaration' &&
    (node.declaration as {id?: Identifier} | undefined)?.id?.name === 'acceptInstalledNativeCli')!.declaration as FunctionDeclaration;
  const run = owner.body.body.find(node => node.type === 'VariableDeclaration' && (node.declarations[0].id as Identifier).name === 'run')!;
  const block = owner.body.body.find(node => node.type === 'TryStatement')!;
  const call = block.block.body.find(node => node.type === 'ExpressionStatement' &&
    source.slice(node.start, node.end).includes("join(repository, 'scripts/test-native-client.mjs')"));
  const rejection = owner.body.body.find(node => node.type === 'IfStatement' && (node.test as Identifier).name === 'rejected');
  assert(call);
  assert(rejection);
  assert(!source.includes('runInstalledNativeCliTransport'));
  const environment: NodeJS.ProcessEnv = Object.freeze({PATH: process.env.PATH, HOME: '/fresh-consumer/home', TMPDIR: '/fresh-consumer/tmp'});
  for (const mode of ['success', 'failure', 'signal']) {
    const records: Command[] = [], reports: Report[] = [];
    let calls = 0, childFailure: unknown;
    const ports = {
      repository: '/original-source', consumer: '/fresh-consumer', binary: '/same-installed/versioned-native',
      env: environment, process, join: (...parts: string[]) => parts.join('/'), records,
      source: {revision: 'a'.repeat(40)}, save: async (value: Report) => {reports.push(value);},
      runNativeInstallCommand: async (command: string, args: string[], options: NonNullable<Parameters<typeof runNativeInstallCommand>[2]>) => {
        calls++;
        assert.equal(command, process.execPath);
        assert.deepEqual(args, ['/original-source/scripts/test-native-client.mjs']);
        assert.equal(options.cwd, '/original-source');
        assert.deepEqual(options.env, {...environment, ACTQL_TEST_NATIVE_CLIENT_BINARY: '/same-installed/versioned-native'});
        assert.equal(options.expectedCode, undefined, 'Keep the original zero-exit requirement');
        assert.equal(options.state, undefined, 'Do not manufacture physical close evidence for the transport script');
        // Execute only a short owned Node fixture through the ACTUAL existing
        // bounded runner; this explicit child port is not a Native execution.
        const script = "require('fs').writeSync(1,'original transport stdout'+String.fromCharCode(10));" +
          "require('fs').writeSync(2,'original transport stderr'+String.fromCharCode(10));" +
          (mode === 'signal' ? 'process.kill(process.pid,"SIGTERM")' : `process.exit(${mode === 'success' ? 0 : 7})`);
        try {return await runNativeInstallCommand(command, ['-e', script], {cwd: process.cwd(), env: process.env});}
        catch (error) {childFailure = error; throw error;}
      },
    };
    const invoke = Function(...Object.keys(ports), `return (async () => {${source.slice(run.start, run.end)};${source.slice(call.start, call.end)}})();`) as AsyncOriginal;
    const outcome = await invoke(...Object.values(ports)).then(() => ({success: true} as const), (error: CommandFailure) => ({success: false, error} as const));
    assert.equal(calls, 1); assert.equal(records.length, 1);
    assert.equal(outcome.success, mode === 'success');
    const record = records[0];
    assert.equal(record.stdout, 'original transport stdout' + String.fromCharCode(10));
    assert.equal(record.stderr, 'original transport stderr' + String.fromCharCode(10));
    assert(record.endedAt && record.startedAt);
    if (mode === 'success') {
      assert.equal(record.code, 0); assert.equal(record.signal, null);
      assert.equal(reports.length, 1); assert.equal(reports[0].records[0], record);
    } else {
      assert.equal((outcome as {error: CommandFailure}).error, childFailure);
      assert.equal((outcome as {error: CommandFailure}).error.commandRecord, record, 'Retain the SAME original failed command record');
      assert.equal(record.code, mode === 'signal' ? null : 7);
      assert.equal(record.signal, mode === 'signal' ? 'SIGTERM' : null);
      assert.equal(reports.length, 0, 'The existing outer rejection path publishes failure, never running success');
      const publish = Function(...Object.keys(ports), 'failure', 'rejected',
        `return (async () => {${source.slice(rejection.start, rejection.end)}})();`) as AsyncOriginal;
      const failed = await publish(...Object.values(ports), (outcome as {error: CommandFailure}).error, true).then(
        () => ({rejected: false} as const), (error: unknown) => ({rejected: true, error} as const));
      assert.equal(failed.rejected, true); assert.equal(failed.error, (outcome as {error: CommandFailure}).error);
      assert.equal(reports.length, 1); assert.equal(reports[0].status, 'failed');
      assert.equal(reports[0].records[0], record, 'The failed installed receipt retains original output/exit/Signal');
    }
  }
  assert.equal(environment.ACTQL_TEST_NATIVE_CLIENT_BINARY, undefined);
});

test('private CI cohort retains ordinary release validation without proposing a publication', () => {
  assert.deepEqual(admitNativeReleaseCohort(nativeCliTestCohort), nativeCliTestCohort);
  assert.equal(nativeCliTestCohort.packageVersion, '0.0.2-rc.0');
  assert.throws(() => requireNativeCliCiInputs({}, {clean: true}, 'linux', 'x64'), /normal Client package producer/u);
  assert.throws(() => requireNativeCliCiInputs({ACTQL_PACKED_CLIENT_PACKAGES: '/fixture'}, {clean: false}, 'linux', 'x64'), /clean source/u);
});

test('installed gate uses real producers and independent Host permissions rather than source overlays', () => {
  const source = readFileSync(new URL('./ci-native-cli-installed.mjs', import.meta.url), 'utf8');
  assert.match(source, /await buildNativeCliArtifact\(artifact/u);
  assert.match(source, /await prepareNativeCliRelease\(release/u);
  assert.match(source, /await packedClientPackage\(/u);
  assert.match(source, /release-native-host-authorization\.mjs/u);
  assert.match(source, /state: join\(host, 'host-state'\)/u);
  assert.match(source, /\['release-native-host\.mjs', launcher\]/u);
  assert.match(source, /cwd: launcherHost/u);
  assert(source.indexOf('await registry.close()') < source.indexOf('await save(receipt)'));
  assert.match(source, /new AggregateError\(\[failure, error\]/u);
  assert.match(source, /assert\.equal\(after\.mtimeMs, before\.mtimeMs\)/u);
  assert.match(source, /assert\.rejects\(stat\(target\), \{\s*code: 'ENOENT'\s*\}\)/u);
  assert.doesNotMatch(source, /publishPackageRelease|npm.*\['publish'|git.*\['push'/u);
});

type AuthorizationCase = {omitted: string; computes?: number; ref?: object;
  clientCloseReturned?: boolean; serverCloseReturned?: boolean; hostCloseReturned?: boolean;
  denials?: {operation: string; code: string; rowsYielded?: number}[]; rows?: {id: number}[];
  resultReadAttempts?: number; pendingResultReads?: {attempt: number; code: string; rowsYielded: number}[]};
const authorizationReceipt = (): {version: string; receipts: AuthorizationCase[]} => ({version: 'actql-native-release-host-authorization/0.1', receipts: [
  {omitted: 'run-read', computes: 1, ref: {original: 'run'},
    clientCloseReturned: true, serverCloseReturned: true, hostCloseReturned: true,
    denials: ['wait', 'status', 'attach', 'lookup-submission'].map(operation =>
      ({operation, code: 'ClientConnectionDenied'})), rows: [{id: 1}, {id: 2}],
    resultReadAttempts: 2, pendingResultReads: [{attempt: 1, code: 'ResultAccessDenied', rowsYielded: 0}]},
  {omitted: 'result-main-read', computes: 1, ref: {original: 'run'},
    clientCloseReturned: true, serverCloseReturned: true, hostCloseReturned: true,
    denials: [{operation: 'read', code: 'ResultAccessDenied', rowsYielded: 0},
      {operation: 'result-describe', code: 'ResultAccessDenied'}]},
]});

test('installed authorization receipt requires both complete cases, counts, independent denials and close returns', () => {
  const original = authorizationReceipt();
  assert.equal(requireNativeHostAuthorizationReceipt(original as Parameters<typeof requireNativeHostAuthorizationReceipt>[0]), original);
  const firstRead = authorizationReceipt();
  firstRead.receipts[0].resultReadAttempts = 1; firstRead.receipts[0].pendingResultReads = [];
  assert.equal(requireNativeHostAuthorizationReceipt(firstRead as Parameters<typeof requireNativeHostAuthorizationReceipt>[0]), firstRead);
  for (const value of [undefined, {}, {version: original.version}, {...original, receipts: []},
    {...original, receipts: [original.receipts[0]]}, {...original, receipts: [original.receipts[0], original.receipts[0]]}])
    assert.throws(() => requireNativeHostAuthorizationReceipt(value as Parameters<typeof requireNativeHostAuthorizationReceipt>[0]));
  const reject = (mutate: (value: ReturnType<typeof authorizationReceipt>) => void) => {const value = authorizationReceipt(); mutate(value); assert.throws(() => requireNativeHostAuthorizationReceipt(value as Parameters<typeof requireNativeHostAuthorizationReceipt>[0]));};
  for (const index of [0, 1]) {
    for (const count of [undefined, 0, 2]) reject(value => {value.receipts[index].computes = count;});
    for (const field of ['clientCloseReturned', 'serverCloseReturned', 'hostCloseReturned'] as const) {
      reject(value => {delete value.receipts[index][field];});
      reject(value => {value.receipts[index][field] = false;});
    }
    reject(value => {delete value.receipts[index].denials;});
    reject(value => {value.receipts[index].denials = [];});
    reject(value => {delete value.receipts[index].ref;});
    reject(value => {value.receipts[index].ref = {};});
  }
  reject(value => {value.receipts[0].rows = [];});
  reject(value => {delete value.receipts[0].rows;});
  for (const attempts of [undefined, 0, 1.5, 301]) reject(value => {value.receipts[0].resultReadAttempts = attempts;});
  reject(value => {delete value.receipts[0].pendingResultReads;});
  reject(value => {value.receipts[0].pendingResultReads = [];});
  reject(value => {value.receipts[0].pendingResultReads![0].rowsYielded = 1;});
  reject(value => {value.receipts[1].denials![0].rowsYielded = 1;});
});

test('installed acceptance preserves undefined and primitive command rejections through original registry cleanup', async () => {
  const source = readFileSync(new URL('./ci-native-cli-installed.mjs', import.meta.url), 'utf8');
  const syntax = parseJavaScript(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const original = syntax.body.find((node): node is ExportedDeclaration => node.type === 'ExportNamedDeclaration' &&
    (node.declaration as {id?: Identifier} | undefined)?.id?.name === 'acceptInstalledNativeCli')!.declaration as FunctionDeclaration;
  assert(source.slice(original.start, original.end).includes('requireNativeHostAuthorizationReceipt('));
  for (const primary of [undefined, null, false, 0, 'original primitive', new Error('original command')]) {
    for (const cleanupFailure of [false, true, 2]) {
      const cleanup = cleanupFailure === 2 ? undefined : new Error('registry cleanup'), reports: {status: string}[] = [];
      let commands = 0, closed = 0, passed = 0, staged = 0, registryOpened = 0;
      const sourceState = {revision: 'a'.repeat(40), clean: true};
      const manifest = {sourceSha: sourceState.revision, artifacts: [{platform: 'linux-x64-gnu'}],
        cohort: {packageVersion: '0.0.2-rc.0'}};
      const cache = '/same-run-transport-cache';
      const transportDirectory = '/owned-scratch/registry-transport';
      const transport = Object.freeze({name: 'undici', version: '7.30.0',
        file: 'undici-7.30.0.tgz', integrity: 'fixture-verified-root-lock'});
      const ports = {
        assert, repository: '/owned-source', checkoutState: () => sourceState,
        requireNativeCliCiInputs: (environment: NodeJS.ProcessEnv, value: {clean: boolean}) => requireNativeCliCiInputs(environment, value, 'linux', 'x64'),
        process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/normal-source-packages', ACTQL_TEST_NPM_CACHE: cache}},
        verifyNativeCliRelease: async () => manifest,
        createOwnedScratch: async () => ({path: '/owned-scratch', passed() {passed++;}}),
        tmpdir: () => '/owned-temp', join: (...parts: string[]) => parts.join('/'),
        releaseConsumerDestination: async () => '/owned-consumer', mkdir: async () => {},
        stageLockedClientTransport: async (originalCache: string, directory: string) => {
          assert.equal(originalCache, cache);
          assert.equal(directory, transportDirectory);
          assert.equal(registryOpened, 0);
          staged++;
          return transport;
        },
        publicConsumerEnvironment: () => ({HOME: '/owned-home', TMPDIR: '/owned-tmp',
          npm_config_userconfig: '/owned-userconfig', npm_config_globalconfig: '/owned-globalconfig'}),
        openReleaseTestRegistry: async (cohorts: {manifest: {packages?: (typeof transport)[]}}[]) => {
          assert.equal(staged, 1);
          assert.deepEqual(cohorts, [{directory: '/owned-release', manifest},
            {directory: transportDirectory, manifest: {packages: [transport]}}]);
          assert.equal(cohorts[1].manifest.packages![0], transport);
          registryOpened++;
          return {url: 'https://fixture-registry/', requested: [],
            async close() {closed++; if (cleanupFailure) throw cleanup;}};
        },
        writeFile: async (path: string, body: string) => {if (path.endsWith('installed-ci.json')) reports.push(JSON.parse(body));},
        runNativeInstallCommand: async () => {commands++; throw primary;},
      };
      const accept = Function(...Object.keys(ports), `return (${source.slice(original.start, original.end)});`)(...Object.values(ports));
      const outcome = await accept('/owned-release').then(
        (value: unknown) => ({rejected: false, value}), (reason: unknown) => ({rejected: true, reason}));
      assert.equal(outcome.rejected, true, 'undefined command rejection cannot mark a receipt passed');
      if (cleanupFailure) {
        assert(outcome.reason instanceof AggregateError);
        assert.equal(outcome.reason.errors.length, 2);
        assert.equal(outcome.reason.errors[0], primary); assert.equal(outcome.reason.errors[1], cleanup);
      } else assert.equal(outcome.reason, primary);
      assert.equal(staged, 1); assert.equal(registryOpened, 1);
      assert.equal(commands, 1); assert.equal(closed, 1); assert.equal(passed, 0);
      assert.deepEqual(reports.map(value => value.status), ['failed']);
    }
  }
});
