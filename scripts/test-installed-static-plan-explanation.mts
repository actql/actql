// Use only the Native and Node packages already installed for the same commit.
import assert from 'node:assert/strict';
import {execFile, execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {mkdir, readFile, readdir, realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {basename, isAbsolute, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {adoptedDirectModelProfile} from './fixtures/direct-model-physical.fixture.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './fixtures/native-local-adoption.mjs';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {admitInstalledNativeArtifact} from './native-cli-artifact-reader.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {checkoutState} from './packed-client-packages.mjs';

const [consumer, platformPackage, sourceSha] = process.argv.slice(2);
assert(process.argv.length === 5 && isAbsolute(consumer) && isAbsolute(platformPackage));
const checkout = checkoutState(fileURLToPath(new URL('../', import.meta.url)));
assert(checkout.clean && checkout.revision === sourceSha, 'Use the exact clean acceptance source');
const artifact = await admitInstalledNativeArtifact(platformPackage, sourceSha);
const runtime = await realpath(join(consumer, 'node_modules/@actql/local-node/_build/local-runtime'));
const nodeArtifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
assert.equal(nodeArtifact.sourceSha, sourceSha);
assert.equal(nodeArtifact.localRuntime.sha256, artifact.localRuntime?.sha256);

const scratch = await createOwnedScratch({parent: await realpath(tmpdir()),
  prefix: 'actql-installed-static-views-', label: 'Installed static Plan and Explanation',
  digests: () => ['report.json']});
const report: object[] = [];
const project = join(scratch.path, 'project');
const home = join(scratch.path, 'home');
const key = join(scratch.path, 'key.pem');
const certificate = join(scratch.path, 'ca.pem');
const operator = join(home, '.config', 'actql');
await mkdir(operator, {recursive: true, mode: 0o700});
await writeFile(join(operator, 'host.json'), '{"version":"actql-host/0.1"}\n', {flag: 'wx'});
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', key, '-out', certificate,
  '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
  ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client'),
  ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
const scenario = 'direct-project-https';
const profile = adoptedDirectModelProfile(scenario);
let providerRequests = 0;
const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, (_, response) => {
  providerRequests++;
  response.writeHead(500).end();
});
const listening = once(provider, 'listening');
provider.listen(0, '127.0.0.1');
const execute = promisify(execFile);
async function invoke(args: string[], cwd: string) {
  const command = execute(process.execPath, args, {cwd, env, timeout: 30000});
  const {stdout} = await command;
  assert(command.child.pid);
  return {pid: command.child.pid, stdout};
}

const sdkViews = String.raw`
import {once} from 'node:events';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [project, entry, key, certificate, ...paths] = process.argv.slice(1);
process.chdir(project);
let host, listener, client, physicalStarts = 0;
const observe = event => { if (event === 'physical_start_reserved') physicalStarts++; };
try {
  if (entry === 'https') {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const principal = 'numeric-operator';
    const account = await readFile(join(project, 'source/account.json'));
    host = await openInstalledRemoteHttpHost({directory: project,
      authenticate: authorization => authorization === 'Bearer static-view-fixture' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization: 'source-free-values',
        currentAccount: subject => subject === principal ? account : undefined, observe}});
    listener = createServer({key: await readFile(key), cert: await readFile(certificate)}, host.handler);
    const listening = once(listener, 'listening');
    listener.listen(0, '127.0.0.1');
    await listening;
    client = await connect({mode: 'remote', durability: 'durable', token: 'static-view-fixture',
      endpoint: 'https://127.0.0.1:' + listener.address().port + '/'});
  } else {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: project, authorization: {observe}}});
  }
  const cases = [];
  for (const path of paths) {
    const statement = await readFile(path, 'utf8');
    const options = {format: 'aql', signal: AbortSignal.timeout(10000)};
    const plan = await client.plan(statement, options);
    const explanation = await client.explain(statement, {...options, signal: AbortSignal.timeout(10000)});
    cases.push({plan, explanation});
  }
  console.log(JSON.stringify({cases, physicalStarts}));
} finally {
  try { await client?.close(); }
  finally {
    try {
      if (listener?.listening) {
        listener.closeAllConnections();
        await new Promise((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));
      }
    } finally { await host?.close(); }
  }
}
`;

const cases = [false, true].flatMap(model => [false, true].map(store => {
  const statement = model ? [
    "SELECT 'key-a' AS id, 'alpha' AS text",
    '|> ASSERT UNIQUE BY (id)',
    '|> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment',
    '|> SELECT assessment.outcome AS outcome',
  ] : ["SELECT 'ok' AS outcome"];
  if (store) {
    statement.push(" |> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)");
  }
  statement.push('|> RESULT answer');
  if (store) statement.push('|> EFFECT STORE destination.files SET (path = name, content = content)');
  return {model, store, statement: statement.join('\n'), path: join(project, `model-${model}-store-${store}.aql`)};
}));

type LogicalPlan = {compiled_plan_cid: string; logical_map: {self_cid: string};};
type StaticPlan = {version: string; provider_io: number; computation?: {plan_view: LogicalPlan}} & Partial<LogicalPlan>;
type StaticExplanation = {plan: StaticPlan;
  context: {binding: {compiled_plan_cid: string; logical_map_cid: string};
    items: {kind: string; task_id?: string}[]};
  facts: {compiled_plan_cid: string; logical_map_cid: string};
};
function compareViews(plan: StaticPlan, explanation: StaticExplanation, test: typeof cases[number]) {
  assert.equal(plan.provider_io, 0);
  assert.equal(explanation.plan.provider_io, 0);
  assert.equal(plan.version, test.store ? 'actql-effectful-static-plan-view/0.1' : 'actql-plan-view/0.1');
  assert.equal(explanation.plan.version, plan.version);
  const plain = plan.computation?.plan_view ?? plan;
  const described = explanation.plan.computation?.plan_view ?? explanation.plan;
  assert.match(plain.compiled_plan_cid!, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(described.compiled_plan_cid, plain.compiled_plan_cid);
  assert.deepEqual(described.logical_map, plain.logical_map);
  assert.match(plain.logical_map!.self_cid, /^sha256:[0-9a-f]{64}$/u);
  for (const facet of [explanation.context.binding, explanation.facts]) {
    assert.equal(facet.compiled_plan_cid, plain.compiled_plan_cid);
    assert.equal(facet.logical_map_cid, plain.logical_map!.self_cid);
  }
  assert.deepEqual(explanation.context.items.filter(item => item.kind === 'model_task').map(item => item.task_id),
    test.model ? ['model-task:first.v1'] : []);
  assert.equal(explanation.context.items.some(item => item.kind === 'effect_set'), test.store);
  return {model: test.model, store: test.store, planCid: plain.compiled_plan_cid, mapCid: plain.logical_map!.self_cid};
}

try {
  await listening;
  const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
  const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
  // The CLI opens the original library paths from its Native platform package.
  await invoke([installer, project, endpoint, sourceSha, scenario, certificate, 'csv-file-store',
    platformPackage, '--omit-resource-classifications'], consumer);
  for (const test of cases) await writeFile(test.path, test.statement, {flag: 'wx'});

  const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
  const native = (path: string, flag: string) => invoke([cli, '--mode', 'local',
    '--state-dir', project, '--input-root', project, 'explain', '--format', 'aql',
    '--program-file', basename(path), flag], project);
  const expected: ReturnType<typeof compareViews>[] = [];
  const firstCliPids: {plan: number; explanation: number}[] = [];
  for (const phase of ['initial', 'reopen']) {
    for (const [index, test] of cases.entries()) {
      const plan = await native(test.path, '--json');
      const explanation = await native(test.path, '--explanation-json');
      assert.notEqual(plan.pid, explanation.pid);
      const compared = compareViews(JSON.parse(plan.stdout), JSON.parse(explanation.stdout), test);
      if (phase === 'initial') {
        expected.push(compared);
        firstCliPids.push({plan: plan.pid, explanation: explanation.pid});
      } else {
        assert.notEqual(plan.pid, firstCliPids[index].plan);
        assert.notEqual(explanation.pid, firstCliPids[index].explanation);
        assert.deepEqual(compared, expected[index]);
      }
      report.push({entry: 'cli', phase, planPid: plan.pid, explanationPid: explanation.pid, ...compared});
    }
  }

  for (const entry of ['sdk', 'https']) {
    let previousPid: number | undefined;
    for (const phase of ['initial', 'reopen']) {
      const {pid, stdout} = await invoke(['--input-type=module', '-e', sdkViews,
        project, entry, key, certificate, ...cases.map(test => test.path)], consumer);
      assert.notEqual(pid, previousPid);
      previousPid = pid;
      const result = JSON.parse(stdout) as {physicalStarts: number; cases: {plan: StaticPlan; explanation: StaticExplanation}[]};
      assert.equal(result.physicalStarts, 0);
      assert.equal(result.cases.length, cases.length);
      const compared = result.cases.map(({plan, explanation}, index) => compareViews(plan, explanation, cases[index]));
      assert.deepEqual(compared, expected);
      report.push({entry, phase, pid, physicalStarts: result.physicalStarts, cases: compared});
    }
  }

  assert.equal(providerRequests, 0);
  assert.deepEqual(await readdir(join(project, 'destination')), []);
  const db = new DatabaseSync(join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile), {readOnly: true});
  try {
    assert.equal(db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace IN (" +
      "'client_runs', 'client_checkpoint_id_index', 'client_model_call_originals', 'client_effect_row_receipt')").get()?.n, 0);
  } finally { db.close(); }
  report.push({sourceSha, providerRequests, runs: 0, checkpoints: 0, writes: 0});
  scratch.passed();
} finally {
  if (provider.listening) {
    provider.closeAllConnections();
    await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
  }
  await writeFile(join(scratch.path, 'report.json'), JSON.stringify(report, null, 2) + '\n');
  console.log(join(scratch.path, 'report.json'));
}
