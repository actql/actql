import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {lstat, readFile, realpath, unlink, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {test} from 'node:test';
import {pathToFileURL} from 'node:url';
import {connect} from '@actql/local-node';
import {createHostObservationConnection} from '@actql/local-node/observation';

type ProjectScaffold = typeof import('../../packages/native-cli/lib/project-scaffold.mjs');
type Project = ReturnType<ProjectScaffold['scaffoldProject']>;

const [executable, installedScaffold] = process.argv.slice(2);
assert(executable && installedScaffold, 'Select the installed Native launcher and project scaffold');
const {scaffoldProject, projectInitialAdoptionArguments} = await import(pathToFileURL(installedScaffold).href) as ProjectScaffold;
const root = await realpath(process.cwd());
const program = await readFile(join(root, 'evidence-values.json'), 'utf8');
const adoptedBinding = /^(?:sha256:[a-f0-9]{64}){2}Asha256:[a-f0-9]{64}$/u;

function runNative(project: Project, args: readonly string[], refusal?: RegExp) {
  const result = spawnSync(executable!, args, {cwd: project.directory, encoding: 'utf8', timeout: 30_000});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, refusal === undefined ? 0 : 1, result.stderr);
  if (refusal !== undefined) assert.match(result.stderr.trim(), refusal);
}

function evidenceFiles(project: Project, directory: 'state' | 'checkpoints') {
  return {
    key: join(project.stateDirectory, directory, 'private-evidence.key'),
    binding: join(project.stateDirectory, directory, 'private-evidence-binding'),
  };
}

async function snapshot(path: string) {
  const {dev, ino, size, mode, mtimeNs, ctimeNs} = await lstat(path, {bigint: true});
  const body = await readFile(path);
  try {
    return {identity: {dev, ino, size, mode, mtimeNs, ctimeNs}, digest: createHash('sha256').update(body).digest('hex')};
  } finally {
    body.fill(0);
  }
}

async function requireUnchanged(path: string, original: Awaited<ReturnType<typeof snapshot>>) {
  const current = await snapshot(path);
  assert.deepEqual(current.identity, original.identity, `Changed file identity at ${path}`);
  assert.ok(current.digest === original.digest, `Changed file contents at ${path}`);
}

async function requireAdoptedBinding(path: string) {
  const body = await readFile(path);
  assert.equal(body.length, 214);
  assert.match(body.toString('latin1'), adoptedBinding);
  return body;
}

function connectNode(project: Project, configured: boolean) {
  const observation = configured ? {observation: createHostObservationConnection({deliver() {}})} : {};
  return connect({mode: 'local', owner: 'local', installation: {directory: project.stateDirectory, ...observation}});
}

test('Native refuses missing or corrupt Content binding without replacing evidence', async () => {
  for (const damage of ['missing', 'corrupt'] as const) {
    const project = scaffoldProject(join(root, 'native-' + damage));
    runNative(project, projectInitialAdoptionArguments(project));
    const input = join(project.directory, 'rows.json');
    await writeFile(input, program, {flag: 'wx'});
    const run = ['run', 'rows.json', '--format', 'json', '--json'];
    runNative(project, run);

    const {key, binding} = evidenceFiles(project, 'state');
    const originalKey = await snapshot(key);
    const original = await requireAdoptedBinding(binding);
    let corruptBinding: Awaited<ReturnType<typeof snapshot>> | undefined;
    if (damage === 'missing') {
      await unlink(binding);
    } else {
      // Retain the wire shape while changing the checksum.
      original[original.length - 1] = original.at(-1) === 48 ? 49 : 48;
      await writeFile(binding, original);
      corruptBinding = await snapshot(binding);
    }
    runNative(project, run, /:ContentEvidenceKeyUnavailable$/u);
    await requireUnchanged(key, originalKey);
    if (corruptBinding === undefined) await assert.rejects(lstat(binding), {code: 'ENOENT'});
    else await requireUnchanged(binding, corruptBinding);
  }
});

test('Native and Node refuse each other’s Local roots without replacing evidence', async () => {
  const native = scaffoldProject(join(root, 'native-writer'));
  runNative(native, projectInitialAdoptionArguments(native));
  const nativeFiles = evidenceFiles(native, 'state');
  await requireAdoptedBinding(nativeFiles.binding);
  const nativeKey = await snapshot(nativeFiles.key);
  const nativeBinding = await snapshot(nativeFiles.binding);

  for (const [writer, configured, nodeRefusal, nativeRefusal] of [
    ['canonical', false, 'LocalFileOriginalChanged', /: LocalRunInstallationRequired$/u],
    ['configured', true, 'LegacyHostRootFormat', /: LocalCommandPreparationUnavailable:retained-installation:adoption$/u],
  ] as const) {
    await assert.rejects(async () => {
      const wrongOwner = await connectNode(native, configured);
      await wrongOwner.close();
    }, {code: nodeRefusal});
    await requireUnchanged(nativeFiles.key, nativeKey);
    await requireUnchanged(nativeFiles.binding, nativeBinding);
    const foreignNode = evidenceFiles(native, 'checkpoints');
    await assert.rejects(lstat(foreignNode.key), {code: 'ENOENT'});
    await assert.rejects(lstat(foreignNode.binding), {code: 'ENOENT'});

    const node = scaffoldProject(join(root, 'node-' + writer));
    const owner = await connectNode(node, configured);
    try {
      if (configured) {
        const run = await owner.startSource(program, {format: 'json'});
        assert.equal((await run.wait()).status, 'succeeded');
      }
    } finally {
      await owner.close();
    }
    const nodeFiles = evidenceFiles(node, 'checkpoints');
    await requireAdoptedBinding(nodeFiles.binding);
    const nodeKey = await snapshot(nodeFiles.key);
    const nodeBinding = await snapshot(nodeFiles.binding);
    runNative(node, projectInitialAdoptionArguments(node), nativeRefusal);
    await requireUnchanged(nodeFiles.key, nodeKey);
    await requireUnchanged(nodeFiles.binding, nodeBinding);
    const foreignNative = evidenceFiles(node, 'state');
    await assert.rejects(lstat(foreignNative.key), {code: 'ENOENT'});
    await assert.rejects(lstat(foreignNative.binding), {code: 'ENOENT'});
  }
});
