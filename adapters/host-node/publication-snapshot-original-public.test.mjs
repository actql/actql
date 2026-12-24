import {execFile} from 'node:child_process';
import {mkdtemp, realpath, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';

const replay = fileURLToPath(new URL('../../scripts/fixtures/packed-sealed-result-replay.mjs', import.meta.url));
const client = new URL('../../packages/node/index.mjs', import.meta.url).href;
const run = promisify(execFile);

test('two adopted Local Runs independently publish and reopen equal sealed Results', {timeout: 60000}, async () => {
  const cwd = await realpath(await mkdtemp(join(tmpdir(), 'actql-equal-sealed-results-')));
  let passed = false;
  try {
    await adoptNativeLocalForTest({directory: join(cwd, 'sealed-result-state')});
    for (const phase of ['save', 'cold']) {
      const {stdout} = await run(process.execPath, [replay, phase, 'equal-outputs', client], {cwd, timeout: 30000});
      console.log(stdout.trimEnd());
    }
    passed = true;
  } finally {
    if (passed) await rm(cwd, {recursive: true, force: true});
    else console.error('Retained equal-output Result fixture at ' + cwd);
  }
});
