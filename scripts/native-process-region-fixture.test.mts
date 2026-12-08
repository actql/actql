import assert from 'node:assert/strict';
import {mkdtempSync, readdirSync, rmSync, statSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {nativeProcessRegionFixture} from './native-process-region-fixture.mjs';

test('process input preparation rejects another platform before acquiring inputs', () => {
  for (const [platform, arch] of [['linux', 'arm64'], ['darwin', 'x64']] as const) {
    assert.throws(() => nativeProcessRegionFixture('/unused', {
      platform, arch, execute() {assert.fail('No command before platform admission');},
    }), /Darwin arm64/u);
  }
});

test('process input preparation selects fresh original private backings only once', t => {
  const namespace = mkdtempSync(join(tmpdir(), 'actql-native-process-inputs-'));
  t.after(() => rmSync(namespace, {recursive: true, force: true}));
  const fixture = () => nativeProcessRegionFixture(namespace, {
    platform: 'darwin', arch: 'arm64', execute(command: string) {
      assert.equal(command, '/usr/bin/getconf');
      return '16384\n';
    },
  });
  const selected = fixture();
  const directory = join(namespace, 'process-region');
  assert.deepEqual(selected, {ACTQL_TEST_NATIVE_PROCESS_REGION_ROOT: directory});
  const names = ['prepared', 'capture-refusal', 'startup', 'process-channel-foreign',
    'process-channel-unstarted', 'process-channel-started', 'process-channel-pending',
    'process-channel-read-context'];
  assert.deepEqual(readdirSync(directory).sort(), names.map(name => name + '.backing').sort());
  assert.equal(statSync(directory).mode & 0o777, 0o700);
  for (const name of names) {
    const info = statSync(join(directory, name + '.backing'));
    assert.equal(info.mode & 0o777, 0o600);
    assert.equal(info.size, 64 * 16384);
  }
  assert.throws(fixture, {code: 'EEXIST'});
});
