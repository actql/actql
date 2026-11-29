// Benchmark assembly over old public APIs, not a modified baseline runtime.
// Capacity profiles are explicit; runtime algorithms are loaded from baseline.
import {readFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';

type Limits = {
  maxRows: number; maxCells: number; maxTransportBytes: number; maxSqlBytes: number;
  maxParameters: number; maxColumns: number; memoryBytes: number; threads: number;
};
type CleanupHandle = {retry(): unknown; status(): {pending: boolean}};
type Execution = {
  status: string; completed: readonly {task: number}[]; failure?: {code?: string};
  close(): void; cleanup(): unknown; cleanupPending(): boolean;
};
type Capture = {openDAG(graph: unknown): unknown; close(): void; cleanupHandle?: CleanupHandle};
// The dependency is a separately built historical checkout. Only its original
// public operations are used, and its runtime handles remain opaque here.
type BaselineModules = [
  {
    prepareApplication(...inputs: string[]): unknown;
    applicationAcquisition(prepared: unknown): unknown;
    applicationLedger(): unknown;
    applicationGraph(prepared: unknown): unknown;
    applicationDispatch(prepared: unknown, graph: unknown, milliseconds: bigint, resident: boolean): unknown;
    applicationOutputCid(graph: unknown, task: number): string | null | undefined;
  },
  {authorizeLocalDatabase(database: string): Promise<unknown>},
  {runStrategyNativeHostQuery(grant: unknown, acquisition: unknown, ledger: unknown, limits: Limits,
    signal?: AbortSignal): Promise<Capture>},
  {runCapturedStrategy(setup: unknown, configurations: {duckdb: unknown}, signal?: AbortSignal): Promise<Execution>},
  {prepareDuckDBStrategyConfiguration(input: {transportLimits: Limits;
    importLimits: {maxRows: number; maxCells: number}}): unknown},
  {checked(result: unknown): unknown},
];
export type BaselineInput = {
  database: string; program: string; environment: string; environmentCid: string; parameters: string;
  nativeMilliseconds: string; signal?: AbortSignal; receivedRows: number; receivedCells?: number;
  receivedBytes?: number; receivedColumns?: number; smallJoin?: boolean;
};
type BaselineResult = {
  execution: Execution; capture: Capture;
  report: {status: string; completed: readonly {task: number}[]; failure: string | null;
    internal_output_cids: readonly {task: number; cid: string | null}[]};
  close(): void;
};
export type BaselineRun = (input: BaselineInput & {accountConfig?: string}) => Promise<BaselineResult>;

export async function baselinePublicEntry(baselineRoot: string): Promise<BaselineRun> {
  const root = pathToFileURL(resolve(baselineRoot) + '/');
  const load = (path: string) => import(new URL(path, root).href);
  const [app, session, host, driver, configuration, runtime] = await Promise.all([
    load('_build/js/release/build/physical_strategy_example/physical_strategy_example.js'),
    load('adapters/connectors/duckdb/node/session.mjs'), load('adapters/connectors/duckdb/node/host.mjs'),
    load('adapters/host-node/entry.mjs'), load('adapters/connectors/duckdb/node/configuration.mjs'),
    load('adapters/connectors/duckdb/node/runtime-result.mjs'),
  ]) as BaselineModules;
  const text = (path: string) => readFile(new URL(path, root), 'utf8');
  const [adoptedText, query, evidence, receipts] = await Promise.all([
    'adapters/connectors/duckdb/node/contracts/adopted-relation.json',
    'spec/contracts/actql-query-acquisition.json', 'spec/contracts/actql-query-process-evidence.json',
    'spec/contracts/actql-query-two-receipt.json',
  ].map(text));
  const adopted: {registry: unknown; values: unknown; fragment: unknown} = JSON.parse(adoptedText);
  return async ({database, program, environment, environmentCid, parameters,
    nativeMilliseconds, signal, receivedRows, receivedCells = 1000,
    receivedBytes = 100000, receivedColumns = 10, smallJoin = false}) => {
    if (typeof smallJoin !== 'boolean') throw TypeError('InvalidBaselineSmallJoin');
    if (!Number.isSafeInteger(receivedRows) || receivedRows < 100 || receivedRows > 2147483647) {
      throw TypeError('InvalidBaselineReceivedRows');
    }
    if (!Number.isSafeInteger(receivedCells) || receivedCells < 1000 ||
        !Number.isSafeInteger(receivedBytes) || receivedBytes < 100000) {
      throw TypeError('InvalidBaselineReceivedEnvelope');
    }
    if (!Number.isSafeInteger(receivedColumns) || receivedColumns < 1 || receivedColumns > 64) {
      throw TypeError('InvalidBaselineReceivedColumns');
    }
    // Only the explicitly supplied receiver envelope differs from the example.
    const limits = {maxRows: receivedRows, maxCells: receivedCells, maxTransportBytes: receivedBytes,
      maxSqlBytes: 10000, maxParameters: 10, maxColumns: Math.max(10, receivedColumns),
      memoryBytes: 128 * 1024 * 1024, threads: 1};
    // Acquisition scaling alone keeps Compute unchanged. The separately named
    // small-join profile covers INSERT acknowledgments and a 200-row input;
    // matching MoonBit assembly limits must already be installed in the archive.
    const computeLimits = {...limits, maxRows: smallJoin ? 600 : 100,
      maxCells: 1000, maxTransportBytes: 100000, maxColumns: 10};
    const [programText, environmentText, parameterText] = await Promise.all(
      [program, environment, parameters].map(path => readFile(path, 'utf8')));
    const prepared = runtime.checked(app.prepareApplication(programText, environmentText, environmentCid,
      parameterText, JSON.stringify(adopted.registry), JSON.stringify(adopted.values),
      JSON.stringify(adopted.fragment), query, evidence, receipts, 'main', 'records'));
    const grant = await session.authorizeLocalDatabase(database);
    const capture = await host.runStrategyNativeHostQuery(grant, app.applicationAcquisition(prepared),
      app.applicationLedger(), limits, signal);
    let execution: Execution | undefined;
    try {
      const graph = capture.openDAG(app.applicationGraph(prepared));
      const setup = runtime.checked(app.applicationDispatch(prepared, graph, BigInt(nativeMilliseconds), false));
      execution = await driver.runCapturedStrategy(setup,
        {duckdb: configuration.prepareDuckDBStrategyConfiguration({transportLimits: computeLimits,
          importLimits: {maxRows: smallJoin ? 200 : 100, maxCells: 1000}})}, signal);
      const completed = execution;
      return {execution: completed, capture, report: {status: execution.status, completed: execution.completed,
        failure: execution.failure?.code ?? (execution.failure ? 'HostFailure' : null),
        internal_output_cids: execution.completed.map(({task}) =>
          ({task, cid: app.applicationOutputCid(graph, task) ?? null}))},
        close() { completed.close(); capture.close(); }};
    } catch (error) {
      execution?.close(); capture.close();
      throw error;
    }
  };
}
