// Argument/environment preparation only; no public HTTP, venv, product or build.
import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, mkdir, rm, symlink, realpath, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pythonReleaseInstallSelection, pythonPublicConsumerEnvironment, pythonInstallCommand, pythonConsumerDestination,
  pythonUvConsumerEnvironment, pythonUvInstallCommand, pythonUvProject, pythonUvProjectParents, verifyPythonPublicReleaseBinding} from './release-public-install.mjs';
import {runPythonReleaseInstall} from './test-python-release-install.mjs';
import {freezeReleaseSet} from './release-set.mjs';
import {writeInertSdkCandidate} from './fixtures/release-python-wheels.mjs';

test('Python public consumer: fixed digest, target, absolute interpreter and new destination are explicit', () => {
  const value = pythonReleaseInstallSelection(['fixed', 'a'.repeat(64), 'python', '/selected/python', '/new/consumer']);
  assert.equal(value.kind, 'public-pypi'); assert.equal(value.python, '/selected/python');
  for (const args of [[], ['fixed'], ['fixed', 'HEAD', 'python', '/selected/python', '/new/consumer'],
    ['fixed', 'a'.repeat(64), 'python', 'python', '/new/consumer'],
    ['fixed', 'a'.repeat(64), 'python', '/selected/python', '/new/consumer', '--fallback']])
    assert.throws(() => pythonReleaseInstallSelection(args));
});

test('Python public consumer: fresh process environment has no Node path, source injection or publisher credentials', () => {
  const env = pythonPublicConsumerEnvironment({PATH: '/old/node:/usr/bin', HOME: '/old', PYTHONPATH: '/source',
    PYTHONHOME: '/old-python', PYTHONSTARTUP: '/old-startup', PIP_INDEX_URL: 'https://owner:secret@private',
    PIP_EXTRA_INDEX_URL: 'https://private', TWINE_PASSWORD: 'secret', HTTPS_PROXY: 'http://private',
    ACTQL_LOCAL_SOURCE_PROFILE: '/old-profile', NODE_OPTIONS: '--require old-code', LANG: 'C'}, '/new/consumer', '/new/consumer/venv/bin/python');
  assert.equal(env.PATH, '/new/consumer/venv/bin'); assert.equal(env.HOME, '/new/consumer/home');
  assert.equal(env.PIP_CONFIG_FILE, '/dev/null');
  assert.deepEqual(Object.keys(env).sort(), ['HOME', 'LANG', 'PATH', 'PIP_CONFIG_FILE', 'TEMP', 'TMP', 'TMPDIR'].sort());
});

test('Python public consumer: pip requests only the exact public entry using the shared version projection and no source builds', () => {
  const command = pythonInstallCommand('0.0.7-rc.1', 'actql-sdk', '/new/report.json');
  assert.deepEqual(command, ['-I', '-B', '-m', 'pip', '--isolated', 'install', '--index-url', 'https://pypi.org/simple',
    '--only-binary=:all:', '--no-cache-dir', '--no-compile', '--disable-pip-version-check', '--no-input',
    '--report', '/new/report.json', 'actql-sdk==0.0.7rc1']);
  assert.equal(pythonInstallCommand('0.0.7', 'actql-sdk', '/new/report.json').at(-1), 'actql-sdk==0.0.7');
  for (const version of ['patch', '0.0.7rc1', '0.0.7\n']) assert.throws(() => pythonInstallCommand(version, 'actql-sdk', '/report'));
  assert.throws(() => pythonInstallCommand('0.0.7', 'actql-local-runtime' as Parameters<typeof pythonInstallCommand>[1], '/report'));
});

test('Python public consumer: invalid launcher input stops before registry, installation or business execution', async () => {
  await assert.rejects(runPythonReleaseInstall([]), /usage:/u);
});

test('Python uv consumer: explicit tool, exact entry and isolated no-cache wheel-only command', () => {
  const args = ['fixed', 'a'.repeat(64), 'python', '/selected/python', '/new/consumer'];
  assert.equal(pythonReleaseInstallSelection(args).manager, 'pip');
  assert.equal(pythonReleaseInstallSelection([...args, '--uv', '/selected/uv']).uv, '/selected/uv');
  assert.throws(() => pythonReleaseInstallSelection([...args, '--uv', 'uv']));
  assert.throws(() => pythonReleaseInstallSelection([...args, '--uv', '/selected/uv', '--index', '/old']));
  assert.deepEqual(pythonUvInstallCommand('0.0.7-rc.1', 'actql-sdk', '/selected/python'),
    ['add', '--python', '/selected/python', '--no-managed-python', '--no-python-downloads', '--no-config',
      '--default-index', 'https://pypi.org/simple', '--no-build', '--no-sources', '--no-cache', '--link-mode', 'copy',
      '--no-install-project', '--no-workspace', '--bounds', 'exact', '--keyring-provider', 'disabled', 'actql-sdk==0.0.7rc1']);
  assert.throws(() => pythonUvInstallCommand('patch', 'actql-sdk', '/selected/python'));
  assert.throws(() => pythonUvInstallCommand('0.0.7', 'actql-local-runtime' as Parameters<typeof pythonUvInstallCommand>[1], '/selected/python'));
});

test('Python uv consumer: actual fresh project and environment exclude shared caches, active venv and injected sources', () => {
  const env = pythonUvConsumerEnvironment({PATH: '/old', HOME: '/old', UV_CACHE_DIR: '/shared',
    UV_INDEX: 'https://private', UV_PROJECT_ENVIRONMENT: '/old/venv', VIRTUAL_ENV: '/old/venv',
    UV_PYTHON: '/other/python', UV_CONFIG_FILE: '/old/uv.toml', LANG: 'C'}, '/fresh');
  assert.equal(env.PATH, ''); assert.equal(env.HOME, '/fresh/home'); assert.equal(env.UV_CACHE_DIR, '/fresh/uv-cache');
  assert.deepEqual(Object.keys(env).sort(), ['HOME', 'LANG', 'PATH', 'PIP_CONFIG_FILE', 'TEMP', 'TMP', 'TMPDIR', 'UV_CACHE_DIR'].sort());
  assert.equal(pythonUvProject('3.12'), '[project]\nname = "release-consumer-check"\nversion = "0.0.0"\nrequires-python = "==3.12.*"\ndependencies = []\n');
  assert.throws(() => pythonUvProject('3.12\n[tool.uv.sources]'));
});

test('Python uv consumer: enclosing workspace refuses before the new manager can mutate it', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-uv-ancestor-')); t.after(() => rm(root, {recursive: true}));
  await pythonUvProjectParents(join(root, 'new-consumer'));
  await writeFile(join(root, 'pyproject.toml'), '[tool.uv.workspace]\nmembers=["*"]\n');
  await assert.rejects(pythonUvProjectParents(join(root, 'new-consumer')), /enclosing project/u);
});

test('Python public consumer: physical destination refuses a source-parent alias or any existing state', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-python-consumer-path-')); t.after(() => rm(root, {recursive: true}));
  const source = join(root, 'source'), outside = join(root, 'outside'); await mkdir(source); await mkdir(outside);
  const alias = join(root, 'source-alias'); await symlink(source, alias);
  await assert.rejects(pythonConsumerDestination(join(alias, 'new-state'), [source]), /physically outside/u);
  await assert.rejects(pythonConsumerDestination(source, [source]), /physically outside/u);
  await assert.rejects(pythonConsumerDestination(outside, [source]), /already exists/u);
  assert.equal(await pythonConsumerDestination(join(outside, 'fresh'), [source]), join(await realpath(outside), 'fresh'));
});

test('Python public consumer selects identical SDK wheel bytes for Linux and Darwin', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-python-public-sdk-')); t.after(() => rm(root, {recursive: true}));
  const {descriptor, fetchPythonCandidateMetadata} = await writeInertSdkCandidate(join(root, 'original'), 'python3', {version: '0.0.3'});
  const request = {schemaVersion: 'actql-release-request/0.1', releaseId: 'synthetic-public-sdk', version: '0.0.3',
    source: {repository: 'https://github.com/actql/actql', commit: 'a'.repeat(40), branch: 'main'},
    targets: [{id: 'python', ecosystem: 'pypi', packages: ['actql-sdk'],
      platforms: ['linux-x64', 'darwin-arm64'], profiles: ['remote'], destination: 'https://upload.pypi.org/legacy/', channels: []}],
    notes: {summary: 'Inert public binding test', breakingChanges: [], migration: [], knownLimitations: []}};
  const policy: Parameters<typeof freezeReleaseSet>[0]['policy'] = {
    schemaVersion: 'actql-release-policy/0.1', allowedLines: ['0.0'], publicationAuthority: 'external-owner-approval-required'};
  const directory = join(root, 'fixed');
  const fixed = await freezeReleaseSet({request, policy, cohorts: [descriptor], destination: directory, fetchPythonCandidateMetadata});
  const selection = {directory, manifestSha256: fixed.sha256, targetId: 'python'};
  const linux = await verifyPythonPublicReleaseBinding(selection, 'linux-x64');
  const darwin = await verifyPythonPublicReleaseBinding(selection, 'darwin-arm64');
  assert.deepEqual(linux.plan, darwin.plan);
  assert.equal(linux.plan.artifacts.length, 1);
  assert.equal(linux.cohort.path, 'python/python-sdk-candidate.json');
  assert.match(linux.plan.artifacts[0].path, /actql_sdk-0\.0\.3-py3-none-any\.whl$/u);
  await assert.rejects(verifyPythonPublicReleaseBinding(selection, 'darwin-x64'), /outside the fixed SDK target/u);
  await assert.rejects(verifyPythonPublicReleaseBinding({...selection, manifestSha256: '0'.repeat(64)}, 'darwin-arm64'),
    /differs from the externally retained digest/u);
});
