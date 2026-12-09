// Optional telemetry custody shares the request journal's database, but not
// its semantic transactions or identities. Missing/corrupt custody disables
// additional observations; it never resets an admitted Run's consumption.
import type {StatementSync} from 'node:sqlite';
import type {ObservationContext} from '../../packages/local-node/observation.js';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {createSqliteTransaction} from '../host-common/sqlite-transaction.mjs';
import {snapshotObservationContext, type ObservationStorage} from '../host-common/observation.mjs';
import {localSqliteObservationFormat} from '../store-local/local-sqlite-format.generated.mjs';

type ObservationSqlValue = number | string | null;
type ObservationStatement = Readonly<{
  all(...values: ObservationSqlValue[]): ReturnType<StatementSync['all']>;
  get(...values: ObservationSqlValue[]): ReturnType<StatementSync['get']>;
  run(...values: ObservationSqlValue[]): ReturnType<StatementSync['run']>;
}>;
// The execution-bounded Journal returns just these synchronous statement operations.
type ObservationDatabase = Readonly<{
  exec(sql: string): SynchronousRuntimeData;
  prepare(sql: string): ObservationStatement;
}>;

type ObservationStart = Parameters<ObservationStorage['initialize']>[0];
type ObservationCharge = Parameters<ObservationStorage['consume']>[0];
type RunReference = ObservationStart['ref'];
type RetainedRequest = (ref: RunReference) => string | undefined;

const {version, catalog, seed} = localSqliteObservationFormat;
const columns = ['namespace_id', 'authority_scope_cid', 'run_definition_cid',
  'caller_request_id', 'scope', 'configuration_revision', 'context_json',
  'records', 'bytes', 'owner_fact_key'].sort();
const safe = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) >= 0;
const cid = (value: unknown) => typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value);
const label = (value: unknown) => typeof value === 'string' && /^[a-zA-Z0-9._/-]{1,64}$/u.test(value);
const validRef = (ref: RunReference) => typeof ref?.namespaceId === 'string' &&
  ref.namespaceId.length <= 256 && cid(ref.authorityScopeCid) && cid(ref.runDefinitionCid);
const fail = () => { throw new Error('ObservationBudgetUnavailable'); };
// A physical storage bound, not the Run outcome or equivalence classifier.
const factKey = (value: unknown) => typeof value === 'string' && value.length <= 64 &&
  /^[a-z_]{1,24};(?:0|[1-9][0-9]{0,15});[01?];[01?]$/u.test(value);

export function openClientObservationStorage(database: ObservationDatabase,
  transaction: Pick<ReturnType<typeof createSqliteTransaction>, 'run'>,
  combinedRetainedRequest?: RetainedRequest) {
  const tables = database.prepare(`SELECT name FROM sqlite_master WHERE
    type = 'table' AND name IN ('client_observation_format', 'client_observation_runs')`).all();
  if (tables.length === 0 && combinedRetainedRequest === undefined) {
    transaction.run(() => {
      for (const entry of catalog) database.exec(entry.ddl);
      return database.exec(seed);
    });
  } else if (tables.length !== 2) fail();
  if (JSON.stringify(database.prepare('PRAGMA table_info(client_observation_runs)')
    .all().map(x => x.name).sort()) !== JSON.stringify(columns)) fail();
  const formats = database.prepare('SELECT * FROM client_observation_format').all();
  if (formats.length !== 1 || formats[0].singleton !== 1 || formats[0].version !== version ||
    Object.keys(formats[0]).sort().join(',') !== 'singleton,version') fail();
  const args = (ref: RunReference) => [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid];
  const retained = combinedRetainedRequest ?? (() => {
    const statement = database.prepare(`SELECT caller_request_id FROM client_requests
      WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`);
    return (ref: RunReference) => {
      const request = statement.get(...args(ref))?.caller_request_id;
      return typeof request === 'string' ? request : undefined;
    };
  })();
  const select = database.prepare(`SELECT namespace_id, authority_scope_cid,
    run_definition_cid, caller_request_id, scope, configuration_revision,
    CASE WHEN length(context_json) <= 256 THEN context_json
      WHEN context_json IS NULL THEN NULL ELSE 'invalid' END AS context_json,
    records, bytes, CASE WHEN length(owner_fact_key) <= 64 THEN owner_fact_key
      WHEN owner_fact_key IS NULL THEN NULL ELSE 'invalid' END AS owner_fact_key
    FROM client_observation_runs
    WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`);
  return Object.freeze({
    // Call only after the existing acceptDefinition owner reports inserted.
    // An old Run or an idempotent acceptance cannot manufacture fresh custody.
    initialize({ref, requestId, scope, revision, context, maxRuns = 1024}: ObservationStart) {
      if (!validRef(ref) || typeof requestId !== 'string' || requestId.length > 256 ||
        !safe(maxRuns) || maxRuns < 1 || maxRuns > 1024 ||
        !label(scope) || !label(revision)) fail();
      return transaction.run(() => {
        if (retained(ref) !== requestId || select.get(...args(ref))) fail();
        if (database.prepare('SELECT count(*) AS n FROM client_observation_runs').get()!.n as number >= maxRuns) fail();
        const observed: ObservationContext | undefined = snapshotObservationContext(context);
        database.prepare(`INSERT INTO client_observation_runs VALUES
          (?, ?, ?, ?, ?, ?, ?, 0, 0, NULL)`).run(...args(ref), requestId, scope,
          revision, observed === undefined ? null : JSON.stringify(observed));
      });
    },
    consume({ref, scope, revision, bytes, maxRecords, maxBytes, ownerFactKey}: ObservationCharge) {
      if (!validRef(ref) || !label(scope) || !label(revision) || !safe(bytes) ||
        !safe(maxRecords) || !safe(maxBytes) ||
        ownerFactKey !== undefined && !factKey(ownerFactKey)) fail();
      return transaction.run(() => {
        const row = select.get(...args(ref));
        const original = retained(ref);
        if (!row || row.caller_request_id !== original ||
          row.scope !== scope || row.configuration_revision !== revision ||
          !safe(row.records) || !safe(row.bytes) ||
          row.owner_fact_key !== null && !factKey(row.owner_fact_key)) return undefined;
        let context: ObservationContext | undefined;
        if (row.context_json !== null) {
          try {
            const stored = JSON.parse(row.context_json as string);
            context = snapshotObservationContext(stored);
            if (context === undefined || JSON.stringify(context) !== row.context_json) return undefined;
          } catch { return undefined; }
        }
        if (ownerFactKey !== undefined && row.owner_fact_key === ownerFactKey) {
          return Object.freeze({accepted: false, repeated: true});
        }
        if (row.records >= maxRecords || bytes > maxBytes - row.bytes) {
          return Object.freeze({accepted: false});
        }
        database.prepare(`UPDATE client_observation_runs SET records = records + 1,
          bytes = bytes + ?, owner_fact_key = COALESCE(?, owner_fact_key)
          WHERE namespace_id = ? AND authority_scope_cid = ?
          AND run_definition_cid = ?`).run(bytes, ownerFactKey ?? null, ...args(ref));
        return Object.freeze({accepted: true, context});
      });
    },
  }) satisfies ObservationStorage;
}
