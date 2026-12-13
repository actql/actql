import {spawnSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {assertTestExecution, nodeTestArguments} from '../../scripts/test-execution.mjs';
import './effect-crash-evidence.test.mjs';

const scratch = new URL('../../_build/effect-partial-refusal/', import.meta.url);
const childFile = fileURLToPath(new URL('./remote-checkpoint-host.test.mjs', import.meta.url));
await mkdir(scratch, {recursive: true});

test('failed reference Effect constructor keeps its real token through same cleanup retry', async t => {
  const root = await mkdtemp(join(scratch.pathname, 'constructor-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const hostRoot = join(root, 'host');
  await mkdir(hostRoot);
  const keys = Object.fromEntries(['reviewer', 'host'].map(name => [name,
    generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'})]));
  const keyPath = join(root, 'keys.json');
  await writeFile(keyPath, JSON.stringify(keys), {mode: 0o600});
  const args = nodeTestArguments(['--test', '--test-name-pattern',
    '^combined Effect constructor cleanup fixture$', childFile]);
  const {NODE_TEST_CONTEXT: _outerContext, ...childEnvironment} = process.env;
  const result = spawnSync(process.execPath, args, {
    cwd: new URL('../../', import.meta.url), encoding: 'utf8', timeout: 45_000,
    env: {...childEnvironment, ACTQL_TEST_HOST_CRASH_ROOT: hostRoot,
      ACTQL_TEST_HOST_CRASH_KEYS: keyPath, ACTQL_TEST_EFFECT_CONSTRUCTOR_FAILURE: '1'},
  });
  assertTestExecution('node', process.execPath, args, result);
});
