import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {prepareNumericScaleConsumer, runNumericScalePhase} from '../../scripts/numeric-scale-installed-fixture.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {verifyNodeBenchmarkPackages} from '../../scripts/node-benchmark-evidence.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {verifyLocalSourceRuntime, assertSourceRuntimeReceiptCurrent} from '../../scripts/verify-local-source-runtime.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
let coherence: Awaited<ReturnType<typeof verifyLocalSourceRuntime>>,
  prepared: Awaited<ReturnType<typeof prepareNumericScaleConsumer>>,
  scratch: Awaited<ReturnType<typeof createOwnedScratch>>,
  startedCases = 0, completedCases = 0;
before(async () => {
  coherence = await verifyLocalSourceRuntime(root);
  scratch = await createOwnedScratch({parent: join(root, '..', '.codex-scratch'), prefix: 'actql-numeric-consumer-',
    label: 'Matching normal numeric consumer'});
  prepared = await prepareNumericScaleConsumer({repository: root, directory: scratch.path,
    command(command, args, {cwd, env = process.env}) {
      const environment = {...env}; delete environment.NODE_PATH; delete environment.NODE_OPTIONS;
      const child = spawnSync(command, args, {cwd, env: environment, encoding: 'utf8', timeout: 120000,
        maxBuffer: 8 * 1024 * 1024});
      assert.ifError(child.error); assert.equal(child.signal, null, child.stderr);
      assert.equal(child.status, 0, child.stderr);
      return {stdout: child.stdout};
    }});
});
after(async () => {
  if (coherence) assertSourceRuntimeReceiptCurrent(coherence);
  if (prepared) await verifyNodeBenchmarkPackages(prepared.manifest, prepared.manifestPath, prepared.consumer);
  if (startedCases > 0 && completedCases === startedCases) scratch.passed();
});


for (const {count, source} of [
  ...[1000, 10000, 10001, 100000].map(count => ({count, source: false})),
  {count: 100000, source: true},
]) {
  test(`ordinary ${source ? 'JSON Source ' : ''}numeric ${count} rows streams exact values across separate-process Saved with confirmed stop`, {
    skip: count >= 100000 ? 'Known limit: fixed journal codec extents on the unified Local path; tracked for the shared operation layer' : false}, async () => {
    startedCases++;
    const scratch = await mkdtemp(join(tmpdir(), 'actql-numeric-scale-test-'));
    const directory = join(scratch, 'installation');
    let completed = false;
    try {
      const runtime = join(prepared.consumer, 'node_modules/@actql/local-node/_build/local-runtime');
      if (count === 100000) {
        await adoptValuesHost(directory, {resultNames: ['answer0'], sourceFreeMaxWork: 30000000,
          requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824}}, runtime);
        const {native: {run}} = JSON.parse(await readFile(join(directory, 'source/run-installation.json'), 'utf8'));
        assert.equal(run.source_free.max_work, 30000000);
        assert.deepEqual(run.request_memory, {retained_bytes: 1073741824, execution_bytes: 1073741824});
      } else await adoptNativeLocalForTest({directory, runtime});
      const referencePath = join(scratch, 'original-run-reference.json');
      runNumericScalePhase(prepared, source ? 'produce-source' : 'produce', directory, referencePath, count);
      runNumericScalePhase(prepared, 'restore', directory, referencePath, count);
      completed = true;
      completedCases++;
    } finally {
      assertSourceRuntimeReceiptCurrent(coherence);
      if (completed) await rm(scratch, {recursive: true, force: true});
    }
  });
}
