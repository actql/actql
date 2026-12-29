import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readdir, readFile, symlink, writeFile} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {DatabaseSync} from 'node:sqlite';

const here = dirname(fileURLToPath(import.meta.url));
const plan = JSON.parse(await readFile(join(here, 'selection.json')));
if (process.argv[2] === '--plan') {
  console.log(JSON.stringify(plan, null, 2));
} else {
  await launch();
}

async function json(path, value) {
  await writeFile(path, JSON.stringify(value, null, 2) + '\n', {flag: 'wx'});
}

async function linkContents(from, to, exclusions) {
  await mkdir(to, {recursive: true});
  for (const entry of await readdir(from)) {
    if (!exclusions.includes(entry)) await symlink(join(from, entry), join(to, entry));
  }
}

async function launch() {
  const [action, installedConsumer, savedFixtureRoot] = process.argv.slice(2);
  assert(action === '--run' && installedConsumer && savedFixtureRoot,
    'Use --plan, or --run CONSUMER SAVED_FIXTURE_ROOT on the selected native Linux runner.');
  assert.equal(process.platform, plan.platform);
  assert.equal(process.arch, plan.architecture);
  assert.equal(process.versions.node, plan.nodeVersion);
  const consumer = resolve(installedConsumer);
  const fixtureRoot = resolve(savedFixtureRoot);
  const originalFixtures = join(fixtureRoot, 'scripts', 'fixtures');
  for (const [name, digest] of Object.entries(plan.fixtureInputs)) {
    const data = await readFile(join(originalFixtures, name));
    assert.equal(createHash('sha256').update(data).digest('hex'), digest, name);
  }
  const cohort = spawnSync('python3', [join(here, 'cohort.py'), 'verify', consumer], {encoding: 'utf8'});
  assert.ifError(cohort.error);
  assert.equal(cohort.status, 0, cohort.stderr);
  const output = resolve(process.env.ACTQL_TABLE111_OUTPUT ?? here);
  const trial = join(output, 'trial-1');
  await mkdir(output, {recursive: true});
  await mkdir(trial);
  await json(join(trial, 'cohort.json'), JSON.parse(cohort.stdout));
  const overlay = join(trial, 'fixture');
  await linkContents(fixtureRoot, overlay, ['scripts']);
  await linkContents(join(fixtureRoot, 'scripts'), join(overlay, 'scripts'), ['fixtures']);
  const fixtures = join(overlay, 'scripts', 'fixtures');
  await linkContents(originalFixtures, fixtures, ['installed-project-file-store.mjs']);
  const inventoryDriver = join(fixtures, 'installed-project-file-store.mjs');
  await copyFile(join(originalFixtures, 'installed-project-file-store.mjs'), inventoryDriver);
  const patch = spawnSync('patch', ['--batch', inventoryDriver, join(here, 'fixture-overlay.patch')], {encoding: 'utf8'});
  assert.ifError(patch.error);
  assert.equal(patch.status, 0, patch.stderr || patch.stdout);
  const {checkInstalledProjectFileStore, projectFileStoreInventorySelections} =
    await import(pathToFileURL(inventoryDriver));
  const sdkCases = plan.inventory.filter(name => name.startsWith('sdk-'));
  assert.deepEqual(sdkCases, ['sdk-82', 'sdk-101']);
  assert(sdkCases.every(name => projectFileStoreInventorySelections.includes(name)));
  const {projectFileStoreInventoryAcceptance} =
    await import(pathToFileURL(join(fixtures, 'project-file-store-inventory-cases.mjs')));
  assert.equal(projectFileStoreInventoryAcceptance.budgetBytes, plan.publicationBytes);
  assert.equal(projectFileStoreInventoryAcceptance.captureTimeoutMs, plan.sdkWaitMs);
  const {admitInstalledNativeArtifact} =
    await import(pathToFileURL(join(overlay, 'scripts', 'native-cli-artifact-reader.mjs')));
  const platformPackage = join(consumer, 'node_modules', '@actql', 'cli-linux-x64-gnu');
  const artifact = await admitInstalledNativeArtifact(platformPackage, plan.sourceSha);
  const sdkRuntime = await readFile(join(consumer, 'node_modules', '@actql', 'local-node',
    '_build', 'local-runtime', 'local-runtime.json'));
  assert.equal(createHash('sha256').update(sdkRuntime).digest('hex'), artifact.localRuntime.sha256);
  const cli = join(consumer, 'node_modules', 'actql', 'bin', 'actql.mjs');
  const policy = await adoptStandardPolicy(trial, cli);
  process.env.ACTQL_TABLE111_POLICY = policy;

  const earlyObserver = join(consumer, 'table111-observe-terminated-inventory.mjs');
  await copyFile(join(here, 'observe-terminated-inventory.mjs'), earlyObserver);
  let incomplete = false;
  for (const inventory of sdkCases) {
    try {
      if (!await runCase(inventory)) incomplete = true;
    } catch (error) {
      incomplete = true;
      await json(join(trial, inventory + '.json'), {
        inventory, candidate: plan.sourceSha, outcome: 'failed', failureStage: 'observation',
        failureKind: error instanceof assert.AssertionError ? 'AssertionError' : 'ObservationUnavailable',
      });
    }
  }
  process.exitCode = incomplete ? 1 : 0;

  async function runCase(inventory) {
    const size = Number(inventory.split('-')[1]);
    const root = join(trial, inventory);
    await mkdir(root);
    const report = [];
    let failure;
    try {
      await checkInstalledProjectFileStore({root, artifact, consumer, platformPackage, cli, report, inventory});
    } catch (error) {
      failure = String(error.stack ?? error);
    }
    const installation = join(root, 'sdk', 'project-file-store-' + size + 'rows-one-listing', 'installation');
    const attempts = report.filter(entry => entry.label === 'submit' && entry.pid > 0);
    const raw = {
      inventory, candidate: plan.sourceSha, runtimeSha: artifact.localRuntime.sha256,
      outcome: failure ? 'failed' : 'passed', failure, report, physical: await observe(installation),
    };
    await json(join(trial, inventory + '-raw.json'), raw);
    assert.equal(attempts.length, 1, inventory);
    const original = parseReport(attempts[0]?.stdout);
    const approved = report.find(entry => entry.label === 'approve' && entry.pid > 0);
    const cold = report.find(entry => entry.label === 'cold' && entry.pid > 0);
    let early;
    if (failure && original?.ref && !cold) {
      early = await observeChild(earlyObserver, trial, inventory + '-early-cold', size);
    }
    const receiptCheck = await observeChild(join(here, 'verify-file-receipts.mjs'), trial, inventory + '-receipt-identity', size);
    const receipts = receiptCheck.report;
    const fullReceipts = receiptCheck.ok && receipts?.receipt === size && receipts?.generation === size && receipts?.original === size;
    const passed = !failure && fullReceipts;
    const end = report.findLast(entry => entry.label && entry.pid > 0);
    const endState = parseReport(end?.stdout)?.state;
    const coldControl = early?.report;
    const state = endState ?? parseReport(approved?.stdout)?.state ?? original?.state;
    const rejection = endState?.terminal_error?.code ?? (end?.stderr ?? '').match(/\bACTQL_E_[A-Z_]+\b/u)?.[0]
      ?? coldControl?.failed?.code ?? state?.terminal_error?.code;
    await json(join(trial, inventory + '.json'), {
      inventory, candidate: plan.sourceSha, runtimeSha: artifact.localRuntime.sha256,
      outcome: passed ? 'passed' : 'failed',
      failureStage: failure ? (end?.label ?? 'setup') : passed ? undefined : 'receipts',
      publicRefusal: failure ? (rejection ?? null) : undefined,
      runId: coldControl?.runId ?? state?.run_id,
      status: coldControl?.status ?? state?.status,
      revision: coldControl?.revision ?? state?.revision,
      physicalStop: coldControl?.stop ?? state?.control?.physical_stop,
      resultAvailable: coldControl?.resultAvailable ?? state?.result_available,
      submitPid: attempts[0].pid, approvePid: approved?.pid, coldPid: cold?.pid ?? coldControl?.coldPid,
      beforeApprovalWrites: approved ? 0 : undefined,
      receiptIdentity: {...receipts, matchedExpected: fullReceipts},
      resultRows: passed ? parseReport(cold?.stdout)?.rows?.length : undefined,
      additionalWrites: passed ? 0 : coldControl?.addedWrites,
      additionalStarts: passed ? 0 : coldControl?.addedStarts,
      physicalWrites: coldControl?.physicalWrites ?? raw.physical.destination?.filter(name => name !== 'existing.txt').length,
      reservedPublicationBytes: raw.physical.payload?.reduce((total, row) => total + row.bytes, 0),
      sealedPublicationBytes: raw.physical.sealed?.reduce((total, bytes) => total + bytes, 0),
      capturedContent: raw.physical.records?.filter(row => row.namespace === 'captured_content')
        .reduce((total, row) => total + row.n, 0),
      observedCold: !!cold || early?.ok === true,
    });
    return passed;
  }
}

async function adoptStandardPolicy(trial, cli) {
  const cwd = join(trial, 'standard-policy');
  const home = join(cwd, 'home');
  await mkdir(home, {recursive: true, mode: 0o700});
  await mkdir(join(cwd, 'input'));
  await writeFile(join(cwd, 'input', 'records.csv'), 'id\n1\n');
  await json(join(cwd, 'actql.config.json'), {version: 'actql-config/0.1', connectors: './connectors.json',
    model_tasks: './model-tasks.json', state_dir: './.actql'});
  await json(join(cwd, 'model-tasks.json'), {version: 'actql-model-tasks/0.1', tasks: {}, providers: {}});
  await json(join(cwd, 'connectors.json'), {version: 'actql-connectors/0.1', connections: {source: {
    connector: 'local', root: './input', tables: {records: {path: 'records.csv',
      columns: {id: 'int64'}, key: ['id']}},
  }}});
  const child = spawnSync(process.execPath, [cli, 'adopt'], {cwd, env: {...process.env, HOME: home},
    encoding: 'utf8', timeout: plan.phaseTimeoutMs});
  await json(join(cwd, 'adopt.json'), {pid: child.pid, status: child.status, stdout: child.stdout, stderr: child.stderr});
  assert.ifError(child.error);
  assert.equal(child.status, 0, child.stderr);
  const store = new DatabaseSync(join(cwd, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const read = filename => JSON.parse(store.prepare(
      "SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace='client_local_settings' AND record_key=?",
    ).get('file:' + filename + '.json').body);
    const sdkLimit = read('sdk-read').max_bytes;
    const fileLimit = read('file-read').native.result_read.max_bytes;
    const {bytes} = store.prepare(
      "SELECT coalesce(sum(reserved_bytes),0) AS bytes FROM actql_capacity WHERE namespace='publication_payload'",
    ).get();
    assert.equal(sdkLimit, plan.publicationBytes);
    assert.equal(fileLimit, sdkLimit);
    assert.equal(bytes, 0);
    const path = join(cwd, 'policy.json');
    await json(path, {resultPayloadBytes: sdkLimit, readBytes: fileLimit, initialReservedBytes: bytes});
    return path;
  } finally {
    store.close();
  }
}

function parseReport(stdout) {
  try { return JSON.parse(stdout); } catch { return undefined; }
}

async function observeChild(script, trial, label, size) {
  const child = spawnSync(process.execPath, [script, trial, String(size)],
    {encoding: 'utf8', timeout: plan.phaseTimeoutMs});
  await json(join(trial, label + '-process.json'), {
    pid: child.pid, status: child.status, error: child.error?.message, stdout: child.stdout, stderr: child.stderr,
  });
  return {ok: child.status === 0, report: parseReport(child.stdout)};
}

async function observe(installation) {
  try {
    const config = JSON.parse(await readFile(join(installation, 'source', 'run-installation.json'))).native.run;
    assert.equal(config.result_payload_bytes, plan.publicationBytes);
    assert.equal(config.store_capacity_bytes, plan.publicationBytes);
    assert.equal(config.store_record_bytes, plan.storeRecordBytes);
    assert.deepEqual(config.request_memory, {execution_bytes: plan.publicationBytes, retained_bytes: plan.publicationBytes});
    const destination = await readdir(join(installation, 'destination'));
    const db = new DatabaseSync(join(installation, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const records = db.prepare("SELECT namespace, revision, count(*) AS n FROM actql_records WHERE namespace IN " +
        "('captured_content','client_runs','client_effect_ledger_entries','client_effect_response_meta'," +
        "'client_effect_row_receipt','publication_payload','publication_contract') GROUP BY namespace, revision").all();
      const payload = db.prepare("SELECT reserved_bytes AS bytes FROM actql_capacity WHERE namespace = 'publication_payload'").all();
      const sealed = db.prepare("SELECT CAST(body AS TEXT) AS body FROM actql_records WHERE namespace='publication_payload'").all()
        .map(row => JSON.parse(row.body)).filter(row => row.state === 'sealed').map(row => Number(row.actual_bytes));
      return {config, records, payload, sealed, destination: destination.sort()};
    } finally {
      db.close();
    }
  } catch (error) {
    if (error.code === 'ENOENT') return {unavailable: error.message};
    throw error;
  }
}
