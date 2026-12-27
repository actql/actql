import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdtempSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {checkInstallationPreparationBinding, installationPreparationBindingPath}
  from './generate-credential-scope-binding.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const subjectPath = 'src/remote_credential/installation_preparation_subject.mbt';
const grantPath = 'src/remote_credential/installation_preparation_grant.mbt';
const declarationsPath = installationPreparationBindingPath.replace(/\.mjs$/u, '.d.mts');

const cli = 'scripts/generate-credential-scope-binding.mjs';
const cliInputs = [cli, 'src/connector_io/credential_admission.mbt',
  'adapters/host-common/credential-http-reserved.generated.mts',
  subjectPath, grantPath, installationPreparationBindingPath, declarationsPath];

test('actual prepack freshness CLI preserves machine stdout and reports its diagnostic on stderr', () => {
  const before = cliInputs.map(path => readFileSync(join(root, path), 'utf8'));
  const result = spawnSync(process.execPath, [join(root, cli), '--check'], {
    cwd: join(root, 'packages/local-node'), encoding: 'utf8', timeout: 30000,
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.signal, null);
  assert.equal(result.stdout, '', 'npm pack --json owns stdout');
  assert.match(result.stderr, /^Credential headers and installation preparation fields match their Owners$/mu);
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
    const target = join(scratch, installationPreparationBindingPath);
    const original = readFileSync(target, 'utf8');
    const stale = original.replace("  'principal',\n", '');
    assert.notEqual(stale, original, 'The independent mutation must remove its subject field');
    writeFileSync(target, stale);
    const result = spawnSync(process.execPath, [join(scratch, cli), '--check'], {
      cwd: scratch, encoding: 'utf8', timeout: 30000,
    });
    assert.notEqual(result.status, 0);
    assert.equal(result.signal, null);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /InstallationPreparationBindingStale/u);
    assert.doesNotMatch(result.stderr, /Credential headers and installation preparation fields match/u);
    assert.equal(readFileSync(target, 'utf8'), stale);
  } finally { rmSync(scratch, {recursive: true, force: true}); }
});


test('installation preparation fields refuse independently stale declarations', () => {
  const scratch = realpathSync(mkdtempSync(join(tmpdir(), 'installation-preparation-types-')));
  try {
    for (const path of [subjectPath, grantPath, installationPreparationBindingPath, declarationsPath]) {
      const target = join(scratch, path);
      mkdirSync(dirname(target), {recursive: true});
      writeFileSync(target, readFileSync(join(root, path)));
    }
    checkInstallationPreparationBinding(scratch);
    const types = join(scratch, declarationsPath);
    const original = readFileSync(types, 'utf8');
    const stale = original.replace('"principal"', '"foreignPrincipal"');
    assert.notEqual(stale, original);
    writeFileSync(types, stale);
    assert.throws(() => checkInstallationPreparationBinding(scratch), /InstallationPreparationDeclarationsStale/u);
    assert.equal(readFileSync(types, 'utf8'), stale);
  } finally { rmSync(scratch, {recursive: true, force: true}); }
});
