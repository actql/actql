// Cold metadata verification must not load installed SDK/runtime dependencies.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFileSync, type SpawnSyncReturns} from 'node:child_process';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {writeInertPythonReleaseCohort} from './fixtures/release-python-wheels.mjs';

type CommandFailure = Pick<SpawnSyncReturns<string>, 'status' | 'stderr'>;

test('cold Python cohort verifier keeps complete wheel checks without SDK or site packages', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-cold-release-verifier-')), directory = join(root, 'cohort');
  t.after(() => rm(root, {recursive: true}));
  const python = execFileSync('python3', ['-E', '-S', '-c', 'import sys;print(sys.executable)'], {encoding: 'utf8'}).trim();
  await writeInertPythonReleaseCohort(directory, python);
  const args = ['-E', '-S', 'scripts/python_sdk_release.py', '--verify-directory', directory,
    '--source', 'a'.repeat(40), '--version', '0.0.7rc1'];
  const receipt = await readFile(join(directory, 'acceptance.json'));
  const wheel = join(directory, JSON.parse(receipt.toString('utf8')).wheel), original = await readFile(wheel);
  const verified: unknown = JSON.parse(execFileSync(python, args, {encoding: 'utf8', stdio: 'pipe'}));
  assert.deepEqual(verified, {manifest_sha256: createHash('sha256').update(receipt).digest('hex'), wheel_bytes: original.length});
  await writeFile(wheel, Buffer.concat([original, Buffer.from('changed')]));
  assert.throws(() => execFileSync(python, args, {encoding: 'utf8', stdio: 'pipe'}),
    failure => (failure as CommandFailure).status !== 0 &&
      (failure as CommandFailure).stderr.includes('Original SDK wheel digest mismatch'));
});
