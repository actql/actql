import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import assert from 'node:assert/strict';
import {after, before, test} from 'node:test';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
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

function savedInlineExecution(directory: string, originalRunCid: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    journal.exec('BEGIN');
    const original = journal.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = ? ORDER BY record_key`);
    const submissions = original.all('client_submitted_intents');
    assert.equal(submissions.length, 1);
    const {body, record_key: key} = submissions[0];
    assert.ok(body instanceof Uint8Array);
    const {intent, reference, run_admission} = JSON.parse(Buffer.from(body).toString('utf8'));
    assert.equal(typeof reference, 'string');
    assert.equal(JSON.parse(intent).kind, 'program');
    assert.equal(JSON.parse(run_admission).run_definition_cid, originalRunCid);
    const runs = original.all('client_runs');
    const publications = original.all('public_index');
    assert.equal(runs.length, 1);
    assert.equal(publications.length, 1);
    return {
      key, intent, reference, run_admission,
      runs, publications, decisions: original.all('client_run_execution_decisions'),
    };
  } finally { journal.close(); }
}


for (const {count, source} of [
  ...[1000, 10000, 10001, 100000].map(count => ({count, source: false})),
  {count: 100000, source: true},
]) {
  test(`ordinary ${source ? 'JSON Source ' : ''}numeric ${count} rows streams exact values across separate-process Saved with confirmed stop`, async () => {
    startedCases++;
    const scratch = await mkdtemp(join(tmpdir(), 'actql-numeric-scale-test-'));
    const directory = join(scratch, 'installation');
    let completed = false;
    try {
      const runtime = join(prepared.consumer, 'node_modules/@actql/local-node/_build/local-runtime');
      if (count === 100000) {
        await adoptValuesHost(directory, {resultNames: ['answer0'], numericRows: count, sourceFreeMaxWork: 30000000,
          requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824}}, runtime);
        const {native: {run}} = JSON.parse(await readFile(join(directory, 'source/run-installation.json'), 'utf8'));
        assert.equal(run.source_free.max_work, 30000000);
        assert.deepEqual(run.request_memory, {retained_bytes: 1073741824, execution_bytes: 1073741824});
      } else await adoptNativeLocalForTest({directory, runtime});
      const referencePath = join(scratch, 'original-run-reference.json');
      runNumericScalePhase(prepared, source ? 'produce-source' : 'produce', directory, referencePath, count);
      const reference = count === 100000 && !source ? await readFile(referencePath, 'utf8') : undefined;
      const runCid: string | undefined = reference === undefined ? undefined : JSON.parse(reference).runDefinitionCid;
      if (reference !== undefined) assert.match(runCid ?? '', /^sha256:[a-f0-9]{64}$/u);
      const original = runCid === undefined ? undefined : savedInlineExecution(directory, runCid);
      runNumericScalePhase(prepared, 'restore', directory, referencePath, count);
      if (runCid !== undefined) {
        assert.equal(await readFile(referencePath, 'utf8'), reference);
        assert.deepEqual(savedInlineExecution(directory, runCid), original);
      }
      completed = true;
      completedCases++;
    } finally {
      assertSourceRuntimeReceiptCurrent(coherence);
      if (completed) await rm(scratch, {recursive: true, force: true});
    }
  });
}
