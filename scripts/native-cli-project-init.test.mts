import assert from 'node:assert/strict';
import {test} from 'node:test';
import {copyFile, mkdir, mkdtemp, readdir, realpath, rm, readFile, writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {projectInitArguments, projectInitialAdoptionArguments, scaffoldProject} from '../packages/native-cli/lib/project-scaffold.mjs';
import {nativeCliPackageInputs} from './native-cli-package-inputs.mjs';
import {nativeLauncherEnvelope} from './native-cli-mock-scenario.mjs';
import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';

import type {BinaryLike} from 'node:crypto';
import type {TestContext} from 'node:test';

type InitSelection = Extract<ReturnType<typeof projectInitArguments>, {directory: string}>;
type SourceCatalogue = {connections: Record<string, {views: {resource: string; data_classification: string}[]}>};
type LocalRuntime = {path: string; bytes: number; sha256: string};
type AcceptanceEvent = Omit<ReturnType<typeof import('../packages/native-cli/lib/project-scaffold.mjs').nativeMockAcceptanceObservations>[number]['events'][number], 'pid' | 'seq'>;

test('init forwards one explicit operator Host path unchanged to the original Native adoption', () => {
  const selection = projectInitArguments(['init', '--template', 'deal-review-mock',
    '--host-config', './operator/host.json', 'project']);
  assert.deepEqual(selection, {directory: 'project', template: 'deal-review-mock',
    hostConfiguration: './operator/host.json'});
  assert.equal((projectInitArguments(['init', '--host-config=./selected.json']) as InitSelection).hostConfiguration,
    './selected.json');
  assert.deepEqual(projectInitialAdoptionArguments({configuration: '/owned/project/actql.config.json',
    stateDirectory: '/owned/project/.actql'}, (selection as InitSelection).hostConfiguration),
  ['--host-config', './operator/host.json', '--mode', 'local', '--config', '/owned/project/actql.config.json',
    '--state-dir', '/owned/project/.actql', 'adopt']);
  for (const args of [['--host-config'], ['--host-config='], ['--host-config', '--force'],
    ['--host-config', 'a', '--host-config', 'b'], ['--host-config', 'nul\0file']]) {
    assert.throws(() => projectInitArguments(['init', ...args]), {code: 'ACTQL_E_INIT_ARGUMENTS'});
  }
});

test('deal-review fixture declares its three internal Source policies without a global Mock default', () => {
  const files = projectTemplateFiles('deal-review-mock');
  const catalogue = JSON.parse(files['mock/catalog.json']) as SourceCatalogue;
  const views = Object.values(catalogue.connections).flatMap(connection => connection.views);
  assert.deepEqual(views.map(view => [view.resource, view.data_classification]),
    [['Opportunity', 'internal'], ['files', 'internal'], ['contents', 'internal']]);
  const plain = JSON.parse(projectTemplateFiles()['actql.config.json']);
  assert.equal(Object.hasOwn(plain, 'mock'), false);
});

test('churn-risk fixture declares the classification of both original input Sources', () => {
  const files = projectTemplateFiles('churn-risk-mock');
  const catalogue = JSON.parse(files['mock/catalog.json']) as SourceCatalogue;
  const views = Object.values(catalogue.connections).flatMap(connection => connection.views);
  assert.deepEqual(views.map(view => [view.resource, view.data_classification]),
    [['Account', 'internal'], ['usage_30d', 'internal']]);
});

const repository = fileURLToPath(new URL('../', import.meta.url));
const launcher = fileURLToPath(new URL('../packages/native-cli/bin/actql.mjs', import.meta.url));
const installedPlatform = process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64'
  : process.platform === 'linux' && process.arch === 'x64' && (process.report.getReport() as {header: {glibcVersionRuntime?: string}}).header.glibcVersionRuntime
    ? 'linux-x64-gnu' : undefined;
const installedTest = {skip: installedPlatform === undefined};
const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const scratch = async (t: TestContext) => {
  const root = await mkdtemp(join(tmpdir(), 'actql-project-init-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  return root;
};
const command = (cwd: string, args: readonly string[]) => spawnSync(process.execPath, [launcher, ...args],
  {cwd, encoding: 'utf8', timeout: 10_000, maxBuffer: 8192});

async function installedFixture(t: TestContext, {runtime = false, traceSupport = false} = {}) {
  const root = await scratch(t), cwd = join(root, 'workspace');
  const cli = join(root, 'node_modules/actql');
  const packageName = `@actql/cli-${installedPlatform}`;
  const native = join(root, 'node_modules', packageName), executable = join(native, 'bin/actql-native-client');
  await mkdir(cwd); await mkdir(dirname(executable), {recursive: true});
  const inputs = nativeCliPackageInputs(repository)!;
  for (const {source, member} of inputs.copies) {
    await mkdir(dirname(join(cli, member)), {recursive: true});
    await copyFile(join(repository, source), join(cli, member));
  }
  await copyFile(join(repository, inputs.manifest), join(cli, 'package.json'));
  await writeFile(join(native, 'package.json'), JSON.stringify({name: packageName, version: '0.0.2'}));
  // An explicitly synthetic dispatch observer, never a Native implementation
  // or package acceptance result. Its exact bytes pass normal launcher checks.
  const binary = Buffer.from(`#!${process.execPath}\n` +
    'if (process.argv[2] === "project-init-support") {\n' +
    '  const observing = process.env.ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS === "1";\n' +
    '  if (process.env.ACTQL_NATIVE_TIMINGS !== (observing ? "1" : "0")) process.stderr.write("wrong query timing mode");\n' +
    `  process.stdout.write(process.env.ACTQL_INIT_FIXTURE_SUPPORT ?? ${JSON.stringify(supportWire({}, true))});\n` +
    '  process.stderr.write(process.env.ACTQL_INIT_FIXTURE_SUPPORT_DIAGNOSTICS ?? "");\n' +
    '  if (process.env.ACTQL_INIT_FIXTURE_SUPPORT_SIGNAL === "1") process.kill(process.pid, "SIGTERM");\n' +
    '  if (process.env.ACTQL_INIT_FIXTURE_SUPPORT_TIMEOUT === "1") {\n' +
    '    process.on("SIGTERM", () => {});\n' +
    '    setTimeout(() => {}, 15000);\n' +
    '  }\n' +
    '  process.exitCode = Number(process.env.ACTQL_INIT_FIXTURE_SUPPORT_EXIT ?? 0);\n' +
    '} else {\n' +
    '  const observeTimings = process.env.ACTQL_INIT_FIXTURE_OBSERVE_TIMINGS === "1";\n' +
    '  if (observeTimings) process.stderr.write("original adoption diagnostics\\n");\n' +
    '  process.stdout.write(JSON.stringify({args: process.argv.slice(2), runtime: process.env.ACTQL_NATIVE_LOCAL_RUNTIME ?? null,\n' +
    '    ...(observeTimings ? {timings: process.env.ACTQL_NATIVE_TIMINGS} : {})}) + "\\n");\n' +
    '  process.exitCode = Number(process.env.ACTQL_INIT_FIXTURE_EXIT ?? 0);\n' +
    '}\n');
  await writeFile(executable, binary, {mode: 0o755});
  const sourceSha = 'a'.repeat(40);
  const abi = installedPlatform === 'darwin-arm64' ? {minimumMacOS: '11.0'} : {minimumGlibc: '2.17'};
  const metadata = {version: 'actql-native-cli-artifact/0.1', platform: installedPlatform,
    sourceSha, binarySha256: digest(binary), binaryBytes: binary.length, abi} as {version: string; platform?: string; sourceSha: string; binarySha256: string; binaryBytes: number; abi: typeof abi; localRuntime?: LocalRuntime};
  const expected = {package: packageName, sourceSha,
    binarySha256: metadata.binarySha256, binaryBytes: binary.length} as {package: string; sourceSha: string; binarySha256: string; binaryBytes: number; localRuntimeSha256?: string};
  if (runtime) {
    // Metadata selection alone cannot establish physical/runtime admission.
    // These bounded synthetic members only let the dispatch observer run.
    const member = async (path: string, bytes: Buffer) => {
      await mkdir(dirname(join(native, path)), {recursive: true});
      await writeFile(join(native, path), bytes);
      return {path, bytes: bytes.length, sha256: digest(bytes)};
    };
    const license = await member('licenses/fixture.txt', Buffer.from('Synthetic fixture only.\n'));
    const libraries = await Promise.all(['sqlite', 'crypto'].map(async role => ({role,
      ...await member(`lib/${role}.fixture`, Buffer.alloc(64)), license: license.path, dependencies: [], abi})));
    const assets = await Promise.all(['environment', 'registry', 'values', 'fragment', 'result-policy'].map(async role => ({role,
      ...await member(`data/${role}.json`, Buffer.from('{}\n'))})));
    metadata.localRuntime = await member('local-runtime.json', Buffer.from(JSON.stringify({
      sourceSha, platform: installedPlatform, libraries, assets, licenses: [license],
    })));
    expected.localRuntimeSha256 = metadata.localRuntime!.sha256;
  }
  const save = async () => {
    await writeFile(join(native, 'artifact.json'), JSON.stringify(metadata));
    await writeFile(join(cli, 'platforms.json'), JSON.stringify({[installedPlatform!]: expected}));
  };
  await save();
  const probe = join(root, 'observe-support.mjs'), trace = join(root, 'support-queries.jsonl');
  if (traceSupport) await writeFile(probe, `
import childProcess from 'node:child_process';
import {appendFileSync} from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
const spawnSync = childProcess.spawnSync;
childProcess.spawnSync = (executable, args, options) => {
  if (args?.[0] === 'project-init-support') {
    const {stdio, timeout, killSignal, maxBuffer, env} = options;
    appendFileSync(${JSON.stringify(trace)}, JSON.stringify({executable, args, stdio, timeout, killSignal, maxBuffer,
      timings: env.ACTQL_NATIVE_TIMINGS, runtime: env.ACTQL_NATIVE_LOCAL_RUNTIME}) + '\\n');
  }
  return spawnSync(executable, args, options);
};
syncBuiltinESMExports();
`);
  const invoke = (args: readonly string[], environment: NodeJS.ProcessEnv = {}) => spawnSync(process.execPath,
    [...(traceSupport ? ['--import', probe] : []), join(cli, 'bin/actql.mjs'), ...args], {
    cwd, env: {...process.env, ACTQL_NATIVE_TIMINGS: '0', ACTQL_INIT_FIXTURE_EXIT: '0', ...environment},
    encoding: 'utf8', timeout: 10_000, maxBuffer: traceSupport ? 65_536 : 8192,
  });
  const assertSupportQuery = async (timings: '0' | '1', maxBuffer: number) => {
    const calls = (await readFile(trace, 'utf8')).trimEnd().split('\n').map(line => JSON.parse(line));
    assert.deepEqual(calls, [{executable: await realpath(executable), args: ['project-init-support'],
      stdio: ['ignore', 'pipe', 'pipe'], timeout: 5000, killSignal: 'SIGKILL', maxBuffer, timings,
      runtime: JSON.stringify({root: await realpath(native), sourceSha, platform: installedPlatform,
        manifestSha256: metadata.localRuntime!.sha256})}]);
  };
  return {cwd, native, executable, binary, metadata, expected, save, invoke, assertSupportQuery};
}

test('installed init dispatcher forwards the original Host selector without reading or creating that file', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const host = './operator/host.json';
  const result = f.invoke(['init', 'project', '--host-config', host],
    {ACTQL_INIT_FIXTURE_SUPPORT: supportWire()});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0);
  assert.equal(result.stderr, '');
  const project = await realpath(join(f.cwd, 'project'));
  assert.deepEqual(JSON.parse(result.stdout).args,
    ['--host-config', host, '--mode', 'local', '--config', join(project, 'actql.config.json'),
      '--state-dir', join(project, '.actql'), 'adopt']);
  assert.deepEqual(await readdir(f.cwd), ['project']);
  assert.deepEqual(await readdir(project), ['actql.config.json', 'connectors.json', 'model-tasks.json']);
  assert.equal(await readFile(join(project, 'actql.config.json'), 'utf8'),
    projectTemplateFiles('source-free')['actql.config.json']);
  // This synthetic process observes dispatch only. Native still owns creation,
  // current/custody, Account admission, signer selection and all physical ACKs.
});

test('the installed launcher uses the Native default and each named capability before writing', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const host = './operator/host.json';
  const wire = supportWire({explicitHostDefault: 'deal-review-mock',
    templates: {...supportedTemplates(), 'deal-review-mock': true}});
  const env = {ACTQL_INIT_FIXTURE_SUPPORT: wire};
  const refused = f.invoke(['init', '--host-config', host, '--template', 'churn-risk-mock', 'refused'], env);
  assert.equal(refused.status, 69);
  assert.deepEqual(await readdir(f.cwd), []);
  const adopted = f.invoke(['init', '--host-config', host, 'project'], env);
  assert.ifError(adopted.error);
  assert.equal(adopted.status, 0);
  const project = await realpath(join(f.cwd, 'project'));
  assert.deepEqual(JSON.parse(adopted.stdout).args,
    ['--host-config', host, '--mode', 'local', '--config', join(project, 'actql.config.json'),
      '--state-dir', join(project, '.actql'), 'adopt']);
  for (const [file, body] of Object.entries(projectTemplateFiles('deal-review-mock'))) {
    assert.equal(await readFile(join(project, file), 'utf8'), body);
  }
  assert.deepEqual(await readdir(f.cwd), ['project']);
  const churn = f.invoke(['init', '--host-config', host, '--template', 'churn-risk-mock', 'churn'], {
    ACTQL_INIT_FIXTURE_SUPPORT: supportWire({explicitHostDefault: 'deal-review-mock',
      templates: {...supportedTemplates(), 'deal-review-mock': true, 'churn-risk-mock': true}}),
  });
  assert.ifError(churn.error);
  assert.equal(churn.status, 0, churn.stderr);
  assert.equal(await readFile(join(f.cwd, 'churn/actql.config.json'), 'utf8'),
    projectTemplateFiles('churn-risk-mock')['actql.config.json']);
});

test('only init is intercepted while all protocol operations retain their original argv', () => {
  for (const args of [[], ['adopt'], ['run', 'program.aql'], ['--mode', 'local', 'connect'], ['initialize']]) {
    const before = structuredClone(args);
    assert.equal(projectInitArguments(args), undefined);
    assert.deepEqual(args, before);
  }
  assert.deepEqual(projectInitArguments(['init']), {directory: '.', template: undefined});
});

test('init admits exactly the documented template and optional directory in either order', () => {
  const expected = {directory: 'project', template: 'churn-risk-mock'};
  for (const args of [['init', '--template', 'churn-risk-mock', 'project'],
    ['init', 'project', '--template=churn-risk-mock']]) {
    assert.deepEqual(projectInitArguments(args), expected);
    assert(Object.isFrozen(projectInitArguments(args)));
  }
  assert.deepEqual(projectInitArguments(['init', 'project']), {directory: 'project', template: undefined});
});

test('init rejects unknown options, multiple targets and duplicate or incomplete template selection', () => {
  for (const tail of [['--runtime', 'replacement'], ['--approval', 'allow'], ['--initialize-signing'], ['--force'], ['a', 'b'],
    ['--template'], ['--template='], ['--template', '--'],
    ['--template=churn-risk-mock', '--template=churn-risk-mock'], ['--help', 'project']]) {
    assert.throws(() => projectInitArguments(['init', ...tail]), {code: 'ACTQL_E_INIT_ARGUMENTS'});
  }
  assert.throws(() => projectInitArguments(['init', '--template', 'other']), {code: 'ACTQL_E_TEMPLATE'});
});

test('prepared init requests Native adoption using the original paths and leaves signing to that adoption', () => {
  const project = Object.freeze({configuration: '/owned/project/actql.config.json',
    stateDirectory: '/owned/project/.actql'});
  const args = projectInitialAdoptionArguments(project);
  assert.deepEqual(args, ['--mode', 'local', '--config', '/owned/project/actql.config.json',
    '--state-dir', '/owned/project/.actql', 'adopt']);
  assert(Object.isFrozen(args));
  assert.deepEqual(project, {configuration: '/owned/project/actql.config.json',
    stateDirectory: '/owned/project/.actql'});
});

test('the existing separator admits a dash-prefixed directory without treating it as a supplier option', () => {
  assert.deepEqual(projectInitArguments(['init', '--', '--directory']),
    {directory: '--directory', template: undefined});
});

test('public init help does not need a runtime or create project files', async t => {
  const root = await scratch(t);
  for (const help of ['--help', '-h']) {
    const result = command(root, ['init', help]);
    assert.equal(result.error, undefined);
    assert.equal(result.status, 0);
    assert.equal(result.stderr, '');
    assert.equal(result.stdout, 'Usage: actql init [--template source-free|churn-risk-mock|deal-review-mock] [--host-config <file>] [<directory>]\n');
  }
  assert.deepEqual(await readdir(root), []);
});

test('public help init uses the existing init help without Native package admission or writes', async t => {
  const root = await scratch(t), args = ['help', 'init'];
  const original = [...args];
  const direct = command(root, ['init', '--help']);
  const selected = command(root, args);
  assert.equal(direct.status, 0);
  assert.equal(selected.error, undefined);
  assert.equal(selected.status, 0, selected.stderr);
  assert.equal(selected.stderr, '');
  assert.equal(selected.stdout, direct.stdout);
  assert.match(selected.stdout, /^Usage: actql init /u);
  assert.deepEqual(projectInitArguments(args), {help: true});
  assert.deepEqual(args, original);
  assert(Object.isFrozen(projectInitArguments(args)));
  assert.deepEqual(await readdir(root), []);
  for (const other of [['help'], ['help', 'run'], ['help', 'init', 'extra'],
    ['help', 'init', '--host-config', 'UNOPENED.json']]) {
    const before = [...other];
    assert.equal(projectInitArguments(other), undefined);
    assert.deepEqual(other, before);
  }
});

test('actual launcher rejects invalid preparation before writes or Native package selection', async t => {
  const root = await scratch(t);
  for (const tail of [['--template', 'other', 'project'], ['--runtime', 'replacement'], ['project', 'second']]) {
    const result = command(root, ['init', ...tail]);
    assert.equal(result.error, undefined);
    assert.notEqual(result.status, 0);
    assert.equal(result.stdout, '');
    assert.doesNotMatch(result.stderr, /Native package|Missing @actql|Unsupported platform/u);
    assert.deepEqual(await readdir(root), []);
  }
});

test('a source checkout without a staged Native cohort refuses init before template preparation', async t => {
  const root = await scratch(t);
  // The checkout has no staged platform mapping. This negative uses the actual
  // launcher and package resolver, not a fabricated Native success binary.
  const result = command(root, ['init', '--template', 'churn-risk-mock', 'project']);
  assert.equal(result.error, undefined);
  assert.notEqual(result.status, 0);
  if (['darwin', 'linux'].includes(process.platform)) {
    const mapping = fileURLToPath(new URL('../packages/native-cli/platforms.json', import.meta.url));
    assert.equal(result.stderr, `actql: ENOENT: no such file or directory, open '${mapping}'\n`);
  } else {
    assert.match(result.stderr, /Unsupported platform/u);
  }
  assert.equal(result.stdout, '');
  assert.deepEqual(await readdir(root), []);
});

test('an installed package without Local runtime refuses every init template before any project writes', installedTest, async t => {
  const f = await installedFixture(t);
  for (const template of [undefined, 'churn-risk-mock', 'deal-review-mock']) {
    for (const directory of [undefined, 'project']) {
      const args = ['init', ...(template ? ['--template', template] : []), ...(directory ? [directory] : [])];
      const result = f.invoke(args, {ACTQL_NATIVE_LOCAL_RUNTIME: 'untrusted ambient selector'});
      assert.ifError(result.error); assert.equal(result.signal, null); assert.equal(result.status, 69);
      assert.equal(result.stdout, '');
      assert.equal(result.stderr, `actql: Packaged Local runtime is unavailable for ${installedPlatform}; actql init requires it. No project files were created. Remote commands remain available.\n`);
      assert.deepEqual(await readdir(f.cwd), []);
    }
  }
});

test('init capability refusal preserves an existing destination and never overwrites its files', installedTest, async t => {
  const f = await installedFixture(t), project = join(f.cwd, 'project');
  await mkdir(project); await writeFile(join(project, 'keep.txt'), 'Original user content.\n');
  const result = f.invoke(['init', '--template', 'deal-review-mock', 'project']);
  assert.ifError(result.error); assert.equal(result.status, 69); assert.equal(result.stdout, '');
  assert.match(result.stderr, /Packaged Local runtime is unavailable/u);
  assert.deepEqual(await readdir(f.cwd), ['project']);
  assert.deepEqual(await readdir(project), ['keep.txt']);
  assert.equal(await readFile(join(project, 'keep.txt'), 'utf8'), 'Original user content.\n');
});

test('installed binary identity failures are not hidden by the missing Local runtime preflight', installedTest, async t => {
  const f = await installedFixture(t), original = structuredClone(f.metadata);
  for (const changed of [{sourceSha: 'b'.repeat(40)}, {platform: 'foreign-platform'},
    {binarySha256: 'c'.repeat(64)}, {binaryBytes: f.binary.length + 1}]) {
    Object.assign(f.metadata, original, changed); await f.save();
    const result = f.invoke(['init', 'project']);
    assert.ifError(result.error); assert.equal(result.status, 65); assert.equal(result.stdout, '');
    assert.match(result.stderr, /Native artifact identity mismatch/u);
    assert.deepEqual(await readdir(f.cwd), []);
  }
  Object.assign(f.metadata, original); await f.save();
  const changed = Buffer.from(f.binary); changed[changed.length - 1] ^= 1;
  await writeFile(f.executable, changed);
  const result = f.invoke(['init', 'project']);
  assert.ifError(result.error); assert.equal(result.status, 65); assert.equal(result.stdout, '');
  assert.match(result.stderr, /Native artifact identity mismatch/u);
  assert.deepEqual(await readdir(f.cwd), []);
});

test('incomplete or damaged installed runtime descriptors keep their identity refusal before init writes', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const original = f.metadata.localRuntime, pinned = f.expected.localRuntimeSha256;
  for (const missing of ['metadata', 'pin', 'manifest']) {
    f.metadata.localRuntime = original; f.expected.localRuntimeSha256 = pinned;
    if (missing === 'metadata') delete f.metadata.localRuntime;
    if (missing === 'pin') delete f.expected.localRuntimeSha256;
    if (missing === 'manifest') await writeFile(join(f.native, 'local-runtime.json'), '{}\n');
    await f.save();
    const result = f.invoke(['init', 'project']);
    assert.ifError(result.error); assert.equal(result.status, 65); assert.equal(result.stdout, '');
    assert.match(result.stderr, /Native Local runtime identity or dependency mismatch/u);
    assert.deepEqual(await readdir(f.cwd), []);
  }
});

test('missing Local runtime does not block help, version or unchanged Remote argument dispatch', installedTest, async t => {
  const f = await installedFixture(t);
  for (const args of [['--help'], ['--version'], ['version'], ['--mode', 'remote', 'connect'],
    ['--mode', 'remote', 'run', 'program.aql']]) {
    const result = f.invoke(args, {ACTQL_NATIVE_LOCAL_RUNTIME: 'untrusted ambient selector'});
    assert.ifError(result.error); assert.equal(result.signal, null); assert.equal(result.status, 0);
    assert.equal(result.stderr, '');
    assert.deepEqual(JSON.parse(result.stdout), {args: args[0] === 'version' ? ['--version'] : args, runtime: null});
  }
  const help = f.invoke(['init', '--help']);
  assert.ifError(help.error); assert.equal(help.status, 0); assert.equal(help.stderr, '');
  assert.match(help.stdout, /^Usage: actql init /u);
  assert.deepEqual(await readdir(f.cwd), []);
});

test('available runtime metadata preserves Native adoption dispatch and retains files on child failure', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true}), project = join(f.cwd, 'project');
  const result = f.invoke(['init', 'project'], {ACTQL_INIT_FIXTURE_EXIT: '71', ACTQL_PROFILE: 'prod'});
  assert.ifError(result.error); assert.equal(result.signal, null); assert.equal(result.status, 71);
  assert.equal(result.stderr, '');
  const observed = JSON.parse(result.stdout);
  const canonicalProject = await realpath(project);
  assert.deepEqual(observed.args, ['--mode', 'local', '--config', join(canonicalProject, 'actql.config.json'),
    '--state-dir', join(canonicalProject, '.actql'), 'adopt']);
  assert.deepEqual(JSON.parse(observed.runtime), {root: await realpath(f.native), sourceSha: f.expected.sourceSha,
    platform: installedPlatform, manifestSha256: f.expected.localRuntimeSha256});
  assert.deepEqual(await readdir(project), ['actql.config.json', 'connectors.json', 'mock', 'model-tasks.json']);
  // Retained files are not adopted state or permission to overwrite on retry.
  const retry = f.invoke(['init', 'project']);
  assert.ifError(retry.error); assert.equal(retry.status, 69); assert.equal(retry.stdout, '');
  assert.match(retry.stderr, /project directory must be an empty owned directory/u);
  assert.deepEqual(await readdir(project), ['actql.config.json', 'connectors.json', 'mock', 'model-tasks.json']);
});

// The root README and the churn Quickstart are distinct public examples.
// This checks the documented argv only: no Native runtime, Host or file write.
test('root README deal-review init selects its exact documented template and directory', async () => {
  const readme = await readFile(new URL('../README.md', import.meta.url), 'utf8');
  const line = readme.split(/\r?\n/u).find(value => value.startsWith('actql init --template '));
  assert.equal(line, 'actql init --template deal-review-mock deal-review && cd deal-review');
  const args = line.split(' && ')[0].split(' ').slice(1);
  assert.deepEqual(projectInitArguments(args), {directory: 'deal-review', template: 'deal-review-mock'});
});

const supportedTemplates = (mock = false) => ({default: mock, 'source-free': true,
  'churn-risk-mock': mock, 'deal-review-mock': mock});
const supportWire = (overrides?: Record<string, unknown>, mock = false) =>
  JSON.stringify({version: 'actql-project-init-support/0.1', explicitHostDefault: 'source-free',
    templates: supportedTemplates(mock), ...overrides});

test('the installed launcher accepts the Native final LF and refuses noncanonical support replies', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const wire = supportWire();
  const accepted = f.invoke(['init', '--template', 'source-free', 'project'], {ACTQL_INIT_FIXTURE_SUPPORT: wire + '\n'});
  assert.ifError(accepted.error);
  assert.equal(accepted.status, 0, accepted.stderr);
  const project = await realpath(join(f.cwd, 'project'));
  assert.deepEqual(JSON.parse(accepted.stdout).args,
    ['--mode', 'local', '--config', join(project, 'actql.config.json'), '--state-dir', join(project, '.actql'), 'adopt']);
  const invalid = [
    wire.replace('"churn-risk-mock":false', '"churn-risk-mock":false,"churn-risk-mock":true'),
    wire.replace('"explicitHostDefault":"source-free"', '"explicitHostDefault":"deal-review-mock","explicitHostDefault":"source-free"'),
    wire.replace('"version":', '"version":"unknown","version":'),
    wire + wire, wire + '\n{}', wire + ' trailing',
    wire.replace('"churn-risk-mock"', '"churn-risk-mo\\u0063k"'),
    JSON.stringify({templates: supportedTemplates(), explicitHostDefault: 'source-free', version: 'actql-project-init-support/0.1'}),
    JSON.stringify(JSON.parse(wire), null, 2), wire + '\n\n',
  ];
  for (const reply of invalid) {
    const refused = f.invoke(['init', '--template', 'source-free', 'absent'], {ACTQL_INIT_FIXTURE_SUPPORT: reply});
    assert.ifError(refused.error);
    assert.equal(refused.status, 69, refused.stderr);
    assert.equal(refused.stdout, '');
    assert.match(refused.stderr, /initialization support is unavailable/u);
    assert.deepEqual(await readdir(f.cwd), ['project']);
  }
});

test('installed launcher refuses unavailable mock support before scaffolding or adoption', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  await mkdir(join(f.cwd, 'empty'));
  await mkdir(join(f.cwd, 'occupied'));
  await writeFile(join(f.cwd, 'occupied/sentinel'), 'unchanged');
  for (const template of [undefined, 'churn-risk-mock', 'deal-review-mock']) {
    for (const target of ['absent', 'empty', 'occupied']) {
      const args = ['init', ...(template === undefined ? [] : ['--template', template]), target];
      const result = f.invoke(args, {ACTQL_INIT_FIXTURE_SUPPORT: supportWire()});
      assert.ifError(result.error); assert.equal(result.status, 69);
      assert.equal(result.stdout, '');
      assert.match(result.stderr, /does not implement the selected project bindings/u);
      assert.deepEqual((await readdir(f.cwd)).sort(), ['empty', 'occupied']);
      assert.deepEqual(await readdir(join(f.cwd, 'empty')), []);
      assert.deepEqual(await readdir(join(f.cwd, 'occupied')), ['sentinel']);
      assert.equal(await readFile(join(f.cwd, 'occupied/sentinel'), 'utf8'), 'unchanged');
    }
  }
});

test('installed launcher rejects failed, timed out, malformed and oversized support replies before scaffold', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const invalid: NodeJS.ProcessEnv[] = [
    {ACTQL_INIT_FIXTURE_SUPPORT_EXIT: '2'},
    {ACTQL_INIT_FIXTURE_SUPPORT_SIGNAL: '1'},
    {ACTQL_INIT_FIXTURE_SUPPORT_TIMEOUT: '1'},
    {ACTQL_INIT_FIXTURE_SUPPORT_DIAGNOSTICS: 'unexpected warning'},
    ...['not JSON', '', '{} trailing', 'null', '[]', '{}', 'x'.repeat(4097), 'x'.repeat(5000),
      JSON.stringify({version: 'old', sourceFree: true, mock: true}), supportWire({version: 'unknown'}),
      supportWire({templates: {...supportedTemplates(), default: 'true'}}), supportWire({extra: true}),
      supportWire({explicitHostDefault: 'unknown'}),
    ].map(wire => ({ACTQL_INIT_FIXTURE_SUPPORT: wire})),
  ];
  for (const environment of invalid) {
    const result = f.invoke(['init', '--template', 'source-free', 'absent'], environment);
    assert.ifError(result.error); assert.equal(result.status, 69, result.stderr);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /initialization support is unavailable/u);
    assert.deepEqual(await readdir(f.cwd), []);
  }
  const result = f.invoke(['init', '--template', 'source-free', 'absent'],
    {ACTQL_INIT_FIXTURE_SUPPORT: supportWire({templates: {...supportedTemplates(), 'source-free': false}})});
  assert.ifError(result.error); assert.equal(result.status, 69, result.stderr);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /does not implement the selected project bindings/u);
  assert.deepEqual(await readdir(f.cwd), []);
});

test('installed init silences only private query timings and preserves adoption diagnostics', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true, traceSupport: true});
  const result = f.invoke(['init', 'project'], {
    ACTQL_NATIVE_TIMINGS: '1', ACTQL_INIT_FIXTURE_OBSERVE_TIMINGS: '1',
    ACTQL_NATIVE_LOCAL_RUNTIME: 'foreign',
  });
  assert.ifError(result.error); assert.equal(result.status, 0);
  const observed = JSON.parse(result.stdout);
  assert.equal(observed.timings, '1');
  await f.assertSupportQuery('0', 4096);
  const canonicalProject = await realpath(join(f.cwd, 'project'));
  assert.deepEqual(observed.args, ['--mode', 'local', '--config', join(canonicalProject, 'actql.config.json'),
    '--state-dir', join(canonicalProject, '.actql'), 'adopt']);
  const envelope = nativeLauncherEnvelope(result.stderr, 'required');
  assert.equal(envelope.native, 'original adoption diagnostics\n');
  assert.equal(envelope.timing!.units, 'nanoseconds');
  assert(Number.isSafeInteger(envelope.timing!.preparation) && envelope.timing!.preparation >= 0);
  assert(Number.isSafeInteger(envelope.timing!.child) && envelope.timing!.child >= 0);
  assert.equal(envelope.timing!.total, envelope.timing!.preparation + envelope.timing!.child);
  assert.doesNotMatch(result.stderr, /wrong query timing mode/u);
  assert.deepEqual(await readdir(join(f.cwd, 'project')), ['actql.config.json', 'connectors.json', 'mock', 'model-tasks.json']);
});

function observation(pid: number, events: readonly AcceptanceEvent[] = []) {
  return 'ACTQL_NATIVE_TIMINGS ' + JSON.stringify({pid, origin:'first_hook',elapsed_ns:1,clock_current:true,nested_inclusive:true,
    child_process_counters:false,phase_slots:39,counter_slots:70,initializing_drops:0,invalid_tags:0,invalid_amounts:0,clock_failures:0,overflow:false,stack_overflows:0,parallel_observed:false}) + '\n' +
    Array.from({length:39},(_,tag)=>'ACTQL_NATIVE_PHASE '+JSON.stringify({tag,name:['startup','config_auth','preparation','execution','save','close','saved_result','journal'][tag] ?? ({32:'approval_material_complete',33:'approval_reviewer_sign',34:'approval_host_sign',35:'approval_resolution_commit',36:'approval_apply',37:'approval_publish',38:'approval_checkpoint_restore'} as Record<number, string>)[tag] ?? 'private_phase',begins:0,ends:0,inclusive_ns:0,exclusive_ns:0,active:0,overlap:0,unmatched_end:0,sql_prepares:0,current_calls:0})+'\n').join('') +
    Array.from({length:70},(_,tag)=>'ACTQL_NATIVE_COUNTER '+JSON.stringify({tag,name:({0:'sqlite_open_calls',1:'sqlite_prepare_calls',2:'sqlite_step_calls',3:'sqlite_exec_calls',16:'member_hash_calls',17:'parse_check_calls',18:'current_calls',19:'account_auth_calls',20:'run_record_save_calls',22:'host_authorize_calls',23:'captured_read_authorize_calls',24:'publisher_authorize_calls',25:'run_record_read_calls',26:'adoption_digest_calls',46:'backing_allocated_bytes',47:'backing_explicit_zeroed_bytes',64:'signing_full_boundary_calls',65:'signing_helper_revalidation_calls',66:'request_query_parse_calls',67:'request_query_lower_calls',68:'request_semantic_check_calls',69:'request_program_compile_calls'} as Record<number, string>)[tag] ?? 'private_counter',count:0})+'\n').join('') +
    'ACTQL_NATIVE_ACCEPTANCE_BEGIN ' + JSON.stringify({pid, count: events.length, limit: 32, complete: true}) + '\n' +
    events.map((event, seq) => 'ACTQL_NATIVE_ACCEPTANCE_EVENT ' + JSON.stringify({pid, seq, ...event}) + '\n').join('') +
    'ACTQL_NATIVE_ACCEPTANCE_END ' + JSON.stringify({pid, count: events.length}) + '\n';
}

test('opt-in installed init forwards only complete original child metadata within its support contract', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true, traceSupport: true});
  const diagnostics = observation(123);
  const result = f.invoke(['init', '--template', 'source-free', 'project'], {
    ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1',
    ACTQL_INIT_FIXTURE_SUPPORT: supportWire(),
    ACTQL_INIT_FIXTURE_SUPPORT_DIAGNOSTICS: diagnostics,
  });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, 0, result.stderr);
  const project = await realpath(join(f.cwd, 'project'));
  assert.deepEqual(JSON.parse(result.stdout).args,
    ['--mode', 'local', '--config', join(project, 'actql.config.json'), '--state-dir', join(project, '.actql'), 'adopt']);
  assert.equal(result.stderr, diagnostics);
  await f.assertSupportQuery('1', 32768);
});

test('opt-in installed init refuses unknown, malformed and partial diagnostics before scaffold', installedTest, async t => {
  const f = await installedFixture(t, {runtime: true});
  const good = observation(123);
  for (const stderr of [
    '', 'ACTQL_NATIVE_ERROR {"code":"PRIVATE"}\n', good+'plain error\n',
    good.replace(/ACTQL_NATIVE_ACCEPTANCE_END[^\n]*\n/u,''),
    good.replace('"complete":true','"complete":"true"'),
    good.replace('"tag":0,','"tag":0,"payload":"PRIVATE",'),
    good.replace('"count":0','"count":0,"count":0'),
  ]) {
    const result = f.invoke(['init', '--template', 'source-free', 'absent'], {
      ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1', ACTQL_INIT_FIXTURE_SUPPORT_DIAGNOSTICS: stderr,
    });
    assert.ifError(result.error);
    assert.equal(result.status, 69, result.stderr);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /initialization support is unavailable/u);
    assert.doesNotMatch(result.stderr, /ACTQL_NATIVE_|plain error/u);
    assert.deepEqual(await readdir(f.cwd), []);
  }
});
