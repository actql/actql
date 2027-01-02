import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {fileURLToPath} from 'node:url';
import type {Client, ClientError, DynamicRow, Execution, NodeConnectionOptions, RunReference} from '@actql/node';
import type {WireSubmissionAttempt, WireSubmissionOutcome} from '@actql/client-wire';

type SourceOptions = Omit<import('@actql/sdk').SourceRunOptions, 'submissionRef' | 'requestId' | 'unresolvedHistory'>;
type SubmissionRef = ReturnType<Client['newSubmission']>;
type ReadyLookup = Extract<Awaited<ReturnType<Client['lookupSubmission']>>, {kind: 'ready'}>;
type NotAccepted = Extract<WireSubmissionOutcome, {kind: 'not_accepted'}>;
type Conflict = Extract<WireSubmissionAttempt, {kind: 'conflict'}> & {outcome?: unknown};
type FixtureColumn = {name: string; contract: Readonly<Record<string, unknown>>};
type SourceRows = readonly Readonly<Record<string, unknown>>[];
type FixtureInput = SourceOptions & {name: string; text: string};
type FixtureSource<Rows> = {sourceRows?: Rows; sourceReadSessionCount?: number};
type ResultOracle = {rows: readonly unknown[] | undefined; columns?: readonly FixtureColumn[]; unordered?: boolean};
export type PublicQuerySuccess<Rows = SourceRows> = FixtureInput & FixtureSource<Rows> & {
  expected?: readonly unknown[];
  columns?: readonly FixtureColumn[];
  results?: Readonly<Record<string, ResultOracle>>;
  resultName?: string;
  unordered?: boolean;
  sourceReadCount?: number;
};
export type FixtureRefusal = FixtureInput & {expectedCode?: string};
type FixtureFailure<Rows = SourceRows> = FixtureInput & FixtureSource<Rows> & {
  resultNames: readonly string[];
  sourceReadCount?: number;
  terminal?: {code: string; cause: string};
};
type Counters = {acceptedRuns: number; sourceIo: number; sourceReads?: number; sourceReadSessions?: number};
type ObservedResult = {
  rows: DynamicRow[];
  columns?: Awaited<ReturnType<ReturnType<Execution['result']>['describe']>>['columns'];
};
type Observations = Counters & {sourceReadCommands?: unknown};
type OracleInput = Pick<PublicQuerySuccess, 'results' | 'resultName' | 'format' | 'text' | 'expected' | 'columns'>;
type PublicQueryFixtureOptions<Rows = SourceRows> = {
  requestPrefix: string;
  observe: () => Observations | Promise<Observations>;
  successes?: readonly PublicQuerySuccess<Rows>[];
  primaryResultName?: string;
  refusals?: readonly FixtureRefusal[];
  executionFailures?: readonly FixtureFailure<Rows>[];
  prepareCase?: (rows?: Rows) => unknown;
  persistSubmission?: (record: {name: string; submissionRef: SubmissionRef}) => unknown;
  completedCase?: (record: {
    name: string; ref: RunReference; submissionRef: SubmissionRef; execution: Execution;
    expected: PublicQuerySuccess['expected']; columns: PublicQuerySuccess['columns'];
    beforeSubmit: Counters; beforeRead: Counters; afterReplay: Counters;
    observedResults: Record<string, ObservedResult>;
  }) => unknown;
  completedRefusal?: (record: {
    name: string; submissionRef: SubmissionRef; outcome: NotAccepted | undefined;
    beforeSubmit: Counters; afterRefusal: Counters;
  }) => unknown;
};
type ConflictError = ClientError & {submissionRef: SubmissionRef; outcome: Conflict};
type RefusalError = ClientError & {outcome: NotAccepted};

// Install these rows through the ordinary source profile. The Host must
// publish the explicit relation alias "records" in that same generation.
// Expected output is independent of the frontend and its generated Program.
export const sourceRows = [
  {id: 3, amount: 30}, {id: 1, amount: null},
  {id: 2, amount: 20}, {id: 3, amount: 30},
];
const declarations = {minimum: {type: 'number'}};
const relationNumber = (name: string, nullable = false) => ({name,
  contract: {type: 'number', nullable}});
// Hand-authored tap expectations: each Result retains the Relation at its
// own point, including duplicates, NULLs and declared column order.
// The pinned carrier_schema in query-amount-environment.json declares
// amount before id. Plain FROM retains that order, independently of the
// insertion order of keys in the sourceRows objects above.
const sourceColumns = [relationNumber('amount', true), relationNumber('id')];
// The ordered WITH repro has two roots, append, one hidden sort slot and LIMIT.
// The packed harness reuses main's independently authored JSON control.
export const relationDataSuccesses: PublicQuerySuccess[] = [
  {name: 'data-set-order-reuses-hidden-slot', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id UNION ALL SELECT 1 AS other ORDER BY id + 1, id + 1 DESC LIMIT 1) FROM n |> SELECT id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}], columns: [relationNumber('id')]}}, sourceReadCount: 0},
  {name: 'data-quoted-set-order', format: 'aql-text',
    text: 'WITH `n` AS (SELECT 2 AS id UNION ALL SELECT 1 AS other ORDER BY id) FROM `n` |> SELECT id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}, {id: 2}], columns: [relationNumber('id')]}}, sourceReadCount: 0},
  {name: 'data-retained-results', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id) FROM n |> RESULT original |> WHERE id > 0 |> RESULT active',
    results: {original: {rows: [{id: 2}], columns: [relationNumber('id')]},
      active: {rows: [{id: 2}], columns: [relationNumber('id')]}}, sourceReadCount: 0},
  {name: 'data-anonymous-set-duplicate-order-limit', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id UNION ALL SELECT 1 + 0 UNION ALL SELECT 1) FROM n |> ORDER BY id |> LIMIT 2 |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}, {id: 1}], columns: [relationNumber('id')]}}, sourceReadCount: 0},
  {name: 'data-anonymous-set-null-json-control', format: 'json',
    text: JSON.stringify({version: 'actql/0.1', id: 'fixture.data_anonymous_null',
      stages: [{id: 'main', inputs: {}, steps: [
        {values: {schema: {id: {type: 'number', nullable: true}}, rows: [{id: 2}, {id: null}]}, as: 'rows'},
        {from: 'rows', sort: [{field: 'id', dir: 'asc', nulls: 'first'}], as: 'sorted'},
      ], results: {nodes: {from: 'sorted', fields: ['id']}}}],
      results: {nodes: {from: {stage: 'main', result: 'nodes'}}}}),
    results: {nodes: {rows: [{id: null}, {id: 2}], columns: [relationNumber('id', true)]}}, sourceReadCount: 0},
  {name: 'data-anonymous-set-null-source', format: 'aql-text',
    text: 'WITH n AS (SELECT 2 AS id UNION ALL SELECT CAST(NULL AS FLOAT64)) FROM n |> ORDER BY id NULLS FIRST |> RESULT nodes',
    results: {nodes: {rows: [{id: null}, {id: 2}], columns: [relationNumber('id', true)]}}, sourceReadCount: 0},
  {name: 'data-anonymous-set-cte-source', format: 'aql-text',
    text: 'WITH n AS (WITH seed AS (SELECT 2 AS id) SELECT id FROM seed UNION ALL SELECT id - 1 FROM seed) FROM n |> ORDER BY id |> RESULT nodes',
    results: {nodes: {rows: [{id: 1}, {id: 2}], columns: [relationNumber('id')]}}, sourceReadCount: 0},
];
export const relationDataRefusals: FixtureRefusal[] = [
  {name: 'data-forward-reference', format: 'aql-text', text: 'WITH n AS (FROM later |> SELECT id), later AS (SELECT 1 AS id) FROM n |> SELECT id'},
  {name: 'data-duplicate', format: 'aql-text', text: 'WITH n AS (SELECT 1 AS id), `N` AS (SELECT 2 AS id) FROM n |> SELECT id'},
  {name: 'data-sql-format', format: 'sql', text: 'DATA n = SELECT 1 AS id; FROM n |> SELECT id'},
  {name: 'data-anonymous-set-by-name', format: 'aql-text', expectedCode: 'ClientProgramImplementationLimit', text: 'WITH n AS (SELECT 1 AS id UNION ALL BY NAME SELECT 2) FROM n |> SELECT id'},
  {name: 'data-anonymous-set-private-field', format: 'aql-text', expectedCode: 'ClientProgramInvalidInput', text: 'WITH n AS (SELECT 1 AS id UNION ALL SELECT 2) FROM n |> WHERE aql_set_anonymous_0 > 0 |> SELECT id'},
];
export const pipeResultSuccesses: PublicQuerySuccess[] = [
  {name: 'result-exact-string-prefix', format: 'sql',
    text: "SELECT r'\\n' 'e\\u0301' AS value |> RESULT original |> SET value = '\\r\\néx' |> RESULT updated",
    results: {
      original: {rows: [{value: '\\ne\u0301'}], columns: [{name: 'value',
        contract: {type: 'string', nullable: false, max_utf8_bytes: 5}}]},
      updated: {rows: [{value: '\r\néx'}], columns: [{name: 'value',
        contract: {type: 'string', nullable: false, max_utf8_bytes: 5}}]},
    }, sourceReadCount: 0},
  {name: 'result-cte-exact-string-octal', format: 'aql-text',
    text: "WITH base AS (SELECT id, r'\\n' 'e\\u0301' AS label FROM records) FROM base |> ORDER BY id |> RESULT original |> WHERE id = 1 |> SET label = '\\377' |> RESULT selected",
    results: {
      original: {rows: [{id: 1, label: '\\ne\u0301'}, {id: 2, label: '\\ne\u0301'},
        {id: 3, label: '\\ne\u0301'}, {id: 3, label: '\\ne\u0301'}],
        columns: [relationNumber('id'), {name: 'label',
          contract: {type: 'string', nullable: false, max_utf8_bytes: 5}}]},
      selected: {rows: [{id: 1, label: '\u00ff'}],
        columns: [relationNumber('id'), {name: 'label',
          contract: {type: 'string', nullable: false, max_utf8_bytes: 2}}]},
    }, sourceReadSessionCount: 1},
  {name: 'result-before-count', format: 'aql-text',
    text: 'FROM records |> RESULT original |> AGGREGATE COUNT(*) AS n |> RESULT summary',
    results: {
      original: {rows: sourceRows, columns: sourceColumns, unordered: true},
      summary: {rows: [{n: 4}], columns: [relationNumber('n')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-before-grouped-count', format: 'aql-text',
    text: 'FROM records |> RESULT original |> AGGREGATE COUNT(*) AS n GROUP BY amount |> ORDER BY amount |> RESULT summary',
    results: {
      original: {rows: sourceRows, columns: sourceColumns, unordered: true},
      summary: {rows: [{amount: null, n: 1}, {amount: 20, n: 1}, {amount: 30, n: 2}],
        columns: [relationNumber('amount', true), relationNumber('n')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-empty-before-count', format: 'aql-text',
    text: 'FROM records |> RESULT original |> AGGREGATE COUNT(*) AS n |> RESULT summary',
    sourceRows: [],
    results: {
      original: {rows: [], columns: sourceColumns},
      summary: {rows: [{n: 0}], columns: [relationNumber('n')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-before-distinct', format: 'aql-text',
    text: 'FROM records |> RESULT original |> SELECT DISTINCT amount |> ORDER BY amount |> RESULT unique_amounts',
    results: {
      original: {rows: sourceRows, columns: sourceColumns, unordered: true},
      unique_amounts: {rows: [{amount: null}, {amount: 20}, {amount: 30}],
        columns: [relationNumber('amount', true)]},
    }, sourceReadSessionCount: 1},
  {name: 'result-before-limit', format: 'aql-text',
    text: 'FROM records |> ORDER BY id |> RESULT original |> LIMIT 1',
    results: {
      original: {rows: [{id: 1, amount: null}, {id: 2, amount: 20}, {id: 3, amount: 30}, {id: 3, amount: 30}], columns: sourceColumns},
      answer: {rows: [{id: 1, amount: null}], columns: sourceColumns},
    }, sourceReadSessionCount: 1},
  {name: 'terminal-result', format: 'sql',
    text: 'SELECT amount, id FROM records ORDER BY id |> RESULT complete',
    results: {complete: {rows: [{amount: null, id: 1}, {amount: 20, id: 2}, {amount: 30, id: 3}, {amount: 30, id: 3}],
      columns: [relationNumber('amount', true), relationNumber('id')]}}, sourceReadSessionCount: 1},
  {name: 'result-before-filter', format: 'aql-text',
    text: 'FROM records |> ORDER BY id |> RESULT original |> WHERE amount IS NOT NULL |> SELECT id |> RESULT active',
    results: {
      original: {rows: [{id: 1, amount: null}, {id: 2, amount: 20}, {id: 3, amount: 30}, {id: 3, amount: 30}], columns: sourceColumns},
      active: {rows: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-after-set', format: 'aql-text',
    text: 'FROM records AS old |> SET id = id + 10 |> RESULT changed |> SELECT old.id AS original, id AS `current` |> ORDER BY original |> RESULT final',
    results: {
      changed: {rows: [{id: 13, amount: 30}, {id: 11, amount: null}, {id: 12, amount: 20}, {id: 13, amount: 30}], columns: sourceColumns, unordered: true},
      final: {rows: [{original: 1, current: 11}, {original: 2, current: 12}, {original: 3, current: 13}, {original: 3, current: 13}], columns: [relationNumber('original'), relationNumber('current')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-after-drop', format: 'aql-text',
    text: 'FROM records AS old |> DROP amount |> RESULT ids |> SELECT old.amount AS previous, id |> ORDER BY id |> RESULT final',
    results: {
      ids: {rows: [{id: 3}, {id: 1}, {id: 2}, {id: 3}], columns: [relationNumber('id')], unordered: true},
      final: {rows: [{previous: null, id: 1}, {previous: 20, id: 2}, {previous: 30, id: 3}, {previous: 30, id: 3}], columns: [relationNumber('previous', true), relationNumber('id')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-cte', format: 'aql-text',
    text: 'WITH base AS (SELECT amount, id FROM records ORDER BY id) FROM base |> RESULT original |> WHERE id = 1 |> RESULT selected',
    results: {
      original: {rows: [{amount: null, id: 1}, {amount: 20, id: 2}, {amount: 30, id: 3}, {amount: 30, id: 3}], columns: [relationNumber('amount', true), relationNumber('id')]},
      selected: {rows: [{amount: null, id: 1}], columns: [relationNumber('amount', true), relationNumber('id')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-cte-join', format: 'sql',
    text: 'WITH base AS (SELECT id FROM records) SELECT l.id AS id FROM base l JOIN base r ON l.id = r.id ORDER BY id |> RESULT joined |> LIMIT 1 |> RESULT limited',
    results: {
      joined: {rows: [{id: 1}, {id: 2}, {id: 3}, {id: 3}, {id: 3}, {id: 3}], columns: [relationNumber('id')]},
      limited: {rows: [{id: 1}], columns: [relationNumber('id')]},
    }, sourceReadSessionCount: 1},
  {name: 'result-empty', format: 'sql',
    text: 'SELECT amount, id FROM records WHERE amount > 100 |> RESULT empty |> LIMIT 1 |> RESULT final',
    results: {empty: {rows: [], columns: [relationNumber('amount', true), relationNumber('id')]},
      final: {rows: [], columns: [relationNumber('amount', true), relationNumber('id')]}}, sourceReadSessionCount: 1},
  {name: 'result-source-free', format: 'sql',
    text: 'SELECT 2 AS x |> RESULT original |> SET x = x + 1 |> RESULT updated',
    results: {original: {rows: [{x: 2}], columns: [relationNumber('x')]},
      updated: {rows: [{x: 3}], columns: [relationNumber('x')]}}, sourceReadCount: 0},
];
export const pipeResultRefusals: FixtureRefusal[] = [
  {name: 'result-octal-out-of-range', format: 'sql',
    text: "SELECT '\\400' AS value |> RESULT original"},
  {name: 'result-duplicate', format: 'aql-text', text: 'FROM records |> RESULT saved |> RESULT saved'},
  {name: 'result-case-duplicate', format: 'aql-text', text: 'FROM records |> RESULT Saved |> RESULT `SAVED`'},
  {name: 'result-primary-collision', format: 'aql-text', text: 'FROM records |> RESULT answer |> LIMIT 1'},
  {name: 'result-cte-body', format: 'sql', text: 'WITH base AS (FROM records |> RESULT saved) SELECT id FROM base'},
  {name: 'result-derived-body', format: 'sql', text: 'SELECT id FROM (FROM records |> RESULT saved) AS base'},
  {name: 'result-missing-name', format: 'aql-text', text: 'FROM records |> RESULT'},
  {name: 'result-removed-range', format: 'aql-text', text: 'FROM records AS old |> AS current |> RESULT saved |> SELECT old.id'},
];
// The retained prefix is only a candidate until the ordinary Run owner
// commits publication. A downstream expression failure must not expose it.
export const pipeResultExecutionFailures: FixtureFailure[] = [
  {name: 'result-before-division-failure', format: 'aql-text',
    text: 'FROM records |> RESULT original |> SET id = id / (id - id) |> RESULT invalid',
    resultNames: ['original', 'invalid'], sourceReadSessionCount: 1},
];
export const arrayLengthOriginal: PublicQuerySuccess = {name: 'array-length-original', format: 'sql',
  text: "WITH t AS (SELECT ['coffee', NULL, 'milk'] AS items) SELECT ARRAY_LENGTH(items) AS entries, "
    + 'ARRAY_LENGTH([]) AS empty_count, ARRAY_LENGTH([NULL]) AS null_entry_count, '
    + 'ARRAY_LENGTH(CAST(NULL AS ARRAY<INT64>)) AS missing_count FROM t',
  expected: [{entries: '3', empty_count: '0', null_entry_count: '1', missing_count: null}],
  columns: ['entries', 'empty_count', 'null_entry_count', 'missing_count']
    .map(name => ({name, contract: {type: 'int64', nullable: name === 'missing_count'}})),
  sourceReadCount: 0};

export const unixSecondsOriginal: PublicQuerySuccess = {name: 'unix-seconds-original', format: 'sql',
  text: "SELECT UNIX_SECONDS(CAST('1969-12-31T23:59:59.999999999Z' AS TIMESTAMP)) AS before_epoch, "
    + "UNIX_SECONDS(CAST('2008-12-25T15:30:00.000Z' AS TIMESTAMP)) AS present_seconds, "
    + 'UNIX_SECONDS(CAST(NULL AS TIMESTAMP)) AS missing_seconds',
  expected: [{before_epoch: '-1', present_seconds: '1230219000', missing_seconds: null}],
  columns: ['before_epoch', 'present_seconds', 'missing_seconds']
    .map(name => ({name, contract: {type: 'int64', nullable: name === 'missing_seconds'}})),
  sourceReadCount: 0};

export const commaJoinOriginal: PublicQuerySuccess = {
  name: 'comma-join-original', format: 'sql',
  text: "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) SELECT a.n AS a_n, b.n AS b_n FROM t AS a, t AS b ORDER BY a_n, b_n",
  expected: [
    {a_n: 1, b_n: 1}, {a_n: 1, b_n: 2}, {a_n: 1, b_n: 3},
    {a_n: 2, b_n: 1}, {a_n: 2, b_n: 2}, {a_n: 2, b_n: 3},
    {a_n: 3, b_n: 1}, {a_n: 3, b_n: 2}, {a_n: 3, b_n: 3},
  ],
  columns: [
    {name: 'a_n', contract: {type: 'number', nullable: false}},
    {name: 'b_n', contract: {type: 'number', nullable: false}},
  ],
  sourceReadCount: 0, sourceReadSessionCount: 0,
};

export const scalarSubquerySuccesses: PublicQuerySuccess[] = ([
  ['scalar-subquery-literal', 'SELECT (SELECT 1) AS x', 1],
  ['scalar-subquery-cte-aggregate',
    "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL "
      + "SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) "
      + 'SELECT (SELECT MAX(v) FROM t) AS x', 30],
  ['scalar-subquery-empty', 'SELECT (SELECT 1 WHERE FALSE) AS x', null],
] as const).map(([name, text, x]) => ({name, text, format: 'sql',
  expected: [{x}], columns: [relationNumber('x', true)], sourceReadCount: 0}));

export const membershipSubqueryNullDuplicates: PublicQuerySuccess = {name: 'membership-subquery-null-duplicates', format: 'sql',
  text: 'WITH t AS (SELECT n FROM UNNEST(ARRAY<NUMBER>[1, 1, NULL, 7]) AS n), '
    + 'k AS (SELECT n FROM UNNEST(ARRAY<NUMBER>[1, 1, NULL]) AS n) '
    + 'SELECT n FROM t WHERE n IN (SELECT n FROM k)',
  results: {main: {rows: [{n: 1}, {n: 1}], columns: [relationNumber('n', true)], unordered: true}},
  sourceReadCount: 0, sourceReadSessionCount: 0};

const existsOriginalRows = "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL "
  + "SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) ";
export const existsSubquerySuccesses: PublicQuerySuccess[] = ([
  ['exists-subquery-uncorrelated', 'SELECT n FROM t WHERE EXISTS (SELECT n FROM t)'],
  ['exists-subquery-correlated',
    'SELECT a.n FROM t AS a WHERE EXISTS (SELECT b.n FROM t AS b WHERE b.n = a.n)'],
] as const).map(([name, text]) => ({name, text: existsOriginalRows + text, format: 'sql',
  results: {main: {rows: [{n: 1}, {n: 2}, {n: 3}], columns: [relationNumber('n')], unordered: true}},
  sourceReadCount: 0, sourceReadSessionCount: 0}));

const existsSubqueryCarriedText: PublicQuerySuccess = {name: 'exists-subquery-carried-text', format: 'sql',
  text: existsOriginalRows
    + 'SELECT a.s AS s FROM t AS a WHERE EXISTS (SELECT b.n FROM t AS b WHERE b.n = a.n)',
  results: {main: {
    rows: [{s: 'a'}, {s: 'b'}, {s: 'a'}],
    columns: [{name: 's', contract: {type: 'string', nullable: false, max_utf8_bytes: 1}}],
    unordered: true,
  }},
  sourceReadCount: 0, sourceReadSessionCount: 0};

// The round-7 cases keep the full original SQL and its independent result oracle.
const stagedAnalyticRegressionSuccesses: PublicQuerySuccess[] = [
  {name: 'external-r7-ranking-fusion-10', format: 'aql-text',
    text: "WITH q0 AS (SELECT 5 AS id, 1 AS position UNION ALL SELECT 3, 2 UNION ALL SELECT 8, 3 UNION ALL SELECT 2, 4), "
      + "q1 AS (SELECT 7 AS id, 1 AS position UNION ALL SELECT 8, 2 UNION ALL SELECT 2, 3), "
      + "q2 AS (FROM q0 AS `current` |> merge_rankings(with: [q1, q1],by: [],candidate: current.id,rank: current.position,k: 2,score_policy: {rrf: {rank_constant: 10,weights: [1,2,3],rank_window: 4}})), "
      + "q3 AS (SELECT id AS rid,id AS bucket,rank AS val FROM q2), "
      + "q4 AS (SELECT rid,bucket,val FROM q3 ORDER BY val DESC,rid,bucket LIMIT 3), "
      + "q5 AS (SELECT 1 AS lk, 3 AS delta UNION ALL SELECT 0, -1 UNION ALL SELECT 2, 0 UNION ALL SELECT 5, 5), "
      + "q6 AS (SELECT l.rid AS rid,l.bucket AS bucket,l.val + COALESCE(r.delta,0) AS val FROM q4 AS l INNER JOIN q5 AS r ON l.bucket = r.lk), "
      + "q7 AS (SELECT rid,MIN(bucket) AS bucket,SUM(val) AS val FROM q6 GROUP BY rid), "
      + "q8 AS (SELECT rid AS node_key,bucket,val FROM q7), "
      + "q9 AS (GRAPH (NODE TABLES (q8 AS N KEY (node_key) LABEL Node PROPERTIES (bucket,val)))), "
      + "q10 AS (FROM q9 |> node_rows(definition: 'N') |> SELECT node_key AS rid,bucket,val), "
      + "q11 AS (SELECT rid,bucket,val + SUM(val) OVER(PARTITION BY bucket) AS val FROM q10), "
      + "q12 AS (SELECT DISTINCT rid,bucket,val FROM q11), "
      + "q13 AS (SELECT rid,bucket,val FROM q12 ORDER BY val DESC,rid,bucket LIMIT 5), "
      + "q14 AS (SELECT rid,bucket,val + SUM(val) OVER(PARTITION BY bucket) AS val FROM q13) SELECT rid,bucket,val FROM q14 ORDER BY rid,bucket,val",
    expected: [{rid: 2, bucket: 2, val: 8}],
    sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: 'external-r7-graph-union-12', format: 'aql-text',
    text: "WITH q0 AS (SELECT 4 AS rid, 1 AS bucket, 1 AS val UNION ALL SELECT 24, 0, 15 UNION ALL SELECT 14, 1, 0 UNION ALL SELECT 20, 3, 18 UNION ALL SELECT 27, 0, 5), "
      + "q1 AS (SELECT 8 AS lk, 5 AS delta UNION ALL SELECT 6, 1), "
      + "q2 AS (SELECT l.rid AS rid,l.bucket AS bucket,l.val + COALESCE(r.delta,0) AS val FROM q0 AS l INNER JOIN q1 AS r ON l.bucket = r.lk), "
      + "q3 AS (SELECT MIN(rid) AS rid,bucket,SUM(val) AS val FROM q2 GROUP BY bucket), "
      + "q4 AS (SELECT rid,MIN(bucket) AS bucket,SUM(val) AS val FROM q3 GROUP BY rid), "
      + "q5 AS (SELECT rid AS node_key,val FROM q4), "
      + "q6 AS (GRAPH (NODE TABLES (q5 AS N KEY (node_key) LABEL Node PROPERTIES (val)))), "
      + "q7 AS (FROM q6 |> union_graphs(with: [q6], merge: {node_properties: {val: 'number_sum'}})), "
      + "q8 AS (FROM q7 |> node_rows() |> SELECT node_key AS rid,node_key AS bucket,val), "
      + "q9 AS (SELECT DISTINCT rid,bucket,val FROM q8), "
      + "q10 AS (SELECT MIN(rid) AS rid,bucket,SUM(val) AS val FROM q9 GROUP BY bucket), "
      + "q11 AS (SELECT rid,bucket,val + SUM(val) OVER(PARTITION BY bucket) AS val FROM q10) SELECT rid,bucket,val FROM q11 ORDER BY rid,bucket,val",
    expected: [],
    sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: 'external-r7-events-dedupe-09', format: 'aql-text',
    text: "WITH q0 AS (SELECT 10 AS rid, 1 AS bucket, 8 AS val UNION ALL SELECT 21, 0, 16 UNION ALL SELECT 8, 1, 13 UNION ALL SELECT 3, 2, 6 UNION ALL SELECT 15, 2, 13 UNION ALL SELECT 29, 1, 7 UNION ALL SELECT 4, 1, -3 UNION ALL SELECT 16, 2, 10), "
      + "q1 AS (SELECT 1 AS lk, 1 AS delta UNION ALL SELECT 7, 2 UNION ALL SELECT 0, 4 UNION ALL SELECT 4, 5 UNION ALL SELECT 8, 3), "
      + "q2 AS (SELECT l.rid AS rid,l.bucket AS bucket,l.val + COALESCE(r.delta,0) AS val FROM q0 AS l LEFT JOIN q1 AS r ON l.bucket = r.lk), "
      + "q3 AS (SELECT rid,bucket,val + SUM(val) OVER(PARTITION BY bucket) AS val FROM q2), "
      + "q4 AS (SELECT 2 AS lk, 0 AS delta UNION ALL SELECT 8, 1 UNION ALL SELECT 7, 1 UNION ALL SELECT 5, -2 UNION ALL SELECT 6, -2), "
      + "q5 AS (SELECT l.rid AS rid,l.bucket AS bucket,l.val + COALESCE(r.delta,0) AS val FROM q3 AS l INNER JOIN q4 AS r ON l.bucket = r.lk), "
      + "q6 AS (SELECT rid,MIN(bucket) AS bucket,SUM(val) AS val FROM q5 GROUP BY rid), "
      + "q7 AS (SELECT rid,bucket,val, rid*100+7 AS occurred_ms FROM q6), "
      + "q8 AS (FROM q7 |> to_events(id: rid,time: occurred_ms)), "
      + "q9 AS (FROM q8 |> dedupe_events(by: [bucket],order_by: [{field: val, dir: 'desc', nulls: 'last'},{field: rid, dir: 'asc', nulls: 'last'}])), "
      + "q10 AS (FROM q9 |> events() |> SELECT rid,bucket,val), "
      + "q11 AS (SELECT MIN(rid) AS rid,bucket,SUM(val) AS val FROM q10 GROUP BY bucket), "
      + "q12 AS (SELECT MIN(rid) AS rid,bucket,SUM(val) AS val FROM q11 GROUP BY bucket) SELECT rid,bucket,val FROM q12 ORDER BY rid,bucket,val",
    expected: [{rid: 15, bucket: 2, val: 42}],
    sourceReadCount: 0, sourceReadSessionCount: 0},
];

export const queryCompositionSuccesses: PublicQuerySuccess[] = [
  ...stagedAnalyticRegressionSuccesses,
  arrayLengthOriginal, unixSecondsOriginal, commaJoinOriginal,
  ...scalarSubquerySuccesses,
  membershipSubqueryNullDuplicates,
  ...existsSubquerySuccesses,
  existsSubqueryCarriedText,
  {
    name: 'simple-case-original', format: 'sql',
    text: "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, 20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) SELECT CASE n WHEN 1 THEN 'one' ELSE 'other' END AS result FROM t",
    expected: [{result: 'one'}, {result: 'other'}, {result: 'other'}],
    columns: [{name: 'result', contract: {type: 'string', nullable: false, max_utf8_bytes: 5}}],
    unordered: true, sourceReadCount: 0, sourceReadSessionCount: 0,
  },
  ...(['sql', 'aql-text'] as const).map<PublicQuerySuccess>(format => ({
    name: `cte-join-right-shared-capture-${format}`, format,
    text: 'WITH chosen AS (SELECT id FROM records WHERE id = 1), pairs AS (SELECT r.id AS id FROM chosen AS l CROSS JOIN records AS r) SELECT id FROM pairs ORDER BY id',
    sourceRows: [{id: 1, amount: null}, {id: 2, amount: 20}],
    expected: [{id: 1}, {id: 2}], columns: [relationNumber('id')],
    sourceReadSessionCount: 1,
  })),
  {name: 'cte-outer-join-right-shared-capture', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records WHERE id = 1) SELECT r.id AS id FROM chosen AS l CROSS JOIN records AS r ORDER BY id',
    sourceRows: [{id: 1, amount: null}, {id: 2, amount: 20}],
    expected: [{id: 1}, {id: 2}], columns: [relationNumber('id')],
    sourceReadSessionCount: 1},
  {name: 'cte-join-right-shadows-outer-capture', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records WHERE id = 1), records AS (SELECT id FROM chosen), pairs AS (SELECT r.id AS id FROM chosen AS l CROSS JOIN records AS r) SELECT id FROM pairs ORDER BY id',
    sourceRows: [{id: 1, amount: null}, {id: 2, amount: 20}],
    expected: [{id: 1}], columns: [relationNumber('id')],
    sourceReadSessionCount: 1},
  {name: 'derived-exact-string-chunks', format: 'sql',
    text: "SELECT value FROM (SELECT r'\\n' 'e\\u0301' AS value) AS chosen",
    expected: [{value: '\\ne\u0301'}],
    columns: [{name: 'value', contract: {type: 'string', nullable: false,
      max_utf8_bytes: 5}}], sourceReadCount: 0},
  {name: 'captured-cte-set-exact-string-chunks', format: 'sql',
    text: "WITH chosen AS (SELECT r'\\n' 'e\\u0301' AS label FROM records WHERE id = 1) SELECT label FROM chosen UNION ALL SELECT '\\r\\néx' AS other FROM chosen ORDER BY label",
    expected: [{label: '\r\néx'}, {label: '\\ne\u0301'}],
    columns: [{name: 'label', contract: {type: 'string', nullable: false,
      max_utf8_bytes: 5}}], sourceReadSessionCount: 1},
  {name: 'set-output-alias-expression', format: 'sql',
    text: 'SELECT id AS amount FROM records UNION ALL SELECT id AS other FROM records ORDER BY 0 - amount, 0 - amount DESC LIMIT 3',
    expected: [{amount: 3}, {amount: 3}, {amount: 3}], columns: [relationNumber('amount')], sourceReadSessionCount: 1},
  {name: 'set-output-expression-null', format: 'sql',
    text: 'SELECT amount, id FROM records UNION DISTINCT SELECT amount, id FROM records ORDER BY COALESCE(amount, 0) + 1 DESC, id',
    expected: [{amount: 30, id: 3}, {amount: 20, id: 2}, {amount: null, id: 1}],
    columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'cte-set-output-expression', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records WHERE amount >= 20 UNION ALL SELECT id FROM records WHERE amount IS NULL ORDER BY 0 - id LIMIT 2) SELECT id FROM chosen ORDER BY id',
    expected: [{id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'empty-set-output-expression', format: 'sql',
    text: 'SELECT id FROM records WHERE amount > 100 UNION ALL SELECT id FROM records WHERE amount < 0 ORDER BY id + 1',
    expected: [], columns: [relationNumber('id')], sourceReadSessionCount: 1},

  {name: 'quoted-cte-case', format: 'sql',
    text: 'WITH `Chosen` AS (SELECT id FROM records WHERE amount IS NULL) SELECT chosen.id FROM chosen ORDER BY id',
    expected: [{id: 1}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'nested-with-quoted-case', format: 'sql',
    text: 'WITH chosen AS (WITH `Hidden` AS (SELECT id FROM records WHERE amount IS NULL) SELECT hidden.id FROM hidden) SELECT id FROM chosen ORDER BY id',
    expected: [{id: 1}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'nested-with-shadow', format: 'sql',
    text: 'WITH base AS (SELECT id, amount FROM records), chosen AS (WITH base AS (SELECT id FROM base WHERE amount >= 20) SELECT base.id FROM base) SELECT id FROM chosen UNION ALL SELECT id FROM base WHERE amount IS NULL ORDER BY id',
    expected: [{id: 1}, {id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'nested-with-quoted-range', format: 'sql',
    text: 'SELECT chosen.id FROM (WITH `Hidden` AS (SELECT id FROM records WHERE amount IS NULL) SELECT `Hidden`.id FROM `Hidden`) AS chosen ORDER BY id',
    expected: [{id: 1}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'nested-with-pipe-range', format: 'aql-text',
    text: 'WITH chosen AS (WITH hidden AS (FROM records |> WHERE amount >= 20 |> SELECT id) FROM hidden |> SELECT hidden.id AS id) FROM chosen |> SELECT id |> ORDER BY id',
    expected: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-pipe', format: 'sql',
    text: 'SELECT id FROM (FROM records |> WHERE amount >= @minimum |> SELECT id) AS chosen ORDER BY id',
    parameterDeclarations: declarations, parameters: {minimum: 20},
    expected: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-select-pipe', format: 'sql',
    text: 'SELECT id FROM (SELECT id FROM records |> WHERE id > 1) AS chosen ORDER BY id',
    expected: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-outer-pipe', format: 'aql-text',
    text: 'FROM (FROM records |> WHERE amount >= 20 |> SELECT id) AS chosen |> SELECT chosen.id AS id |> ORDER BY id',
    expected: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-null', format: 'sql',
    text: 'SELECT amount, id FROM (FROM records |> WHERE amount IS NULL |> SELECT id, amount) AS chosen ORDER BY id',
    expected: [{amount: null, id: 1}], columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-empty', format: 'sql',
    text: 'SELECT amount, id FROM (FROM records |> WHERE amount > 100 |> SELECT id, amount) AS chosen ORDER BY id',
    expected: [], columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'cte-query-order-limit', format: 'sql',
    text: 'WITH chosen AS (SELECT id, amount FROM records ORDER BY id LIMIT 1) SELECT amount, id FROM chosen ORDER BY id',
    expected: [{amount: null, id: 1}], columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'parenthesized-query', format: 'sql',
    text: '(SELECT id FROM records WHERE amount >= 20) |> WHERE id > 1 |> SELECT id |> ORDER BY id',
    expected: [{id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'cte-set-differing-predicates', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records WHERE amount >= 20 UNION ALL SELECT id FROM records WHERE amount IS NULL) SELECT id FROM chosen ORDER BY id',
    expected: [{id: 1}, {id: 2}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'pipe-after-set', format: 'sql',
    text: 'SELECT id FROM records UNION ALL SELECT id FROM records |> WHERE id > 1 |> SELECT id |> ORDER BY id',
    expected: [{id: 2}, {id: 2}, {id: 3}, {id: 3}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'set-reuses-cte', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records WHERE amount >= 20) SELECT id FROM chosen UNION ALL SELECT id FROM chosen ORDER BY id',
    expected: [{id: 2}, {id: 2}, {id: 3}, {id: 3}, {id: 3}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'parenthesized-set-operand', format: 'sql',
    text: 'SELECT id FROM records WHERE amount IS NULL UNION ALL (SELECT id FROM records WHERE amount >= 20 ORDER BY id LIMIT 1) ORDER BY id',
    expected: [{id: 1}, {id: 2}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'nested-set-operand', format: 'sql',
    text: 'SELECT id FROM records WHERE amount IS NULL UNION ALL (SELECT id FROM records WHERE amount >= 20 INTERSECT DISTINCT SELECT id FROM records WHERE amount >= 20) ORDER BY id',
    expected: [{id: 1}, {id: 2}, {id: 3}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'pipe-set-operand', format: 'aql-text',
    text: 'FROM records |> SELECT id |> UNION ALL (FROM records |> WHERE amount IS NULL |> SELECT id) |> WHERE id = 1 |> SELECT id |> ORDER BY id',
    expected: [{id: 1}, {id: 1}], columns: [relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'derived-set', format: 'sql',
    text: 'SELECT amount, id FROM (SELECT id, amount FROM records WHERE amount IS NULL UNION ALL SELECT id, amount FROM records WHERE amount IS NULL) AS chosen ORDER BY id',
    expected: [{amount: null, id: 1}, {amount: null, id: 1}], columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},
  {name: 'empty-set', format: 'sql',
    text: '(SELECT id, amount FROM records WHERE amount > 100 UNION ALL SELECT id, amount FROM records WHERE amount < 0) |> SELECT amount, id |> ORDER BY id',
    expected: [], columns: [relationNumber('amount', true), relationNumber('id')], sourceReadSessionCount: 1},

];
// Independently authored unaliased table-query controls. Source aliases remain
// optional syntax; current columns, row scopes and explicit result order do not.
const optionalNumber = (name: string,nullable=false) => ({name,contract:{type:'number',nullable}});
const optionalCase = (name: string, text: string, expected: readonly unknown[], columns: readonly FixtureColumn[], extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess  => ({name:'derived-optional-'+name,
 format:'sql',text,expected,columns,sourceReadCount:0,sourceReadSessionCount:0,...extra});
const optionalNullProgram={"version":"actql/0.1","id":"fixture.optional_derived_alias","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":true}},"rows":[{"id":1},{"id":null},{"id":2},{"id":1}]},"as":"rows"},{"from":"rows","filter":{"not":{"is_null":{"field":"id"}}}},{"sort":[{"field":"id","dir":"desc","nulls":"first"}]},{"take":3},{"select":["id"],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}};
const optionalRangeHead="FROM (SELECT 1 AS x,20 AS y UNION ALL SELECT 2,10) base |> AS r |> SET x=x+10";
queryCompositionSuccesses.push(
 optionalCase('range-snapshot-json-control',JSON.stringify({"version":"actql/0.1","id":"fixture.optional_range_snapshot","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"x":{"type":"number","nullable":false},"y":{"type":"number","nullable":false}},"rows":[{"x":1,"y":20},{"x":2,"y":10}]},"as":"rows"},{"from":"rows","derive":{"current":{"add":[{"field":"x"},{"literal":10}]}}},{"select":[{"original":"x"},"current","y"]},{"sort":[{"field":"original","dir":"asc","nulls":"first"}],"as":"out"}],"results":{"rows":{"from":"out","fields":["original","current","y"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}),[{original:1,current:11,y:20},{original:2,current:12,y:10}],[optionalNumber('original'),optionalNumber('current'),optionalNumber('y')],{format:'json'}),
 optionalCase('null-duplicate-json-control',JSON.stringify(optionalNullProgram),
  [{id:2},{id:1},{id:1}],[optionalNumber('id',true)],{format:'json'}),
 optionalCase('null-duplicate-set-source',"SELECT id FROM (SELECT 1 AS id UNION ALL SELECT CAST(NULL AS FLOAT64) UNION ALL SELECT 2 UNION ALL SELECT 1) WHERE id IS NOT NULL ORDER BY id DESC NULLS FIRST LIMIT 3",
  [{id:2},{id:1},{id:1}],[optionalNumber('id',true)]),
 optionalCase('identity-star',"SELECT * FROM (SELECT 1 AS id,'x' AS label)",[{id:1,label:'x'}],
  [optionalNumber('id'),{name:'label',contract:{type:'string',nullable:false,max_utf8_bytes:1}}]),
 optionalCase('range-snapshot',"SELECT r.x AS original,x AS `current`,y FROM ("+optionalRangeHead+") ORDER BY original",
  [{original:1,current:11,y:20},{original:2,current:12,y:10}],
  [optionalNumber('original'),optionalNumber('current'),optionalNumber('y')]),
 optionalCase('range-through-parentheses',"SELECT r.x AS original FROM ((FROM (SELECT 1 AS x UNION ALL SELECT 2) base |> AS r)) ORDER BY original",
  [{original:1},{original:2}],[optionalNumber('original')]),
 optionalCase('explicit-alias-replaces-ranges',"SELECT chosen.x AS `current`,chosen.y FROM ("+optionalRangeHead+") chosen ORDER BY current",
  [{current:11,y:20},{current:12,y:10}],[optionalNumber('current'),optionalNumber('y')]),
 optionalCase('scalar-value-table',"SELECT element AS value FROM (FROM UNNEST([1,CAST(NULL AS FLOAT64),2,1]) AS element) ORDER BY value DESC NULLS FIRST",
  [{value:null},{value:2},{value:1},{value:1}],[optionalNumber('value',true)]),
 optionalCase('left-and-right-join-sources',"SELECT lefts.id,right_value FROM (SELECT 1 AS id UNION ALL SELECT 2) lefts JOIN (SELECT 1 AS key,100 AS right_value) ON lefts.id=key MAX_OUTPUT_ROWS 10 ORDER BY lefts.id",
  [{id:1,right_value:100}],[optionalNumber('id'),optionalNumber('right_value')]),
 optionalCase('pipe-query-head',"FROM (SELECT 1 AS id UNION ALL SELECT 2) |> WHERE id>1 |> SELECT id |> ORDER BY id",
  [{id:2}],[optionalNumber('id')],{format:'aql-text'}),
 optionalCase('captured-null',"SELECT amount,id FROM (FROM records |> WHERE amount IS NULL |> SELECT id,amount) ORDER BY id",
  [{amount:null,id:1}],[optionalNumber('amount',true),optionalNumber('id')],
  {sourceReadCount:undefined,sourceReadSessionCount:1}),
 optionalCase('captured-range-snapshot',"SELECT id,r.amount AS original,amount AS `current` FROM (FROM records |> AS r |> SET amount=99) ORDER BY id",
  [{id:1,original:null,current:99},{id:2,original:20,current:99},{id:3,original:30,current:99},{id:3,original:30,current:99}],
  [optionalNumber('id'),optionalNumber('original',true),optionalNumber('current')],
  {sourceReadCount:undefined,sourceReadSessionCount:1}),
 optionalCase('closed-set-fields',"SELECT id FROM (SELECT 1 AS id UNION ALL BY NAME SELECT 2 AS id) ORDER BY id",
  [{id:1},{id:2}],[optionalNumber('id')]),
);

// A derived alias names the existing value-table receiver, including the
// whole nullable object. It does not manufacture a STRUCT around a scalar.
const derivedScalarDeclarations={items:{type:'array',nullable:true,max_items:3,
 items:{type:'number',nullable:true}}};
const derivedScalarItems=[2,null,2];
const derivedScalarControl={version:'actql/0.1',id:'fixture.derived_scalar_alias',
 params:derivedScalarDeclarations,stages:[{id:'main',inputs:{},steps:[
 {values:{schema:{unit:{type:'boolean',nullable:false}},rows:[{unit:true}]},as:'seed'},
 {from:'seed',derive:{items:{$param:'items'}}},
 {unnest:{column:'items',as:'value'}},
 {sort:[{field:'value',dir:'asc',nulls:'first'}]},
 {select:['value'],as:'out'},
 ],results:{rows:{from:'out',fields:['value']}}}],
 results:{answer:{from:{stage:'main',result:'rows'}}}};
const derivedValueCase = (name: string, text: string, expected: readonly unknown[], columns: readonly FixtureColumn[], extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess =>({
 name:'derived-value-'+name,format:'sql',text,expected,columns,
 parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},
 sourceReadCount:0,sourceReadSessionCount:0,...extra});
const derivedValueColumns=[optionalNumber('value',true)];
const derivedScalarRows=[{value:null},{value:2},{value:2}];
const derivedScalarText='SELECT chosen AS value FROM (FROM UNNEST(@items) element) chosen ORDER BY value NULLS FIRST';
const derivedObjectContract={type:'object',nullable:true,fields:{id:{type:'number',nullable:false},label:{type:'string',nullable:true}}};
const derivedObjectDeclarations={items:{type:'array',nullable:true,max_items:3,items:derivedObjectContract}};
const derivedObjectItems=[{id:2,label:'kept'},null,{id:2,label:null}];
const derivedObjectRows=[{value:null,id:null},{value:{id:2,label:null},id:2},{value:{id:2,label:'kept'},id:2}];
const derivedObjectColumns=[{name:'value',contract:{...derivedObjectContract,additional_properties:false}},optionalNumber('id',true)];
const derivedObjectControl={version:'actql/0.1',id:'fixture.derived_object_alias',params:derivedObjectDeclarations,
 stages:[{id:'main',inputs:{},steps:[
 {values:{schema:{unit:{type:'boolean',nullable:false}},rows:[{unit:true}]},as:'seed'},
 {from:'seed',derive:{items:{$param:'items'}}},
 {unnest:{column:'items',as:'element'}},
 {derive:{id:{property:{value:{field:'element'},name:'id'}},label:{property:{value:{field:'element'},name:'label'}}}},
 {sort:[{field:'id',dir:'asc',nulls:'first'},{field:'label',dir:'asc',nulls:'first'}]},
 {select:[{value:'element'},'id'],as:'out'},
 ],results:{rows:{from:'out',fields:['value','id']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
queryCompositionSuccesses.push(
 derivedValueCase('scalar-json-control',JSON.stringify(derivedScalarControl),derivedScalarRows,derivedValueColumns,{format:'json',parameterDeclarations:undefined}),
 derivedValueCase('scalar-receiver',derivedScalarText,derivedScalarRows,derivedValueColumns),
 derivedValueCase('quoted-scalar','FROM (FROM UNNEST(@items) element) `ORDER` |> SELECT `ORDER` AS value |> ORDER BY value NULLS FIRST',derivedScalarRows,derivedValueColumns,{format:'aql-text'}),
 derivedValueCase('scalar-empty',derivedScalarText,[],derivedValueColumns,{parameters:{items:[]}}),
 derivedValueCase('scalar-null-array',derivedScalarText,[],derivedValueColumns,{parameters:{items:null}}),
 derivedValueCase('object-json-control',JSON.stringify(derivedObjectControl),derivedObjectRows,derivedObjectColumns,{format:'json',parameterDeclarations:undefined,parameters:{items:derivedObjectItems}}),
 derivedValueCase('object-whole-and-property','SELECT chosen AS value,chosen.id AS id FROM (FROM UNNEST(@items) element) chosen ORDER BY id NULLS FIRST,value.label NULLS FIRST',derivedObjectRows,derivedObjectColumns,{parameterDeclarations:derivedObjectDeclarations,parameters:{items:derivedObjectItems}}),
 derivedValueCase('object-star','SELECT chosen.* FROM (FROM UNNEST(@items) element) chosen ORDER BY id NULLS FIRST,label NULLS FIRST',
 [{id:null,label:null},{id:2,label:null},{id:2,label:'kept'}],[optionalNumber('id',true),{name:'label',contract:{type:'string',nullable:true}}],{parameterDeclarations:derivedObjectDeclarations,parameters:{items:derivedObjectItems}}),
 derivedValueCase('object-empty','SELECT chosen AS value,chosen.id AS id FROM (FROM UNNEST(@items) element) chosen ORDER BY id NULLS FIRST,value.label NULLS FIRST',[],derivedObjectColumns,{parameterDeclarations:derivedObjectDeclarations,parameters:{items:[]}}),
 derivedValueCase('offset-row-columns','SELECT chosen.element AS value,chosen.position FROM (FROM UNNEST(@items) element WITH OFFSET position) chosen ORDER BY position',
 [{value:2,position:0},{value:null,position:1},{value:2,position:2}],[optionalNumber('value',true),optionalNumber('position')]),
 derivedValueCase('offset-row-star','SELECT chosen.* FROM (FROM UNNEST(@items) element WITH OFFSET position) chosen ORDER BY position',
 [{element:2,position:0},{element:null,position:1},{element:2,position:2}],[optionalNumber('element',true),optionalNumber('position')]),
);

// JOIN carries the admitted operand kind: a value-table receiver stays a
// value, while WITH OFFSET is an ordinary row. Controls are authored JSON.
export const joinValueControl={version:'actql/0.1',id:'fixture.join_value_receiver',params:derivedScalarDeclarations,
 stages:[{id:'main',inputs:{},steps:[
 {values:{schema:{id:{type:'number',nullable:false}},rows:[{id:7}]},as:'left'},
 {values:{schema:{unit:{type:'boolean',nullable:false}},rows:[{unit:true}]},as:'seed'},
 {from:'seed',derive:{items:{$param:'items'}}},
 {unnest:{column:'items',as:'element'},as:'right'},
 {from:'left',cross_join:{with:'right',max_output_rows:10,select:{value:'right.element'}},as:'joined'},
 {from:'joined',sort:[{field:'value',dir:'asc',nulls:'first'}]},
 {select:['value'],as:'out'},
 ],results:{rows:{from:'out',fields:['value']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
const joinValueCase = (name: string, text: string, expected: readonly unknown[] = derivedScalarRows, columns: readonly FixtureColumn[] = derivedValueColumns, extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess =>({
 name:'join-value-'+name,format:'sql',text,expected,columns,
 parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},
 sourceReadCount:0,sourceReadSessionCount:0,...extra});
const joinValueScalarText='SELECT r AS value FROM (SELECT 7 AS id) l CROSS JOIN (FROM UNNEST(@items) old_r) r MAX_OUTPUT_ROWS 10 ORDER BY value NULLS FIRST';
queryCompositionSuccesses.push(
 joinValueCase('json-control',JSON.stringify(joinValueControl),derivedScalarRows,derivedValueColumns,{format:'json',parameterDeclarations:undefined}),
 joinValueCase('right-null-duplicates',joinValueScalarText),
 joinValueCase('right-empty',joinValueScalarText,[],derivedValueColumns,{parameters:{items:[]}}),
 joinValueCase('quoted-right','FROM (SELECT 7 AS id) l |> CROSS JOIN (FROM UNNEST(@items) old_r) `ORDER` MAX_OUTPUT_ROWS 10 |> SELECT `ORDER` AS value |> ORDER BY value NULLS FIRST',derivedScalarRows,derivedValueColumns,{format:'aql-text'}),
 joinValueCase('both-scalar-on','SELECT l AS left_value,r AS right_value FROM (FROM UNNEST([1,2]) old_l) l JOIN (FROM UNNEST([2,3]) old_r) r ON l=r MAX_OUTPUT_ROWS 10 ORDER BY left_value',[{left_value:2,right_value:2}],[optionalNumber('left_value'),optionalNumber('right_value')],{parameterDeclarations:undefined,parameters:undefined}),
 joinValueCase('right-range-column-collision','SELECT r AS value FROM (SELECT 1 AS id,90 AS r) l JOIN (FROM UNNEST([1,2]) old_r) r ON l.id=r MAX_OUTPUT_ROWS 10',[{value:1}],[optionalNumber('value')],{parameterDeclarations:undefined,parameters:undefined}),
 joinValueCase('left-null-extension','SELECT l.id,r AS value FROM (SELECT 1 AS id UNION ALL SELECT 3) l LEFT JOIN (FROM UNNEST([1,2]) old_r) r ON l.id=r MAX_OUTPUT_ROWS 10 ORDER BY l.id',[{id:1,value:1},{id:3,value:null}],[optionalNumber('id'),optionalNumber('value',true)],{parameterDeclarations:undefined,parameters:undefined}),
 joinValueCase('right-object','SELECT r AS value,r.id AS id FROM (SELECT 7 AS key) l CROSS JOIN (FROM UNNEST(@items) old_r) r MAX_OUTPUT_ROWS 10 ORDER BY id NULLS FIRST,value.label NULLS FIRST',derivedObjectRows,derivedObjectColumns,{parameterDeclarations:derivedObjectDeclarations,parameters:{items:derivedObjectItems}}),
 joinValueCase('offset-row','SELECT r AS row,r.element AS value,r.position FROM (SELECT 7 AS id) l CROSS JOIN (FROM UNNEST(@items) element WITH OFFSET position) r MAX_OUTPUT_ROWS 10 ORDER BY position',
 [{row:{element:2,position:0},value:2,position:0},{row:{element:null,position:1},value:null,position:1},{row:{element:2,position:2},value:2,position:2}],
 [{name:'row',contract:{type:'object',nullable:false,fields:{element:{type:'number',nullable:true},position:{type:'number',nullable:false}},additional_properties:false}},optionalNumber('value',true),optionalNumber('position')]),
);


// Independent ordinary-row expectations. A NULL element is one NULL field,
// not a NULL row; the declared OFFSET remains non-NULL.
const wholeRowHead='FROM UNNEST(@items) element WITH OFFSET position';
const wholeRowFields={element:{type:'number',nullable:true},position:{type:'number',nullable:false}};
const wholeRowColumn={name:'row',contract:{type:'object',nullable:false,fields:wholeRowFields,additional_properties:false}};
const wholeRowRows=[{row:{element:2,position:0},value:2,position:0},{row:{element:null,position:1},value:null,position:1},{row:{element:2,position:2},value:2,position:2}];
const wholeRowColumns=[wholeRowColumn,optionalNumber('value',true),optionalNumber('position')];
const wholeRowSource='SELECT chosen AS row,chosen.element AS value,chosen.position FROM ('+wholeRowHead+') chosen ORDER BY position';
const wholeRowControl={version:'actql/0.1',id:'fixture.whole_row_range',params:derivedScalarDeclarations,stages:[{id:'main',inputs:{},steps:[
 {values:{schema:{unit:{type:'boolean',nullable:false}},rows:[{unit:true}]},as:'seed'},
 {from:'seed',derive:{items:{$param:'items'}}},
 {unnest:{column:'items',as:'element',with_index:'position'}},
 {derive:{row:{object:{element:{field:'element'},position:{field:'position'}}}}},
 {select:['row',{value:'element'},'position']},
 {sort:[{field:'position',dir:'asc',nulls:'first'}],as:'out'},
 ],results:{rows:{from:'out',fields:['row','value','position']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
const wholeRowCase = (name: string, text: string, expected: readonly unknown[] = wholeRowRows, columns: readonly FixtureColumn[] = wholeRowColumns, extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess =>({name:'whole-row-'+name,format:'sql',text,expected,columns,parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},sourceReadCount:0,sourceReadSessionCount:0,...extra});
queryCompositionSuccesses.push(
 wholeRowCase('json-control',JSON.stringify(wholeRowControl),wholeRowRows,wholeRowColumns,{format:'json',parameterDeclarations:undefined}),
 wholeRowCase('offset-receiver',wholeRowSource),
 wholeRowCase('empty',wholeRowSource,[],wholeRowColumns,{parameters:{items:[]}}),
 wholeRowCase('implicit-output-name','FROM ('+wholeRowHead+') chosen |> SELECT chosen |> ORDER BY chosen.position',wholeRowRows.map(r=>({chosen:r.row})),[{...wholeRowColumn,name:'chosen'}],{format:'aql-text'}),
 wholeRowCase('immutable-set','FROM ('+wholeRowHead+') chosen |> SET element = position + 10 |> SELECT chosen AS row,element AS value,position |> ORDER BY position',wholeRowRows.map(r=>({...r,value:r.position+10})),[wholeRowColumn,optionalNumber('value'),optionalNumber('position')],{format:'aql-text'}),
 wholeRowCase('rebound-set','FROM ('+wholeRowHead+') chosen |> SET element = position + 10 |> AS fresh |> SELECT fresh AS row,element AS value,position |> ORDER BY position',wholeRowRows.map(r=>({row:{element:r.position+10,position:r.position},value:r.position+10,position:r.position})),[{...wholeRowColumn,contract:{...wholeRowColumn.contract,fields:{...wholeRowFields,element:{type:'number',nullable:false}}}},optionalNumber('value'),optionalNumber('position')],{format:'aql-text'}),
 wholeRowCase('drop-rename-rebind','FROM ('+wholeRowHead+') chosen |> DROP element |> RENAME position AS index |> AS fresh |> SELECT fresh AS row,index |> ORDER BY index',[{row:{index:0},index:0},{row:{index:1},index:1},{row:{index:2},index:2}],[{name:'row',contract:{type:'object',nullable:false,fields:{index:{type:'number',nullable:false}},additional_properties:false}},optionalNumber('index')],{format:'aql-text'}),
 wholeRowCase('range-priority','FROM ('+wholeRowHead+') chosen |> AS element |> SELECT element AS value,position |> ORDER BY position',wholeRowRows.map(r=>({value:r.row,position:r.position})),[{...wholeRowColumn,name:'value'},optionalNumber('position')],{format:'aql-text'}),
 wholeRowCase('computed-order','FROM ('+wholeRowHead+') chosen |> AS fresh |> SELECT fresh AS row |> ORDER BY IF(TRUE,fresh,NULL).position DESC',wholeRowRows.toReversed().map(r=>({row:r.row})),[wholeRowColumn],{format:'aql-text'}),
);

// Fixed NameScope::AddNameTarget: an input range shadows a current column.
// CopyNameScopeWithOverridingNames gives ORDER aliases a separate nearer scope.
const shadowHead='FROM ('+wholeRowHead+') chosen |> AS element';
const shadowCase = (name: string, text: string, expected: readonly unknown[], columns: readonly FixtureColumn[], extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess =>({...wholeRowCase(name,text,expected,columns),name:'range-shadow-'+name,format:'aql-text',...extra});
const shadowPayloadDeclaration={payload:{type:'object',nullable:true,fields:{score:{type:'number',nullable:false}}}};
const shadowPayloadText='FROM (SELECT 90 AS score,@payload AS payload) |> AS payload |> SELECT (payload).score AS value';
const shadowScoreControl={version:'actql/0.1',id:'fixture.range_shadow_score',stages:[{id:'main',inputs:{},steps:[{values:{schema:{score:{type:'number',nullable:false},payload:{type:'object',nullable:true,fields:{score:{type:'number',nullable:false}}}},rows:[{score:90,payload:{score:10}}]},as:'objects'},{from:'objects',select:[{value:'score'}],as:'out'}],results:{rows:{from:'out',fields:['value']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
queryCompositionSuccesses.push(
 shadowCase('where-row',shadowHead+' |> WHERE COALESCE(element,NULL).position > 0 |> SELECT element AS row,position |> ORDER BY position',[{row:{element:null,position:1},position:1},{row:{element:2,position:2},position:2}],[wholeRowColumn,optionalNumber('position')]),
 shadowCase('set-removes-range',shadowHead+' |> SET element = position + 10 |> SELECT element AS value,position |> ORDER BY position',[{value:10,position:0},{value:11,position:1},{value:12,position:2}],[optionalNumber('value'),optionalNumber('position')]),
 shadowCase('order-alias',shadowHead+' |> SELECT position AS element |> ORDER BY element DESC',[{element:2},{element:1},{element:0}],[optionalNumber('element')]),
 shadowCase('extend-surviving-range','FROM ('+wholeRowHead+') chosen |> AS kept |> EXTEND 99 AS kept |> SELECT kept AS row,position |> ORDER BY position',wholeRowRows.map(r=>({row:r.row,position:r.position})),[wholeRowColumn,optionalNumber('position')]),
 shadowCase('object-column-json-control',JSON.stringify(shadowScoreControl),[{value:90}],[optionalNumber('value')],{format:'json',parameterDeclarations:undefined,parameters:undefined}),
 shadowCase('object-column',shadowPayloadText,[{value:90}],[optionalNumber('value')],{parameterDeclarations:shadowPayloadDeclaration,parameters:{payload:{score:10}}}),
 shadowCase('null-object-column',shadowPayloadText,[{value:90}],[optionalNumber('value')],{parameterDeclarations:shadowPayloadDeclaration,parameters:{payload:null}}),
);

// JOIN rows reuse the existing range/column scope and closed-object form.
// These rows and contracts are authored from SQL multiplicity/null extension,
// independently of compiler output. FULL retains explicit key evidence.
const joinedLeft='(SELECT 20 AS amount,2 AS id UNION ALL SELECT CAST(NULL AS FLOAT64),1 UNION ALL SELECT 20,2)';
const joinedRight='(SELECT 2 AS id,20 AS marker UNION ALL SELECT 4,40)';
const joinedLeftFields={amount:{type:'number',nullable:true},id:{type:'number',nullable:false}};
const joinedObject=(name: string, fields: Record<string, unknown>): FixtureColumn =>({name,contract:{type:'object',nullable:false,fields,additional_properties:false}});
const joinedLeftColumn=joinedObject('left_row',joinedLeftFields);
const joinedRightColumn=joinedObject('right_row',{id:{type:'number',nullable:false}});
const joinedCrossRows=[
 {left_row:{amount:null,id:1},right_row:{id:7}},
 {left_row:{amount:20,id:2},right_row:{id:7}},
 {left_row:{amount:20,id:2},right_row:{id:7}},
];
export const joinedRowControl={version:'actql/0.1',id:'fixture.joined_rows',stages:[{id:'main',inputs:{},steps:[
 {values:{schema:joinedLeftFields,rows:[{amount:20,id:2},{amount:null,id:1},{amount:20,id:2}]},as:'left'},
 {values:{schema:{id:{type:'number',nullable:false}},rows:[{id:7}]},as:'right'},
 {from:'left',cross_join:{with:'right',max_output_rows:10,select:{left_amount:'left.amount',left_id:'left.id',right_id:'right.id'}},as:'joined'},
 {from:'joined',derive:{left_row:{object:{amount:{field:'left_amount'},id:{field:'left_id'}}},right_row:{object:{id:{field:'right_id'}}}}},
 {sort:[{field:'left_id',dir:'asc',nulls:'first'}]},
 {select:['left_row','right_row'],as:'out'},
 ],results:{rows:{from:'out',fields:['left_row','right_row']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
const joinedCase = (name: string, text: string, expected: readonly unknown[] = joinedCrossRows, columns: readonly FixtureColumn[] = [joinedLeftColumn,joinedRightColumn], extra: Partial<PublicQuerySuccess> = {}): PublicQuerySuccess =>({name:'joined-row-'+name,format:'sql',text,expected,columns,sourceReadCount:0,sourceReadSessionCount:0,...extra});
const joinedCrossSource='SELECT l AS left_row,r AS right_row FROM '+joinedLeft+' l CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10 ORDER BY l.id';
const joinedNullableRight=joinedObject('right_row',{id:{type:'number',nullable:true},marker:{type:'number',nullable:true}});
const joinedNonNullRight=joinedObject('right_row',{id:{type:'number',nullable:false},marker:{type:'number',nullable:false}});
const joinedNullableLeft=joinedObject('left_row',{amount:{type:'number',nullable:true},id:{type:'number',nullable:true}});
const joinedAliasSource='SELECT COALESCE(l,NULL).amount AS original,r AS l,l.id AS id FROM (SELECT 1 AS id,20 AS amount UNION ALL SELECT 2,10 UNION ALL SELECT 2,10) l JOIN (SELECT 1 AS id,10 AS amount UNION ALL SELECT 2,30) r ON l.id=r.id MAX_OUTPUT_ROWS 10 ORDER BY COALESCE(l,NULL).amount';
const joinedAliasColumns=[optionalNumber('original'),joinedObject('l',{amount:{type:'number',nullable:false},id:{type:'number',nullable:false}}),optionalNumber('id')];
queryCompositionSuccesses.push(
 joinedCase('json-control',JSON.stringify(joinedRowControl),joinedCrossRows,[joinedLeftColumn,joinedRightColumn],{format:'json'}),
 joinedCase('cross-null-duplicates',joinedCrossSource),
 joinedCase('empty',joinedCrossSource.replace(joinedLeft, '(SELECT CAST(NULL AS FLOAT64) AS amount,1 AS id WHERE FALSE)'),[],[joinedLeftColumn,joinedRightColumn]),
 joinedCase('range-column-collision','SELECT l AS row FROM (SELECT 7 AS l,9 AS id) l CROSS JOIN (SELECT 2 AS id) r MAX_OUTPUT_ROWS 10',[{row:{l:7,id:9}}],[joinedObject('row',{l:{type:'number',nullable:false},id:{type:'number',nullable:false}})]),
 joinedCase('quoted-range','SELECT `ORDER` AS left_row,r AS right_row FROM '+joinedLeft+' `ORDER` CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10 ORDER BY `ORDER`.id'),
 joinedCase('left-null-extension','SELECT l AS left_row,r AS right_row FROM '+joinedLeft+' l LEFT JOIN '+joinedRight+' r ON l.id=r.id MAX_OUTPUT_ROWS 10 ORDER BY l.id',[
  {left_row:{amount:null,id:1},right_row:{id:null,marker:null}},
  {left_row:{amount:20,id:2},right_row:{id:2,marker:20}},
  {left_row:{amount:20,id:2},right_row:{id:2,marker:20}},
 ],[joinedLeftColumn,joinedNullableRight]),
 joinedCase('right-null-extension','SELECT l AS left_row,r AS right_row FROM '+joinedLeft+' l RIGHT JOIN '+joinedRight+' r ON l.id=r.id MAX_OUTPUT_ROWS 10 ORDER BY r.id',[
  {left_row:{amount:20,id:2},right_row:{id:2,marker:20}},
  {left_row:{amount:20,id:2},right_row:{id:2,marker:20}},
  {left_row:{amount:null,id:null},right_row:{id:4,marker:40}},
 ],[joinedNullableLeft,joinedNonNullRight]),
 joinedCase('full-using','WITH lefts AS (FROM (SELECT 1 AS id UNION ALL SELECT 2) |> ASSERT UNIQUE BY (id)), rights AS (FROM '+joinedRight+' |> ASSERT UNIQUE BY (id)) SELECT l AS left_row,r AS right_row FROM lefts l FULL JOIN rights r USING (id) MAX_OUTPUT_ROWS 10 ORDER BY id',[
  {left_row:{id:1},right_row:{id:null,marker:null}},
  {left_row:{id:2},right_row:{id:2,marker:20}},
  {left_row:{id:null},right_row:{id:4,marker:40}},
 ],[joinedObject('left_row',{id:{type:'number',nullable:true}}),joinedNullableRight],{format:'aql-text'}),
 joinedCase('pre-join-predicate','FROM '+joinedLeft+' l |> WHERE COALESCE(l,NULL).id > 1 |> LIMIT 1 |> CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10 |> SELECT l AS left_row,r AS right_row',[{left_row:{amount:20,id:2},right_row:{id:7}}],[joinedLeftColumn,joinedRightColumn],{format:'aql-text'}),
 joinedCase('order-alias-not-input-reuse',joinedAliasSource,[
  {original:20,l:{amount:10,id:1},id:1},
  {original:10,l:{amount:30,id:2},id:2},
  {original:10,l:{amount:30,id:2},id:2},
 ],joinedAliasColumns),
 joinedCase('shared-acquired-cte','WITH chosen AS (SELECT amount,id FROM records) SELECT l AS left_row,r AS right_row FROM chosen l JOIN chosen r ON l.id=r.id MAX_OUTPUT_ROWS 10 ORDER BY l.id',[
  {left_row:{amount:null,id:1},right_row:{amount:null,id:1}},
  {left_row:{amount:20,id:2},right_row:{amount:20,id:2}},
  {left_row:{amount:30,id:3},right_row:{amount:30,id:3}},
  {left_row:{amount:30,id:3},right_row:{amount:30,id:3}},
  {left_row:{amount:30,id:3},right_row:{amount:30,id:3}},
  {left_row:{amount:30,id:3},right_row:{amount:30,id:3}},
 ],[joinedLeftColumn,joinedObject('right_row',joinedLeftFields)],{sourceReadCount:undefined,sourceReadSessionCount:1}),
);

export const queryCompositionRefusals: FixtureRefusal[] = [
  {name: 'nested-cte-octal-range', format: 'sql',
    text: "WITH chosen AS (SELECT '\\400' AS label FROM records) SELECT label FROM chosen"},
  {name: 'literal-set-later-alias-hidden', format: 'sql',
    text: "WITH chosen AS (SELECT r'\\400' AS label FROM records) SELECT label FROM chosen UNION ALL SELECT label AS other FROM chosen ORDER BY other"},
  {name: 'set-order-operand-column', format: 'sql',
    text: 'SELECT id AS amount FROM records UNION ALL SELECT id AS other FROM records ORDER BY id + 1'},
  {name: 'set-order-right-alias', format: 'sql',
    text: 'SELECT id AS amount FROM records UNION ALL SELECT id AS other FROM records ORDER BY other + 1'},
  {name: 'set-order-qualified-input', format: 'sql',
    text: 'SELECT id FROM records UNION ALL SELECT id FROM records ORDER BY records.id + 1'},

  {name: 'nested-with-quoted-duplicate', format: 'sql',
    text: 'WITH chosen AS (WITH `Hidden` AS (SELECT id FROM records), hidden AS (SELECT id FROM records) SELECT id FROM hidden) SELECT id FROM chosen'},
  {name: 'nested-with-escaped-name', format: 'sql',
    text: 'WITH chosen AS (WITH hidden AS (SELECT id FROM records) SELECT id FROM hidden) SELECT id FROM chosen UNION ALL SELECT id FROM hidden'},
  {name: 'derived-with-escaped-name', format: 'sql',
    text: 'SELECT id FROM (WITH hidden AS (SELECT id FROM records) SELECT id FROM hidden) AS chosen UNION ALL SELECT id FROM hidden'},
  {name: 'nested-with-forward-reference', format: 'sql',
    text: 'WITH chosen AS (WITH hidden AS (SELECT id FROM later), later AS (SELECT id FROM records) SELECT id FROM hidden) SELECT id FROM chosen'},
  {name: 'nested-with-duplicate-name', format: 'sql',
    text: 'WITH chosen AS (WITH hidden AS (SELECT id FROM records), HIDDEN AS (SELECT id FROM records) SELECT id FROM hidden) SELECT id FROM chosen'},
  {name: 'derived-hidden-column', format: 'sql',
    text: 'SELECT chosen.amount FROM (FROM records |> SELECT id) AS chosen'},
  {name: 'derived-hidden-range', format: 'sql',
    text: 'SELECT old.id FROM (FROM records AS old |> SELECT id) AS chosen'},
  {name: 'derived-displaced-range', format: 'sql',
    text: 'SELECT id FROM (FROM records AS old |> AS fresh |> SELECT old.id) AS chosen'},
  {name: 'derived-inner-terminator', format: 'sql',
    text: 'SELECT id FROM (FROM records |> SELECT id;) AS chosen'},
  {name: 'parenthesized-hidden-range', format: 'sql',
    text: '(SELECT id FROM records) |> SELECT records.id'},
  {name: 'set-hidden-column', format: 'sql',
    text: 'SELECT id FROM records UNION ALL SELECT id FROM records |> SELECT amount'},
  {name: 'set-forward-cte', format: 'sql',
    text: 'WITH chosen AS (SELECT id FROM records UNION ALL SELECT id FROM later), later AS (SELECT id FROM records) SELECT id FROM chosen'},
  {name: 'parenthesized-inner-terminator', format: 'sql',
    text: '(SELECT id FROM records;)'},

];
queryCompositionRefusals.push(...[
 ['unregistered-qualifier','SELECT chosen.id FROM (SELECT 1 AS id)'],
 ['projected-old-range','SELECT r.x FROM (FROM (SELECT 1 AS x) base |> AS r |> SELECT x)'],
 ['explicit-alias-old-range','SELECT r.x FROM ('+optionalRangeHead+') chosen'],
 ['set-old-range','SELECT before.id FROM (SELECT 1 AS id UNION ALL SELECT 2)'],
 ['private-producer','SELECT aql_query_source_0.id FROM (SELECT 1 AS id)'],
 ['ambiguous-column','SELECT id FROM (SELECT 1 AS id) CROSS JOIN (SELECT 2 AS id) MAX_OUTPUT_ROWS 10'],
].map<FixtureRefusal>(([name,text])=>({name:'derived-optional-refusal-'+name,format:'sql',text,
 expectedCode:'ClientProgramInvalidInput'})));

queryCompositionRefusals.push(...[
 ['old-scalar-receiver','SELECT element AS value FROM (FROM UNNEST(@items) element) chosen'],
 ['scalar-star','SELECT chosen.* FROM (FROM UNNEST(@items) element) chosen'],
 ['unregistered-scalar-property','SELECT chosen.score AS value FROM (FROM UNNEST(@items) element) chosen'],
 ['duplicate-derived-alias','SELECT chosen.value FROM (FROM UNNEST(@items) element) chosen CROSS JOIN (SELECT 1 AS value) chosen MAX_OUTPUT_ROWS 10'],
].map<FixtureRefusal>(([name,text])=>({name:'derived-value-refusal-'+name,format:'sql',text,
 parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},expectedCode:'ClientProgramInvalidInput'})));

queryCompositionRefusals.push(...([
 ['displaced','aql-text','FROM ('+wholeRowHead+') chosen |> AS fresh |> SELECT chosen AS row'],
 ['removed','aql-text','FROM ('+wholeRowHead+') chosen |> SELECT element |> WHERE element > 0 |> SELECT chosen AS row'],
 ['missing-member','sql','SELECT (chosen).missing AS value FROM ('+wholeRowHead+') chosen'],
 ['distinct-hidden','aql-text','FROM ('+wholeRowHead+') chosen |> SELECT DISTINCT element |> ORDER BY IF(TRUE,chosen,NULL).position'],
] as const).map<FixtureRefusal>(([name,format,text])=>({name:'whole-row-refusal-'+name,format,text,parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},expectedCode:'ClientProgramInvalidInput'})));

queryCompositionRefusals.push(...[
 ['drop-removes-range',shadowHead+' |> DROP element |> SELECT element AS row'],
 ['row-is-not-number',shadowHead+' |> SELECT element + 1 AS value'],
].map<FixtureRefusal>(([name,text])=>({name:'range-shadow-refusal-'+name,format:'aql-text',text,parameterDeclarations:derivedScalarDeclarations,parameters:{items:derivedScalarItems},expectedCode:'ClientProgramInvalidInput'})));

queryCompositionRefusals.push(...[
 ['missing-row-member','SELECT (l).missing AS value FROM '+joinedLeft+' l CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10'],
 ['row-is-not-number','SELECT l+1 AS value FROM '+joinedLeft+' l CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10'],
 ['displaced-range','FROM '+joinedLeft+' l |> CROSS JOIN (SELECT 7 AS id) r MAX_OUTPUT_ROWS 10 |> AS current |> SELECT l AS row'],
 ['duplicate-range','SELECT l AS row FROM '+joinedLeft+' l CROSS JOIN (SELECT 7 AS id) l MAX_OUTPUT_ROWS 10'],
].map<FixtureRefusal>(([name,text])=>({name:'joined-row-refusal-'+name,format:name==='displaced-range'?'aql-text':'sql',text,expectedCode:'ClientProgramInvalidInput'})));

export const querySuccesses: PublicQuerySuccess[] = [
  {name: 'sql', format: 'sql',
    text: 'SELECT id FROM records WHERE amount >= @minimum ORDER BY id',
    parameterDeclarations: declarations, parameters: {minimum: 20},
    expected: [{id: 2}, {id: 3}, {id: 3}]},
  {name: 'pipe', format: 'aql-text',
    text: 'FROM records |> WHERE amount >= @minimum |> SELECT id |> ORDER BY id',
    parameterDeclarations: declarations, parameters: {minimum: 20},
    expected: [{id: 2}, {id: 3}, {id: 3}]},
  {name: 'nullable-parameter', format: 'sql',
    text: 'SELECT id FROM records WHERE @minimum IS NULL OR amount >= @minimum ORDER BY id',
    parameterDeclarations: {minimum: {type: 'number', nullable: true}},
    parameters: {minimum: null}, expected: [{id: 1}, {id: 2}, {id: 3}, {id: 3}]},
  {name: 'null', format: 'sql',
    text: 'SELECT id FROM records WHERE amount IS NULL ORDER BY id',
    expected: [{id: 1}]},
  {name: 'empty', format: 'sql',
    text: 'SELECT id FROM records WHERE amount > 100 ORDER BY id', expected: []},
];
// Hand-authored source-free expectations. No compiler or output snapshot
// generates these rows, contracts or order. Installed source aliases remain
// available in the Host, but none of these Programs acquires them.
const numberColumn = (name: string): FixtureColumn => ({name, contract: {type: 'number', nullable: false}});
export const dateLiteralOriginal: PublicQuerySuccess = {name: 'date-literal', format: 'sql',
  text: "SELECT DATE '2026-01-02' AS x", expected: [{x: '2026-01-02'}],
  columns: [{name: 'x', contract: {type: 'date', nullable: false}}], sourceReadCount: 0};
export const timestampLiteralOriginal: PublicQuerySuccess = {name: 'timestamp-literal', format: 'sql',
  text: "SELECT TIMESTAMP '2026-01-02 03:04:05+00' AS x", expected: [{x: '2026-01-02T03:04:05.000Z'}],
  columns: [{name: 'x', contract: {type: 'timestamp', nullable: false}}], sourceReadCount: 0};
export const generateArrayOriginalCases: PublicQuerySuccess[] = [
  {name: 'generate-array-signed64', format: 'sql', text: 'SELECT GENERATE_ARRAY(1, 3) AS x',
    results: {main: {rows: [{x: ['1', '2', '3']}], columns: [{name: 'x',
      contract: {type: 'array', nullable: false, max_items: 3, items: {type: 'int64', nullable: false}}}]}},
    sourceReadCount: 0},
  {name: 'generate-array-unnest', format: 'sql', text: 'FROM UNNEST(GENERATE_ARRAY(1, 3)) AS x',
    results: {main: {rows: [{x: '1'}, {x: '2'}, {x: '3'}], unordered: true,
      columns: [{name: 'x', contract: {type: 'int64', nullable: false}}]}}, sourceReadCount: 0},
];
export const timestampDiffOriginal: PublicQuerySuccess = {name: 'timestamp-diff', format: 'sql',
  text: "WITH t AS (SELECT TIMESTAMP '2026-01-02 03:04:05+00' AS a, "
    + "TIMESTAMP '2026-01-02 00:00:00+00' AS b) "
    + "SELECT TIMESTAMP_DIFF(a, b, HOUR) AS hours, TIMESTAMP_DIFF(b, a, HOUR) AS reverse_hours FROM t",
  expected: [{hours: '3', reverse_hours: '-3'}],
  columns: ['hours', 'reverse_hours'].map(name => ({name,
    contract: {type: 'int64', nullable: false}})), sourceReadCount: 0};
export const timestampTruncOriginal: PublicQuerySuccess = {name: 'timestamp-trunc', format: 'sql',
  text: "WITH t AS (SELECT TIMESTAMP '1969-12-31 23:59:59.999999+00' AS ts) "
    + "SELECT TIMESTAMP_TRUNC(ts, DAY) AS day_start, TIMESTAMP_TRUNC(ts, MICROSECOND) AS at_micros FROM t",
  expected: [{day_start: '1969-12-31T00:00:00.000Z', at_micros: '1969-12-31T23:59:59.999999Z'}],
  columns: ['day_start', 'at_micros'].map(name => ({name,
    contract: {type: 'timestamp', nullable: false}})), sourceReadCount: 0};
export const extractTimestampOriginal: PublicQuerySuccess = {name: 'extract-timestamp-year', format: 'sql',
  text: "SELECT EXTRACT(YEAR FROM CAST('2026-01-02T03:04:05.000Z' AS TIMESTAMP)) AS year_part",
  expected: [{year_part: '2026'}],
  columns: [{name: 'year_part', contract: {type: 'int64', nullable: false}}],
  sourceReadCount: 0};
export const makeDateOriginal: PublicQuerySuccess = {name: 'date-constructor', format: 'sql',
  text: 'SELECT DATE(2026, 1, 2) AS constructed, DATE(2000, 2, 29) AS leap_day',
  expected: [{constructed: '2026-01-02', leap_day: '2000-02-29'}],
  columns: ['constructed', 'leap_day'].map(name => ({name,
    contract: {type: 'date', nullable: false}})), sourceReadCount: 0};
export const groupingRollupOriginal: PublicQuerySuccess = {name: 'grouping-rollup-original', format: 'sql',
  text: "WITH t AS (SELECT 'a' AS k, CAST(NULL AS STRING) AS s, 10 AS v "
    + "UNION ALL SELECT 'a' AS k, 'x' AS s, 20 AS v UNION ALL SELECT 'b' AS k, 'x' AS s, 30 AS v) "
    + 'SELECT k, s, SUM(v) AS total, COUNT(*) AS n FROM t GROUP BY ROLLUP(k, s)',
  results: {main: {unordered: true, rows: [
    {k: 'a', s: null, total: 10, n: 1},
    {k: 'a', s: 'x', total: 20, n: 1},
    {k: 'b', s: 'x', total: 30, n: 1},
    {k: 'a', s: null, total: 30, n: 2},
    {k: 'b', s: null, total: 30, n: 1},
    {k: null, s: null, total: 60, n: 3},
  ], columns: [
    {name: 'k', contract: {type: 'string', nullable: true, max_utf8_bytes: 1}},
    {name: 's', contract: {type: 'string', nullable: true}},
    {name: 'total', contract: {type: 'number', nullable: true}},
    {name: 'n', contract: {type: 'number', nullable: false}},
  ]}}, sourceReadCount: 0};
const dateCalendarOriginal: PublicQuerySuccess = {name: 'date-calendar-boundaries', format: 'sql',
  text: "WITH t AS (SELECT DATE '2000-02-29' AS a, DATE '2000-03-01' AS b) "
    + 'SELECT DATE_ADD(a, INTERVAL 1 DAY) AS next_day, DATE_DIFF(a, b, DAY) AS days, '
    + 'DATE_TRUNC(a, MONTH) AS first_day FROM t',
  expected: [{next_day: '2000-03-01', days: '-1', first_day: '2000-02-01'}],
  columns: [
    {name: 'next_day', contract: {type: 'date', nullable: false}},
    {name: 'days', contract: {type: 'int64', nullable: false}},
    {name: 'first_day', contract: {type: 'date', nullable: false}},
  ], sourceReadCount: 0};
const currentDateOriginal: PublicQuerySuccess = {name: 'current-date-query-time', format: 'sql',
  text: 'WITH query_clock AS (SELECT CURRENT_TIMESTAMP() AS ts) '
    + 'SELECT CURRENT_DATE = CURRENT_DATE() AS same_day, '
    + 'CURRENT_DATE() = DATE(EXTRACT(YEAR FROM ts), EXTRACT(MONTH FROM ts), EXTRACT(DAY FROM ts)) '
    + 'AS same_original_utc_day FROM query_clock',
  expected: [{same_day: true, same_original_utc_day: true}],
  columns: ['same_day', 'same_original_utc_day'].map(name => ({name,
    contract: {type: 'boolean', nullable: false}})), sourceReadCount: 0};
const arrayConcatOriginal: PublicQuerySuccess = {name: 'array-concat', format: 'sql',
  text: 'SELECT ARRAY_CONCAT([1], [2]) AS joined, ARRAY_CONCAT([], [3, 3], [1]) AS duplicates, '
    + 'ARRAY_CONCAT(NULL, [2]) AS absent',
  expected: [{joined: [1, 2], duplicates: [3, 3, 1], absent: null}],
  columns: ([['joined', false, 2], ['duplicates', false, 3], ['absent', true, 1]] as const)
    .map(([name, nullable, max_items]) => ({name, contract: {type: 'array', nullable, max_items,
      items: {type: 'number', nullable: false}}})), sourceReadCount: 0};
const arrayToStringOriginal: PublicQuerySuccess = {name: 'array-to-string', format: 'sql',
  text: "SELECT ARRAY_TO_STRING(['a'], ',') AS joined, "
    + "ARRAY_TO_STRING([NULL, '', NULL, 'x'], '|') AS skipped, "
    + "ARRAY_TO_STRING([NULL, '', NULL, 'x'], '|', 'n') AS replaced",
  expected: [{joined: 'a', skipped: '|x', replaced: 'n||n|x'}],
  columns: ['joined', 'skipped', 'replaced'].map(name => ({name,
    contract: {type: 'string', nullable: false}})), sourceReadCount: 0};
export const farmFingerprintOriginal: PublicQuerySuccess = {name: 'farm-fingerprint-original', format: 'sql',
  text: "SELECT FARM_FINGERPRINT('a') AS result",
  expected: [{result: '-5528939962900187677'}], columns: [{name: 'result',
    contract: {type: 'int64', nullable: false}}], sourceReadCount: 0};
export const sha256Original: PublicQuerySuccess = {name: 'sha256-original', format: 'sql',
  text: "SELECT SHA256('a') AS x, SHA256(NULL) AS missing, SHA256(SHA256('a')) AS twice",
  expected: [{x: 'ypeBEsobvcr6wjGzmiPcTaeG7/gUfE5yuYB3ha/uSLs=', missing: null,
    twice: 'v106/7c+/S7Gw2rTES3ZM+/tY8Thy//PqI4nWcFE8tg='}],
  columns: ['x', 'missing', 'twice'].map(name => ({name,
    contract: {type: 'bytes', nullable: name === 'missing'}})), sourceReadCount: 0};
export const regexpContainsOriginal: PublicQuerySuccess = {name: 'regexp-contains-original', format: 'sql',
  text: "SELECT REGEXP_CONTAINS('abc', 'a') AS result",
  expected: [{result: true}], columns: [{name: 'result',
    contract: {type: 'boolean', nullable: false}}], sourceReadCount: 0};
const regexpContainsBoundaries: PublicQuerySuccess = {name: 'regexp-contains-boundaries', format: 'sql',
  text: "SELECT REGEXP_CONTAINS('a🙂b', '[🙂-🙃]') AS unicode_match, "
    + "REGEXP_CONTAINS('abc', '^b$') AS anchored_miss, REGEXP_CONTAINS(NULL, 'a') AS absent",
  expected: [{unicode_match: true, anchored_miss: false, absent: null}],
  columns: [...['unicode_match', 'anchored_miss'].map(name => ({
    name, contract: {type: 'boolean', nullable: false},
  })), {name: 'absent', contract: {type: 'boolean', nullable: true}}], sourceReadCount: 0};
export const regexpExtractOriginal: PublicQuerySuccess = {name: 'regexp-extract-original', format: 'sql',
  text: "SELECT REGEXP_EXTRACT('abc', 'b.') AS whole, "
    + "REGEXP_EXTRACT('a🙂b', 'a(.)b') AS captured, "
    + "REGEXP_EXTRACT('b', '(a)?b') AS unmatched, "
    + "REGEXP_EXTRACT('b', '(a?)b') AS empty_capture, "
    + "REGEXP_EXTRACT('abc', '^b$') AS no_match, "
    + "REGEXP_EXTRACT(NULL, 'a') AS absent",
  expected: [{whole: 'bc', captured: '🙂', unmatched: null,
    empty_capture: '', no_match: null, absent: null}],
  columns: ['whole', 'captured', 'unmatched', 'empty_capture', 'no_match', 'absent']
    .map(name => ({name, contract: {type: 'string', nullable: true}})), sourceReadCount: 0};
const regexpExtractBound: PublicQuerySuccess = {name: 'regexp-extract-bound', format: 'sql',
  text: "SELECT REGEXP_EXTRACT('abc', @pattern) AS result",
  parameterDeclarations: {pattern: {type: 'string'}}, parameters: {pattern: 'a(b)c'},
  expected: [{result: 'b'}], columns: [{name: 'result',
    contract: {type: 'string', nullable: true}}], sourceReadCount: 0};
export const regexpReplaceOriginal: PublicQuerySuccess = {name: 'regexp-replace-original', format: 'sql',
  text: String.raw`SELECT REGEXP_REPLACE('banana', 'ana', 'X') AS overlap,
    REGEXP_REPLACE('abc', 'b(.)', r'[\0|\1]$') AS capture,
    REGEXP_REPLACE('a🙂a', 'a?', '$1') AS adjacent,
    REGEXP_REPLACE('a', '(a)', r'\12\\') AS one_digit,
    REGEXP_REPLACE(NULL, 'a', 'X') AS absent`,
  expected: [{overlap: 'bXna', capture: 'a[bc|c]$', adjacent: '$1🙂$1',
    one_digit: 'a2\\', absent: null}],
  columns: [...['overlap', 'capture', 'adjacent', 'one_digit'].map(name => ({
    name, contract: {type: 'string', nullable: false},
  })), {name: 'absent', contract: {type: 'string', nullable: true}}], sourceReadCount: 0};
const regexpReplaceBound: PublicQuerySuccess = {name: 'regexp-replace-bound', format: 'sql',
  text: "SELECT REGEXP_REPLACE('abc', @pattern, @replacement) AS result",
  parameterDeclarations: {pattern: {type: 'string'}, replacement: {type: 'string'}},
  parameters: {pattern: 'a(b)c', replacement: 'e\u0301\r\n\\1$'},
  expected: [{result: 'e\u0301\r\nb$'}], columns: [{name: 'result',
    contract: {type: 'string', nullable: false}}], sourceReadCount: 0};
const tryTimestampPatterned: PublicQuerySuccess = {name: 'try-timestamp-patterned', format: 'sql',
  text: "SELECT TRY_TIMESTAMP('2000-02-29', 'yyyy-MM-dd') AS valid, "
    + "TRY_TIMESTAMP('1900-02-29', 'yyyy-MM-dd') AS invalid, "
    + "TRY_TIMESTAMP(NULL, 'yyyy-MM-dd') AS absent",
  expected: [{valid: '2000-02-29T00:00:00.000Z', invalid: null, absent: null}],
  columns: ['valid', 'invalid', 'absent'].map(name => ({name,
    contract: {type: 'timestamp', nullable: true}})), sourceReadCount: 0};
const tryTimestampPatternedBound: PublicQuerySuccess = {name: 'try-timestamp-patterned-bound', format: 'sql',
  text: "SELECT TRY_TIMESTAMP('29/02/2000', @pattern) AS result",
  parameterDeclarations: {pattern: {type: 'string'}}, parameters: {pattern: 'dd/MM/yyyy'},
  expected: [{result: '2000-02-29T00:00:00.000Z'}], columns: [{name: 'result',
    contract: {type: 'timestamp', nullable: true}}], sourceReadCount: 0};
export const jsonValueOriginals: PublicQuerySuccess[] = [
  {name: 'json-value-original', format: 'sql',
    text: "SELECT JSON_VALUE('{}', '$.n') AS result",
    expected: [{result: null}], columns: [{name: 'result',
      contract: {type: 'string', nullable: true}}], sourceReadCount: 0},
  {name: 'json-value-prefix', format: 'sql',
    text: `SELECT JSON_VALUE('{"n":9007199254740993,"tail":', '$.n') AS result`,
    expected: [{result: '9007199254740993'}], columns: [{name: 'result',
      contract: {type: 'string', nullable: true}}], sourceReadCount: 0},
];
export const toJsonStringOriginal: PublicQuerySuccess = {name: 'to-json-string-original', format: 'sql',
  text: 'SELECT TO_JSON_STRING(1) AS result',
  expected: [{result: '1'}], columns: [{name: 'result',
    contract: {type: 'string', nullable: false}}], sourceReadCount: 0};
const formatStringsOriginal: PublicQuerySuccess = {name: 'format-strings-original', format: 'sql',
  text: "SELECT FORMAT('%s', 'a') AS result",
  expected: [{result: 'a'}], columns: [{name: 'result',
    contract: {type: 'string', nullable: false}}], sourceReadCount: 0};
const logicalAggregateColumns = ['all_true', 'any_true'].map(name => ({name,
  contract: {type: 'boolean', nullable: true}}));
const logicalAggregateSuccesses: PublicQuerySuccess[] = [
  {name: 'logical-aggregate-original', format: 'sql',
    text: 'SELECT LOGICAL_AND(TRUE) AS all_true, LOGICAL_OR(FALSE) AS any_true',
    expected: [{all_true: true, any_true: false}], columns: logicalAggregateColumns, sourceReadCount: 0},
  {name: 'logical-aggregate-empty', format: 'sql',
    text: 'SELECT LOGICAL_AND(TRUE) AS all_true, LOGICAL_OR(FALSE) AS any_true WHERE FALSE',
    expected: [{all_true: null, any_true: null}], columns: logicalAggregateColumns, sourceReadCount: 0},
  {name: 'logical-aggregate-grouped', format: 'sql',
    text: 'WITH f AS (SELECT 1 AS k, TRUE AS flag UNION ALL SELECT 1 AS k, FALSE AS flag '
      + 'UNION ALL SELECT 2 AS k, CAST(NULL AS BOOLEAN) AS flag) '
      + 'SELECT k, LOGICAL_AND(flag) AS all_true, LOGICAL_OR(flag WHERE k > 0) AS any_true '
      + 'FROM f GROUP BY k ORDER BY k',
    expected: [{k: 1, all_true: false, any_true: true}, {k: 2, all_true: null, any_true: null}],
    columns: [numberColumn('k'), ...logicalAggregateColumns], sourceReadCount: 0},
];
const anyValueSuccesses: PublicQuerySuccess[] = [
  {name: 'any-value-original', format: 'sql',
    text: 'SELECT ANY_VALUE(1) AS result',
    expected: [{result: 1}], columns: [{name: 'result', contract: {type: 'number', nullable: true}}], sourceReadCount: 0},
  {name: 'any-value-grouped', format: 'sql',
    text: 'WITH f AS (SELECT 1 AS k, CAST(NULL AS INT64) AS v UNION ALL '
      + 'SELECT 1 AS k, CAST(7 AS INT64) AS v UNION ALL SELECT 2 AS k, CAST(11 AS INT64) AS v) '
      + 'SELECT k, ANY_VALUE(v WHERE k = 1) AS result FROM f GROUP BY k ORDER BY k',
    expected: [{k: 1, result: '7'}, {k: 2, result: null}],
    columns: [numberColumn('k'), {name: 'result', contract: {type: 'int64', nullable: true}}],
    sourceReadCount: 0},
];
const navigationDefaultOriginal: PublicQuerySuccess = {name: 'navigation-default-original', format: 'sql',
  text: "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, "
    + "20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) "
    + 'SELECT LAG(v, 1, 0) OVER (ORDER BY n) AS x FROM t',
  results: {main: {rows: [{x: 0}, {x: 10}, {x: 20}], unordered: true,
    columns: [{name: 'x', contract: {type: 'number', nullable: true}}]}},
  sourceReadCount: 0};
const numberingInputs = "WITH t AS (SELECT 1 AS n, 'a' AS s, 10 AS v UNION ALL SELECT 2 AS n, 'b' AS s, "
  + "20 AS v UNION ALL SELECT 3 AS n, 'a' AS s, 30 AS v) ";
const numberingSuccesses: PublicQuerySuccess[] = [
  {name: 'ntile-original', format: 'sql',
    text: numberingInputs + 'SELECT NTILE(2) OVER (ORDER BY n) AS result FROM t',
    results: {main: {rows: [{result: '1'}, {result: '1'}, {result: '2'}], unordered: true,
      columns: [{name: 'result', contract: {type: 'int64', nullable: false}}]}},
    sourceReadCount: 0},
  {name: 'percent-rank-original', format: 'sql',
    text: numberingInputs + 'SELECT PERCENT_RANK() OVER (ORDER BY n) AS result FROM t',
    results: {main: {rows: [{result: 0}, {result: 0.5}, {result: 1}], unordered: true,
      columns: [numberColumn('result')]}},
    sourceReadCount: 0},
];
const navigationFrameSuccesses = [
  {name: 'first-value-default-original', op: 'FIRST_VALUE', values: [10, 10, 10]},
  {name: 'last-value-default-original', op: 'LAST_VALUE', values: [10, 20, 30]},
].map<PublicQuerySuccess>(({name, op, values}) => ({name, format: 'sql',
  text: numberingInputs + `SELECT ${op}(v) OVER (ORDER BY n) AS result FROM t`,
  results: {main: {rows: values.map(result => ({result})), unordered: true,
    columns: [{name: 'result', contract: {type: 'number', nullable: true}}]}},
  sourceReadCount: 0}));
const aggregateDefaultWindows = [
  ['ordered', 'ORDER BY n'], ['partition', 'PARTITION BY s'], ['whole', ''],
];
const aggregateDefaultFrameSuccesses = [
  {name: 'sum', call: 'SUM(v)', nullable: true,
    rows: [[10, 30, 60], [40, 20, 40], [60, 60, 60]]},
  {name: 'count', call: 'COUNT(*)', nullable: false,
    rows: [[1, 2, 3], [2, 1, 2], [3, 3, 3]]},
  {name: 'avg', call: 'AVG(v)', nullable: true,
    rows: [[10, 15, 20], [20, 20, 20], [20, 20, 20]]},
  {name: 'min', call: 'MIN(v)', nullable: true,
    rows: [[10, 10, 10], [10, 20, 10], [10, 10, 10]]},
].flatMap(({name, call, nullable, rows}) =>
  aggregateDefaultWindows.map<PublicQuerySuccess>(([mode, window], index) => ({
    name: `default-frame-${name}-${mode}-original`, format: 'sql',
    text: numberingInputs + `SELECT ${call} OVER (${window}) AS x FROM t`,
    results: {main: {rows: rows[index].map(x => ({x})), unordered: true,
      columns: [{name: 'x', contract: {type: 'number', nullable}}]}},
    sourceReadCount: 0,
  })));
const octalQuotes = [['single', "'"], ['double', '"'],
  ['triple-single', "'''"], ['triple-double', '"""']];
export const sourceFreeSuccesses: PublicQuerySuccess[] = [
  ...octalQuotes.flatMap<PublicQuerySuccess>(([name, quote]) => [
    {name: `octal-boundary-${name}`, format: 'sql',
      text: `SELECT ${quote}\\000${quote} AS low, ${quote}\\377${quote} AS high`,
      expected: [{low: '\u0000', high: '\u00ff'}],
      columns: ([['low', 1], ['high', 2]] as const).map(([name, bytes]) => ({name,
        contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
      sourceReadCount: 0},
    {name: `raw-octal-${name}`, format: 'sql',
      text: `SELECT r${quote}\\400${quote} AS four, R${quote}\\777${quote} AS seven`,
      expected: [{four: '\\400', seven: '\\777'}],
      columns: ['four', 'seven'].map(name => ({name,
        contract: {type: 'string', nullable: false, max_utf8_bytes: 4}})),
      sourceReadCount: 0},
  ]),
  {name: 'raw-string-chunks', format: 'sql',
    text: `SELECT r'\\n' AS slash_n, R"\\u0041" AS unicode_text, r'a\\'b' AS quoted`,
    expected: [{slash_n: '\\n', unicode_text: '\\u0041', quoted: "a\\'b"}],
    columns: ([['slash_n', 2], ['unicode_text', 6], ['quoted', 4]] as const).map(([name, bytes]) => ({name,
      contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
    sourceReadCount: 0},
  {name: 'triple-string-newlines', format: 'aql-text',
    text: `SELECT '''a\r\nb''' AS physical, """\\r""" AS escaped, '''e\u0301''' AS decomposed`,
    expected: [{physical: 'a\nb', escaped: '\r', decomposed: 'e\u0301'}],
    columns: ([['physical', 3], ['escaped', 1], ['decomposed', 3]] as const).map(([name, bytes]) => ({name,
      contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
    sourceReadCount: 0},
  {name: 'mixed-separated-string-chunks', format: 'sql',
    text: `SELECT r'\\n' /* only this chunk is raw */ '\\n' "é" '''e\u0301''' AS joined, '' "" '''''' AS empty`,
    expected: [{joined: '\\n\née\u0301', empty: ''}],
    columns: ([['joined', 8], ['empty', 0]] as const).map(([name, bytes]) => ({name,
      contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
    sourceReadCount: 0},
  {name: 'double-quoted-exact-values', format: 'sql',
    text: 'SELECT "\\r" AS cr, "\\n" AS lf, "\\r\\n" AS crlf, "é" AS composed, "e\\u0301" AS decomposed, "\\\\n" AS slash_n',
    expected: [{cr: '\r', lf: '\n', crlf: '\r\n', composed: 'é', decomposed: 'e\u0301', slash_n: '\\n'}],
    columns: ([['cr', 1], ['lf', 1], ['crlf', 2], ['composed', 2],
      ['decomposed', 3], ['slash_n', 2]] as const).map(([name, bytes]) => ({name,
        contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
    sourceReadCount: 0},
  {name: 'quoted-scalar-escapes', format: 'sql',
    text: `SELECT '\\101\\x42\\X43\\u65e5\\U0001F600' AS single_value, "\\101\\x42\\X43\\u65e5\\U0001F600" AS double_value`,
    expected: [{single_value: 'ABC日😀', double_value: 'ABC日😀'}],
    columns: ['single_value', 'double_value'].map(name => ({name,
      contract: {type: 'string', nullable: false, max_utf8_bytes: 10}})),
    sourceReadCount: 0},
  {name: 'exact-string-values', format: 'sql',
    // SQL escapes and direct decomposed text are decoded once. Expected values
    // below are authored independently, including a literal backslash plus n.
    text: "SELECT '\\r' AS cr, '\\n' AS lf, '\\r\\n' AS crlf, 'é' AS composed, 'e\u0301' AS decomposed, '\\\\n' AS slash_n",
    expected: [{cr: '\r', lf: '\n', crlf: '\r\n', composed: 'é', decomposed: 'e\u0301', slash_n: '\\n'}],
    columns: ([['cr', 1], ['lf', 1], ['crlf', 2], ['composed', 2],
      ['decomposed', 3], ['slash_n', 2]] as const).map(([name, bytes]) => ({name,
        contract: {type: 'string', nullable: false, max_utf8_bytes: bytes}})),
    sourceReadCount: 0},
  {name: 'literal-values', format: 'sql',
    text: "SELECT 1 AS id, 'hello' AS label",
    expected: [{id: 1, label: 'hello'}], sourceReadCount: 0,
    columns: [numberColumn('id'), {name: 'label', contract: {type: 'string', nullable: false,
      // The authored ASCII literal has five UTF-8 bytes; its extent is exact.
      max_utf8_bytes: 5}}]},
  {name: 'machine-values-migration', format: 'sql',
    text: 'SELECT 1 AS id UNION ALL SELECT 2 AS id ORDER BY id',
    expected: [{id: 1}, {id: 2}], columns: [numberColumn('id')], sourceReadCount: 0},
  {name: 'source-free-duplicates', format: 'sql',
    text: 'SELECT 2 AS id UNION ALL SELECT 1 AS id UNION ALL SELECT 2 AS id ORDER BY id',
    expected: [{id: 1}, {id: 2}, {id: 2}], columns: [numberColumn('id')], sourceReadCount: 0},
  {name: 'source-free-null', format: 'sql',
    text: 'SELECT CAST(NULL AS STRING) AS label', expected: [{label: null}],
    columns: [{name: 'label', contract: {type: 'string', nullable: true}}], sourceReadCount: 0},
  {name: 'source-free-empty', format: 'sql',
    text: 'SELECT 1 AS id WHERE FALSE', expected: [], columns: [numberColumn('id')], sourceReadCount: 0},
  {name: 'source-free-parameter', format: 'sql', text: 'SELECT @minimum AS amount',
    parameterDeclarations: declarations, parameters: {minimum: 20},
    expected: [{amount: 20}], columns: [numberColumn('amount')], sourceReadCount: 0},
  {name: 'source-free-pipe', format: 'aql-text',
    text: 'SELECT 2 AS x |> WHERE x > 0 |> SET x = x + 1 |> SELECT x',
    expected: [{x: 3}], columns: [numberColumn('x')], sourceReadCount: 0},
  {name: 'source-free-count', format: 'sql', text: 'SELECT COUNT(*) AS n',
    expected: [{n: 1}], columns: [numberColumn('n')], sourceReadCount: 0},
  {name: 'source-free-cte', format: 'sql',
    text: 'WITH seed AS (SELECT 2 AS x |> WHERE x > 0 |> SELECT x) SELECT x FROM seed ORDER BY x',
    expected: [{x: 2}], columns: [numberColumn('x')], sourceReadCount: 0},
  dateLiteralOriginal,
  timestampLiteralOriginal,
  ...generateArrayOriginalCases,
  timestampDiffOriginal,
  timestampTruncOriginal,
  extractTimestampOriginal,
  makeDateOriginal,
  dateCalendarOriginal,
  groupingRollupOriginal,
  currentDateOriginal,
  arrayConcatOriginal,
  arrayToStringOriginal,
  formatStringsOriginal,
  farmFingerprintOriginal,
  sha256Original,
  toJsonStringOriginal,
  ...jsonValueOriginals,
  regexpContainsOriginal,
  regexpContainsBoundaries,
  regexpExtractOriginal,
  regexpExtractBound,
  regexpReplaceOriginal,
  regexpReplaceBound,
  tryTimestampPatterned,
  tryTimestampPatternedBound,
  ...logicalAggregateSuccesses,
  ...anyValueSuccesses,
  navigationDefaultOriginal,
  ...numberingSuccesses,
  ...navigationFrameSuccesses,
  ...aggregateDefaultFrameSuccesses,
];
export const sourceFreeRefusals: FixtureRefusal[] = [
  {name: 'try-timestamp-patterned-invalid', format: 'sql',
    text: "SELECT TRY_TIMESTAMP(NULL, 'yyyy') AS result",
    expectedCode: 'ClientProgramTimestampPatternInvalid'},
  {name: 'regexp-replace-invalid-escape', format: 'sql',
    text: String.raw`SELECT REGEXP_REPLACE(NULL, 'a', r'\x') AS result`,
    expectedCode: 'ClientProgramInvalidInput'},
  {name: 'regexp-replace-missing-capture', format: 'sql',
    text: String.raw`SELECT REGEXP_REPLACE(NULL, '(a)', r'\2') AS result`,
    expectedCode: 'ClientProgramInvalidInput'},
  {name: 'regexp-extract-multiple-captures', format: 'sql',
    text: "SELECT REGEXP_EXTRACT(NULL, '(a)(b)') AS result",
    expectedCode: 'ClientProgramInvalidInput'},
  ...octalQuotes.flatMap<PublicQuerySuccess>(([name, quote]) => ['400', '777'].map<FixtureRefusal>(digits => ({
    name: `octal-range-${name}-${digits}`, format: 'sql',
    // A valid published source is present. Lexical refusal must still occur
    // before Run admission or physical acquisition of that source.
    text: `SELECT ${quote}\\${digits}${quote} AS s FROM records`,
  }))),
  ...['SELECT "\\uD800" AS s', 'SELECT "\\U00110000" AS s',
    'SELECT "\\x4" AS s', 'SELECT "\\12" AS s',
    'SELECT "memory"."main"."table"', 'SELECT r"odd\\" AS s',
    'SELECT """unfinished"" AS s', 'SELECT b"bytes" AS s',
    'SELECT "a""b" AS s', 'SELECT "a" b"b" AS s',
    'SELECT rb"bytes" AS s', 'SELECT """bad\\\nline""" AS s'].map<FixtureRefusal>((text, index) => ({
    name: `quoted-input-refusal-${index}`, format: 'sql', text})),
  // The selected source-free profile cannot expand star without a relation.
  // The existing check owner reports an implementation limit, not bad input.
  {name: 'source-free-star', format: 'sql', text: 'SELECT *',
    expectedCode: 'ClientProgramImplementationLimit'},
  {name: 'source-free-private-column', format: 'sql', text: 'SELECT aql_source_free_unit AS x'},
  {name: 'source-free-private-range', format: 'sql', text: 'SELECT aql_source_free.aql_source_free_unit AS x'},
  {name: 'source-free-sibling', format: 'sql', text: 'SELECT 1 AS x, x AS y'},
  {name: 'source-free-before-select', format: 'sql', text: 'SELECT 1 AS x WHERE x > 0'},
  {name: 'source-free-undeclared', format: 'sql', text: 'SELECT @p AS x'},
  {name: 'source-free-missing-value', format: 'sql', text: 'SELECT @minimum AS x', parameterDeclarations: declarations},
];
export const queryRefusals: FixtureRefusal[] = [
  ...(['aql-text', 'sql'] as const).flatMap<FixtureRefusal>(format => [
    {name: `retired-envelope-${format}`, format,
      text: "-- prefix\nAQL '0.1'; PROGRAM 'old' { STAGE s { STEP {}; } }"},
    {name: `retired-program-${format}`, format, text: "PROGRAM 'old' {}"},
    {name: `retired-stage-${format}`, format, text: 'STAGE s { STEP {}; }'},
    {name: `retired-step-${format}`, format, text: 'STEP {};'},
    {name: `retired-op-${format}`, format, text: 'OP values {};'},
  ]),
  {name: 'syntax', text: 'SELECT id FROM', format: 'sql'},
  {name: 'undeclared', text: 'SELECT id FROM records WHERE id = @p',
    format: 'sql'},
  {name: 'missing-value', text: querySuccesses[0].text, format: 'sql',
    parameterDeclarations: declarations},
  {name: 'wrong-type', text: querySuccesses[0].text, format: 'sql',
    parameterDeclarations: declarations, parameters: {minimum: 'secret-value'}},
  {name: 'missing-alias', text: 'SELECT id FROM unregistered', format: 'sql'},
  {name: 'wrong-language', text: 'FROM records |> SELECT id', format: 'sql'},
];
// This Host installs no ModelTask. Valid INFER syntax cannot grant a missing
// installation; scope/name failures are separate pre-admission refusals.
export const inferRefusals: FixtureRefusal[] = [
  {name: 'infer-missing-model-task', format: 'aql-text',
    text: 'FROM records |> INFER `model-task:risk.v1` ITEM KEY (id) '
      + 'INPUT (n = amount) KEEP (id) AS assessment'},
  {name: 'infer-omitted-keep-missing-model-task', format: 'aql-text',
    text: 'FROM records |> INFER `model-task:risk.v1` ITEM KEY (id) '
      + 'INPUT (n = amount) AS assessment'},
  {name: 'infer-removed-alias', format: 'aql-text',
    text: 'FROM records AS old |> INFER score ITEM KEY (id) INPUT (n = amount) '
      + 'KEEP (id) AS assessment |> SELECT old.amount'},
  {name: 'infer-output-collision', format: 'aql-text',
    text: 'FROM records |> INFER score ITEM KEY (id) INPUT (n = amount) '
      + 'KEEP (id AS assessment) AS assessment'},
];
// Preserve the Core-owned parameter cause while recognizing the same public
// pre-admission input refusal; do not collapse it back to a generic code.
const inputCodes = new Set(['ClientProgramInvalidInput',
  'ClientProgramParameterUndeclared', 'ClientSuppliedParameterUndeclared',
  'ClientParametersInvalid', 'ClientParametersTooLarge',
  'ClientProgramUnsupported', 'ClientProgramNeedsInputs',
  'ClientProgramRejected']);

type NativeStatement = {stream(...args: unknown[]): unknown};
type Extracted = {prepare(index: number): Promise<NativeStatement>};
export type FixtureConnection = {
  run(sql: string, values?: (string | number | null)[]): Promise<unknown>;
  closeSync(): void;
};
type NativeConnection = FixtureConnection & {extractStatements(sql: string): Promise<Extracted>};
type NativeInstance = {connect(): Promise<NativeConnection>; closeSync(): void};
type NativeDuckDB = {
  DuckDBInstance: {create(database?: string, ...rest: unknown[]): Promise<NativeInstance>; prototype: NativeInstance};
  DuckDBConnection: {prototype: NativeConnection};
  DuckDBExtractedStatements: {prototype: Extracted};
  DuckDBPreparedStatement: {prototype: NativeStatement};
};
type SourceReadCommand = {session: number | undefined; database: string; sql: string | undefined};

export function installedDuckDbFixtureProvider() {
  // The copied adapter resolves DuckDB from the installed Host package.
  const anchor = fileURLToPath(import.meta.resolve('@actql/local-node'));
  return {anchor, duckdb: createRequire(anchor)('@duckdb/node-api') as NativeDuckDB};
}

// Observe the real Native driver. Equal bytes cannot conceal use of the wrong
// installed database, and installing an unused source must not open it.
export function observeTwoSourceProvider(duckdb: NativeDuckDB, databases: Record<string, string>,
  beforeRead?: (command: SourceReadCommand) => Promise<void>) {
  const {DuckDBInstance, DuckDBPreparedStatement, DuckDBConnection,
    DuckDBExtractedStatements} = duckdb;
  const sourceDatabases = new Set(Object.values(databases));
  const original = {create: DuckDBInstance.create, connect: DuckDBInstance.prototype.connect,
    extract: DuckDBConnection.prototype.extractStatements,
    prepare: DuckDBExtractedStatements.prototype.prepare, stream: DuckDBPreparedStatement.prototype.stream};
  const instanceDatabase = new WeakMap<NativeInstance, string | undefined>(),
    connectionDatabase = new WeakMap<NativeConnection, string | undefined>();
  const extractedSql = new WeakMap<Extracted, string>(), extractedConnection = new WeakMap<Extracted, NativeConnection>();
  const preparedSql = new WeakMap<NativeStatement, string | undefined>(),
    preparedConnection = new WeakMap<NativeStatement, NativeConnection | undefined>(),
    sessions = new WeakMap<NativeConnection, number>();
  let sourceIo = 0, sourceReads = 0, sourceReadSessions = 0;
  const sourceReadCommands: SourceReadCommand[] = [],
    sourceProviderOpens: string[] = [];
  DuckDBInstance.create = async function(database?: string, ...rest: unknown[]) {
    if (sourceDatabases.has(database!)) sourceProviderOpens.push(database!);
    const instance: NativeInstance = await Reflect.apply(original.create, this, [database, ...rest]);
    instanceDatabase.set(instance, database); return instance;
  };
  DuckDBInstance.prototype.connect = async function(...args: Parameters<typeof original.connect>) {
    const connection: NativeConnection = await Reflect.apply(original.connect, this, args);
    connectionDatabase.set(connection, instanceDatabase.get(this)); return connection;
  };
  DuckDBConnection.prototype.extractStatements = async function(sql: string) {
    const statements: Extracted = await Reflect.apply(original.extract, this, [sql]);
    extractedSql.set(statements, sql); extractedConnection.set(statements, this); return statements;
  };
  DuckDBExtractedStatements.prototype.prepare = async function(index: number) {
    const statement: NativeStatement = await Reflect.apply(original.prepare, this, [index]);
    preparedSql.set(statement, extractedSql.get(this));
    preparedConnection.set(statement, extractedConnection.get(this)); return statement;
  };
  DuckDBPreparedStatement.prototype.stream = function(...args: Parameters<typeof original.stream>) {
    sourceIo++;
    if (/\bFROM\s+(?:"main"\.)?"records"(?=\s|$)/iu.test(preparedSql.get(this) ?? '')) {
      sourceReads++;
      const connection = preparedConnection.get(this), database = connectionDatabase.get(connection!);
      if (!connection || !sourceDatabases.has(database!)) {
        process.stderr.write(`FixtureSourceIdentityMismatch ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}\n`);
      }
      assert.ok(connection && sourceDatabases.has(database!),
        `source scan retains exact physical identity: ${JSON.stringify({database,
          expectedDatabases: [...sourceDatabases], sql: preparedSql.get(this)})}`);
      if (!sessions.has(connection)) sessions.set(connection, ++sourceReadSessions);
      const command = {session: sessions.get(connection), database, sql: preparedSql.get(this)} as SourceReadCommand;
      sourceReadCommands.push(command);
      if (beforeRead !== undefined) {
        return beforeRead(command).then(() => Reflect.apply(original.stream, this, args));
      }
    }
    return Reflect.apply(original.stream, this, args);
  };
  return {snapshot: () => ({sourceIo, sourceReads, sourceReadSessions,
    sourceReadCommands: sourceReadCommands.slice(), sourceProviderOpens: sourceProviderOpens.slice()}),
  restore() {
    DuckDBInstance.create = original.create; DuckDBInstance.prototype.connect = original.connect;
    DuckDBConnection.prototype.extractStatements = original.extract;
    DuckDBExtractedStatements.prototype.prepare = original.prepare;
    DuckDBPreparedStatement.prototype.stream = original.stream;
  }};
}

// Passed with its assertion port to the packed consumer's separate process.
export async function observeSiblingResultReaders(
  check: typeof assert, result: ReturnType<Execution['result']>, rows: readonly unknown[],
) {
  check.ok(rows.length > 1, 'the independent fixture has a remaining suffix');
  const prefix = result.rows(), continuing = result.rows();
  const prefixIterator = prefix[Symbol.asyncIterator]();
  const continuingIterator = continuing[Symbol.asyncIterator]();
  check.notEqual(prefix.attemptId, continuing.attemptId);
  try {
    check.deepEqual(await prefixIterator.next(), {value: rows[0], done: false});
    check.deepEqual(await continuingIterator.next(), {value: rows[0], done: false});
    await prefixIterator.return!();
    check.equal(prefix.state(), 'prefix');
    check.equal(prefix.rowsYielded(), 1);
    check.deepEqual(await Array.fromAsync(continuingIterator as AsyncIterator<DynamicRow> & AsyncIterable<DynamicRow>),
      rows.slice(1));
    check.equal(continuing.state(), 'complete');
    check.equal(continuing.rowsYielded(), rows.length);
    check.deepEqual(await result.all(), rows, 'a new consumer still sees the complete independent Result');
    return {
      closedReader: {attemptId: prefix.attemptId, state: prefix.state(), rowsYielded: prefix.rowsYielded()},
      continuingReader: {attemptId: continuing.attemptId, state: continuing.state(), rowsYielded: continuing.rowsYielded()},
    };
  } finally {
    try { await prefixIterator.return!(); }
    finally { await continuingIterator.return!(); }
  }
}

export function assertPublicQueryRows(actual: readonly unknown[], expected: ResultOracle['rows'], unordered?: boolean) {
  // An unordered SQL Relation is compared as a multiset. Sorting this test
  // copy preserves duplicates and leaves the product output intact.
  const canonicalRow = (value: unknown): string | undefined => Array.isArray(value)
    ? '[' + value.map(canonicalRow).join(',') + ']'
    : value !== null && typeof value === 'object'
      ? '{' + Object.keys(value).sort().map(key =>
        JSON.stringify(key) + ':' + canonicalRow((value as Record<string, unknown>)[key])).join(',') + '}'
      : JSON.stringify(value);
  if (unordered) assert.deepEqual(actual.map(canonicalRow).sort(),
    expected!.map(canonicalRow).sort());
  else assert.deepEqual(actual, expected);
}

// Public text without an explicit RESULT exports main. Explicit text names
// belong to authored fixture metadata; structured Programs retain their own
// declared exports. None of these names comes from a product reply.
export function publicQueryResultOracles(item: OracleInput, primaryResultName = 'main'): Readonly<Record<string, ResultOracle>> {
  if (item.results !== undefined) return item.results;
  let resultName = item.resultName;
  if (resultName === undefined && ['json', 'aql-json'].includes(item.format)) {
    const names = Object.keys(JSON.parse(item.text).results ?? {});
    assert.equal(names.length, 1,
      'A structured fixture with multiple exports requires authored result oracles');
    [resultName] = names;
  }
  resultName ??= primaryResultName;
  assert.equal(typeof resultName, 'string');
  assert.ok(resultName.length > 0);
  return {[resultName]: {rows: item.expected, columns: item.columns}};
}

export function exercisePublicQueryInput<Rows>(connect: (options: NodeConnectionOptions) => Promise<Client>, options: NodeConnectionOptions,
  fixture: PublicQueryFixtureOptions<Rows> & {successes: readonly PublicQuerySuccess<Rows>[]}): Promise<void>;
export function exercisePublicQueryInput(connect: (options: NodeConnectionOptions) => Promise<Client>, options: NodeConnectionOptions,
  fixture: PublicQueryFixtureOptions): Promise<void>;
// Run this unchanged with installed Local and HTTP connect options. The test
// owner supplies cumulative observations of real Run admission and source
// I/O, not a replacement provider or a Client-side alias map. This function
// does not lower source, manufacture schema, or call a test compiler bridge.
export async function exercisePublicQueryInput<Rows>(connect: (options: NodeConnectionOptions) => Promise<Client>, options: NodeConnectionOptions,
  {requestPrefix, observe, successes = querySuccesses as readonly PublicQuerySuccess<Rows>[], primaryResultName = 'main',
    refusals = queryRefusals, executionFailures = [], prepareCase, persistSubmission, completedCase, completedRefusal}: PublicQueryFixtureOptions<Rows>) {
  assert.equal(typeof observe, 'function');
  const counters = async () => {
    const current = await observe();
    assert.ok(Number.isSafeInteger(current.acceptedRuns));
    assert.ok(Number.isSafeInteger(current.sourceIo));
    return {acceptedRuns: current.acceptedRuns, sourceIo: current.sourceIo,
      ...(current.sourceReads === undefined ? {} : {sourceReads: current.sourceReads}),
      ...(current.sourceReadSessions === undefined ? {} : {sourceReadSessions: current.sourceReadSessions})};
  };
  const client = await connect(options);
  try {
    for (const item of successes) {
      const {name, text, expected, columns, results, resultName, sourceRows,
        sourceReadCount, sourceReadSessionCount, ...input} = item;
      await prepareCase?.(sourceRows);
      const requestId = requestPrefix + '-' + name;
      const submissionRef = client.newSubmission({nonce: requestId});
      await persistSubmission?.({name, submissionRef});
      const beforeSubmit = await counters();
      const execution = await client.run(text, {...input, submissionRef});
      const state = await execution.wait();
      assert.equal(state.status, 'succeeded', JSON.stringify({name, state}));
      const beforeRead = await counters();
      if (sourceReadCount !== undefined) {
        assert.equal(beforeRead.sourceReads! - beforeSubmit.sourceReads!, sourceReadCount,
          'physical source row scan count: ' +
            JSON.stringify((await observe()).sourceReadCommands));
      }
      if (sourceReadSessionCount !== undefined) {
        assert.equal(beforeRead.sourceReadSessions! - beforeSubmit.sourceReadSessions!,
          sourceReadSessionCount, 'one acquisition session per authored source: ' +
            JSON.stringify((await observe()).sourceReadCommands));
      }
      const expectedResults = publicQueryResultOracles(item, primaryResultName);
      const observedResults: Record<string, ObservedResult> = Object.create(null);
      for (const [resultName, result] of Object.entries(expectedResults)) {
        const rows = await execution.result(resultName).all();
        assertPublicQueryRows(rows, result.rows, result.unordered);
        observedResults[resultName] = {rows};
        if (result.columns !== undefined) {
          const columns = (await execution.result(resultName).describe()).columns;
          assert.deepEqual(columns,
            result.columns, 'retained column order and contracts match the authored fixture');
          observedResults[resultName].columns = columns;
        }
      }
      const attached = await client.attach(execution.ref);
      for (const [resultName, result] of Object.entries(expectedResults)) {
        assertPublicQueryRows(await attached.result(resultName).all(), result.rows, result.unordered);
      }
      const resent = await client.run(text, {...input, submissionRef});
      assert.deepEqual(resent.ref, execution.ref);
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual((lookup as ReadyLookup).admission.ref, execution.ref);
      const afterReplay = await counters();
      assert.deepEqual(afterReplay, beforeRead,
        'reading, attaching and resending must not accept or acquire again');
      await completedCase?.({name, ref: execution.ref, submissionRef, execution, expected, columns,
        beforeSubmit, beforeRead, afterReplay, observedResults});
      console.log(`Public query passed: ${requestPrefix}/${name}`);
      if (name === 'sql') {
        assert.equal(Object.keys(expectedResults).length, 1);
        await assert.rejects(execution.result(Object.keys(expectedResults)[0]).all({maxRows: 1}),
          {code: 'ResultRetainedLimit'});
        const attemptId = requestId + '-changed-intent';
        const expectedAttemptRef = {operation: 'submit', attemptId};
        await assert.rejects(client.run(text, {...input, submissionRef,
          parameters: {minimum: 21}, attemptId}), (error: ConflictError) => {
          assert.equal(error.code, 'SubmissionConflict');
          assert.equal(error.cause, undefined);
          assert.deepEqual(error.submissionRef, submissionRef);
          assert.deepEqual(error.attemptRef, expectedAttemptRef);
          // The SDK exposes this validated invocation attempt on the error.
          // Its identity is authored above, independently of the returned reply.
          const attempt = error.outcome;
          assert.equal(attempt.kind, 'conflict');
          assert.equal(attempt.reason, 'intent');
          assert.deepEqual(attempt.attemptRef, expectedAttemptRef);
          assert.deepEqual(attempt.submissionRef, submissionRef);
          assert.equal(attempt.outcome, undefined);
          assert.ok(Object.isFrozen(attempt));
          return true;
        });
        assert.equal((await execution.status()).status, 'succeeded');
        assert.deepEqual(await client.lookupSubmission(submissionRef), lookup,
          'a conflicting invocation must preserve the original submission');
        assert.deepEqual(await counters(), beforeRead,
          'a conflicting invocation must not accept another Run or acquire source');
      }
    }
    for (const {name, text, resultNames, sourceRows, sourceReadCount, sourceReadSessionCount, terminal, ...input} of executionFailures) {
      await prepareCase?.(sourceRows);
      const requestId = requestPrefix + '-execution-failure-' + name;
      const submissionRef = client.newSubmission({nonce: requestId});
      const beforeSubmit = await counters();
      const execution = await client.run(text, {...input, submissionRef});
      const state = await execution.wait({signal: AbortSignal.timeout(60_000)});
      assert.equal(state.status, 'failed', JSON.stringify({name, state}));
      if (terminal !== undefined) {
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.equal(state.terminal_error?.code, terminal.code);
        assert.ok(state.terminal_error?.message.includes(terminal.cause));
      }
      const beforeRead = await counters();
      assert.equal(beforeRead.acceptedRuns - beforeSubmit.acceptedRuns, 1);
      if (sourceReadCount !== undefined) {
        assert.equal(beforeRead.sourceReads! - beforeSubmit.sourceReads!, sourceReadCount);
      }
      if (sourceReadSessionCount !== undefined) {
        assert.equal(beforeRead.sourceReadSessions! - beforeSubmit.sourceReadSessions!,
          sourceReadSessionCount);
      }
      for (const resultName of resultNames) {
        await assert.rejects(execution.result(resultName).all(), {
          code: 'ResultUnavailable', rowsYielded: 0,
        });
        await assert.rejects(execution.result(resultName).describe(), {code: 'ResultAccessDenied'});
      }
      const attached = await client.attach(execution.ref);
      const retainedState = await attached.status();
      assert.equal(retainedState.status, 'failed');
      if (terminal !== undefined) {
        assert.equal(retainedState.control?.physical_stop, 'confirmed');
        assert.deepEqual(retainedState.terminal_error, state.terminal_error);
      }
      const resent = await client.run(text, {...input, submissionRef});
      assert.deepEqual(resent.ref, execution.ref);
      assert.equal((await resent.status()).status, 'failed');
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual((lookup as ReadyLookup).admission.ref, execution.ref);
      assert.deepEqual(await counters(), beforeRead,
        'failed Result reads, attach and resubmit must not recompute or acquire');
      console.log(`Public query execution failure passed: ${requestPrefix}/${name}`);
    }
    for (const {name, text, expectedCode, ...input} of refusals) {
      const refusalContext = `${requestPrefix}/${name}`;
      await prepareCase?.();
      const requestId = requestPrefix + '-reject-' + name;
      const submissionRef = client.newSubmission({nonce: requestId});
      const before = await counters();
      let outcome: NotAccepted | undefined;
      await assert.rejects(client.run(text, {...input, submissionRef}), (error: RefusalError) => {
        assert.equal(error.code, 'SubmissionNotAccepted', refusalContext);
        outcome = error.outcome;
        assert.equal(outcome.kind, 'not_accepted');
        assert.deepEqual(outcome.submissionRef, submissionRef);
        if (expectedCode === undefined) {
          assert.ok(inputCodes.has(outcome.problem.code), JSON.stringify({name, code: outcome.problem.code}));
        } else {
          assert.equal(outcome.problem.code, expectedCode, refusalContext);
        }
        assert.ok(!String(error.message).includes('secret-value'));
        return true;
      }, `${requestPrefix}/${name}`);
      const afterRefusal = await counters();
      assert.deepEqual(afterRefusal, before,
        'rejected source must not accept a Run or perform source I/O');
      assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
      await completedRefusal?.({name, submissionRef, outcome, beforeSubmit: before, afterRefusal});
      if (expectedCode !== undefined) {
        console.log(`Public query refusal passed: ${requestPrefix}/${name} (${expectedCode}); no admission or source I/O`);
      }
    }
  } finally {
    await client.close();
  }
}

queryCompositionRefusals.push(...[
 ['old-receiver','SELECT old_r FROM (SELECT 7 AS id) l CROSS JOIN (FROM UNNEST([1,2]) old_r) r MAX_OUTPUT_ROWS 10'],
 ['scalar-star','SELECT r.* FROM (SELECT 7 AS id) l CROSS JOIN (FROM UNNEST([1,2]) old_r) r MAX_OUTPUT_ROWS 10'],
 ['duplicate-range','SELECT r AS value FROM (SELECT 7 AS id) r CROSS JOIN (FROM UNNEST([1,2]) old_r) r MAX_OUTPUT_ROWS 10'],
].map<FixtureRefusal>(([name,text])=>({name:'join-value-refusal-'+name,format:'sql',text,expectedCode:'ClientProgramInvalidInput'})));

// Bare ordinary range names are row objects, never same-named scalar columns
// in ON. The independent scalar-key JSON control remains executable.
export const joinOnColumnControl = {version:'actql/0.1',id:'fixture.join_on_column',
 stages:[{id:'main',inputs:{},steps:[
  {values:{schema:{l:{type:'number',nullable:false},id:{type:'number',nullable:false}},rows:[{l:1,id:2}]},as:'left'},
  {values:{schema:{id:{type:'number',nullable:false}},rows:[{id:1}]},as:'right'},
  {from:'left',join:{with:'right',kind:'inner',on:[{left:'l',right:'id'}],max_output_rows:10,select:{id:'left.id'}},as:'out'},
 ],results:{rows:{from:'out',fields:['id']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
const joinOnCase = (name: string, text: string, id = 2, format: SourceOptions['format'] = 'sql'): PublicQuerySuccess =>({name:'join-on-range-'+name,
 format,text,expected:[{id}],columns:[relationNumber('id')],sourceReadCount:0,sourceReadSessionCount:0});
queryCompositionSuccesses.push(
 joinOnCase('json-column-control',JSON.stringify(joinOnColumnControl),2,'json'),
 joinOnCase('qualified-left','SELECT l.id FROM (SELECT 1 AS l,2 AS id) l JOIN (SELECT 1 AS id) r ON l.l=r.id MAX_OUTPUT_ROWS 10'),
 joinOnCase('qualified-right','SELECT l.id FROM (SELECT 1 AS id) l JOIN (SELECT 1 AS r,2 AS id) r ON l.id=r.r MAX_OUTPUT_ROWS 10',1),
 joinOnCase('using-column','FROM (SELECT 1 AS l,2 AS id) l |> JOIN (SELECT 1 AS l) r USING(l) MAX_OUTPUT_ROWS 10 |> SELECT l.id',2,'aql-text'),
);
queryCompositionRefusals.push(...([
 ['left','sql','SELECT l.id FROM (SELECT 1 AS l,2 AS id) l JOIN (SELECT 1 AS id) r ON l=r.id MAX_OUTPUT_ROWS 10'],
 ['right-shared','sql','SELECT l AS row FROM (SELECT 1 AS id) l JOIN (SELECT 1 AS r,2 AS id) r ON l.id=r MAX_OUTPUT_ROWS 10'],
 ['quoted-cte','aql-text','WITH a AS (SELECT 1 AS l,2 AS id),b AS (SELECT 1 AS id) FROM a AS `L` |> JOIN b AS r ON `L`=r.id MAX_OUTPUT_ROWS 10 |> SELECT `L`.id'],
 ['acquired','sql','SELECT records.id FROM records JOIN (SELECT 1 AS id) r ON records=r.id MAX_OUTPUT_ROWS 10'],
] as const).map<FixtureRefusal>(([name,format,text])=>({name:'join-on-range-refusal-'+name,format,text,expectedCode:'ClientProgramImplementationLimit'})));

// Grouping parentheses preserve the same common equality key mapping.
// NULL key rows do not match; duplicate keys retain all matching pairs.
export const parenthesizedJoinControl = {version:'actql/0.1',id:'fixture.parenthesized_join',
 stages:[{id:'main',inputs:{},steps:[
  {values:{schema:{id:{type:'number',nullable:true}},rows:[{id:2},{id:null},{id:1},{id:2}]},as:'left'},
  {values:{schema:{key:{type:'number',nullable:true},tag:{type:'number',nullable:false}},rows:[{key:2,tag:20},{key:null,tag:99},{key:2,tag:21},{key:3,tag:30}]},as:'right'},
  {from:'left',join:{with:'right',kind:'inner',on:[{left:'id',right:'key'}],max_output_rows:10,select:{id:'left.id',tag:'right.tag'}},as:'joined'},
  {from:'joined',sort:[{field:'tag',dir:'asc',nulls:'first'},{field:'id',dir:'asc',nulls:'first'}],as:'out'},
 ],results:{rows:{from:'out',fields:['id','tag']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}};
// Explicit FLOAT64 NULLs match the independently declared Number control.
// Untyped NULL set inference is a separate retained frontend gap.
const parenthesizedLeft='SELECT 2 AS id UNION ALL SELECT CAST(NULL AS FLOAT64) UNION ALL SELECT 1 UNION ALL SELECT 2';
const parenthesizedRight='SELECT 2 AS key,20 AS tag UNION ALL SELECT CAST(NULL AS FLOAT64),99 UNION ALL SELECT 2,21 UNION ALL SELECT 3,30';
const parenthesizedJoinCase = (name: string, text: string, format: SourceOptions['format'] = 'sql'): PublicQuerySuccess =>({name:'join-parenthesized-'+name,format,text,
 expected:[{id:2,tag:20},{id:2,tag:20},{id:2,tag:21},{id:2,tag:21}],
 columns:[relationNumber('id',true),relationNumber('tag')],sourceReadCount:0,sourceReadSessionCount:0});
queryCompositionSuccesses.push(
 parenthesizedJoinCase('json-control',JSON.stringify(parenthesizedJoinControl),'json'),
 parenthesizedJoinCase('sql-null-duplicates',`SELECT l.id,r.tag FROM (${parenthesizedLeft}) l JOIN (${parenthesizedRight}) r ON (l.id)=((r.key)) MAX_OUTPUT_ROWS 10 ORDER BY tag,id`),
 parenthesizedJoinCase('pipe-conjunction',`FROM (${parenthesizedLeft}) l |> JOIN (${parenthesizedRight}) r ON (((l.id)=(r.key)) AND ((r.key)=((l.id)))) MAX_OUTPUT_ROWS 10 |> SELECT l.id,r.tag |> ORDER BY tag,id`,'aql-text'),
 {name:'join-parenthesized-quoted-cte',format:'aql-text',
  text:'WITH a AS (SELECT 1 AS id),b AS (SELECT 1 AS id) FROM a AS `L` |> JOIN b AS r ON ((`L`.id))=(r.id) MAX_OUTPUT_ROWS 10 |> SELECT `L`.id',
  expected:[{id:1}],columns:[relationNumber('id')],sourceReadCount:0,sourceReadSessionCount:0},
 {name:'join-parenthesized-scalar-receivers',format:'sql',
  text:'SELECT l AS value FROM (FROM UNNEST([1,2]) old_l) l JOIN (FROM UNNEST([2,3]) old_r) r ON ((l))=(r) MAX_OUTPUT_ROWS 10 ORDER BY value',
  expected:[{value:2}],columns:[relationNumber('value')],sourceReadCount:0,sourceReadSessionCount:0},
 {name:'join-parenthesized-acquired-source',format:'sql',
  text:'SELECT records.amount,records.id FROM records JOIN (SELECT 2 AS key UNION ALL SELECT 3) r ON ((records.id))=(r.key) MAX_OUTPUT_ROWS 10 ORDER BY id',
  expected:[{amount:20,id:2},{amount:30,id:3},{amount:30,id:3}],columns:[relationNumber('amount',true),relationNumber('id')],sourceReadSessionCount:1},
);
queryCompositionRefusals.push(...[
 ['ordinary-row','SELECT l.id FROM (SELECT 1 AS l,2 AS id) l JOIN (SELECT 1 AS id) r ON (l)=((r.id)) MAX_OUTPUT_ROWS 10'],
 ['arithmetic','SELECT l.id FROM (SELECT 1 AS id) l JOIN (SELECT 2 AS id) r ON (l.id+1)=(r.id) MAX_OUTPUT_ROWS 10'],
 ['acquired-row','SELECT records.id FROM records JOIN (SELECT 1 AS id) r ON ((records))=(r.id) MAX_OUTPUT_ROWS 10'],
].map<FixtureRefusal>(([name,text])=>({name:'join-parenthesized-refusal-'+name,format:'sql',text,expectedCode:'ClientProgramImplementationLimit'})));
