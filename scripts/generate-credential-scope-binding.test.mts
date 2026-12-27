import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdtempSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const cli = 'scripts/generate-credential-scope-binding.mjs';
const credentialHeaders = 'adapters/host-common/credential-http-reserved.generated.mts';
const cliInputs = [cli, 'src/connector_io/credential_admission.mbt', credentialHeaders];

test('actual prepack freshness CLI preserves machine stdout and reports its diagnostic on stderr', () => {
  const before = cliInputs.map(path => readFileSync(join(root, path), 'utf8'));
  const result = spawnSync(process.execPath, [join(root, cli), '--check'], {
    cwd: join(root, 'packages/local-node'), encoding: 'utf8', timeout: 30000,
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.signal, null);
  assert.equal(result.stdout, '', 'npm pack --json owns stdout');
  assert.match(result.stderr, /^Credential headers match their Owner$/mu);
  assert.deepEqual(cliInputs.map(path => readFileSync(join(root, path), 'utf8')), before,
    'The actual --check command must remain read-only');
});

test('actual stale freshness CLI remains nonzero and cannot emit success or rewrite its binding', () => {
  const scratch = realpathSync(mkdtempSync(join(tmpdir(), 'credential-scope-cli-')));
  try {
    for (const path of cliInputs) {
      const target = join(scratch, path);
      mkdirSync(dirname(target), {recursive: true});
      writeFileSync(target, readFileSync(join(root, path)));
    }
    const target = join(scratch, credentialHeaders);
    const original = readFileSync(target, 'utf8');
    const stale = original.replace('"cookie",', '');
    assert.notEqual(stale, original, 'The independent mutation must remove a reserved header');
    writeFileSync(target, stale);
    const result = spawnSync(process.execPath, [join(scratch, cli), '--check'], {
      cwd: scratch, encoding: 'utf8', timeout: 30000,
    });
    assert.notEqual(result.status, 0);
    assert.equal(result.signal, null);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /CredentialHeaderBindingStale/u);
    assert.doesNotMatch(result.stderr, /Credential headers match/u);
    assert.equal(readFileSync(target, 'utf8'), stale);
  } finally { rmSync(scratch, {recursive: true, force: true}); }
});
