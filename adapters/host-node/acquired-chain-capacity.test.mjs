// Real SDK/Host regressions for the independently reported #640 and #509
// failures. The saved Programs are reproduction material, not lowering oracles.
// Rows/schema below are authored independently. No Host budget is overridden.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, readdir, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire, registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../packages/sdk/index.mjs';
import {canonicalJson as canonical} from './local-account-config.mjs';
import {installDuckDBSourceProfile} from './installed-duckdb-profile.mjs';
import {authorizeLocalDatabase, withSourceDatabase} from '../connectors/duckdb/node/session.mjs';
import {machineCid} from '../../scripts/actql-spec-family.mjs';
import {installedConnectors} from '../connectors-builtin/installations.generated.mjs';
import {createInstalledConnectorTable} from './installed-connectors.mjs';

// Observe the real requirement where the Host passes it to the selected
// adapter. Apply the test label to the published snapshot after construction
// so the underlying adapter, authorization, and registration stay original.
const observationKey = 'actql.test.acquired-chain-query-requirement';
const sourceModule = new URL('./installed-source.mjs', import.meta.url).href;
const observationHook = registerHooks({load(url, context, next) {
  const loaded = next(url, context);
  if (url !== sourceModule) return loaded;
  const seam = 'const source = Object.freeze({ ...adapter, queryAliases,';
  const source = String(loaded.source);
  assert.equal(source.split(seam).length, 2);
  return {...loaded, source: source.replace(seam, seam +
    ` ...globalThis[Symbol.for(${JSON.stringify(observationKey)})]?.(adapter, moon),`)};
}});
const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await (async () => {
  try { return await import('./embedded-local.mjs'); }
  finally { observationHook.deregister(); }
})();

const root = new URL('../../', import.meta.url).pathname;
const hash = value => createHash('sha256').update(value).digest('hex');
const revision = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: root, encoding: 'utf8'}).trim();
const sourceStatus = execFileSync('git', ['status', '--porcelain'], {cwd: root, encoding: 'utf8'});
const provenance = {head: revision, clean: sourceStatus.length === 0, sourceStatus,
  ownerSha256: hash(await readFile(join(root, 'src/connectors/local/selected_relation_provider.mbt'))),
  testSha256: hash(await readFile(new URL(import.meta.url))),
  runtimeSha256: hash(await readFile(join(root,
    '_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js')))};
const {DuckDBInstance, DuckDBConnection, DuckDBExtractedStatements,
  DuckDBPreparedStatement} = createRequire(new URL(
  '../connectors/duckdb/node/package.json', import.meta.url))('@duckdb/node-api');
const number = {type: 'number', nullable: false};
// Checked Object descriptors require the existing explicit closed-object flag
// (value_contract/encode.mbt and the checked ValueContract wire schema).
const object = {type: 'object', nullable: false, additional_properties: false,
  fields: {score: number}};
const cases = [
  {name: 'distinct-join-limit', file: 'acquired-distinct-join-limit.program.json',
    rows: [{id: 3, amount: 2}, {id: 1, amount: 2}, {id: 2, amount: 1},
      {id: 4, amount: null}, {id: 0, amount: 99}],
    expected: [{amount: -1}, {amount: -2}],
    columns: [{name: 'amount', contract: {...number, nullable: true}}]},
  {name: 'having-alias-collision', file: 'acquired-having-alias-collision.program.json',
    rows: [{id: 2, amount: 10}, {id: 1, amount: 20}, {id: 3, amount: null},
      {id: 4, amount: 40}, {id: 2, amount: 10}, {id: 0, amount: 99}],
    parameters: {p1: {score: 20}, p2: {score: 10}, p3: null, p4: {score: null},
      o1: {score: 5}, o2: {score: 30}, o3: {score: 15}, o4: {score: 25}},
    expected: [{n: 5, payload: {score: 5}, original: 'b|b|a|c'}],
    columns: [{name: 'n', contract: number}, {name: 'payload', contract: object},
      {name: 'original', contract: {type: 'string', nullable: true}}]},
];

async function fixture(t, transport, item, cancel) {
  const parent = join(root, '_build', 'acquired-chain-capacity');
  await mkdir(parent, {recursive: true});
  const directory = await mkdtemp(join(parent, `${transport}-${item.name}-`));
  console.log('Acquired-chain receipt directory:', directory);
  const database = join(directory, 'source.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run(item.singleColumn ? 'CREATE TABLE records(id DOUBLE)'
      : 'CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    if (item.tableRowCount !== undefined) {
      await connection.run(item.singleColumn ? 'INSERT INTO records SELECT range + ? FROM range(?)'
        : 'INSERT INTO records SELECT range + 1, 1 FROM range(?)',
        item.singleColumn ? [item.firstId ?? 1, item.tableRowCount] : [item.tableRowCount]);
    } else {
      for (const row of item.rows) await connection.run(
        'INSERT INTO records VALUES (?, ?)', [row.id, row.amount]);
    }
  } finally { connection.closeSync(); instance.closeSync(); }
  const environment = JSON.parse(await readFile(new URL(
    './fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
  const catalog = environment.connector_catalogs[0];
  const view = environment.source_views[0];
  const operations = item.pushdownOperations ?? ['projection', 'filter'];
  if (operations.length > 0) {
    const originalCid = view.pushdown.contract.cid;
    const declared = catalog.contracts.find(contract => contract.cid === originalCid);
    const registryIndex = environment.contract_registry.findIndex(contract => contract.cid === originalCid);
    assert.notEqual(registryIndex, -1);
    declared.body = {version: 'actql-source-view-pushdown/0.1', carrier: 'relation', operations};
    delete declared.cid;
    declared.cid = machineCid(declared);
    environment.contract_registry[registryIndex] = declared;
    view.pushdown.operations = operations;
    view.pushdown.contract.cid = declared.cid;
  }
  if (item.singleColumn) {
    // Exactly one physical cell per row lets the real receiver reach its
    // row ceiling without first exhausting the unchanged cell allowance.
    const schema = catalog.contracts.find(contract => contract.cid === view.output.schema.cid);
    const registryIndex = environment.contract_registry.findIndex(contract => contract.cid === schema.cid);
    assert.notEqual(registryIndex, -1);
    delete schema.body.fields.amount;
    delete schema.cid;
    schema.cid = machineCid(schema);
    environment.contract_registry[registryIndex] = schema;
    view.output.schema.cid = schema.cid;
    environment.schema_snapshots[0].carrier_schema_contract_cid = schema.cid;
  }
  if (item.candidateKey !== undefined) {
    const facts = catalog.contracts.find(contract => contract.cid === view.output.facts.cid);
    const registryIndex = environment.contract_registry.findIndex(contract => contract.cid === facts.cid);
    assert.notEqual(registryIndex, -1);
    facts.body = {relation_keys: {candidate_keys: [[item.candidateKey]]}};
    delete facts.cid;
    facts.cid = machineCid(facts);
    environment.contract_registry[registryIndex] = facts;
    view.output.facts.cid = facts.cid;
  }
  if (operations.length > 0 || item.singleColumn || item.candidateKey !== undefined) {
    catalog.contracts.sort((left, right) => left.cid.localeCompare(right.cid));
    environment.contract_registry.sort((left, right) => machineCid(left).localeCompare(machineCid(right)));
    delete view.contract_cid;
    view.contract_cid = machineCid(view);
    catalog.source_views = [view];
    delete catalog.catalog_cid;
    catalog.catalog_cid = machineCid(catalog);
    for (const member of [...environment.connector_capabilities, ...environment.schema_snapshots]) {
      member.source_contract_cid = view.contract_cid;
      member.source_view_contract_cid = view.contract_cid;
    }
  }
  const base = JSON.parse(await readFile(join(root, 'spec/local-check-environment.json'), 'utf8'));
  const hostCapacityPolicy = base.host_policy_profile.capacity;
  environment.host_policy_profile = base.host_policy_profile;
  if (item.ordinaryReceipt !== false) {
    const processEvidence = await readFile(new URL(
      '../../spec/contracts/actql-query-process-evidence.json', import.meta.url), 'utf8');
    environment.connector_capabilities[0].capability_contract_cids.push(
      machineCid(JSON.parse(processEvidence)));
    environment.connector_capabilities[0].capability_contract_cids.sort();
  }
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = 'sha256:' + createHash('sha256')
    .update(canonical(environment)).digest('hex');
  const account = canonical({version: 'actql-execution-account-config/0.1',
    account_id: 'acquired-chain-capacity', entries: [{entry_id: 'read-write',
      outcome: 'allow', principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []}]});
  const sourceProfilePath = join(directory, 'source-profile.json');
  await writeFile(sourceProfilePath, canonical({
    version: 'actql-installed-duckdb-source/0.1', database,
    schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v',
    acquisitionPlanning: {policy: 'priority', priority: item.acquisitionPriority ?? ['nativeQuery', 'broadQuery']},
    queryAliases: [{name: 'records', sourceRef: 'connector://crm/main/r#v',
      sourceViewContractCid: view.contract_cid, schemaContractCid: view.output.schema.cid}],
    checkEnvironmentWire: canonical(environment), accountConfigurationWire: account}));

  // Count real source read connections, including both native acquisition scans
  // within one session. The installation never injects rows into the evaluator.
  let sessions = 0, sourceReads = 0, advances = 0;
  const readSessions = new WeakSet(), sql = new WeakMap(), connections = new WeakMap();
  const sourceCommands = [];
  const prepared = new WeakMap();
  const extract = DuckDBConnection.prototype.extractStatements;
  const prepare = DuckDBExtractedStatements.prototype.prepare;
  const stream = DuckDBPreparedStatement.prototype.stream;
  DuckDBConnection.prototype.extractStatements = async function(text) {
    const value = await Reflect.apply(extract, this, [text]);
    sql.set(value, text); connections.set(value, this); return value;
  };
  DuckDBExtractedStatements.prototype.prepare = async function(index) {
    const value = await Reflect.apply(prepare, this, [index]);
    prepared.set(value, {sql: sql.get(this), connection: connections.get(this)}); return value;
  };
  DuckDBPreparedStatement.prototype.stream = function(...args) {
    const value = prepared.get(this);
    if (/\bFROM\s+(?:"main"\.)?"records"(?=\s|$)/iu.test(value?.sql ?? '')) {
      sourceReads++;
      sourceCommands.push(value.sql);
      if (!readSessions.has(value.connection)) {
        readSessions.add(value.connection); sessions++;
      }
    }
    return Reflect.apply(stream, this, args);
  };
  const barrier = Promise.withResolvers(), release = Promise.withResolvers();
  const dispatchCleanup = Promise.withResolvers();
  const keys = generateKeyPairSync('ed25519');
  const authorization = {accountConfiguration: account,
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: userInfo().username,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
    observe(event, detail) {
      if (event === 'dispatch_cleanup_completed') dispatchCleanup.resolve(detail.resourceUsage);
      if (event === 'dispatch_failed') t.diagnostic(JSON.stringify({
        code: detail.code, primary: detail.primaryDiagnostic, issue: detail.issueTag,
        nested: detail.nestedIssueTag, leaf: detail.leafIssueTag,
      }));
    },
    async faultInjection(step, detail) {
      if (step !== 'local_compute_advanced') return;
      advances++;
      if (cancel && detail.task === 1 && advances === 1) {
        barrier.resolve(); await release.promise;
      }
    }};
  const hostDirectory = join(directory, 'host');
  let client, host, server, previousCertificates;
  t.after(async () => {
    release.resolve();
    try {
      await client?.close();
      if (server) {
        server.closeAllConnections(); await new Promise(resolve => server.close(resolve));
      }
      await host?.close();
    } finally {
      DuckDBConnection.prototype.extractStatements = extract;
      DuckDBExtractedStatements.prototype.prepare = prepare;
      DuckDBPreparedStatement.prototype.stream = stream;
      if (previousCertificates !== undefined) setDefaultCACertificates(previousCertificates);
    }
    // Keep owned evidence, including failed attempts, for fixed-SHA review.
  });
  const openLocal = () => connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: hostDirectory, sourceProfilePath, authorization, hostCapacityPolicy,
      ...(item.connectorTable === undefined ? {} : {connectorTable: item.connectorTable})}});
  if (transport === 'local') {
    client = await openLocal();
  } else {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
      '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: directory, stdio: 'ignore'});
    const cert = await readFile(join(directory, 'remote.crt'));
    previousCertificates = getCACertificates('default');
    setDefaultCACertificates([...previousCertificates, cert.toString('utf8')]);
    host = await openInstalledRemoteHttpHost({directory: hostDirectory,
      sourceProfilePath, authorization, hostCapacityPolicy,
      authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined});
    server = createServer({key: await readFile(join(directory, 'remote.key')), cert}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', durability: 'durable', token: 'fixture-token',
      endpoint: `https://127.0.0.1:${server.address().port}/`});
  }
  return {client, directory, sourceProfilePath, barrier, release, dispatchCleanup: dispatchCleanup.promise,
    async reopenLocal() {
      assert.equal(transport, 'local');
      await client.close();
      client = await openLocal();
      return client;
    },
    counts: () => ({sessions, sourceReads, advances}),
    sourceCommands: () => [...sourceCommands],
    cleaned: async () => {
      try { return await readdir(join(hostDirectory, 'carrier-snapshots')); }
      catch (error) {
        if (error.code !== 'ENOENT') throw error;
        // Cancellation can stop before this temporary directory is created.
        return [];
      }
    }};
}

for (const transport of ['local', 'https']) {
  for (const item of cases) {
    for (const variant of ['original', 'empty', 'cancel']) {
      test(`${transport}: acquired ${item.name} ${variant} keeps capacity and cleanup`,
        {timeout: 60_000}, async t => {
          const cancel = variant === 'cancel';
          const selected = variant === 'empty' ? {...item, rows: [], expected: []} : item;
          const f = await fixture(t, transport, selected, cancel);
          const document = await readFile(new URL('./fixtures/' + item.file, import.meta.url), 'utf8');
          const options = {format: 'json', submissionRef: f.client.newSubmission({nonce: `${item.name}-${variant}`}),
            ...(item.parameters === undefined ? {} : {parameters: item.parameters})};
          const run = await f.client.startSource(document, options);
          if (cancel) {
            await Promise.race([f.barrier.promise, run.wait().then(state => {
              throw new Error(`Run ended before cancellation barrier: ${JSON.stringify(state)}`);
            })]);
            try {
              await run.cancel();
              const pending = await run.status();
              assert.equal(pending.control.cancellation_requested, true);
              assert.notEqual(pending.control.physical_stop, 'confirmed');
            } finally { f.release.resolve(); }
          }
          const state = await run.wait({signal: AbortSignal.timeout(30_000)});
          await writeFile(join(f.directory, 'receipt.json'), JSON.stringify({
            source: provenance,
            node: process.version, transport, case: item.name, variant,
            inputSha256: createHash('sha256').update(document).digest('hex'),
            state, ...f.counts()}, null, 2));
          assert.equal(f.counts().sessions, 1);
          assert.equal(state.status, cancel ? 'cancelled' : 'succeeded', JSON.stringify(state));
          assert.equal(state.control.physical_stop, 'confirmed');
          if (cancel) {
            assert.equal(state.result_availability.answer.state, 'unavailable');
            await assert.rejects(run.result('answer').all(), {code: 'ResultAccessDenied'});
            await assert.rejects(run.result('answer').describe(), {code: 'ResultAccessDenied'});
          } else {
            assert.deepEqual(await run.result('answer').all(), selected.expected);
            assert.deepEqual((await run.result('answer').describe()).columns, item.columns);
          }
          const counts = f.counts();
          const attached = await f.client.attach(run.ref);
          const repeated = await f.client.startSource(document, options);
          assert.deepEqual(repeated.ref, run.ref);
          const original = await f.client.lookupSubmission(options.submissionRef);
          assert.equal(original.kind, 'ready');
          assert.deepEqual(original.submissionRef, options.submissionRef);
          assert.deepEqual(original.admission.ref, run.ref);
          assert.equal((await attached.status()).status, state.status);
          if (!cancel) assert.deepEqual(await attached.result('answer').all(), selected.expected);
          assert.deepEqual(f.counts(), counts, 'read/attach/replay cannot reacquire or recompute');
          assert.deepEqual(await f.cleaned(), [], 'temporary input/output files are reclaimed');
        });
    }
  }
}

const installedQueryCapacityProgram = JSON.stringify({version: 'actql/0.1', id: 'capture-past-100', stages: [
    {id: 'capture', inputs: {source: {connector: 'crm/main', resource: 'r', view: 'v'}},
      steps: [{from: 'source', filter: {gt: [{field: 'id'}, {literal: 0}]}},
        {as: 'captured', select: ['id']}],
      results: {rows: {from: 'captured', fields: ['id']}}},
    {id: 'compute', inputs: {source: {result: {stage: 'capture', result: 'rows'}}},
      steps: [{from: 'source', as: 'ordered', sort: [{field: 'id', dir: 'asc', nulls: 'last'}]}],
      results: {rows: {from: 'ordered', fields: ['id']}}},
], results: {answer: {from: {stage: 'compute', result: 'rows'}}}});

function queryWithDownstreamLimit() {
  const program = JSON.parse(installedQueryCapacityProgram);
  const compute = program.stages[1];
  compute.steps[0].from = 'unique';
  compute.steps.unshift({from: 'source', as: 'unique', distinct: ['id']});
  compute.steps.push({from: 'ordered', as: 'limited', take: {count: 1, offset: 0}});
  compute.results.rows.from = 'limited';
  return program;
}

test('installed DuckDB emits the declared projection and filter through the public Local client',
  {timeout: 60_000}, async t => {
    const rows = [{id: 2, amount: 2}, {id: 0, amount: 99}, {id: 1, amount: 1}];
    const program = JSON.stringify(queryWithDownstreamLimit());
    for (const {name, operations, ordinaryReceipt, native} of [
      {name: 'both operations', operations: ['projection', 'filter'], native: true},
      {name: 'filter residual with order and limit declared',
        operations: ['projection', 'order_by', 'limit'], native: false},
      {name: 'projection missing', operations: ['filter'], native: false},
      {name: 'both receipt contracts with no pushdown operations', operations: [], native: true},
      {name: 'two-receipt Source with no pushdown operations',
        operations: [], ordinaryReceipt: false, native: true},
    ]) {
      await t.test(name, async sub => {
        const f = await fixture(sub, 'local', {name: 'declared-pushdown', rows,
          pushdownOperations: operations, ordinaryReceipt}, false);
        const run = await f.client.startSource(program, {format: 'json',
          submissionRef: f.client.newSubmission({nonce: 'duckdb-declared-pushdown'})});
        const state = await run.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(), [{id: 1}]);
        const commands = f.sourceCommands();
        assert.equal(commands.length, native ? 2 : 1);
        assert.equal(f.counts().sessions, 1);
        if (native) {
          assert.match(commands[1], /^SELECT "id" AS "id" FROM "main"\."records" WHERE CAST\("id" AS DOUBLE\) > \?$/u);
        } else {
          assert.doesNotMatch(commands[0], /\bWHERE\b/u);
        }
        assert.ok(commands.every(sql => !/\b(?:ORDER BY|LIMIT|OFFSET)\b/u.test(sql)));
      });
    }
  });

test('a Query-only installed Source reads every row when SQL omits WHERE',
  {timeout: 60_000}, async t => {
    const rows = [{id: 2, amount: 20}, {id: 0, amount: 99}, {id: 1, amount: 10}];
    const f = await fixture(t, 'local', {name: 'query-only-whole-read', rows,
      pushdownOperations: [], ordinaryReceipt: false}, false);
    for (const {where, expected} of [
      {where: ' WHERE id > 0', expected: [rows[2], rows[0]]},
      {where: '', expected: [rows[1], rows[2], rows[0]]},
    ]) {
      const before = f.sourceCommands().length;
      const run = await f.client.startSource(`SELECT * FROM records${where} ORDER BY id`, {format: 'sql',
        submissionRef: f.client.newSubmission({nonce: where ? 'filtered-source' : 'whole-source'})});
      const state = await run.wait({signal: AbortSignal.timeout(30_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      const output = await run.result('main').all();
      assert.equal(output.length, expected.length);
      assert.deepEqual(output, expected);
      const commands = f.sourceCommands().slice(before);
      assert.equal(commands[0], 'SELECT "amount", "id" FROM "main"."records"');
      if (where === '') assert.ok(commands.every(sql => !/\b(LIMIT|OFFSET)\b/u.test(sql)));
    }

    // Run the checked Query boundary generated for a whole Source read. Its
    // two receipts use the same read session and must contain all three rows.
    const captured = JSON.parse(installedQueryCapacityProgram);
    captured.stages[0].steps[0].filter = {literal: true};
    const before = f.sourceCommands().length;
    const sessions = f.counts().sessions;
    const run = await f.client.startSource(JSON.stringify(captured), {format: 'json',
      submissionRef: f.client.newSubmission({nonce: 'whole-source-query-receipt'})});
    const state = await run.wait({signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.deepEqual(await run.result('answer').all(), [{id: 0}, {id: 1}, {id: 2}]);
    assert.deepEqual(f.sourceCommands().slice(before), [
      'SELECT "amount", "id" FROM "main"."records"',
      'SELECT "id" AS "id" FROM "main"."records" WHERE ?',
    ]);
    assert.equal(f.counts().sessions, sessions + 1);
  });

test('installed DuckDB publishes an ordered Take from the same authorized read as the full input',
  {timeout: 60_000}, async t => {
    const rows = [{id: 7, amount: 9}, {id: 5, amount: 8}, {id: 4, amount: null}, {id: 2, amount: 9}];
    const tail = Array.from({length: 80}, (_, index) => ({id: 100 + index, amount: 7 - index}));
    for (const [transport, input, expected] of [
      ['local', rows, [{id: 2, amount: 9}, {id: 7, amount: 9}]],
      ['https', [...rows, ...tail], [{id: 2, amount: 9}, {id: 7, amount: 9}, {id: 5, amount: 8}, ...tail.slice(0, 77)]],
    ]) {
      await t.test(transport, async sub => {
        const program = JSON.stringify({version: 'actql/0.1', id: 'duckdb-ordered-source',
          stages: [{id: 'capture', inputs: {source: {connector: 'crm/main', resource: 'r', view: 'v'}},
            steps: [
              {from: 'source', as: 'ordered', sort: [{field: 'amount', dir: 'desc', nulls: 'first'}]},
              {from: 'ordered', as: 'limited', take: {count: expected.length, offset: 1}},
            ],
            results: {rows: {from: 'limited', fields: ['id', 'amount']}}}],
          results: {answer: {from: {stage: 'capture', result: 'rows'}}}});
        const f = await fixture(sub, transport, {name: 'ordered-source', rows: input,
          pushdownOperations: ['order_by', 'limit'], candidateKey: 'id'}, false);
        const originalPlan = await f.client.plan(program, {format: 'json'});
        const staticExplanation = await f.client.explain(program, {format: 'json'});
        assert.equal(staticExplanation.plan.compiled_plan_cid, originalPlan.compiled_plan_cid);
        assert.deepEqual(staticExplanation.plan.logical_map, originalPlan.logical_map);
        assert.equal(staticExplanation.facts.logical_map_cid, originalPlan.logical_map.self_cid);
        assert.deepEqual(f.sourceCommands(), [], 'static explanation does not read the Source');
        const originalSteps = new Set(originalPlan.logical_map.steps.map(step => step.step_id));
        const run = await f.client.startSource(program, {format: 'json',
          submissionRef: f.client.newSubmission({nonce: 'duckdb-ordered-source'})});
        const state = await run.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(state.status, 'succeeded', JSON.stringify(state));
        assert.deepEqual(await run.result('answer').all(), expected);
        assert.equal(f.counts().sessions, 1);
        const commands = f.sourceCommands();
        assert.equal(commands.length, 2);
        assert.doesNotMatch(commands[0], /\b(?:WHERE|ORDER BY|LIMIT|OFFSET)\b/u);
        const order = 'ORDER BY CAST("amount" AS DOUBLE) DESC NULLS FIRST, CAST("id" AS DOUBLE) ASC NULLS LAST';
        assert.ok(commands[1].endsWith(`${order} LIMIT ${expected.length} OFFSET 1`), commands[1]);
        const warm = await run.explain();
        assert.deepEqual(warm.explanation, {state: 'not_projected', reason: 'not_retained'});
        const recorded = warm.execution_attempts?.flatMap(attempt => attempt.source_pushdown ?? []);
        assert.deepEqual(recorded?.map(step => [step.operation, step.decision]),
          [['order_by', 'exact'], ['limit', 'exact']]);
        assert.ok(recorded.every(step => originalSteps.has(step.step_id)));
        const reader = transport === 'local' ? await f.reopenLocal() : f.client;
        const saved = await reader.attach(run.ref);
        assert.deepEqual(await saved.explain(), warm);
        assert.deepEqual(await saved.result('answer').all(), expected);
        assert.deepEqual(f.sourceCommands(), commands, 'result replay never reacquires the Source');
        assert.deepEqual(await f.cleaned(), [], 'temporary carrier material is reclaimed');
        const usage = await f.dispatchCleanup;
        assert.equal(usage.heldBytes, '0');
        assert.equal(usage.reservedRetentionBytes, '0');
        assert.equal(usage.reservedExecutionBytes, '0');
        assert.deepEqual(staticExplanation.source_pushdown, recorded);
      });
    }
  });

test('installed DuckDB leaves a failing conjunct before a downstream limit',
  {timeout: 60_000}, async t => {
    const program = queryWithDownstreamLimit();
    const id = {field: 'id'};
    program.stages[0].steps[0].filter = {and: [
      {gt: [id, {literal: 0}]},
      {gt: [{divide: [{literal: 1}, id]}, {literal: 0}]},
    ]};
    const f = await fixture(t, 'local', {name: 'failing-conjunct',
      rows: [{id: 1, amount: 1}, {id: 0, amount: 0}],
      pushdownOperations: ['projection', 'filter', 'order_by', 'limit']}, false);
    const explanation = await f.client.explain(JSON.stringify(program), {format: 'json'});
    assert.equal(explanation.source_pushdown, undefined, 'no ordered candidate can skip the failing Filter');
    assert.deepEqual(f.sourceCommands(), [], 'static explanation does not read the Source');
    const run = await f.client.startSource(JSON.stringify(program), {format: 'json',
      submissionRef: f.client.newSubmission({nonce: 'duckdb-failing-conjunct'})});
    const state = await run.wait({signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.equal(state.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
    assert.equal(f.counts().sessions, 1);
    const commands = f.sourceCommands();
    assert.equal(commands.length, 1);
    assert.doesNotMatch(commands[0], /\b(?:WHERE|ORDER BY|LIMIT|OFFSET)\b/u);
  });

test('Local installed query capacity follows the selected declaration for 101 rows', {timeout: 60_000}, async t => {
  const expected = Array.from({length: 101}, (_, index) => ({id: index + 1}));
  const rows = expected.map(({id}) => ({id, amount: 1}));
  const observation = Symbol.for(observationKey);
  const sourceRef = 'connector://crm/main/r#v';
  const declared = installedConnectors.find(entry => entry.source?.profileVersion ===
    'actql-installed-duckdb-source/0.1');
  assert.equal(declared.source.effectCapture, 'native_query');
  const rowDeclaration = createInstalledConnectorTable([{...declared,
    name: 'capacity_fixture', registration: 'capacity_fixture', revision: 'capacity_fixture/0.1',
    source: {...declared.source, effectCapture: 'row_query'}}]);
  const refusal = new Error('StopAtRowQueryRequirement');
  const cids = new Map();
  for (const scenario of [
    {name: 'native', label: 'duckdb-acquired'},
    {name: 'renamed-native', label: 'renamed-duckdb'},
    {name: 'same-name-row', label: 'duckdb-acquired', connectorTable: rowDeclaration},
    {name: 'renamed-row', label: 'renamed-row', connectorTable: rowDeclaration},
  ]) {
    await t.test(scenario.name, async sub => {
      const required = [];
      globalThis[observation] = (adapter, moon) => ({
        realizationKey: scenario.label,
        managedCaptureCapacity(requirement) {
          assert.equal(moon.clientProgramQueryRequirementSourceRef(requirement), sourceRef);
          const cid = moon.clientProgramQueryRequirementCid(requirement);
          assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
          required.push(cid);
          if (scenario.connectorTable !== undefined) throw refusal;
          return adapter.managedCaptureCapacity(requirement);
        },
      });
      try {
        const f = await fixture(sub, 'local', {...scenario, rows}, false);
        const start = () => f.client.startSource(installedQueryCapacityProgram, {format: 'json',
          submissionRef: f.client.newSubmission({nonce: 'capture-past-100'})});
        if (scenario.connectorTable !== undefined) {
          // The alternate declaration shares the real query input. Stop at
          // the observed requirement before invoking a DuckDB-specific port.
          await assert.rejects(start());
          assert.equal(f.counts().sessions, 0);
        } else {
          const run = await start();
          const state = await run.wait({signal: AbortSignal.timeout(30_000)});
          assert.equal(state.status, 'succeeded', JSON.stringify(state));
          assert.deepEqual(await run.result('answer').all(), expected);
          const counts = f.counts();
          assert.equal(counts.sessions, 1);
          const reopened = await f.reopenLocal();
          const attached = await reopened.attach(run.ref);
          assert.deepEqual(await attached.result('answer').all(), expected);
          assert.deepEqual(f.counts(), counts);
        }
        assert.equal(required.length, 1);
        cids.set(scenario.name, required[0]);
        sub.diagnostic(`QueryRequirement CID: ${required[0]}`);
      } finally {
        delete globalThis[observation];
      }
    });
  }
  assert.equal(cids.size, 4);
  assert.equal(cids.get('native'), cids.get('renamed-native'));
  assert.equal(cids.get('same-name-row'), cids.get('renamed-row'));
  assert.notEqual(cids.get('same-name-row'), cids.get('native'));
});

test('Local installed query admits exactly 1000 receipt rows and refuses 1001', {timeout: 60_000}, async t => {
  for (const receiver of ['nativeQuery', 'broadQuery']) {
    for (const extra of [0, 1]) {
      const count = receiver === 'nativeQuery' ? 500 : 1000;
      // Native charges both receipts. An extra id of zero appears only in
      // the validation scan, so the same result would consume one more row.
      const firstId = receiver === 'nativeQuery' && extra === 1 ? 0 : 1;
      const acquisitionPriority = receiver === 'nativeQuery'
        ? ['nativeQuery', 'broadQuery'] : ['broadQuery', 'nativeQuery'];
      await t.test(`${receiver} with ${1000 + extra} receipt rows`, async sub => {
        const f = await fixture(sub, 'local',
          {name: `receipt-${receiver}-${extra}`, tableRowCount: count + extra, firstId,
            singleColumn: true, acquisitionPriority}, false);
        const run = await f.client.startSource(installedQueryCapacityProgram, {format: 'json',
          submissionRef: f.client.newSubmission({nonce: `receipt-${receiver}-${extra}`})});
        const state = await run.wait({signal: AbortSignal.timeout(30_000)});
        if (extra === 0) {
          assert.equal(state.status, 'succeeded', JSON.stringify(state));
          assert.deepEqual(await run.result('answer').all(),
            Array.from({length: count}, (_, index) => ({id: index + 1})));
        } else {
          assert.equal(state.status, 'failed', JSON.stringify(state));
          assert.equal(state.control.physical_stop, 'confirmed');
          assert.equal(state.result_available, false);
          assert.equal(state.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
          await assert.rejects(run.result('answer').all());
        }
        assert.equal(f.counts().sessions, 1);
        assert.equal(f.counts().sourceReads, receiver === 'nativeQuery' ? 2 : 1);
      });
    }
  }
});

test('installed DuckDB transport admits its exact funded row count and refuses one more', {timeout: 60_000}, async t => {
  const f = await fixture(t, 'local', {name: 'physical-counts', rows: []}, false);
  const {queryAliases, ...source} = JSON.parse(await readFile(f.sourceProfilePath, 'utf8'));
  assert.equal(queryAliases.length, 1);
  const profile = await installDuckDBSourceProfile(source,
    {root: f.directory, principalId: userInfo().username});
  t.after(() => profile.sourceAccess.authorization.close());
  const grant = await authorizeLocalDatabase(profile.database, profile.sourceAccess);
  const limits = profile.transportLimits;
  assert.equal(limits.maxTransportBytes, 10_000_000);
  assert.equal(limits.maxRows, 100_000);
  assert.equal(limits.maxCells, 100_000);
  assert.equal(limits.maxParameters, 100);
  assert.equal(limits.maxColumns, 100);
  let delivered = 0;
  const {usage} = await withSourceDatabase(grant, limits, session =>
    session.command('SELECT 1 AS id FROM range(100000)', [], ({rowCount, columns}) => {
      assert.ok(rowCount <= 128);
      assert.equal(columns[0].length, rowCount);
      delivered += rowCount;
    }));
  assert.equal(delivered, 100_000);
  assert.equal(usage.rows, limits.maxRows);
  assert.equal(usage.cells, limits.maxCells);
  assert.ok(usage.transportBytes <= limits.maxTransportBytes);
  await assert.rejects(withSourceDatabase(grant, limits, session =>
    session.command('SELECT 1 AS id FROM range(100001)', [], () => {})), {code: 'Rows'});

  const large = 'x'.repeat(1_000_001);
  const frameRows = [];
  await withSourceDatabase(grant, profile.wholeSourceTransportLimits, session =>
    session.command("SELECT repeat('x', CASE WHEN i = 1 THEN 1000001 ELSE 1 END) AS body FROM range(3) t(i)",
      [], frame => { frameRows.push(frame.columns[0]); }));
  assert.deepEqual(frameRows, [['x'], [large], ['x']]);
  await assert.rejects(withSourceDatabase(grant, profile.transportLimits, session =>
    session.command("SELECT repeat('x', 1000001) AS body", [], () => assert.fail('Query receiver must not widen'))),
  {code: 'ChunkBytes'});
});

test('Local saves a Result derived from exactly 10,000 Whole Source rows', {timeout: 60_000}, async t => {
  const tableRowCount = 10000;
  const f = await fixture(t, 'local', {name: 'whole-input-at-10000', tableRowCount}, false);
  const document = JSON.stringify({version: 'actql/0.1', id: 'whole-input-at-10000', stages: [
    {id: 'compute', inputs: {source: {connector: 'crm/main', resource: 'r', view: 'v'}},
      steps: [{from: 'source', group: {by: [], aggregates: {n: {fn: 'count'}}}},
        {as: 'summary', select: ['n']}],
      results: {rows: {from: 'summary', fields: ['n']}}},
  ], results: {answer: {from: {stage: 'compute', result: 'rows'}}}});
  const run = await f.client.startSource(document, {format: 'json',
    submissionRef: f.client.newSubmission({nonce: 'whole-input-at-10000'})});
  const state = await run.wait({signal: AbortSignal.timeout(30_000)});
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  const counts = f.counts();
  assert.equal(counts.sessions, 1);
  const reopened = await f.reopenLocal();
  const attached = await reopened.attach(run.ref);
  assert.deepEqual(await attached.result('answer').all(), [{n: tableRowCount}]);
  assert.deepEqual(f.counts(), counts);
});
