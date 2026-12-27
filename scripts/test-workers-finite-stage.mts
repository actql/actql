import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFile, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {buildFiniteRuntime} from '../adapters/workers/build.mjs';
import {finiteOriginalMaterials} from '../adapters/workers/finite-runtime-fixture.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const {metafile} = await buildFiniteRuntime();
assert(Object.hasOwn(metafile.inputs, '_build/workers/modules/finite_bridge.mjs'));
assert(!Object.hasOwn(metafile.inputs, '_build/workers/modules/bridge.mjs'));
const output = join(repository, '_build/workers');
const installation = await mkdtemp(join(output, 'finite-cold-'));
for (const name of ['finite-test-runtime.mjs', 'finite-runtime.mjs']) {
  await copyFile(join(output, name), join(installation, name));
}
await writeFile(join(installation, 'acceptance.mjs'), await readFile(join(repository,
  'scripts/fixtures/workers-finite-package-acceptance.mjs')));
const rows = [{id: 3}, {id: null}, {id: 3}, {id: 1}];
const input = finiteOriginalMaterials({rows, nullable: true});
await writeFile(join(installation, 'original.json'), JSON.stringify(input,
  (_, value) => typeof value === 'bigint' ? {bigint: String(value)} : value));
await writeFile(join(installation, 'smoke.mjs'), `
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createWorkersFiniteRuntime, workersFiniteArtifact} from './finite-test-runtime.mjs';
import {exerciseWorkersFinitePackage} from './acceptance.mjs';
const bytes = readFileSync(new URL('./finite-runtime.mjs', import.meta.url));
assert.deepEqual(workersFiniteArtifact, {
  componentCid: 'sha256:' + createHash('sha256').update(bytes).digest('hex'),
  componentBytes: bytes.length,
});
assert.doesNotMatch(bytes.toString(), /workersFiniteFixture|workers_conformance/);
globalThis.fetch = async () => { throw new Error('UnexpectedFiniteNetwork'); };
const input = JSON.parse(readFileSync('original.json', 'utf8'), (_, value) =>
  value && typeof value === 'object' && Object.keys(value).length === 1 &&
  typeof value.bigint === 'string' ? BigInt(value.bigint) : value);
const result = await exerciseWorkersFinitePackage(createWorkersFiniteRuntime, input);
assert.deepEqual(result.rows, ${JSON.stringify(rows)});
assert.equal(result.measurement.rowCount, 4);
assert.deepEqual(result.measurement.columnNullRows, [1]);
console.log(JSON.stringify({status: 'passed', ...workersFiniteArtifact,
  rows: result.rows.length, logicalRelationCid: result.identity.logicalRelationCid}));
`);
const smoke = spawnSync(process.execPath, ['smoke.mjs'], {cwd: installation,
  encoding: 'utf8', timeout: 60000});
assert.equal(smoke.status, 0, smoke.error?.message ?? smoke.stderr);
console.log(smoke.stdout.trim());
console.log(`Verified isolated Worker stage: ${installation}`);
