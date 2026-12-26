import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {parse} from 'yaml';
import {readNodeLocalRuntime} from '../adapters/host-node/local-files-native.mjs';
import {workflowCommands} from './fixtures/workflow-commands.fixture.mjs';
import {nativeCliPlatforms} from './native-cli-package-inputs.mjs';

type Step = {run?: string; env?: Record<string, string>; with?: Record<string, string>};
const job: {needs: string[]; steps: Step[]; env: Record<string, string>} =
  parse(readFileSync(new URL('../.github/workflows/release-candidate.yml', import.meta.url), 'utf8')).jobs['node-packages'];
const artifactId = '${{ needs.native-packages.outputs.artifact-id }}';
const manifestHash = '${{ needs.native-packages.outputs.manifest-sha256 }}';
const platforms = Object.keys(nativeCliPlatforms).sort();

function scratch(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), 'actql-node-local-runtime-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  return root;
}

function succeeds(step: Step, env: NodeJS.ProcessEnv) {
  assert(step.run);
  const result = spawnSync('bash', ['-eo', 'pipefail', '-c', step.run],
    {encoding: 'utf8', timeout: 10000, env: {...process.env, ...env}});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  return result.status === 0;
}

test('one Node pack stages both same-run originals separately and exposes only the Linux adopter', t => {
  const {steps} = job, fixture = workflowCommands(t, ['node']);
  assert(job.needs.includes('native-packages'));
  const ids = steps.find(step => step.env?.NATIVE_ARTIFACT === artifactId)!;
  const download = steps.find(step => step.with?.['artifact-ids'] === artifactId)!;
  const binding = steps.find(step => step.env?.MANIFEST_SHA256 === manifestHash)!;
  const stage = steps.find(step => step.env?.LOCAL_MANIFEST_SHA256 === manifestHash)!;
  const pack = steps.find(step => step.run?.includes('scripts/packed-client-packages.mjs'))!;
  const order = [ids, download, binding, stage, pack].map(step => steps.indexOf(step));
  assert(order.every((index, i) => index > (order[i - 1] ?? -1)));
  assert.equal(download.with?.['run-id'], '${{ github.run_id }}');
  for (const id of ['12', '11', '13', '', 'latest', '1;true']) {
    assert.equal(succeeds(ids, {NATIVE_ARTIFACT: id, LINUX_ARTIFACT: '11', DARWIN_ARTIFACT: '13'}), id === '12');
  }
  const digest = 'e'.repeat(64), output = join(fixture.root, 'github-env');
  const capture = fixture.run(stage.run!, {env: {GITHUB_ENV: output, LOCAL_MANIFEST_SHA256: digest},
    keys: ['ACTQL_TEST_NATIVE_LOCAL_CLI']});
  assert.equal(capture.status, 0, capture.stderr);
  const release = download.with!.path.replace('${{ runner.temp }}', fixture.root);
  const entries = capture.calls.filter(call => call.argv[0] === 'scripts/stage-node-local-runtime.mjs');
  assert.deepEqual(entries.map(call => call.argv[3]).sort(), platforms);
  for (const {argv, env} of entries) {
    const [, root, pin, platform, target] = argv;
    assert.equal(root, release);
    assert.equal(pin, digest);
    assert.equal(target, join('packages/local-node/_build/local-runtime', platform));
    if (platform === 'linux-x64-gnu') {
      assert(env.ACTQL_TEST_NATIVE_LOCAL_CLI);
      assert.equal(readFileSync(output, 'utf8'), 'ACTQL_TEST_NATIVE_LOCAL_CLI=' + env.ACTQL_TEST_NATIVE_LOCAL_CLI + '\n');
    } else assert(!env.ACTQL_TEST_NATIVE_LOCAL_CLI);
  }
  mkdirSync(join(fixture.root, 'packages/local-node/_build/local-runtime'), {recursive: true});
  const overlay = fixture.run(stage.run!, {env: {GITHUB_ENV: output, LOCAL_MANIFEST_SHA256: digest}});
  assert.notEqual(overlay.status, 0);
  assert.deepEqual(overlay.calls, []);
});

test('the Node consumer rejects a different release digest, source, executable version or platform receipt', t => {
  const root = scratch(t);
  const binding = job.steps.find(step => step.env?.MANIFEST_SHA256 === manifestHash)!;
  assert.equal(binding.env?.CANDIDATE_SHA, '${{ needs.source.outputs.sha }}');
  assert.equal(job.env.SELECTED_VERSION, '${{ needs.source.outputs.package-version }}');
  const sourceSha = 'a'.repeat(40), version = '0.0.3', binarySha256 = 'b'.repeat(64);
  const artifacts = platforms.map((platform, index) => ({sourceSha, platform, packageVersion: version,
    binarySha256, binaryBytes: 1, localRuntime: {sha256: String(index).repeat(64)},
    packageVersionObservation: {argv: ['--version'], stdout: version + '\n', code: 0, signal: null,
      binarySha256, binaryBytes: 1, buildInputSha256: 'd'.repeat(64)}}));
  const manifest = {sourceSha, cohort: {packageVersion: version}, artifacts, platforms: Object.fromEntries(
    artifacts.map(item => [item.platform, {localRuntimeSha256: item.localRuntime.sha256}]))};
  const release = join(root, 'node-native-release');
  mkdirSync(release);
  function accepted(value = manifest, env: NodeJS.ProcessEnv = {}) {
    const bytes = JSON.stringify(value);
    writeFileSync(join(release, 'release.json'), bytes);
    return succeeds(binding, {RUNNER_TEMP: root, CANDIDATE_SHA: sourceSha, SELECTED_VERSION: version,
      MANIFEST_SHA256: createHash('sha256').update(bytes).digest('hex'), ...env});
  }
  assert(accepted());
  assert(!accepted(manifest, {MANIFEST_SHA256: '0'.repeat(64)}));
  assert(!accepted(manifest, {CANDIDATE_SHA: 'f'.repeat(40)}));
  assert(!accepted(manifest, {SELECTED_VERSION: '0.0.2'}));
  assert(!accepted({...manifest, artifacts: artifacts.slice(1)}));
  for (const delta of [{sourceSha: 'f'.repeat(40)}, {packageVersion: '0.0.2'}, {localRuntime: artifacts[1].localRuntime}]) {
    assert(!accepted({...manifest, artifacts: [{...artifacts[0], ...delta}, artifacts[1]]}));
  }
});

test('the Node runtime reader binds the current OS and never borrows another root or a direct overlay', async t => {
  const root = scratch(t);
  const base = join(root, '_build/local-runtime');
  const current = Object.entries(nativeCliPlatforms).find(([, p]) => p.os === process.platform && p.cpu === process.arch)?.[0];
  assert(current);
  const other = platforms.find(platform => platform !== current)!;
  const write = (directory: string, platform: string) => {
    mkdirSync(directory, {recursive: true});
    const artifact = JSON.stringify({platform, localRuntime: {path: 'local-runtime.json'}}) + '\n';
    writeFileSync(join(directory, 'artifact.json'), artifact);
    return {runtime: directory, artifact};
  };
  const read = () => readNodeLocalRuntime(root);
  const refused = {code: 'LocalFilesNativeUnavailable'};
  const direct = write(base, current);
  assert.deepEqual(await read(), direct);
  write(join(base, other), other);
  await assert.rejects(read(), refused);
  renameSync(join(base, 'artifact.json'), join(root, 'withheld'));
  await assert.rejects(read(), refused);
  const selected = join(base, current);
  write(selected, other);
  await assert.rejects(read(), refused);
  const expected = write(selected, current);
  assert.deepEqual(await read(), expected);
  renameSync(selected, join(root, 'saved'));
  symlinkSync(join(root, 'saved'), selected);
  await assert.rejects(read(), refused);
});
