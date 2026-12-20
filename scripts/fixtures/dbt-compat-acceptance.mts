// Copied unchanged into the external tarball installation by
// scripts/probe-dbt-compat.mjs. Submits each compiled dbt model exactly as
// dbt wrote it through the public Client on installed Local and HTTP, and
// records where it stops. Expected rows and schema come from cases.json,
// written from the synthetic source rows, not from ActQL output.
import assert from 'node:assert/strict';
import type {AddressInfo} from 'node:net';
import type {Client, Execution} from '../../packages/sdk/index.mjs';
import type {NodeConnectionOptions} from '../../packages/node/index.d.ts';
import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {inspect} from 'node:util';
import {basename, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {connect} from '@actql/node';
import {getSubmissionOutcome} from '@actql/sdk';
import {openInstalledRemoteHttpHost} from
  '@actql/local-node/http-host';
import {judge, packageIdentity, textIdentity} from
  './dbt-compat-judge.mjs';

type Format = Parameters<Client['startSource']>[1]['format'];
type Transport = 'local' | 'http';
type Expectation = Parameters<typeof judge>[0];
type Row = {id: number; amount: number | null};
type ProbeCase = Expectation & {name: string; format: Format; program?: string; emptySource?: boolean};
type Specification = {source: {table: string; relation: string; rows: Row[]; columns: unknown};
  cases: ProbeCase[]; reproductions?: (ProbeCase & {text: string})[]};
type ProbeOutcome = Pick<Parameters<typeof judge>[1], 'stage' | 'all' | 'streamed' | 'streamState' | 'columns' | 'code'> & {state?: unknown; injected?: boolean;
  message?: string; causes?: unknown[]; syntax?: unknown; checked?: unknown};
type Entry = ProbeOutcome & {case: string; transport: Transport; entry: string;
  module: string; format: Format; input: ReturnType<typeof textIdentity>; verdict: string};
type Fault = Error & {code?: string; cause?: Fault};
type Diagnostics = Record<string, unknown> & {
  issue?: unknown; span?: {start_line?: number; start_column?: number};
  tree?: DiagnosticNode[]; index?: number; cause?: Diagnostics;
};
type DiagnosticNode = {edge?: Record<string, string>; parent: number};
type DuckDB = {DuckDBInstance: {create(path: string): Promise<{
  connect(): Promise<{run(sql: string, values?: readonly (number | null)[]): Promise<unknown>; closeSync(): void}>;
  closeSync(): void;
}>}};

const [casesPath, compiledPath, resultsPath] = process.argv.slice(2);
const specification: Specification = JSON.parse(await readFile(casesPath!, 'utf8'));
// {case name: compiled SQL text exactly as dbt wrote it}
const compiled: Record<string, string> = JSON.parse(await readFile(compiledPath!, 'utf8'));
const installed = await Promise.all(['client-wire', 'sdk', 'run-host-core',
  'local-node', 'node'].map(name => packageIdentity(
  resolve('node_modules', '@actql', name))));
const module = relative(process.cwd(), fileURLToPath(
  import.meta.resolve('@actql/node'))).replaceAll('\\', '/');

// Refusals of a submitted text by the ordinary Client admission. Anything
// else (connection, timeout, missing dependency) is a fault, not a finding.
const refusalCodes = new Set(['ClientProgramInvalidInput',
  'ClientParametersInvalid', 'ClientParametersTooLarge',
  'ClientProgramUnsupported', 'ClientProgramNeedsInputs',
  'ClientProgramRejected']);

// Test-only: case names whose admitted, successful Run is recorded as a Run
// failure, to show that such a failure fails the whole probe and keeps its
// evidence. Every injected outcome is marked as injected.
const injectedRunFailures = new Set((process.env
  .ACTQL_DBT_PROBE_INJECT_RUN_FAILURE ?? '').split(',').filter(Boolean));

const base = JSON.parse(await readFile('base-environment.json', 'utf8'));
const adopt = (directory: string, database: string) => {
  const helper = process.env.ACTQL_TEST_QUERY_DUCKDB_ADOPTER;
  if (helper === undefined) throw new Error('Missing Native DuckDB adoption fixture');
  // Match the durable Store policy used by the original dbt probe. The
  // checked query capacity above the Store is a separate policy.
  const store = {capacityBytes: 512 * 1024 * 1024, maxObjects: 10_000, maxResultBytes: 512 * 1024 * 1024};
  execFileSync(process.execPath, [helper, JSON.stringify({directory, database,
    schema: 'main', table: source.table, alias: source.relation,
    capacity: base.host_policy_profile.capacity, reverseSourceFields: false,
    resultNames: ['answer', 'main'], store})]);
};
const {DuckDBInstance}: DuckDB = createRequire(new URL(
  './node_modules/@actql/local-node/package.json', import.meta.url))(
  '@duckdb/node-api');
const database = resolve('probe.duckdb');
const source = specification.source;
async function installRows(path: string, rows: readonly Row[]) {
  const instance = await DuckDBInstance.create(path);
  const connection = await instance.connect();
  try {
    await connection.run(
      `CREATE TABLE IF NOT EXISTS ${source.table}(id DOUBLE, amount DOUBLE)`);
    await connection.run(`DELETE FROM ${source.table}`);
    for (const row of rows) {
      await connection.run(`INSERT INTO ${source.table} VALUES (?, ?)`,
        [row.id, row.amount]);
    }
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
}
await installRows(database, source.rows);

async function readAnswer(execution: Execution, format: Format) {
  // The public read-only Source profile names the implicit export main.
  // The JSON controls explicitly export answer (docs/spec/query-text.md).
  const result = execution.result(format === 'json' ? 'answer' : 'main');
  const reader = result.rows();
  const streamed = [];
  for await (const row of reader) streamed.push(row);
  return {streamed, streamState: reader.state(), all: await result.all(),
    columns: (await result.describe()).columns};
}

// Each link of an error's cause chain without stacks: the Host's internal
// preparation issue is at the end where the transport carries it.
function causeChain(cause: unknown) {
  const chain = [];
  for (let depth = 0; cause !== undefined && cause !== null && depth < 8;
    depth += 1) {
    if (cause instanceof Error) {
      const {stack, cause: next, ...fields}: Error = cause;
      chain.push({name: cause.name, message: cause.message,
        ...(Object.keys(fields).length === 0 ? {}
          : {fields: inspect(fields, {depth: 4, breakLength: Infinity})})});
      cause = next;
    } else {
      chain.push({value: inspect(cause, {depth: 4, breakLength: Infinity})
        .slice(0, 2000)});
      break;
    }
  }
  return chain;
}

// Best effort, from the field names the installed issue keeps: a syntax
// issue carries {issue, span}; a checker diagnostic carries the lowered
// Program {tree, index} and the node it refers to. Absent on HTTP.
function diagnosticLocation(error: unknown) {
  let value = error as Diagnostics;
  while (value?.cause !== undefined && value instanceof Error) {
    value = value.cause!;
  }
  for (let depth = 0; value !== null && typeof value === 'object' &&
    depth < 16; depth += 1) {
    if ('issue' in value && value.span?.start_line !== undefined) {
      const issue = value.issue;
      const text = typeof issue === 'object' && issue !== null &&
        Object.keys(issue).length === 1 ? (issue as Record<string, unknown>)[Object.keys(issue)[0]!] : issue;
      return {syntax: {issue: String(text), line: value.span.start_line,
        column: value.span.start_column}};
    }
    if (Array.isArray(value.tree) && Number.isInteger(value.index)) {
      const edge = (node: DiagnosticNode) => {
        const keys = Object.keys(node.edge ?? {});
        return keys.length === 0 ? null : node.edge![keys[0]!]!;
      };
      const path = [];
      for (let at = value.index!; at >= 0 && value.tree[at] !== undefined;
        at = value.tree[at]!.parent) {
        const key = edge(value.tree[at]!);
        if (key !== null) path.unshift(key);
      }
      const children = value.tree.filter(node =>
        node.parent === value.index).map(edge);
      return {checked: {path: path.join('.'), children}};
    }
    const keys = Object.keys(value);
    value = value[keys.includes('cause') ? 'cause' : keys[0]!] as Diagnostics;
  }
  return {};
}

// Submit one text and classify where it stops. Faults are thrown.
async function submit(client: Client, requestId: string, text: string, format: Format): Promise<ProbeOutcome> {
  let execution;
  try {
    execution = await client.startSource(text, {format, requestId});
  } catch (error) {
    const outcome = getSubmissionOutcome(error);
    const code = outcome?.kind === 'not_accepted' || outcome?.kind === 'preparation_failed'
      ? outcome.problem.code : (error as Fault | undefined)?.code;
    if (code !== undefined && refusalCodes.has(code)) {
      // Preserve the public problem from the stored submission outcome. A
      // transport or read failure still stops the probe.
      return {stage: 'actql-submission-refused', code,
        message: String((error as Fault).message), causes: causeChain((error as Fault).cause),
        ...diagnosticLocation(error)};
    }
    throw error;
  }
  const state = await execution.wait();
  if (state.status !== 'succeeded') {
    return {stage: 'actql-run-failed', state};
  }
  return {stage: 'named-result', ...await readAnswer(execution, format)};
}

// Submit, apply a test-only injected Run failure, judge and record.
async function record(client: Client, transport: Transport, name: string,
  item: Expectation, text: string, format: Format) {
  let outcome = await submit(client,
    `dbt-${transport}-${name.replaceAll(':', '-')}`, text, format);
  if (injectedRunFailures.has(name) && outcome.stage === 'named-result') {
    outcome = {stage: 'actql-run-failed', injected: true,
      state: {status: 'failed',
        reason: 'injected by ACTQL_DBT_PROBE_INJECT_RUN_FAILURE'}};
  }
  const entry: Entry = {case: name, transport, entry: '@actql/node:client.startSource',
    module, format, input: textIdentity(text), ...outcome,
    ...judge(item, outcome, source.columns)};
  outcomes.push(entry);
  await writeOutcomes();
  return entry;
}

const outcomes: Entry[] = [];
// A fault (anything but a classified outcome) stops the run; the outcomes so
// far and the fault are written first, so the evidence shows where it stopped.
async function writeOutcomes(fault?: unknown) {
  await writeFile(resultsPath!, JSON.stringify({installed, outcomes,
    ...(fault === undefined ? {} : {fault})}, null, 2) + '\n');
}

async function withClient<T>(transport: Transport, directory: string, database: string,
  run: (client: Client) => Promise<T>) {
  adopt(directory, database);
  if (transport === 'local') {
    const options: NodeConnectionOptions = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}};
    const client = await connect(options);
    try {return await run(client);}
    finally {await client.close();}
  }
  const [account, key, cert] = await Promise.all([
    readFile(join(directory, 'source/account.json')), readFile('remote.key'), readFile('remote.crt'),
  ]);
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate: header => header === 'Bearer probe-token' ? 'operator' : undefined,
    authorization: {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
      currentAccount: principal => principal === 'operator' ? account : undefined},
  });
  const server = createServer({key, cert}, host.handler);
  try {
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const options: NodeConnectionOptions = {mode: 'remote', endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
      token: 'probe-token', durability: 'durable'};
    const client = await connect(options);
    try {return await run(client);}
    finally {await client.close();}
  } finally {
    server.closeAllConnections();
    await new Promise<void>(resolve => server.close(() => resolve()));
    await host.close();
  }
}

async function exercise(transport: Transport) {
  const directory = resolve(transport === 'local' ? 'local-state' : 'remote-state');
  await withClient(transport, directory, database, async client => {
    for (const item of specification.cases) {
      const text = compiled[item.name];
      assert.equal(typeof text, 'string', `no compiled text for ${item.name}`);
      const entry = await record(client, transport, item.name, item, text!, item.format);
      if (entry.stage === 'named-result' && item.program !== undefined) {
        // Both inputs must satisfy the independently authored expected rows.
        await record(client, transport, `${item.name}:json-program`, {...item, expect: 'rows'},
          await readFile(item.program, 'utf8'), 'json');
      }
    }
    for (const item of specification.reproductions ?? []) {
      await record(client, transport, `reproduction:${item.name}`, item, item.text, item.format);
    }
    // Keep the same adopted Source and Store. Change only the table rows in
    // that Host's copy of the DuckDB file for the empty-input controls.
    const installedDatabase = join(directory, basename(database));
    await installRows(installedDatabase, []);
    for (const item of specification.cases.filter(item => item.emptySource)) {
      await record(client, transport, `${item.name}:empty-source`, {...item, rows: []},
        compiled[item.name]!, item.format);
    }
    await installRows(installedDatabase, source.rows);
  });
}

let current: Transport = 'local';
try {
  await exercise(current);
  current = 'http';
  await exercise(current);
} catch (error) {
  await writeOutcomes({transport: current,
    after: outcomes.at(-1)?.case ?? null, code: (error as Fault | undefined)?.code ?? null,
    message: String((error as Fault | undefined)?.message),
    cause: (error as Fault | undefined)?.cause?.code ?? (error as Fault | undefined)?.cause?.message ?? null,
    rootCause: (error as Fault | undefined)?.cause?.cause?.message ?? null});
  throw error;
}
await writeOutcomes();
for (const item of outcomes) {
  console.log(`${item.transport}\t${item.case}\t${item.stage}\t${
    item.verdict}${item.code ? '\t' + item.code : ''}`);
}
