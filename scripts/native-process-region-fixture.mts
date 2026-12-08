// Fresh descriptors for the remaining process/channel retirement fixtures.
import assert from 'node:assert/strict';
import {execFileSync, type ExecFileSyncOptionsWithStringEncoding} from 'node:child_process';
import {closeSync, ftruncateSync, mkdirSync, openSync} from 'node:fs';
import {join} from 'node:path';

const labels = ['prepared', 'capture-refusal', 'startup', 'process-channel-foreign',
  'process-channel-unstarted', 'process-channel-started', 'process-channel-pending',
  'process-channel-read-context'];

type ProcessRegionOptions = {
  execute?: (command: string, args: readonly string[], options: ExecFileSyncOptionsWithStringEncoding) => string;
  platform?: NodeJS.Platform;
  arch?: NodeJS.Architecture;
};

export function nativeProcessRegionFixture(namespace: string, {
  execute = execFileSync, platform = process.platform, arch = process.arch,
}: ProcessRegionOptions = {}) {
  assert.equal(platform, 'darwin', 'Existing process fixture requires Darwin arm64');
  assert.equal(arch, 'arm64', 'Existing process fixture requires Darwin arm64');
  const page = Number(execute('/usr/bin/getconf', ['PAGESIZE'],
    {encoding: 'utf8', timeout: 5000, maxBuffer: 65536}).trim());
  const backingBytes = 64 * page;
  assert(Number.isSafeInteger(backingBytes) && Number.isSafeInteger(page) && page > 0);
  const directory = join(namespace, 'process-region');
  mkdirSync(directory, {mode: 0o700});
  for (const label of labels) {
    const fd = openSync(join(directory, label + '.backing'), 'wx', 0o600);
    try { ftruncateSync(fd, backingBytes); } finally { closeSync(fd); }
  }
  return {ACTQL_TEST_NATIVE_PROCESS_REGION_ROOT: directory};
}
