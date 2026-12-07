import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import type {BinaryLike} from 'node:crypto';
import type {Stats} from 'node:fs';
import {copyFile, lstat, mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {verifyReleaseSet} from './release-set.mjs';
import {observePythonReleaseTarget} from './release-registry.mjs';
import {pythonReleaseInstallSelection, pythonPublicConsumerEnvironment, pythonInstallCommand, pythonConsumerDestination,
  pythonUvConsumerEnvironment, pythonUvInstallCommand, pythonUvProject, pythonUvProjectParents, verifyPythonPublicReleaseBinding} from './release-public-install.mjs';

type PythonInstallRecord = {
  command: string; args: readonly string[]; pid: number | undefined; startedAt: string;
  stdout: string; stderr: string; code: number | null; signal?: NodeJS.Signals | null; endedAt?: string;
  spawnFailure?: string;
  terminationReason?: 'original-child-timeout' | 'output-limit';
};
type CohortVerification = {manifest_sha256: string};

const repository = fileURLToPath(new URL('../', import.meta.url));
const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

async function uvToolIdentity(path: string) {
  const actual = await realpath(path), before = await lstat(actual);
  assert(before.isFile() && !before.isSymbolicLink() && (before.mode & 0o111) !== 0 && before.size <= 128 * 1024 * 1024);
  const bytes = await readFile(actual), after = await lstat(actual);
  const stamp = (value: Stats) => [value.dev, value.ino, value.size, value.mode, value.mtimeMs, value.ctimeMs];
  assert.deepEqual(stamp(after), stamp(before)); assert.equal(bytes.length, before.size);
  return {path, actual, stamp: stamp(before), sha256: sha(bytes)};
}

export async function runPythonReleaseInstall(args: string[]) {
  const selection = pythonReleaseInstallSelection(args);
  const actualPlatform = `${process.platform}-${process.arch}`;
  const {fixed, target, cohort, plan} = await verifyPythonPublicReleaseBinding(selection, actualPlatform);
  const root = await pythonConsumerDestination(selection.consumer, [repository, selection.directory]);
  if (selection.manager === 'uv') await pythonUvProjectParents(root);
  await mkdir(root, {mode: 0o700}); // Fresh or fail, never restore an earlier Run.
  const records: PythonInstallRecord[] = [];
  const originalFixture = join(repository, 'scripts/fixtures/python-sdk-installed-https.py');
  const fixtureHelpers = join(repository, 'packages/python-sdk/tests/fixtures.py');
  const auditor = join(root, 'python_sdk_release.py'); await copyFile(join(repository, 'scripts/python_sdk_release.py'), auditor);
  const run = async (command: string, args: readonly string[], cwd: string, env: NodeJS.ProcessEnv) => {
    let record!: PythonInstallRecord;
    await new Promise<void>((resolveRun, rejectRun) => {
      const child = spawn(command, args, {cwd, env, stdio: ['ignore', 'pipe', 'pipe']});
      record = {command, args, pid: child.pid, startedAt: new Date().toISOString(), stdout: '', stderr: '', code: null};
      records.push(record); let bytes = 0;
      const timer = setTimeout(() => {record.terminationReason = 'original-child-timeout'; child.kill('SIGTERM');}, 180_000);
      child.stdout.on('data', chunk => {
        bytes += chunk.length; if (bytes > 8 * 1024 * 1024) {record.terminationReason = 'output-limit'; child.kill('SIGTERM'); return;}
        record.stdout += chunk.toString();
      });
      child.stderr.on('data', chunk => {
        bytes += chunk.length; if (bytes > 8 * 1024 * 1024) {record.terminationReason = 'output-limit'; child.kill('SIGTERM');}
        else record.stderr += chunk.toString();
      });
      child.once('error', failure => {record.spawnFailure = failure.message;});
      child.once('close', async (code, signal) => {
        clearTimeout(timer); Object.assign(record, {code, signal, endedAt: new Date().toISOString()});
        try {
          await writeFile(join(root, `command-${records.length}.json`), `${JSON.stringify(record, null, 2)}\n`, {flag: 'wx', mode: 0o600});
          assert.equal(code, 0, record.stderr); assert(!record.terminationReason && !record.spawnFailure);
          resolveRun();
        } catch (failure) {rejectRun(failure);}
      });
    });
    return record;
  };
  const setupEnv = pythonPublicConsumerEnvironment(process.env, root, selection.python);
  for (const path of [setupEnv.HOME, setupEnv.TMPDIR]) await mkdir(path, {mode: 0o700});
  let uvTool: (Awaited<ReturnType<typeof uvToolIdentity>> & {version?: string}) | null = null, uvMinor: string | null = null;
  if (selection.manager === 'uv') {
    uvTool = await uvToolIdentity(selection.uv!);
    const version = await run(selection.uv!, ['--version'], root, pythonUvConsumerEnvironment(process.env, root));
    assert.match(version.stdout, /^uv [0-9]+\.[0-9]+\.[0-9]+(?: \([^\r\n]+\))?\n$/u); assert.equal(version.stderr, '');
    uvTool.version = version.stdout.trim();
    const minor = await run(selection.python, ['-I', '-B', '-c',
      "import sys;print(str(sys.version_info.major)+'.'+str(sys.version_info.minor))"], root, setupEnv);
    uvMinor = minor.stdout.trim(); pythonUvProject(uvMinor);
  }
  const platform = await run(selection.python, ['-I', '-B', '-c',
    "import platform,sys;print({('darwin','arm64'):'darwin-arm64',('linux','x86_64'):'linux-x64'}.get((sys.platform,platform.machine()),'unsupported'))"],
  root, setupEnv);
  assert.equal(platform.stdout, actualPlatform + '\n', 'Selected Python interpreter differs from the actual consumer platform');
  const verification = await run(selection.python, ['-E', '-s', '-B', join(repository, 'scripts/python_sdk_release.py'),
    '--verify-directory', dirname(join(selection.directory, cohort.path)), '--source', fixed.manifest.request.source.commit,
    '--version', fixed.manifest.release.pythonVersion], root, setupEnv);
  const verified: CohortVerification = JSON.parse(verification.stdout);
  assert.equal(verified.manifest_sha256, cohort.sha256);
  const observe = () => observePythonReleaseTarget(selection.directory, fixed.sha256, target.id);
  const initial = await observe();
  await writeFile(join(root, 'public-before.json'), `${JSON.stringify(initial, null, 2)}\n`, {flag: 'wx', mode: 0o600});
  assert(initial.observations.every(value => value.state === 'present'), 'Every original Python wheel must be public with exact bytes');
  const planPath = join(root, 'install-plan.json'), planBytes = Buffer.from(`${JSON.stringify(plan, null, 2)}\n`);
  await writeFile(planPath, planBytes, {flag: 'wx', mode: 0o600});
  const audits: unknown[] = [];
  const entry = 'actql-sdk';
  const consumer = join(root, entry); await mkdir(consumer, {mode: 0o700});
  const uv = selection.manager === 'uv';
  if (!uv) await run(selection.python, ['-I', '-B', '-m', 'venv', join(consumer, 'venv')], root, setupEnv);
  const python = join(consumer, uv ? '.venv/bin/python' : 'venv/bin/python');
  const env = pythonPublicConsumerEnvironment(process.env, consumer, python);
  for (const path of [env.HOME, env.TMPDIR]) await mkdir(path, {mode: 0o700});
  const report = join(consumer, uv ? 'uv.lock' : 'pip-report.json'), project = join(consumer, 'pyproject.toml');
  const verifyToolAbsence = () => run(python, ['-I', '-B', '-c', "import shutil;assert all(shutil.which(x) is None for x in ('node','npm','actql'))"], consumer, env);
  if (uv) {
    await writeFile(project, pythonUvProject(uvMinor!), {flag: 'wx', mode: 0o600});
    await run(selection.uv!, pythonUvInstallCommand(fixed.manifest.release.version, entry, selection.python), consumer,
      pythonUvConsumerEnvironment(process.env, consumer));
  } else {
    await verifyToolAbsence();
    await run(python, pythonInstallCommand(fixed.manifest.release.version, entry, report), consumer, env);
  }
  await verifyToolAbsence();
  const audit = async () => {
    const result = await run(python, ['-I', '-B', auditor, '--audit-installed', planPath,
      ...(uv ? ['--uv-lock', report, '--uv-project', project] : ['--pip-report', report]), '--entry', entry], consumer, env);
    const value: unknown = JSON.parse(result.stdout); audits.push(value); return value;
  };
  const originalAudit = await audit();
  const fixture = join(consumer, 'installed.py'); await copyFile(originalFixture, fixture);
  const helpers = join(consumer, 'fixtures.py'); await copyFile(fixtureHelpers, helpers);
  await run(python, ['-I', '-B', fixture, fixed.manifest.release.pythonVersion, helpers, '/usr/bin/openssl'], consumer, env);
  assert.deepEqual(await audit(), originalAudit, 'Original manager evidence or installed payload changed during consumption');
  await verifyToolAbsence();
  const after = await observe();
  await writeFile(join(root, 'public-after.json'), `${JSON.stringify(after, null, 2)}\n`, {flag: 'wx', mode: 0o600});
  assert(after.observations.every(value => value.state === 'present'));
  await verifyReleaseSet(selection.directory, {expectedSha256: fixed.sha256});
  assert.deepEqual(await readFile(planPath), planBytes);
  if (uvTool) {
    const {version, ...identity} = uvTool;
    assert.deepEqual(await uvToolIdentity(selection.uv!), identity, 'Selected uv executable changed');
  }
  const result = {schemaVersion: 'actql-python-public-install/0.1', manifestSha256: fixed.sha256, targetId: target.id,
    sourceSha: fixed.manifest.request.source.commit, packageVersion: fixed.manifest.release.version,
    cohortManifestSha256: cohort.sha256,
    manager: selection.manager, uvTool,
    platform: actualPlatform, publicRegistry: 'https://pypi.org/simple', fixtureSha256: sha(await readFile(originalFixture)),
    nodeFreeConsumer: true, audits, records, qualification: 'Installed SDK HTTPS fixture and exact public wheel audit; no approval or publication authority'};
  await writeFile(join(root, 'result.json'), `${JSON.stringify(result, null, 2)}\n`, {flag: 'wx', mode: 0o600});
  return result;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url))
  console.log(JSON.stringify(await runPythonReleaseInstall(process.argv.slice(2)), null, 2));
