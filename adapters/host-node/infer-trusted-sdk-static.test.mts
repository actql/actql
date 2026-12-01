import test from 'node:test';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {withUnselectedProviderEntry} from './infer-trusted-sdk-unselected.fixture.mjs';

const preload = fileURLToPath(new URL('./infer-trusted-node-preload.cjs', import.meta.url));
const fixture = fileURLToPath(new URL('../../packages/provider-ai-sdk/sdk-static-startup.fixture.mjs', import.meta.url));
for (const mode of ['current', 'foreign', 'registration', 'late', 'import-window', 'unselected-sdk']) {
  test(`selected SDK static module responsibility: ${mode}`, () => {
    const runChild = (entry: string) => spawnSync(process.execPath,
      [...(mode === 'late' ? [] : ['--require', preload]), entry, mode], {
        env: {PATH: process.env.PATH}, encoding: 'utf8', timeout: 10000,
        maxBuffer: 1024 * 1024,
      });
    const result = mode === 'unselected-sdk'
      ? withUnselectedProviderEntry(
        fileURLToPath(new URL('./infer-trusted-sdk-static.fixture.mjs', import.meta.url)), runChild)
      : runChild(fixture);
    assert.equal(result.error, undefined);
    assert.equal(result.signal, null);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout.trim()), {mode, checked: true,
      providerCalls: 0, physicalAcks: 0, actualCore: false,
      normalNumericProfile: null, publicE2E: 0});
  });
}
for (const value of ['', 'synthetic-unsupported-startup-input']) {
  test(`selected preload rejects a ${value === '' ? 'present empty' : 'nonempty'} ambient SDK input before SDK initialization`, () => {
    const result = spawnSync(process.execPath, ['--require', preload, fixture, 'ambient-sdk-refused'], {
      env: {PATH: process.env.PATH, OPENAI_BASE_URL: value},
      encoding: 'utf8', timeout: 10000, maxBuffer: 1024 * 1024,
    });
    assert.equal(result.error, undefined);
    assert.equal(result.signal, null);
    assert.equal(result.status, 1);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /InferTrustedStartupUnavailable/u);
    assert.equal(result.stderr.includes('synthetic-unsupported-startup-input'), false);
  });
}
