import './packed-query-cause-data.test.mjs';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {EventEmitter} from 'node:events';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {test, type TestContext} from 'node:test';
import {createTransportOwner, requireCompleteInventory, sourceFixturePaths, observePackedSubmissionCause,
  runSubmissionCauseObserver, createPackedHostFailureDiagnostics, collectPackedFailureData, selectAcceptanceTimeout}
  from './fixtures/packed-query-transport-owner.mjs';
import {encodeRetainedFixture} from './fixtures/retained-fixture-values.mjs';
import {publicQueryResultOracles} from './fixtures/public-query-input.mjs';

type SyntaxNode = import('acorn').Node & {
  name: string; value: unknown; operator: string; id: SyntaxNode; key: SyntaxNode;
  object: SyntaxNode; property: SyntaxNode; right: SyntaxNode; left: SyntaxNode;
  callee: SyntaxNode; init: SyntaxNode; test: SyntaxNode; argument: SyntaxNode;
  params: SyntaxNode[]; arguments: SyntaxNode[]; declarations: SyntaxNode[];
  properties: SyntaxNode[]; elements: SyntaxNode[];
  body: SyntaxNode[] & {body: SyntaxNode[]};
};
type QueryCase = {name: string; expected: readonly unknown[]; columns: Parameters<typeof publicQueryResultOracles>[0]['columns']};
type QueryInput = {successes: readonly QueryCase[]};
type HostOptions = {directory?: string; authorization?: Authorization;
  hostCapacityPolicy?: object; authenticate?(credentials: string): string | undefined};
type ConnectionOptions = {mode: string; installation: {directory: string;sourceProfilePath: string;
  hostCapacityPolicy?: object; authorization?: Authorization}; endpoint?: string; authorization?: Authorization};
type QueryInvocation = {options: ConnectionOptions; input: QueryInput};
type Authorization = {accountConfiguration: string; hostKey?: object; reviewers?: readonly object[]; faultInjection?: unknown};
type Cohort = {mode: string; directory: string; authorization?: Authorization; expectedSampleNames?: string[]};
type AccountEntry = {principal: object; connection: object; resource: object; operation: object};
type FixtureMessage = {kind: string; types?: readonly object[]};
type FixtureSession = EventEmitter & {connectToMainThread(): void; disconnect(): void;
  post(method: string, parameters: unknown, callback: (error: Error|null, value: object) => void): void};
type FixturePort = EventEmitter & {postMessage(value: FixtureMessage): void; close(): void};
type ObserverInput = Parameters<typeof runSubmissionCauseObserver>[0];
type OriginalWorkerData = Pick<ObserverInput['workerData'], 'url'|'frame'|'lineNumber'|'sha256'>;
type FixtureObserver = (ports: {session: FixtureSession; parentPort: FixturePort; workerData: OriginalWorkerData}) => ReturnType<typeof runSubmissionCauseObserver>;
type LaunchArguments = [command: string, args: string[], directoryOrOptions: string | {cwd: string;env: NodeJS.ProcessEnv;timeout: number},
  environment?: NodeJS.ProcessEnv, timeout?: number];
const helper = new URL('./fixtures/packed-query-transport-owner.mjs', import.meta.url).href;
const command = (name: string, source: string) => ({name, args: ['--input-type=module', '-e', source]});

async function fixtureSyntax(path: string) {
  const {parse} = await import('acorn');
  const source = await readFile(new URL(path, import.meta.url), 'utf8');
  const nodes: SyntaxNode[] = [];
  const visit = (node: SyntaxNode | null | undefined) => {
    if (node === null || typeof node !== 'object') return;
    if (typeof node.type === 'string') nodes.push(node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
    }
  };
  visit(parse(source, {sourceType: 'module', ecmaVersion: 'latest'}) as unknown as SyntaxNode);
  return {source, nodes};
}

test('partitioned CHECK observes the same adopted Journal through Local and HTTPS', async () => {
  const {nodes: driver} = await fixtureSyntax('./fixtures/packed-public-query.mjs');
  const calls = driver.filter(node => node.type === 'CallExpression' &&
    node.callee.name === 'exercisePackedPublicChecks');
  assert.equal(calls.length, 1);
  const call = calls[0];
  assert.equal(call.arguments[0].name, 'mode');
  assert.equal(call.arguments[1].callee.name, 'resolve');
  assert.equal(call.arguments[3].name, 'journal');
  const loop = driver.find(node => node.type === 'ForOfStatement' &&
    node.start < call.start && node.end > call.end && node.right?.name === 'checkModes');
  assert(loop, 'the adopted check uses each selected transport');

  const {nodes} = await fixtureSyntax('./fixtures/packed-public-check.mjs');
  const check = nodes.find(node => node.type === 'FunctionDeclaration' && node.id.name === 'exercisePackedPublicChecks');
  assert(check);
  const body = nodes.filter(node => node.start > check.start && node.end < check.end &&
    node.type === 'CallExpression');
  const open = body.find(node => node.callee.name === 'openPackedCheckClient');
  assert(open);
  assert.equal(open.arguments[0].name, 'mode');
  const adoptedDirectory = open.arguments[1].properties.find(node => node.key?.name === 'directory')?.value as SyntaxNode;
  assert.equal(adoptedDirectory.name, 'directory');
  const registered = body.find(node => node.callee.property?.name === 'opened');
  assert(registered);
  assert(open.end < registered.start);
  assert.equal(registered.arguments[0].name, 'directory');
  assert.equal(body.filter(node => node.callee.object?.name === 'observer' &&
    node.callee.property?.name === 'counts').length, 5,
  'AQL and column checks observe before and after, and the full check verifies zero execution');

  const host = nodes.find(node => node.type === 'CallExpression' &&
    node.callee.name === 'openInstalledRemoteHttpHost');
  assert(host);
  const hostDirectory = host.arguments[0].properties.find(node => node.key?.name === 'directory')?.value as SyntaxNode;
  assert.equal(hostDirectory.name, 'directory');
  const connections = nodes.filter(node => node.type === 'CallExpression' && node.callee.name === 'connect');
  assert.equal(connections.length, 2);
  const local = connections.find(node => node.arguments[0].properties.some(property => property.key?.name === 'installation'));
  assert(local);
  const installation = local.arguments[0].properties.find(node => node.key?.name === 'installation')?.value as SyntaxNode;
  const localDirectory = installation.properties.find(node => node.key?.name === 'directory')?.value as SyntaxNode;
  assert.equal(localDirectory.name, 'directory');
});

for (const [name, expression] of Object.entries({
  normal: {gte: [{field: 'amount'}, {literal: 20}]},
  unsupportedPredicate: {gt: [{add: [{field: 'id'}, {literal: 1}]}, {literal: 2}]},
})) test(`planner requirement vectors independently bind ${name} input and every identity preimage`, async () => {
  const vectors = JSON.parse(await readFile(new URL('./fixtures/planner-selection-requirement-preimages.json', import.meta.url), 'utf8'));
  const vector = vectors[name];
  const {plannerSelectionProgram, plannerSelectionRequirementCids} = await import('./fixtures/planner-selection-public-query.mjs');
  const input = JSON.parse(plannerSelectionProgram(vector.filter));
  const environment = JSON.parse(await readFile(new URL('../adapters/host-node/fixtures/two-source/left.environment.json', import.meta.url), 'utf8'));
  const aoa = JSON.parse(await readFile(new URL('../spec/contracts/actql-aoa.json', import.meta.url), 'utf8'));
  const canonical = (value: unknown): string => Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']' :
    value !== null && typeof value === 'object' ? '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}' : JSON.stringify(value);
  const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
  const common = {binding_references: [], bindings: {}, expression_contract_cid: aoa.expression_contract_cid,
    parameter_references: [], parameters: {}};
  const stages = input.stages.map((stage: {inputs: object; results: object; steps: readonly object[]}, index: number) => ({...common,
    local_body: {effects: {}, inputs: stage.inputs, results: stage.results,
      steps: stage.steps.map((step: object, ordinal: number) => index === 0 && ordinal === 0 ? {...step, filter: expression} : step)},
    version: 'actql-stage-semantics/0.1'}));
  assert.deepEqual(vector.expression, expression);
  assert.deepEqual(vector.stageSemantics, stages);
  const semantics = {...common, actql_version: input.version,
    program_template: {exports: input.results, stages: [
      {after: 'initial', id: 'acquire', imports: {}, stage_semantics_cid: cid(stages[0])},
      {after: 'completed', id: 'ordered_result', imports: input.stages[1].inputs, stage_semantics_cid: cid(stages[1])},
    ]}, version: 'actql-program-semantics/0.1'};
  assert.deepEqual(vector.programSemantics, semantics);
  const definition = {id: input.id, program_semantics_cid: cid(semantics), version: 'actql-program-definition/0.1'};
  assert.deepEqual(vector.programDefinition, definition);
  const view = environment.source_views[0];
  const schema = environment.connector_catalogs[0].contracts.find((contract: {cid: string;body: object}) => contract.cid === view.output.schema.cid).body.fields;
  const requirement = {filter: {expression_cid: cid(expression), occurrence: '/steps/0/filter'},
    input_contract_cid: cid(schema), logical_guards: {max_rows: 1000, max_value_bytes: 10000},
    output_contract_cid: cid({id: schema.id}),
    owner: {input: 'remote', program_source_cid: cid(definition), stage: 'acquire'},
    parameter_values_cid: cid({values: {}, version: 'actql-parameter-values/0.1'}), request: {},
    select: {fields: [{input: 'id', output: 'id'}], occurrence: '/steps/1/select'},
    source_contract_cid: view.contract_cid, source_order_cid: null,
    source_ref: environment.schema_snapshots[0].source_ref,
    source_validation: {fields: Object.keys(schema).sort(), scope: 'selected_scan'}, version: 'actql-query-acquisition/0.1'};
  assert.deepEqual(vector.requirement, requirement);
  assert.equal(vector.cid, cid(requirement));
  assert.equal(plannerSelectionRequirementCids[name as keyof typeof plannerSelectionRequirementCids], vector.cid,
    'installation estimates must bind this complete original requirement, never a historical hash');
});

test('public query HTTPS observation selects only its original operator and authored Result names', async () => {
  const {parse} = await import('acorn');
  const source = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations: SyntaxNode[] = [];
  const visit = (node: SyntaxNode | null | undefined) => {
    if (node === null || typeof node !== 'object') return;
    if (node.type === 'FunctionDeclaration' && node.id.name === 'createPublicQueryHttpAuthorization') declarations.push(node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
    }
  };
  visit(syntax as unknown as SyntaxNode);
  assert.equal(declarations.length, 1);
  const declaration = declarations[0];
  const create = Function('userInfo', 'canonical', 'publicQueryResultOracles',
    `return (${source.slice(declaration.start, declaration.end)});`)(
      () => ({username: 'query-operator'}), JSON.stringify, publicQueryResultOracles);
  const account = JSON.parse(create({primaryResultName: 'selected', successes: [
    {name: 'one'}, {name: 'two', results: {secondary: {}, selected: {}}},
  ]}).accountConfiguration);
  assert.deepEqual(account, {version: 'actql-execution-account-config/0.1',
    account_id: 'packed-query-http', entries: [
      {entry_id: 'read-original', outcome: 'allow', principal: {any_of: ['query-operator']},
        connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['result/secondary', 'result/selected', 'run']},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'request-original', outcome: 'allow', principal: {any_of: ['query-operator']},
        connection: {any_of: ['actql-remote-host']}, resource: {any_of: ['duckdb-acquired']},
        operation: {any_of: ['write']}, exclusions: []},
    ]});
  assert.match(source, /authorization: hostFailures\.authorization\(httpAuthorization\)/u);
  assert.match(source, /recordCohort\('remote', directory, cohort, authorization \?\? httpAuthorization\)/u);
  assert.match(source, /if \(authorization !== undefined\)\s+saved\.authorization = authorization/u);
});

test('exact physical HTTPS targets forward only their authored Run and Result observation policy', async () => {
  const {parse} = await import('acorn');
  const source = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const nodes: SyntaxNode[] = [];
  const visit = (node: SyntaxNode | null | undefined) => {
    if (node === null || typeof node !== 'object') return;
    if (typeof node.type === 'string') nodes.push(node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
    }
  };
  visit(syntax as unknown as SyntaxNode);
  const declaration = (name: string) => nodes.find(node =>
    node.type === 'FunctionDeclaration' && node.id.name === name);
  const entry = declaration('exerciseExactPhysicalTargets');
  const targets = nodes.find(node => node.type === 'VariableDeclarator' && node.id.name === 'exactTargetPairs')!.init;
  const exactTargetPairs = Function(`return (${source.slice(targets.start, targets.end)});`)();
  type Target = {directory: string; database: string; schema: string; table: string; alias: string;
    capacity: object; reverseSourceFields: boolean};
  type Authority = {principal: string; connection: string; realization: string;
    currentAccount(principal: string): Buffer | undefined};
  type HttpHost = {directory: string; authorization: Authority; authenticate(header: string): string | undefined};
  const files = new Map<string, string>(), installed = new Map<string, number>();
  const adoptions: Target[] = [], opened: HttpHost[] = [], calls: QueryInvocation[] = [];
  const originals = new Map<string, string>();
  let hostCloses = 0, serverCloses = 0, rejectedChanges = 0;
  const capacity = {original: 'capacity'};
  const account = Buffer.from(JSON.stringify({entries: [{resource: {any_of: ['result/main']}},
    {resource: {any_of: ['run']}}]}));
  const ports = {
    assert, exactTargetPairs, database: 'physical.duckdb', hostCapacityPolicy: capacity,
    process: {execPath: 'node', env: {ACTQL_TEST_QUERY_DUCKDB_ADOPTER: 'native-adopter.mjs'}},
    resolve: (path: string) => path,
    execFileSync(executable: string, args: [string, string]) {
      assert.equal(executable, 'node');
      assert.equal(args[0], 'native-adopter.mjs');
      const target: Target = JSON.parse(args[1]);
      adoptions.push(target);
      const wire = JSON.stringify({native: {source: {table: target.table, schema: target.schema}}});
      originals.set(target.directory, wire);
      files.set(target.directory + '/source/source-installation.json', wire);
    },
    async readFile(path: string) {
      if (path.endsWith('/source/account.json')) return account;
      return files.get(path) ?? 'fixture-TLS';
    },
    async writeFile(path: string, bytes: string) {files.set(path, bytes);},
    observe: () => () => ({original: 'no-provider-I/O'}),
    async connect(options: ConnectionOptions) {
      const {directory} = options.installation;
      assert.deepEqual(Object.keys(options.installation), ['directory']);
      if (files.get(directory + '/source/source-installation.json') !== originals.get(directory)) {
        rejectedChanges++;
        throw Object.assign(new Error('Changed physical target'), {code: 'LocalHostOpeningUnavailable'});
      }
      installed.set(directory, (installed.get(directory) ?? 0) + 1);
      return {async close() {
        const remaining = installed.get(directory)! - 1;
        if (remaining === 0) installed.delete(directory);
        else installed.set(directory, remaining);
      }};
    },
    async exercisePublicQueryInput(_connect: unknown, options: ConnectionOptions, input: QueryInput) {
      calls.push({options, input});
      if (options.mode === 'local') {
        const client = await ports.connect(options);
        await client.close();
        return;
      }
      const host = opened.at(-1)!;
      assert.deepEqual(Object.keys(host).sort(), ['authenticate', 'authorization', 'directory']);
      assert.deepEqual({principal: host.authorization.principal, connection: host.authorization.connection,
        realization: host.authorization.realization}, {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired'});
      assert.strictEqual(host.authorization.currentAccount('operator'), account);
      assert.equal(host.authorization.currentAccount('foreign'), undefined);
      assert.equal(host.authenticate('Bearer fixture-token'), 'operator');
      assert.equal(host.authenticate('Bearer other-token'), undefined);
      assert.equal(adoptions.at(-1)!.directory, host.directory, 'the HTTP Host uses the selected Native original');
    },
    async openInstalledRemoteHttpHost(options: HttpHost) {
      opened.push(options);
      return {handler() {}, async close() {hostCloses++;}};
    },
    createServer() {
      return {listen(_port: number, _host: string, callback: () => void) {callback();}, address() {return {port: 443};},
        closeAllConnections() {}, close(callback: () => void) {serverCloses++; callback();}};
    },
  };
  const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
  await AsyncFunction(...Object.keys(ports),
    `return (${source.slice(entry!.start, entry!.end)})();`)(...Object.values(ports));
  assert.equal(opened.length, 4);
  assert.equal(hostCloses, 4);
  assert.equal(serverCloses, 4);
  assert.equal(calls.length, 8);
  assert.equal(rejectedChanges, 2);
  assert.deepEqual(adoptions, exactTargetPairs.flatMap(({field, targets}: {field: string;
    targets: {schema: string; table: string}[]}) => targets.flatMap(({schema, table}, index) =>
    ['local', 'remote'].map(mode => ({directory: `exact-${field}-${mode}-${index}`,
      database: 'physical.duckdb', schema, table, alias: 'records', capacity, reverseSourceFields: mode === 'remote'})))));
  assert.equal(installed.size, 0, 'every retained original Host lease must be closed');
  assert.deepEqual(calls.map(({input}) => input.successes[0].expected), [
    [{id: 101, amount: 11}], [{id: 101, amount: 11}],
    [{id: 202, amount: 22}], [{id: 202, amount: 22}],
    [{id: 303, amount: 33}], [{id: 303, amount: 33}],
    [{id: 404, amount: 44}], [{id: 404, amount: 44}],
  ]);
});

test('packed two-source observations retain the same scoped policy as their source registration', async () => {
  const {parse} = await import('acorn');
  const accountFrom = async (path: string) => {
    const source = await readFile(new URL(path, import.meta.url), 'utf8');
    const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
    const accounts: SyntaxNode[] = [];
    const visit = (node: SyntaxNode | null | undefined) => {
      if (node === null || typeof node !== 'object') return;
      if (node.type === 'Property' && node.key.name === 'accountConfiguration') accounts.push(node.value as SyntaxNode);
      for (const value of Object.values(node)) {
        if (Array.isArray(value)) value.forEach(visit);
        else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
      }
    };
    visit(syntax as unknown as SyntaxNode);
    assert.equal(accounts.length, 1);
    const [account] = accounts;
    return JSON.parse(Function('canonical', 'userInfo',
      `return (${source.slice(account.start, account.end)});`)(JSON.stringify,
        () => ({username: 'two-source-operator'})));
  };
  const packed = await accountFrom('./fixtures/packed-two-source-public-query.mjs');
  const source = await accountFrom('../adapters/host-node/two-source-public-host.test.mjs');
  assert.deepEqual(packed, source, 'ordinary packed observations use the existing source operator policy');
  assert.deepEqual(packed.entries[1], {entry_id: 'read-owned-test-run-results', outcome: 'allow',
    principal: {any_of: ['two-source-operator']}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['result/joined', 'result/single_source', 'run']},
    operation: {any_of: ['read']}, exclusions: []});
});

test('documented two-source HTTPS example presents the adopted Account to the public Host', async () => {
  const {source, nodes} = await fixtureSyntax('./fixtures/packed-two-source-example.mjs');
  const account = nodes.find(node => node.type === 'VariableDeclarator' && node.id.name === 'account');
  assert(account);
  assert.match(source.slice(account.init.start, account.init.end), /readFile\(resolve\(directory, 'source\/account\.json'\)\)/u);
  const opening = nodes.find(node => node.type === 'CallExpression' && node.callee.name === 'openInstalledRemoteHttpHost');
  assert(opening);
  const authorization = opening.arguments[0].properties.find(property => property.key.name === 'authorization');
  assert(authorization);
  const input = authorization.value as SyntaxNode;
  const original = Buffer.from('adopted Account original');
  const selected = Function('account', `return (${source.slice(input.start, input.end)});`)(original);
  assert.equal(selected.principal, 'operator');
  assert.equal(selected.connection, 'cli');
  assert.equal(selected.realization, 'duckdb-acquired');
  assert.equal(selected.currentAccount(), original);
});

test('two-source example setup forwards its existing declared source capacity', async () => {
  const {source, nodes} = await fixtureSyntax('../examples/two-source-join/setup-example.mjs');
  const program = nodes.find(node => node.type === 'Program');
  const code = program!.body.filter(node => node.type !== 'ImportDeclaration')
    .map(node => source.slice(node.start, node.end)).join('\n')
    .replaceAll("import.meta.resolve('@actql/local-node')", "'file:///installed/index.mjs'")
    .replaceAll('await import(setup.href)', '({adoptNativeDuckDbSources: adoptOriginal})')
    .replaceAll('import.meta.url', JSON.stringify(new URL('../examples/two-source-join/setup-example.mjs', import.meta.url).href));
  const capacity = {max_artifact_rows: 1000};
  for (const changed of [false, true]) {
    const written = new Map();
    const adoptions: {capacity: typeof capacity}[] = [];
    const ports = {
      assert, URL, join, pathToFileURL, fileURLToPath: (url: URL) => url.pathname,
      process: {argv: ['node', 'setup-example.mjs'], env: {ACTQL_CHECKOUT: '/checkout'}},
      resolve: (...parts: string[]) => parts.join('/'), async mkdir() {}, console: {log() {}},
      async readFile(url: URL) {
        if (url.pathname.endsWith('database-rows.json')) return JSON.stringify({left: [], right: []});
        return JSON.stringify({host_policy_profile: {capacity: changed && url.pathname.endsWith('right.environment.json')
          ? {...capacity, max_artifact_rows: 999} : capacity}, connector_capabilities: [{source_ref: 'original-source'}]});
      },
      async writeFile(path: string, bytes: string) {written.set(path, JSON.parse(bytes));},
      async adoptOriginal(options: {capacity: typeof capacity}) {adoptions.push(options);},
      DuckDBInstance: {async create() {return {async connect() {return {async run() {}, closeSync() {}};}, closeSync() {}};}},
    };
    const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
    const run = () => AsyncFunction(...Object.keys(ports), code)(...Object.values(ports));
    if (changed) {
      await assert.rejects(run(), {code: 'ERR_ASSERTION'});
      assert.equal(written.has('two-source-example-data/connection.json'), false);
      assert.equal(adoptions.length, 0);
    } else {
      await run();
      assert.equal(adoptions.length, 1);
      assert.deepEqual(adoptions[0].capacity, capacity);
      assert.deepEqual(written.get('two-source-example-data/connection.json').installation,
        {directory: 'two-source-example-data/actql-state'});
    }
  }
});

test('planner Host observation policy leaves original provider read Deny independent', async () => {
  const {source, nodes} = await fixtureSyntax('./fixtures/planner-selection-public-query.mjs');
  const account = nodes.find(node => node.type === 'VariableDeclarator' && node.id.name === 'accountConfiguration');
  const accountConfiguration = Function('canonical', `return (${source.slice(account!.init.start, account!.init.end)});`)(JSON.stringify);
  const declaration = nodes.find(node => node.type === 'FunctionDeclaration' && node.id.name === 'hostAuthorization');
  const create = Function('generateKeyPairSync', 'accountConfiguration', 'canonical', 'userInfo',
    `return (${source.slice(declaration!.start, declaration!.end)});`)(
      () => ({publicKey: {export: () => 'public-fixture'}, privateKey: {export: () => 'private-fixture'}}),
      accountConfiguration, JSON.stringify, () => ({username: 'planner-operator'}));
  const observe = () => {};
  const authorization = create(observe);
  const policy = JSON.parse(authorization.accountConfiguration);
  assert.equal(authorization.observe, observe);
  assert.deepEqual(policy.entries[0], JSON.parse(accountConfiguration('allow', 'write', 'planner-selection-host')).entries[0]);
  assert.deepEqual(policy.entries[1], {entry_id: 'read-original', outcome: 'allow',
    principal: {any_of: ['planner-operator']}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['result/selected', 'run']}, operation: {any_of: ['read']}, exclusions: []});
  assert.deepEqual(JSON.parse(accountConfiguration('deny', 'read', 'provider-original')).entries,
    [{entry_id: 'fixture-entry', outcome: 'deny', principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {any_of: ['read']}, exclusions: []}]);
});

test('exact-string fresh Saved readers forward only the originally recorded operator policy', async () => {
  const original = await fixtureSyntax('./fixtures/packed-public-query.mjs');
  const record = original.nodes.find(node => node.type === 'VariableDeclarator' && node.id.name === 'recordString')!.init;
  const reader = await fixtureSyntax('./fixtures/string-values-restart.mjs');
  const entry = reader.nodes.find(node => node.type === 'IfStatement' &&
    node.test.type === 'UnaryExpression' && node.test.operator === '!' && node.test.argument.name === 'cohortOnly');
  assert.match(original.source, /recordString\(mode, authorization\)\(item\)/u);
  for (const authorization of [undefined, Object.freeze({accountConfiguration: 'original-scoped-policy'})]) {
    const retained = {hostCapacityPolicy: {original: 'capacity'}, sourceProfilePaths: {local: 'local-source', remote: 'remote-source'}} as {hostCapacityPolicy: object; sourceProfilePaths: {local: string; remote: string}; remote: {authorization?: object}};
    const recordString = Function('retainedStrings', `return (${original.source.slice(record.start, record.end)});`)(retained);
    const item = {name: 'exact-string-values', ref: {original: 'run'}, expected: [{value: 'e\u0301'}], columns: [{name: 'value'}]};
    recordString('local', undefined)(item);
    recordString('remote', authorization)(item);
    assert.equal(retained.remote.authorization, authorization);
    if (authorization === undefined) assert.equal(Object.hasOwn(retained.remote, 'authorization'), false);
    const opened: HostOptions[] = [], connections = [];
    let hostCloses = 0, clientCloses = 0;
    const ports = {
      assert, cohortOnly: false, mode: undefined, resolve: (path: string) => path, accepted: () => 1,
      async readFile(path: string) {return path === 'retained-string-results.json' ? JSON.stringify(retained) : 'fixture-TLS';},
      async connect(options: ConnectionOptions) {
        connections.push(options);
        return {async attach(ref: unknown) {
          assert.deepEqual(ref, item.ref);
          return {async status() {return {status: 'succeeded'};}, result() {
            return {async all() {return item.expected;}, async describe() {return {columns: item.columns};}};
          }};
        }, async close() {clientCloses++;}};
      },
      async openInstalledRemoteHttpHost(options: HostOptions) {
        opened.push(options);return {handler() {}, async close() {hostCloses++;}};
      },
      createServer() {return {listen(_port: number, _host: string, callback: () => void) {callback();}, address() {return {port: 443};},
        closeAllConnections() {}, close(callback: () => void) {callback();}};},
      userInfo: () => ({username: 'saved-operator'}), console: {log() {}},
    };
    const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
    await AsyncFunction(...Object.keys(ports), reader.source.slice(entry!.start, entry!.end))(...Object.values(ports));
    assert.equal(opened.length, 1);
    assert.deepEqual(opened[0].authorization, authorization);
    assert.equal(connections.length, 2);
    assert.equal(hostCloses, 1);
    assert.equal(clientCloses, 2);
  }
});

test('planner Local and HTTPS constructors retain the supplied original source capacity', async () => {
  const {source, nodes} = await fixtureSyntax('./fixtures/planner-selection-public-query.mjs');
  const declaration = nodes.find(node => node.type === 'FunctionDeclaration' && node.id.name === 'openSingleSourcePublicHost');
  const opened: HostOptions[] = [], connected: ConnectionOptions[] = [];
  let closes = 0;
  const create = Function('createServer', 'userInfo',
    `return (${source.slice(declaration!.start, declaration!.end)});`)(() => ({
      listen(_port: number, _host: string, callback: () => void) {callback();}, address() {return {port: 443};},
      closeAllConnections() {}, close(callback: () => void) {callback();},
    }), () => ({username: 'planner-operator'}));
  const hostCapacityPolicy = Object.freeze({max_artifact_rows: 1000});
  for (const mode of ['local', 'https']) {
    const running = await create({mode, directory: mode, sourceProfilePath: 'original-source',
      tls: {key: 'fixture', cert: 'fixture'}, authorization: {original: 'policy'}, hostCapacityPolicy,
      async connect(options: ConnectionOptions) {connected.push(options);},
      async openInstalledRemoteHttpHost(options: HostOptions) {
        opened.push(options);return {handler() {}, async close() {closes++;}};
      }});
    await running.connect();
    await running.close();
  }
  assert.equal(connected[0].installation.hostCapacityPolicy, hostCapacityPolicy);
  assert.equal(opened[0].hostCapacityPolicy, hostCapacityPolicy);
  assert.equal(closes, 1);
});

test('planner refusals require the exact original durable preparation outcome', async () => {
  const {source, nodes} = await fixtureSyntax('./fixtures/planner-selection-public-query.mjs');
  const branch = nodes.find(node => node.type === 'IfStatement' &&
    source.slice(node.test.start, node.test.end) === 'item.denyRead || item.deferred');
  for (const scenario of [
    {item: {denyRead: true}, code: 'ACTQL_E_ACCOUNT_DENIED', kind: 'preparation_failed', valid: true},
    {item: {deferred: true}, code: 'ClientProgramRejected', kind: 'preparation_failed', valid: true},
    {item: {deferred: true}, code: 'ClientProgramUnsupported', kind: 'preparation_failed', valid: false},
    {item: {deferred: true}, code: 'ClientProgramRejected', kind: 'not_accepted', valid: false},
    {item: {deferred: true}, code: 'ClientProgramRejected', kind: 'preparation_failed', foreign: true, valid: false},
  ]) {
    const submissionRef = {original: 'fixture-submission'};
    const outcome = {kind: scenario.kind, submissionRef: scenario.foreign ? {foreign: 'submission'} : submissionRef,
      problem: {code: scenario.code}};
    let durableLookups = 0, runObservations = 0;
    const ports = {assert, items: [scenario.item], text: 'original-program', requestId: 'original-request', submissionRef,
      client: {async startSource() {throw Object.assign(new Error('SubmissionPreparationFailed'),
        {code: 'SubmissionPreparationFailed', outcome});},
        async lookupRequest() {assert.fail('legacy name lookup is not this original submission');},
        async lookupSubmission(ref: unknown) {assert.equal(ref, submissionRef);durableLookups++;return outcome;}},
      provider: {snapshot: () => ({sourceIo: 0})}, before: {sourceIo: 0},
      events: [], readSelection: () => ({original: 'selection'}), assertSelection() {},
      acceptedRuns(directory: string) {
        assert.equal(directory, 'original-fixture');
        runObservations++;
        return 0;
      },
      directory: 'original-fixture', mode: 'local', installation: {source: {}},
      observations: [],
    };
    const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
    const run = () => AsyncFunction(...Object.keys(ports),
      'for (const item of items) {' + source.slice(branch!.start, branch!.end) + '}')(...Object.values(ports));
    if (scenario.valid) {
      await run();
      assert.equal(durableLookups, 1);
      assert.equal(runObservations, 1);
      assert.equal(ports.observations.length, 1);
    } else {
      await assert.rejects(run(), {code: 'ERR_ASSERTION'});
      assert.equal(durableLookups, 0);
      assert.equal(runObservations, 0);
    }
  }
});

test('Host failure diagnostics preserve original authorization and observer call semantics', () => {
  const result = Promise.resolve('original-return'), receiver = {}, detail = {code: 'ClientHostFailure'};
  const context = {}, calls: {receiver: unknown; args: unknown[]}[] = [];
  const authorization = Object.freeze({accountConfiguration: 'original-account', current: () => false,
    observe(...args: unknown[]) {
      calls.push({receiver: this, args});
      if (args[0] === 'model_recovery_failed') throw undefined;
      return result;
    }});
  const diagnostic = createPackedHostFailureDiagnostics(() => {});
  const wrapped = diagnostic.authorization(authorization);
  assert.equal(wrapped.accountConfiguration, authorization.accountConfiguration);
  assert.equal(wrapped.current, authorization.current);
  assert.equal(Reflect.apply(wrapped.observe, receiver, ['dispatch_failed', detail, context, 4]), result);
  let rejected = false;
  try { Reflect.apply(wrapped.observe, receiver, ['model_recovery_failed', detail]); }
  catch (error) { rejected = true; assert.equal(error, undefined); }
  assert.equal(rejected, true);
  assert.deepEqual(calls, [{receiver, args: ['dispatch_failed', detail, context, 4]},
    {receiver, args: ['model_recovery_failed', detail]}]);
  assert.equal(Object.hasOwn(diagnostic.authorization(undefined), 'accountConfiguration'), false);
});

test('Host failure diagnostics copy only allowlisted codes and own numeric tags without getters or payloads', () => {
  let reads = 0;
  const privateGetter = () => { reads++; throw new Error('PRIVATE_DIAGNOSTIC_PAYLOAD'); };
  const cause = Object.defineProperties({$tag: 6, _0: {$tag: 3}}, {
    message: {get: privateGetter}, stack: {get: privateGetter}, payload: {get: privateGetter},
  });
  const diagnostic = createPackedHostFailureDiagnostics(() => {});
  const authorization = diagnostic.authorization(undefined);
  authorization.observe('effect_start_failed', Object.defineProperties({code: 'ClientHostFailure', cause}, {
    ref: {get: privateGetter}, message: {get: privateGetter}, stack: {get: privateGetter},
  }));
  authorization.observe('dispatch_failed', Object.create({code: 'PRIVATE_DIAGNOSTIC_PAYLOAD', issueTag: 99}, {
    code: {get: privateGetter}, issueTag: {value: Infinity}, nestedIssueTag: {value: -1},
  }));
  authorization.observe('model_resume_failed', {code: 'PRIVATE_DIAGNOSTIC_PAYLOAD', issueTag: '6'});
  authorization.observe('dispatch_failed', new Proxy({}, {getOwnPropertyDescriptor: privateGetter}));
  authorization.observe('PRIVATE_DIAGNOSTIC_PAYLOAD', {code: 'ClientHostFailure'});
  const report = diagnostic.report();
  assert.equal(reads, 0);
  assert.equal(report.bestEffort, true);
  assert.equal(report.correlated, false);
  assert.equal(report.available, false);
  assert.equal(report.unavailable, true);
  assert.deepEqual(report.records, [
    {event: 'effect_start_failed', code: 'ClientHostFailure', issueTag: 6, nestedIssueTag: 3},
    {event: 'dispatch_failed'}, {event: 'model_resume_failed', codeOmitted: true},
    {event: 'dispatch_failed'},
  ]);
  assert.equal(JSON.stringify(report).includes('PRIVATE_DIAGNOSTIC_PAYLOAD'), false);
});

test('Host failure diagnostics read inherited MoonBit tags through only two DATA prototype hops', () => {
  let reads = 0;
  const privateGetter = () => { reads++; throw new Error('PRIVATE_PROTOTYPE_PAYLOAD'); };
  const privateFields = Object.fromEntries(['constructor', 'message', 'stack', 'payload'].map(key =>
    [key, {get: privateGetter}]));
  const outer = Object.defineProperties({$tag: 308}, privateFields);
  const inner = Object.defineProperties({$tag: 4}, privateFields);
  const diagnostic = createPackedHostFailureDiagnostics(() => {});
  const authorization = diagnostic.authorization(undefined);
  for (const hops of [1, 2]) {
    const wrap = (prototype: object | null) => hops === 1 ? Object.create(prototype) : Object.create(Object.create(prototype));
    const cause = Object.defineProperty(wrap(outer), '_0', {value: wrap(inner)});
    authorization.observe('effect_start_failed', {code: 'ClientHostFailure', cause});
  }
  authorization.observe('effect_start_failed', {code: 'ClientHostFailure',
    cause: Object.create(Object.create(Object.create({$tag: 999})))});
  authorization.observe('effect_start_failed', {code: 'ClientHostFailure',
    cause: Object.create(new Proxy({$tag: 999}, {
      getOwnPropertyDescriptor: privateGetter, getPrototypeOf: privateGetter, get: privateGetter,
    }))});
  authorization.observe('effect_start_failed', {code: 'ClientHostFailure',
    cause: Object.create(Object.defineProperty({}, '$tag', {get: privateGetter}))});
  const report = diagnostic.report();
  assert.equal(reads, 0);
  assert.equal(report.available, false);
  assert.equal(report.unavailable, true);
  assert.deepEqual(report.records, [
    {event: 'effect_start_failed', code: 'ClientHostFailure', issueTag: 308, nestedIssueTag: 4},
    {event: 'effect_start_failed', code: 'ClientHostFailure', issueTag: 308, nestedIssueTag: 4},
    {event: 'effect_start_failed', code: 'ClientHostFailure'},
    {event: 'effect_start_failed', code: 'ClientHostFailure'},
    {event: 'effect_start_failed', code: 'ClientHostFailure'},
  ]);
  assert.equal(JSON.stringify(report).includes('PRIVATE_PROTOTYPE_PAYLOAD'), false);
});

test('Host failure diagnostics retain at most eight recent sanitized records and absence stays unavailable', () => {
  const diagnostic = createPackedHostFailureDiagnostics(() => { throw new Error('ignored-report'); });
  assert.equal(diagnostic.report().available, false);
  assert.equal(diagnostic.report().unavailable, true);
  const authorization = diagnostic.authorization(undefined);
  for (let index = 0; index < 10; index++) {
    authorization.observe('dispatch_failed', {code: 'MoonBitHostFailure', issueTag: index});
  }
  const report = diagnostic.report();
  assert.equal(report.available, true);
  assert.equal(report.truncated, true);
  assert.deepEqual(report.records.map(record => record.issueTag), [2, 3, 4, 5, 6, 7, 8, 9]);
});

test('cold cohort restart preserves recorded authorization without Graph-only observer metadata', async () => {
  const {parse} = await import('acorn');
  const {observeRetainedGraphDispatch} = await import('./fixtures/retained-graph-observer.mjs');
  const source = await readFile(new URL('./fixtures/string-values-restart.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const boundary = syntax.body.find((node): node is import('acorn').FunctionDeclaration =>
    node.type === 'FunctionDeclaration' && node.id?.name === 'verifyRetainedResults');
  assert.ok(boundary);
  const loops = boundary.body.body.filter(node =>
    node.type === 'ForOfStatement' && (node.right as import('acorn').Identifier).name === 'cohorts');
  assert.equal(loops.length, 1);
  const policySource = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  const policySyntax = parse(policySource, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations: SyntaxNode[] = [];
  const visit = (node: SyntaxNode | null | undefined) => {
    if (node === null || typeof node !== 'object') return;
    if (node.type === 'FunctionDeclaration' && node.id.name === 'createPublicQueryHttpAuthorization') {
      declarations.push(node);
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
    }
  };
  visit(policySyntax as unknown as SyntaxNode);
  assert.equal(declarations.length, 1);
  const [declaration] = declarations;
  const create = Function('userInfo', 'canonical', 'publicQueryResultOracles',
    `return (${policySource.slice(declaration.start, declaration.end)});`)(
      () => ({username: 'cold-reader'}), JSON.stringify, publicQueryResultOracles);
  const authorization = Object.freeze(create({primaryResultName: 'answer', successes: [
    {name: 'recorded', results: {answer: {}, secondary: {}}},
  ]}));
  const graphAuthorization = Object.freeze({...authorization,
    reviewers: [{keyId: 'fixture-only'}], hostKey: {privateKey: 'fixture-only'}});
  const cohorts = ['local', 'remote'].flatMap(mode => [
    {mode, directory: `${mode}-ordinary`, authorization},
    {mode, directory: `${mode}-observed`, authorization: graphAuthorization, expectedSampleNames: ['authored']},
    {mode, directory: `${mode}-no-recorded-policy`},
  ]);
  const reads: {cohort: Cohort; options: ConnectionOptions}[] = [], opened: HostOptions[] = [], wrapped: unknown[] = [], completedRoots: string[] = [], physicalDispatches: unknown[][] = [];
  let hostsClosed = 0, serversClosed = 0, workerChecks = 0;
  const ports = {
    assert, cohorts, completedRoots, physicalDispatches, mode: undefined,
    worker: {check() {workerChecks++;}},
    observeRetainedGraphDispatch(original: Parameters<typeof observeRetainedGraphDispatch>[0], events: Parameters<typeof observeRetainedGraphDispatch>[1]) {
      wrapped.push(original);
      return observeRetainedGraphDispatch(original, events);
    },
    async readRetainedCohort(cohort: Cohort, options: ConnectionOptions) {reads.push({cohort, options});},
    async openInstalledRemoteHttpHost(options: HostOptions) {
      opened.push(options);
      return {handler() {}, async close() {hostsClosed++;}};
    },
    createServer() {
      return {listen(_port: number, _host: string, callback: () => void) {callback();}, address() {return {port: 443};},
        closeAllConnections() {}, close(callback: () => void) {serversClosed++; callback();}};
    },
    async readFile() {return 'synthetic-TLS-fixture';},
    userInfo() {return {username: 'cold-reader'};},
  };
  const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
  await AsyncFunction(...Object.keys(ports), source.slice(loops[0].start, loops[0].end))(...Object.values(ports));
  assert.deepEqual(completedRoots, cohorts.map(cohort => cohort.directory));
  assert.equal(reads.length, 6);
  assert.equal(workerChecks, 6);
  assert.equal(hostsClosed, 3);
  assert.equal(serversClosed, 3);
  assert.deepEqual(wrapped, [graphAuthorization, graphAuthorization]);
  assert.deepEqual(physicalDispatches, []);
  const policy = JSON.parse(authorization.accountConfiguration);
  assert.deepEqual(policy.entries.map((entry: AccountEntry) => ({principal: entry.principal,
    connection: entry.connection, resource: entry.resource, operation: entry.operation})), [
    {principal: {any_of: ['cold-reader']}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/answer', 'result/secondary', 'run']}, operation: {any_of: ['read']}},
    {principal: {any_of: ['cold-reader']}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['duckdb-acquired']}, operation: {any_of: ['write']}},
  ]);
  for (const {cohort, options} of reads) {
    const original = cohort.authorization;
    const installed = cohort.mode === 'local' ? options.installation :
      opened.find(item => item.directory === cohort.directory);
    assert.ok(installed);
    if (original === undefined) {
      assert.equal(installed.authorization, undefined, 'missing recorded policy must not invent grants');
    } else if (cohort.expectedSampleNames === undefined) {
      assert.equal(installed.authorization, original,
        'ordinary cold reader forwards the SAME recorded operator policy');
    } else {
      assert.equal(installed.authorization!.accountConfiguration, original.accountConfiguration);
      assert.equal(installed.authorization!.hostKey, original.hostKey);
      assert.equal(installed.authorization!.reviewers, original.reviewers);
      assert.equal(typeof installed.authorization!.faultInjection, 'function');
    }
  }
});

test('public query fixture names preserve explicit and structured exports independently of product output', () => {
  const expected = [{value: 1}], columns = [{name: 'value'}] as unknown as NonNullable<QueryCase['columns']>;
  const implicit = {format: 'sql' as const, text: 'SELECT 1 AS value', expected, columns};
  assert.deepEqual(publicQueryResultOracles(implicit), {main: {rows: expected, columns}});
  assert.deepEqual(publicQueryResultOracles({...implicit, resultName: 'answer'}),
    {answer: {rows: expected, columns}});
  for (const format of ['json', 'aql-json'] as const) {
    const structured = {...implicit, format, text: JSON.stringify({results: {answer: {from: {stage: 'main', result: 'answer'}}}})};
    assert.deepEqual(publicQueryResultOracles(structured), {answer: {rows: expected, columns}});
    assert.throws(() => publicQueryResultOracles({...structured,
      text: JSON.stringify({results: {answer: {}, other: {}}})}), /requires authored result oracles/u);
  }
  const results = {original: {rows: expected, columns}, answer: {rows: [], columns}};
  assert.equal(publicQueryResultOracles({...implicit, results}), results);
  assert.equal(publicQueryResultOracles(implicit).main.rows, expected);
});

test('scoped ORDER fixtures read the explicit authored export', async () => {
  const scope = JSON.parse(await readFile(new URL(
    '../spec/frontend/fixtures/pipe-scope/cases.json', import.meta.url), 'utf8'));
  const cases = scope.successes.filter((item: QueryCase) => item.name.startsWith('scoped-order-'));
  assert.equal(cases.length, 4);
  for (const item of cases) {
    assert.match(item.text, /\|> RESULT answer$/u);
    assert.equal(item.resultName, 'answer');
    assert.deepEqual(publicQueryResultOracles(item), {
      answer: {rows: item.expected, columns: item.columns},
    });
  }
});
async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-transport-owner-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  return directory;
}

test('private Inspector is off by default and cannot read the ordinary target or report', async () => {
  let reads = 0;
  const sourceURL = new Proxy({} as URL, {get() {reads++; throw new Error('not selected');}});
  for (const enabled of [undefined, false]) {
    const observer = await observePackedSubmissionCause({sourceURL, enabled,
      report() {reads++; throw new Error('not selected');}});
    await observer.close(); await observer.close();
  }
  assert.equal(reads, 0);
});

test('packed cause observer captures only the first original DATA and resumes late notifications', {timeout: 5000}, async () => {
  const session = new EventEmitter() as FixtureSession, port = new EventEmitter() as FixturePort, messages: FixtureMessage[] = [], calls: string[] = [];
  const source = 'original diagnostic boundary', url = 'file:///original-boundary.mjs';
  let original: unknown = Object.assign(new Error('private-original'), {code: 'EIO'}), inspections = 0;
  let notifyClosed: (() => void) | undefined;
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  session.connectToMainThread = () => {};
  session.disconnect = () => calls.push('disconnect');
  port.postMessage = value => messages.push(value);
  port.close = () => notifyClosed!();
  session.post = (method, params, callback) => queueMicrotask(() => {
    calls.push(method);
    if (method === 'Debugger.enable') session.emit('Debugger.scriptParsed', {params: {url, scriptId: 'original-script'}});
    let result = {};
    if (method === 'Debugger.getScriptSource') result = {scriptSource: source};
    if (method === 'Debugger.setBreakpointByUrl') result = {breakpointId: 'original-breakpoint'};
    if (method === 'Debugger.evaluateOnCallFrame') {
      inspections++;
      result = {result: {value: collectPackedFailureData(original).originalCauseTypes[0]}};
    }
    callback(null, result);
  });
  await (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port, workerData: {url, frame: 0,
    lineNumber: 0, sha256: createHash('sha256').update(source).digest('hex')}});
  try {
    const pause = () => session.emit('Debugger.paused', {params: {callFrames: [
      {callFrameId: 'original-frame', location: {scriptId: 'original-script'}},
    ]}});
    pause(); await new Promise(resolve => setImmediate(resolve));
    original = new Proxy({}, {getPrototypeOf() {throw new Error('later original read');}});
    pause(); await new Promise(resolve => setImmediate(resolve));
    assert.equal(inspections, 1);
    assert.deepEqual(messages.filter(value => value.kind === 'primary'), [
      {kind: 'primary', types: [{edge: 'original', type: 'Error', code: 'EIO'}]},
    ]);
    assert.equal(calls.filter(value => value === 'Debugger.resume').length, 2);
  } finally {port.emit('message', {kind: 'close'}); await closed;}
  assert.equal(calls.filter(value => value === 'disconnect').length, 1);
});

test('packed cause observer drains the original resume acknowledgement before session retirement', {timeout: 5000}, async () => {
  const source = 'original diagnostic fixture', url = 'file:///original-diagnostic-fixture.mjs';
  const calls: string[] = [], messages: FixtureMessage[] = [], port = new EventEmitter() as FixturePort, session = new EventEmitter() as FixtureSession;
  let resume: (() => void) | undefined, notifyResume: (() => void) | undefined, notifyLoaded: (() => void) | undefined, notifyClosed: (() => void) | undefined;
  const resuming = new Promise<void>(resolve => {notifyResume = resolve;});
  const loaded = new Promise<void>(resolve => {notifyLoaded = resolve;});
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  port.postMessage = value => {messages.push(value); if (value.kind === 'loaded') notifyLoaded!();};
  port.close = () => {calls.push('port.close'); notifyClosed!();};
  session.connectToMainThread = () => calls.push('connect');
  session.disconnect = () => calls.push('disconnect');
  session.post = (method, parameters, callback) => {
    calls.push(method);
    if (method === 'Debugger.resume') {resume = () => callback(null, {}); notifyResume!(); return;}
    queueMicrotask(() => callback(null,
      method === 'Debugger.setBreakpointByUrl' ? {breakpointId: 'original-breakpoint'} :
      method === 'Debugger.getScriptSource' ? {scriptSource: source} :
      method === 'Debugger.evaluateOnCallFrame' ? {result: {value: [{edge: 'original', type: 'Error'}]}} : {}));
  };
  await (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port,
    workerData: {url, frame: 0, lineNumber: 0, sha256: createHash('sha256').update(source).digest('hex')}});
  try {
    session.emit('Debugger.scriptParsed', {params: {url, scriptId: 'original-script'}});
    await loaded;
    session.emit('Debugger.paused', {params: {callFrames: [{
      callFrameId: 'original-frame', location: {scriptId: 'original-script'},
    }]}});
    await resuming;
    port.emit('message', {kind: 'close'});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls.includes('Debugger.disable'), false, 'Disable cannot overlap the original resume flight');
    assert.equal(calls.includes('disconnect'), false);
  } finally {
    resume?.(); port.emit('message', {kind: 'close'}); await closed;
  }
  assert.equal(calls.filter(value => value === 'disconnect').length, 1);
  assert.equal(calls.filter(value => value === 'port.close').length, 1);
  assert.equal(messages.filter(value => value.kind === 'primary').length, 1);
});

for (const method of ['Debugger.enable', 'Debugger.getScriptSource']) {
test(`packed cause observer drains original ${method} before retiring its session once`, {timeout: 5000}, async () => {
  const source = 'original startup fixture', url = 'file:///original-startup-fixture.mjs';
  const calls: string[] = [], session = new EventEmitter() as FixtureSession, port = new EventEmitter() as FixturePort;
  let release: (() => void) | undefined, notifyPending: (() => void) | undefined, notifyClosed: (() => void) | undefined;
  const pending = new Promise<void>(resolve => {notifyPending = resolve;});
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  port.postMessage = () => {};
  port.close = () => {calls.push('port.close'); notifyClosed!();};
  session.connectToMainThread = () => {};
  session.disconnect = () => calls.push('disconnect');
  session.post = (selected, parameters, callback) => {
    calls.push(selected);
    const result = selected === 'Debugger.setBreakpointByUrl' ? {breakpointId: 'original-breakpoint'} :
      selected === 'Debugger.getScriptSource' ? {scriptSource: source} : {};
    if (selected === method) {release = () => callback(null, result); notifyPending!();}
    else queueMicrotask(() => callback(null, result));
  };
  const starting = (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port,
    workerData: {url, frame: 0, lineNumber: 0, sha256: createHash('sha256').update(source).digest('hex')}});
  try {
    if (method === 'Debugger.getScriptSource') {
      await starting;
      session.emit('Debugger.scriptParsed', {params: {url, scriptId: 'original-script'}});
    }
    await pending;
    port.emit('message', {kind: 'close'});
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls.includes('Debugger.disable'), false);
    assert.equal(calls.includes('disconnect'), false);
  } finally {
    release?.(); port.emit('message', {kind: 'close'}); await starting; await closed;
  }
  assert.equal(calls.filter(value => value === 'disconnect').length, 1);
  assert.equal(calls.filter(value => value === 'Debugger.disable').length, 1);
  assert.equal(calls.filter(value => value === 'port.close').length, 1);
  if (method === 'Debugger.enable') assert.equal(calls.includes('Debugger.setBreakpointByUrl'), false);
});
}

for (const matches of [true, false]) {
test(`packed cause observer validates an already loaded ${matches ? 'matching' : 'mismatched'} Source before arming its boundary`, {timeout: 5000}, async () => {
  const source = 'original loaded Source', url = 'file:///original-loaded-source.mjs';
  const session = new EventEmitter() as FixtureSession, port = new EventEmitter() as FixturePort, calls: string[] = [], messages: FixtureMessage[] = [];
  let release: (() => void) | undefined, notifyPending: (() => void) | undefined, notifyClosed: (() => void) | undefined;
  const pending = new Promise<void>(resolve => {notifyPending = resolve;});
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  session.connectToMainThread = () => {};
  session.disconnect = () => calls.push('disconnect');
  port.postMessage = value => messages.push(value);
  port.close = () => {calls.push('port.close'); notifyClosed!();};
  session.post = (method, parameters, callback) => {
    calls.push(method);
    if (method === 'Debugger.getScriptSource') {
      release = () => callback(null, {scriptSource: matches ? source : 'different Source'});
      notifyPending!();
      return;
    }
    queueMicrotask(() => {
      if (method === 'Debugger.enable') session.emit('Debugger.scriptParsed', {
        params: {url, scriptId: 'original-loaded-script'},
      });
      callback(null, method === 'Debugger.setBreakpointByUrl'
        ? {breakpointId: 'original-breakpoint'} : {});
    });
  };
  const starting = (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port,
    workerData: {url, frame: 0, lineNumber: 0,
      sha256: createHash('sha256').update(source).digest('hex')}});
  try {
    await pending;
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(calls.includes('Debugger.setBreakpointByUrl'), false,
      'An already loaded original must finish its Source validation before its boundary is armed');
    assert.equal(messages.some(value => value.kind === 'ready'), false);
    release!();
    await starting;
    assert.equal(calls.includes('Debugger.setBreakpointByUrl'), matches);
    assert.equal(messages.some(value => value.kind === 'ready'), matches);
    assert.equal(messages.some(value => value.kind === 'loaded'), matches);
    assert.equal(messages.some(value => value.kind === 'unavailable'), !matches);
  } finally {
    release?.(); port.emit('message', {kind: 'close'}); await starting; await closed;
  }
  assert.equal(calls.filter(value => value === 'disconnect').length, 1);
  assert.equal(calls.filter(value => value === 'port.close').length, 1);
});
}

test('packed cause observer still arms a later-loaded Source before its original import', {timeout: 5000}, async () => {
  const source = 'original later Source', url = 'file:///original-later-source.mjs';
  const session = new EventEmitter() as FixtureSession, port = new EventEmitter() as FixturePort, messages: FixtureMessage[] = [];
  let notifyLoaded: (() => void) | undefined, notifyClosed: (() => void) | undefined;
  const loaded = new Promise<void>(resolve => {notifyLoaded = resolve;});
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  session.connectToMainThread = () => {};
  session.disconnect = () => {};
  session.post = (method, parameters, callback) => queueMicrotask(() => callback(null,
    method === 'Debugger.getScriptSource' ? {scriptSource: source} :
    method === 'Debugger.setBreakpointByUrl' ? {breakpointId: 'original-breakpoint'} : {}));
  port.postMessage = value => {messages.push(value); if (value.kind === 'loaded') notifyLoaded!();};
  port.close = () => notifyClosed!();
  await (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port,
    workerData: {url, frame: 0, lineNumber: 0,
      sha256: createHash('sha256').update(source).digest('hex')}});
  try {
    assert.deepEqual(messages.map(value => value.kind), ['ready']);
    session.emit('Debugger.scriptParsed', {params: {url, scriptId: 'original-later-script'}});
    await loaded;
    assert.deepEqual(messages.map(value => value.kind), ['ready', 'loaded']);
  } finally {port.emit('message', {kind: 'close'}); await closed;}
});

test('packed cause observer retains its Worker until the disconnect callback turn completes', async () => {
  const session = new EventEmitter() as FixtureSession, port = new EventEmitter() as FixturePort, calls: string[] = [];
  let notifyClosed: (() => void) | undefined;
  const closed = new Promise<void>(resolve => {notifyClosed = resolve;});
  session.connectToMainThread = () => {};
  session.post = (method, parameters, callback) => queueMicrotask(() => callback(null,
    method === 'Debugger.setBreakpointByUrl' ? {breakpointId: 'original-breakpoint'} : {}));
  session.disconnect = () => {
    calls.push('disconnect');
    setImmediate(() => calls.push('disconnect.callback'));
  };
  port.postMessage = () => {};
  port.close = () => {calls.push('port.close'); notifyClosed!();};
  await (runSubmissionCauseObserver as unknown as FixtureObserver)({session, parentPort: port,
    workerData: {url: 'file:///original-disconnect-fixture.mjs', frame: 0, lineNumber: 0,
      sha256: createHash('sha256').update('original disconnect fixture').digest('hex')}});
  port.emit('message', {kind: 'close'});
  await closed;
  assert.deepEqual(calls, ['disconnect', 'disconnect.callback', 'port.close']);
});

test('complete transport inventory rejects missing, duplicate, extra and reordered identities', () => {
  // Independently authored expected identities, not generated from a partition.
  const expected = ['standard/success/a', 'standard/failure/b', 'standard/refusal/c'];
  requireCompleteInventory(expected, [...expected]);
  for (const supplied of [expected.slice(0, 2), [...expected, expected[0]],
    [...expected, 'standard/success/foreign'], [...expected].reverse()]) {
    assert.throws(() => requireCompleteInventory(expected, supplied));
  }
  assert.throws(() => requireCompleteInventory(['duplicate', 'duplicate'], ['duplicate', 'duplicate']));
});

test('two actual workers isolate mutable source state and counters and both settle', async t => {
  const directory = await fixture(t);
  assert.deepEqual(sourceFixturePaths('local', 'standard', directory), {
    database: join(directory, 'records.duckdb'), sourceProfilePath: join(directory, 'source-profile.json'),
  });
  assert.deepEqual(sourceFixturePaths('remote', 'standard', directory), {
    database: join(directory, 'records-remote.duckdb'), sourceProfilePath: join(directory, 'source-profile-remote.json'),
  });
  const owner = createTransportOwner({deadline: Date.now() + 5000, forward() {}});
  try {
    await owner.run(([['local', 11], ['remote', 17]] as const).map(([mode, expected]) => command(mode, `
      import assert from 'node:assert/strict';
      import {writeFile, readFile} from 'node:fs/promises';
      import {ownTransportWorker, sourceFixturePaths} from ${JSON.stringify(helper)};
      const worker = ownTransportWorker();
      const file = sourceFixturePaths(${JSON.stringify(mode)}, 'standard', ${JSON.stringify(directory)}).database;
      globalThis.sourceCounter = 0;
      try {
        for (let row = 0; row < ${expected}; row++) {
          worker.check();
          await writeFile(file, String(row));
          await new Promise(resolve => setTimeout(resolve, 1));
          assert.equal(await readFile(file, 'utf8'), String(row));
          globalThis.sourceCounter++;
        }
        await writeFile(file + '.count', String(globalThis.sourceCounter));
      } finally { worker.release(); }
    `)));
    assert.equal(await readFile(join(directory, 'records.duckdb.count'), 'utf8'), '11');
    assert.equal(await readFile(join(directory, 'records-remote.duckdb.count'), 'utf8'), '17');
    const report = owner.report();
    assert.equal(report.liveChildren, 0);
    assert.equal(new Set(report.children.map(child => child.pid)).size, 2);
    assert.ok(report.children.every(child => child.terminal && child.status === 0));
  } finally { owner.close(); }
});

test('a worker failure remains primary and sibling cancellation finishes cleanup before release', async t => {
  const directory = await fixture(t);
  const owner = createTransportOwner({deadline: Date.now() + 5000, forward() {}});
  const ready = join(directory, 'ready'), cleaned = join(directory, 'cleaned');
  try {
    await assert.rejects(owner.run([
      command('original-failure', `
        import {access} from 'node:fs/promises';
        for (;;) { try { await access(${JSON.stringify(ready)}); break; }
          catch { await new Promise(resolve => setTimeout(resolve, 1)); } }
        process.exitCode = 9;
      `),
      command('sibling', `
        import {writeFile} from 'node:fs/promises';
        import {ownTransportWorker} from ${JSON.stringify(helper)};
        const worker = ownTransportWorker();
        try {
          await writeFile(${JSON.stringify(ready)}, 'ready');
          for (;;) { worker.check(); await new Promise(resolve => setTimeout(resolve, 1)); }
        } finally { await writeFile(${JSON.stringify(cleaned)}, 'closed'); worker.release(); }
      `),
    ]), /PackedQueryWorkerFailed:original-failure/u);
    assert.equal(await readFile(cleaned, 'utf8'), 'closed');
    assert.equal(owner.report().liveChildren, 0);
    assert.ok(owner.report().children.every(child => child.terminal));
    assert.equal(owner.report().children[0].status, 9);
  } finally { owner.close(); }
});

test('one absolute deadline stops both owned workers without granting a new child budget', async () => {
  const deadline = Date.now() + 200;
  const owner = createTransportOwner({deadline, forward() {}});
  try {
    await assert.rejects(owner.run(['local', 'remote'].map(mode => command(mode, `
      import {ownTransportWorker} from ${JSON.stringify(helper)};
      ownTransportWorker();
      setInterval(() => {}, 1000);
    `))), /PackedQueryAcceptanceDeadline/u);
    assert.equal(owner.report().deadline, deadline);
    assert.equal(owner.report().liveChildren, 0);
    assert.ok(owner.report().children.every(child => child.terminal && child.signal === 'SIGKILL'));
    assert.throws(() => owner.check(), /PackedQueryAcceptanceDeadline/u);
  } finally { owner.close(); }
});

test('the two workers consume one aggregate output allowance', async () => {
  const owner = createTransportOwner({deadline: Date.now() + 5000, outputLimit: 100, forward() {}});
  try {
    await assert.rejects(owner.run(['local', 'remote'].map(mode => command(mode,
      `process.stdout.write('x'.repeat(60));`))), /PackedQueryAggregateOutputLimit/u);
    assert.equal(owner.report().liveChildren, 0);
    assert.equal(owner.report().outputLimit, 100);
  } finally { owner.close(); }
});

test('abrupt coordinator death stops its worker through the owned IPC connection', async t => {
  const directory = await fixture(t);
  const stopped = join(directory, 'stopped');
  const worker = `
    import {writeFileSync} from 'node:fs';
    import {ownTransportWorker} from ${JSON.stringify(helper)};
    ownTransportWorker();
    process.on('exit', () => writeFileSync(${JSON.stringify(stopped)}, 'physically stopped'));
    process.send({ready: true});
    setInterval(() => {}, 1000);
  `;
  const parent = spawn(process.execPath, ['--input-type=module', '-e', `
    import {spawn} from 'node:child_process';
    const child = spawn(process.execPath, ['--input-type=module', '-e', ${JSON.stringify(worker)}],
      {stdio: ['ignore', 'ignore', 'ignore', 'ipc'], detached: false});
    child.once('message', () => process.send({ready: true}));
    process.on('disconnect', () => { child.kill('SIGKILL'); process.exit(1); });
  `], {stdio: ['ignore', 'ignore', 'ignore', 'ipc'], detached: false});
  t.after(() => { if (parent.exitCode === null && parent.signalCode === null) parent.kill('SIGKILL'); });
  const terminal = new Promise(resolve => parent.once('close', resolve));
  await new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('fixture worker did not become ready')), 3000);
    parent.once('message', () => { clearTimeout(timer); resolve(); });
    parent.once('error', error => { clearTimeout(timer); reject(error); });
  });
  parent.kill('SIGKILL');
  await terminal;
  const deadline = Date.now() + 3000;
  for (;;) {
    try { assert.equal(await readFile(stopped, 'utf8'), 'physically stopped'); break; }
    catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT' || Date.now() >= deadline) throw error;
      await new Promise(resolve => setTimeout(resolve, 5));
    }
  }
});

test('the serial tail runs once after both terminal workers and its failure is retained', async t => {
  const directory = await fixture(t);
  for (const name of ['packed-query-transports.mjs', 'packed-query-transport-owner.mjs',
    'packed-query-worker.mjs', 'retained-fixture-values.mjs',
    'graph-argument-check.mjs', 'graph-argument-origin-literals.json']) {
    await writeFile(join(directory, name), await readFile(new URL(`./fixtures/${name}`, import.meta.url)));
  }
  await writeFile(join(directory, 'acceptance.mjs'), `
    import {writeFile, readFile} from 'node:fs/promises';
    import {encodeRetainedFixture} from './retained-fixture-values.mjs';
    const mode = process.env.ACTQL_TEST_QUERY_TRANSPORT;
    if (mode === 'tail') {
      await readFile('finished.local'); await readFile('finished.remote');
      await writeFile('tail-once', 'one', {flag: 'wx'});
      throw new Error('IndependentlyAuthoredTailFailure');
    }
    const inventory = [JSON.stringify(['standard', 'refusals', 0, 'authored-case', 'a'.repeat(64)])];
    await writeFile('transport-completion.' + mode + '.json', JSON.stringify({mode, complete: true,
      expectedInventory: inventory, completedInventory: inventory, expectedRetainedCohorts: 0, needsTail: true}));
    await writeFile('retained-cohort-results.' + mode + '.json', encodeRetainedFixture([]));
    await writeFile('finished.' + mode, 'finished');
  `);
  const child = spawn(process.execPath, [join(directory, 'packed-query-transports.mjs')], {
    cwd: directory, env: {...process.env, ACTQL_TEST_QUERY_DEADLINE: String(Date.now() + 5000)},
    stdio: ['ignore', 'pipe', 'pipe'], detached: false,
  });
  child.stdout.resume(); child.stderr.resume();
  const timeout = setTimeout(() => child.kill('SIGKILL'), 5000);
  let status;
  try { status = await new Promise(resolve => child.once('close', resolve)); }
  finally { clearTimeout(timeout); }
  assert.equal(status, 1);
  const report = JSON.parse(await readFile(join(directory, 'transport-processes.json'), 'utf8'));
  assert.equal(report.complete, false);
  assert.equal(report.primaryError, 'IndependentlyAuthoredTailFailure');
  assert.equal(report.liveChildren, 0);
  assert.equal(report.children.length, 2);
  assert.ok(report.children.every((receipt: {terminal: boolean; status: number|null}) => receipt.terminal && receipt.status === 0));
  assert.equal(await readFile(join(directory, 'tail-once'), 'utf8'), 'one');
});

for (const cohortOnly of [false, true]) {
test(`restart assigns each related root to one of two serial transport workers (cohort only: ${cohortOnly})`, async t => {
  const directory = await fixture(t);
  for (const name of ['packed-query-restart-transports.mjs', 'packed-query-transport-owner.mjs',
    'packed-query-worker.mjs', 'retained-fixture-values.mjs']) {
    await writeFile(join(directory, name), await readFile(new URL(`./fixtures/${name}`, import.meta.url)));
  }
  const cohorts = [
    {mode: 'local', directory: 'local-first'}, {mode: 'local', directory: 'local-next'},
    {mode: 'remote', directory: 'remote-first'}, {mode: 'remote', directory: 'remote-next'},
  ];
  await writeFile(join(directory, 'retained-cohort-results.json'), encodeRetainedFixture(cohorts));
  await writeFile(join(directory, 'string-values-restart.mjs'), `
    import {writeFile} from 'node:fs/promises';
    import {transportWorker} from './packed-query-transport-owner.mjs';
    const worker = transportWorker(), mode = process.env.ACTQL_TEST_QUERY_TRANSPORT;
    const expected = mode === 'local' ? ['local-first', 'local-next'] : ['remote-first', 'remote-next'];
    const completedRoots = [];
    for (const root of expected) {
      worker.check();
      await new Promise(resolve => setTimeout(resolve, 1));
      completedRoots.push(root);
    }
    await writeFile('transport-restart.' + mode + '.json', JSON.stringify({mode,
      stringComplete: process.env.ACTQL_TEST_RETAINED_COHORT_ONLY !== '1', completedRoots}));
  `);
  const child = spawn(process.execPath, [join(directory, 'packed-query-restart-transports.mjs')], {
    cwd: directory, env: {...process.env, ACTQL_TEST_RETAINED_COHORT_ONLY: cohortOnly ? '1' : '0',
      ACTQL_TEST_QUERY_RESTART_DEADLINE: String(Date.now() + 5000)},
    stdio: ['ignore', 'pipe', 'pipe'], detached: false,
  });
  child.stdout.resume(); child.stderr.resume();
  const timeout = setTimeout(() => child.kill('SIGKILL'), 5000);
  let status;
  try { status = await new Promise(resolve => child.once('close', resolve)); }
  finally { clearTimeout(timeout); }
  assert.equal(status, 0);
  const report = JSON.parse(await readFile(join(directory, 'transport-restart-processes.json'), 'utf8'));
  assert.equal(report.timeoutMs, 120_000);
  assert.equal(report.complete, true);
  assert.equal(report.liveChildren, 0);
  assert.equal(report.children.length, 2, 'no new process or allowance per root');
  assert.deepEqual(report.roots, [
    {mode: 'local', expectedRoots: 2, completedRoots: 2},
    {mode: 'remote', expectedRoots: 2, completedRoots: 2},
  ]);
});
}


test('transport harness admits a selected finite envelope while preserving its default', () => {
  const ordinary = createTransportOwner({deadline: Date.now() + 1000, forward() {}});
  try { assert.equal(ordinary.report().timeoutMs, 900_000); }
  finally { ordinary.close(); }
  const selected = createTransportOwner({deadline: Date.now() + 1_799_000,
    timeoutMs: 1_800_000, forward() {}});
  try {
    assert.equal(selected.report().timeoutMs, 1_800_000);
    assert.equal(selected.report().outputLimit, 8 * 1024 * 1024);
    assert.equal(selected.report().liveChildren, 0);
  } finally { selected.close(); }
});

test('transport harness refuses an unbounded or inconsistent selected envelope', () => {
  for (const timeoutMs of [0, -1, 0.5, NaN, Infinity, 1_800_001]) {
    assert.throws(() => createTransportOwner({deadline: Date.now() + 1000,
      timeoutMs, forward() {}}));
  }
  assert.throws(() => createTransportOwner({deadline: Date.now() + 901_000,
    forward() {}}));
  assert.throws(() => createTransportOwner({deadline: Date.now() + 1_801_000,
    timeoutMs: 1_800_000, forward() {}}));
});


test('canonical query timeout selector rejects invalid input before package work', () => {
  assert.equal(selectAcceptanceTimeout({}), 900_000);
  for (const value of ['1', '120000', '1800000']) {
    assert.equal(selectAcceptanceTimeout({ACTQL_TEST_QUERY_TIMEOUT_MS: value}), Number(value));
  }
  for (const value of ['', '0', '-1', '0.5', 'NaN', 'Infinity', '1800001']) {
    assert.throws(() => selectAcceptanceTimeout({ACTQL_TEST_QUERY_TIMEOUT_MS: value}));
  }
});

test('canonical query launcher forwards one selected envelope to deadline and command', async () => {
  const {parse} = await import('acorn');
  const source = await readFile(new URL('./test-packed-public-query.mjs', import.meta.url), 'utf8');
  const syntax = parse(source, {sourceType: 'module', ecmaVersion: 'latest'});
  const declarations: SyntaxNode[] = [];
  const visit = (node: SyntaxNode | null | undefined) => {
    if (node === null || typeof node !== 'object') return;
    if (node.type === 'VariableDeclaration' && node.declarations.some(declaration =>
        declaration.id.name === 'acceptanceDeadline' || declaration.id.name === 'output' &&
        declaration.init?.type === 'CallExpression' && declaration.init.callee.name === 'run' &&
        declaration.init.arguments[1]?.elements?.[0]?.value === 'packed-query-transports.mjs')) {
      declarations.push(node);
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value as unknown as SyntaxNode);
    }
  };
  visit(syntax as unknown as SyntaxNode);
  assert.equal(declarations.length, 2);
  const invoke = Function('run', 'process', 'root', 'runtimeEnvironment', 'acceptanceTimeout', 'Date', 'portablePart', 'ciPart', 'adoptionRuntime',
    declarations.map(node => source.slice(node.start, node.end)).join('\n'));
  for (const portablePart of [undefined, 1, 2, 3]) for (const environment of [{}, {ACTQL_TEST_QUERY_TIMEOUT_MS: '1800000'}]) {
    const selected = selectAcceptanceTimeout(environment);
    const calls: LaunchArguments[] = [];
    invoke((...args: LaunchArguments) => { calls.push(args); return ''; },
      {execPath: process.execPath, argv: []}, 'owned-consumer', {original: 'unchanged'}, selected,
      {now: () => 1000}, portablePart, portablePart === undefined ? undefined : `portable-${portablePart}`,
      'selected Native runtime');
    assert.equal(calls.length, 1);
    const [command, args, root, passed, timeout] = calls[0];
    assert.equal(command, process.execPath);
    assert.deepEqual(args, ['packed-query-transports.mjs']);
    assert.equal(root, 'owned-consumer');
    assert.equal(passed!.original, 'unchanged');
    assert.equal(passed!.ACTQL_TEST_QUERY_ADOPTION_RUNTIME, 'selected Native runtime');
    assert.equal(passed!.ACTQL_TEST_QUERY_TIMEOUT_MS, String(selected));
    assert.equal(passed!.ACTQL_TEST_QUERY_DEADLINE, String(1000 + selected));
    assert.equal(passed!.ACTQL_TEST_QUERY_EXPECT_FULL_CORPUS, '1');
    assert.equal(passed!.ACTQL_TEST_QUERY_CI_PART, portablePart === undefined ? undefined : `portable-${portablePart}`);
    assert.equal(timeout, selected);
    const owner = createTransportOwner({deadline: Date.now() + selected - 100, timeoutMs: selected,
      forward() {}});
    try { assert.equal(owner.report().timeoutMs, selected); }
    finally { owner.close(); }
  }
});

async function nativeGraphLauncherControl(capture: (...args: LaunchArguments) => unknown, {releasePath, ciPart, releaseSource = 'selected',
  platform = process.platform, arch = process.arch, artifactCurrent = true, localRuntime}: {
    releasePath?: string;ciPart?: string;releaseSource?: string;platform?: NodeJS.Platform;arch?: NodeJS.Architecture;
    artifactCurrent?: boolean;localRuntime?: {sha256: string};
  } = {}) {
  const {source, nodes} = await fixtureSyntax('./test-packed-public-query.mjs');
  const functions = ['run', 'exerciseNativeGraphSource'].map(name => {
    const selected = nodes.filter(node => node.type === 'FunctionDeclaration' && node.id?.name === name);
    assert.equal(selected.length, 1);
    return source.slice(selected[0].start, selected[0].end);
  });
  const context = {root: 'owned-consumer', repository: 'original-repository', directory: 'owned-evidence',
    environment: Object.freeze({compiler: 'original',
      ...(releasePath === undefined ? {} : {ACTQL_PACKED_NATIVE_GRAPH_RELEASE: releasePath})}),
    runtimeEnvironment: Object.freeze({runtime: 'original'})};
  const prefix = join(context.root, 'native-graph-install');
  const installed = join(prefix, 'node_modules/@actql/cli-linux-x64-gnu');
  const artifact = {platform: 'linux-x64-gnu', binarySha256: 'original', localRuntime};
  const verifyRelease = async (directory: string) => {
    assert.equal(directory, releasePath);
    return {sourceSha: releaseSource, artifacts: [artifact],
      packages: [{name: '@actql/cli-linux-x64-gnu', file: 'native.tgz'}, {name: 'actql', file: 'launcher.tgz'}]};
  };
  const tarballs: string[] = [];
  const launch = Function('capture', 'root', 'environment', 'repository', 'runtimeEnvironment',
    'directory', 'join', 'process', 'console', 'ciPart', 'revision', 'assert',
    'verifyNativeCliRelease', 'recordTarball', 'mkdir', 'admitInstalledNativeArtifact',
    functions.join('\n') + '\nreturn exerciseNativeGraphSource;')(
    capture, context.root, context.environment, context.repository, context.runtimeEnvironment,
    context.directory, join, {execPath: process.execPath, platform, arch}, {log() {}}, ciPart, {stdout: 'selected'},
    assert, verifyRelease, (tar: string) => tarballs.push(tar),
    async (path: string, options: {mode: number}) => {
      assert.equal(path, prefix);
      assert.deepEqual(options, {mode: 0o700});
    }, async (path: string, source: string) => {
      assert.equal(path, installed);
      assert.equal(source, 'selected');
      return artifactCurrent ? artifact : {...artifact, binarySha256: 'changed'};
    });
  return {...context, prefix, installed, launch, tarballs};
}

test('selected Native Graph launches the admitted Remote package without building or narrowing the corpus', async () => {
  const calls: LaunchArguments[] = [];
  const selected = await nativeGraphLauncherControl((...args: LaunchArguments) => { calls.push(args); return ''; },
    {ciPart: 'native', releasePath: 'original-release', platform: 'linux', arch: 'x64'});
  await selected.launch();
  assert.deepEqual(selected.tarballs, ['original-release/native.tgz', 'original-release/launcher.tgz']);
  assert.equal(calls.length, 2);
  assert.deepEqual(calls[0], ['npm', ['install', '--offline', '--ignore-scripts', '--no-audit', '--no-fund',
    '--prefix', selected.prefix, ...selected.tarballs],
    {cwd: selected.root, env: selected.environment, timeout: 60_000}]);
  assert.deepEqual(calls[1], [process.execPath, [join(selected.repository, 'scripts/test-native-sga-public-source.mjs'),
    selected.root, join(selected.prefix, 'node_modules/.bin/actql'), selected.directory,
    `--installed-binary=${join(selected.installed, 'bin/actql-native-client')}`],
    {cwd: selected.root, env: selected.runtimeEnvironment, timeout: 240_000}]);
});

test('selected Native Graph refuses absent, foreign and Local releases before installation', async () => {
  for (const [releasePath, releaseSource, localRuntime, expected] of [
    [undefined, 'selected', undefined, /requires its same-attempt Native release/u],
    ['original-release', 'foreign', undefined, /differs from the checked source/u],
    ['original-release', 'selected', {sha256: 'local'}, /requires the ordinary Native Remote release/u],
  ] as const) {
    const calls: LaunchArguments[] = [];
    const selected = await nativeGraphLauncherControl((...args: LaunchArguments) => { calls.push(args); return ''; },
      {ciPart: 'native', releasePath, releaseSource, localRuntime, platform: 'linux', arch: 'x64'});
    await assert.rejects(selected.launch(), expected);
    assert.deepEqual(calls, []);
    assert.deepEqual(selected.tarballs, []);
  }
});

test('selected Native Graph refuses changed installed material and preserves the runtime failure', async () => {
  for (const artifactCurrent of [false, true]) {
    const calls: LaunchArguments[] = [];
    const failure = new Error('original Graph consumer error');
    const selected = await nativeGraphLauncherControl((...args: LaunchArguments) => {
      calls.push(args);
      if (args[0] !== 'npm') throw failure;
      return '';
    }, {ciPart: 'native', releasePath: 'original-release', platform: 'linux', arch: 'x64', artifactCurrent});
    await assert.rejects(selected.launch(), error => artifactCurrent ? error === failure : (error as NodeJS.ErrnoException).code === 'ERR_ASSERTION');
    assert.equal(calls.length, artifactCurrent ? 2 : 1);
    assert.equal(calls[0][0], 'npm');
  }
});

test('canonical Native Graph launcher selects the existing compile budget without changing runtime scope', async () => {
  for (const sourceOnly of [false, true]) {
    const calls: LaunchArguments[] = [];
    const original = await nativeGraphLauncherControl((...args: LaunchArguments) => { calls.push(args); return ''; });
    await original.launch(sourceOnly);
    assert.equal(calls.length, 2);
    assert.equal(calls[0][0], 'moon');
    assert.deepEqual(calls[0][1], ['build', '--target', 'native', '--release', 'src/cmd/native_client']);
    assert.deepEqual(calls[0][2], {cwd: original.repository, env: original.environment, timeout: 900_000});
    assert.equal(calls[1][0], process.execPath);
    assert.deepEqual(calls[1][1], [join(original.repository, 'scripts/test-native-sga-public-source.mjs'),
      original.root, join(original.repository, '_build/native/release/build/actql/actql/cmd/native_client/native_client.exe'),
      original.directory, ...(sourceOnly ? ['--authored-source-only'] : [])]);
    assert.deepEqual(calls[1][2], {cwd: original.root, env: original.runtimeEnvironment, timeout: 240_000});
  }
});

test('canonical Native Graph launcher preserves original build and consumer failures without retry', async () => {
  for (const phase of ['build', 'consumer']) {
    const calls = [];
    const failure = Object.assign(new Error('fixture Native phase failure'),
      {code: phase === 'build' ? 'ETIMEDOUT' : 'PackedQueryCommandFailed'});
    const original = await nativeGraphLauncherControl((...args: LaunchArguments) => {
      calls.push(args);
      if (phase === 'build' || calls.length === 2) throw failure;
      return '';
    });
    await assert.rejects(original.launch(), error => error === failure);
    assert.equal(calls.length, phase === 'build' ? 1 : 2);
  }
});
