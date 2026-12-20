import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {graphGraftSourceSuccesses} from './fixtures/graph-graft-source-input.mjs';
import {graphReachSourceSuccesses} from './fixtures/graph-reach-source-input.mjs';
import {inputStageResultSuccesses} from './fixtures/input-stage-result.mjs';
import {checkOriginalSnapshotCleanup} from './fixtures/graph-original-carrier-cleanup.mjs';

const packed = process.env.ACTQL_GRAPH_PACKED === '1';
const scratch = new URL(packed ? './failure-state/' : '../_build/graph-public-failure/', import.meta.url);
await mkdir(scratch, {recursive: true});

// Graph carriers, Graph-derived rows and input-stage Relations use the same Store.
const cases = process.env.ACTQL_TEST_INPUT_STAGE_RESULT_ONLY === '1' ? [
  {family: 'input-only-relation', failure: 'seal' as const, task: 0, sample: inputStageResultSuccesses[0]},
] : [
  {family: 'carrier', failure: 'seal' as const, task: 3, sample: graphGraftSourceSuccesses[0]},
  {family: 'relation', failure: 'append' as const, task: 3,
    sample: graphReachSourceSuccesses.find(sample => sample.name === 'graph-reach-json-connected-out')},
];
assert(cases.every(value => value.sample?.format === 'json'));
for (const mode of ['local', 'remote'] as const) for (const {family, failure, task, sample} of cases) {
  test(`Graph ${family} ${failure} keeps public cleanup custody (${mode})`,
    {timeout: 60_000}, async t => {
      const directory = await mkdtemp(fileURLToPath(new URL(`${family}-${mode}-`, scratch)));
      t.diagnostic(`Public Graph failure evidence: ${directory}`);
      const adopted = packed
        ? fileURLToPath(new URL(`./snapshot-failure-adopted/${family}-${mode}`, import.meta.url))
        : join(directory, 'adopted');
      if (!packed) {
        const {openNativeGraphSourceHost} = await import('./fixtures/native-graph-source-host.mjs');
        await openNativeGraphSourceHost({sourceOnly: true,
          installation: fileURLToPath(new URL('../', import.meta.url)),
          stateDirectory: adopted, cases: [sample!], observeDispatch() {}}, async () => {});
      }
      await checkOriginalSnapshotCleanup(t, mode, adopted, sample!, task, failure, mode === 'remote' ? async () => {
        if (packed) {
          const read = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
          return {ca: await read('ca.crt'), siteKey: await read('site.key'), siteCertificate: await read('site.crt')};
        }
        const {certificates} = await import('../adapters/site-node/https-test-certificates.mjs');
        return certificates(await mkdtemp(fileURLToPath(new URL('tls-', scratch))));
      } : undefined);
    });
}
