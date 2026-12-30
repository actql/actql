import type {FixtureRefusal, PublicQuerySuccess} from './public-query-input.mjs';

type Success = Omit<PublicQuerySuccess, 'expected' | 'columns'> & {
  hostProfile?: string;
  expected: readonly Readonly<Record<string, unknown>>[];
  columns: NonNullable<PublicQuerySuccess['columns']>;
};
type OrderKey = {field: string; dir: 'asc' | 'desc'; nulls: 'first' | 'last'};

// Independent rows and contracts follow the pinned GoogleSQL clause scopes.
// ORDER's inline windows run before QUALIFY; Pipe/set windows see current rows.
const number = {type: 'number', nullable: false};
const nullable = {...number, nullable: true};
const col = (name: string, contract = number) => ({name, contract});
const sourceRows = [{id: 4, amount: 20}, {id: 1, amount: null},
  {id: 3, amount: 10}, {id: 2, amount: 20}, {id: 5, amount: null},
  {id: 0, amount: 999}];
const expected = [{id: 5}, {id: 1}, {id: 3}, {id: 4}, {id: 2}];
const window = 'ORDER BY amount DESC NULLS LAST, id';
const sql = `SELECT id FROM records WHERE id > 0 ORDER BY ROW_NUMBER() OVER (${window}) DESC`;
export const orderWindowProgram = {version: 'actql/0.1', id: 'fixture.order_window',
  stages: [{id: 'capture', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
    steps: [{from: 'remote', filter: {gt: [{field: 'id'}, {literal: 0}]}},
      {select: ['amount', 'id'], as: 'captured'}] as const,
    results: {source: {from: 'captured', fields: ['amount', 'id']}}},
  {id: 'main', inputs: {records: {result: {stage: 'capture', result: 'source'}}},
    steps: [{from: 'records', analytic: {partition_by: [], order_by: [
      {field: 'amount', dir: 'desc', nulls: 'last'},
      {field: 'id', dir: 'asc', nulls: 'first'}], functions: {position: {fn: 'row_number'}}}},
    {sort: [{field: 'position', dir: 'desc', nulls: 'last'}]},
    {select: ['id'], as: 'ordered'}],
    results: {rows: {from: 'ordered', fields: ['id']}}}] as const,
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
const success = (name: string, text: string, extra: Partial<Success> = {}): Success => ({name: 'order-window-' + name,
  format: 'sql', text, sourceRows, expected, columns: [col('id')],
  sourceReadSessionCount: 1, ...extra});
const aliasRows = [{id: 5, amount: null}, {id: 1, amount: null},
  {id: 3, amount: -10}, {id: 4, amount: -20}, {id: 2, amount: -20}];
// Round 4 acceptance originals. The independent row oracles include NULLs,
// unmatched rows, and repeated matches. The query itself owns the ordering.
export const leftJoinWindowRegressions: Success[] = [
  {name: "join-composition-3-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,CAST(NULL AS STRING) AS k,0 AS v,'X' AS g UNION ALL SELECT 2 AS seq,'B' AS k,9 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 3 AS seq,'A' AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g UNION ALL SELECT 4 AS seq,CAST(NULL AS STRING) AS k,1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 5 AS seq,'C' AS k,2 AS v,'X' AS g UNION ALL SELECT 6 AS seq,CAST(NULL AS STRING) AS k,-3 AS v,'Y' AS g), b AS (SELECT 1 AS seq,CAST(NULL AS STRING) AS k,CAST(NULL AS NUMBER) AS v,CAST(NULL AS STRING) AS g WHERE FALSE) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: null, hits: 0, rn: 1}, {l: 3, r: null, hits: 0, rn: 1},
      {l: 4, r: null, hits: 0, rn: 1}, {l: 5, r: null, hits: 0, rn: 1}, {l: 6, r: null, hits: 0, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-4-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'東京' AS k,9 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,'A' AS k,9 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,CAST(NULL AS NUMBER) AS v,'X' AS g UNION ALL SELECT 4 AS seq,'A' AS k,-3 AS v,'X' AS g UNION ALL SELECT 5 AS seq,'A' AS k,1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 6 AS seq,CAST(NULL AS STRING) AS k,-3 AS v,'X' AS g), b AS (SELECT 1 AS seq,'C' AS k,-1 AS v,CAST(NULL AS STRING) AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: null, hits: 0, rn: 1}, {l: 3, r: null, hits: 0, rn: 1},
      {l: 4, r: null, hits: 0, rn: 1}, {l: 5, r: null, hits: 0, rn: 1}, {l: 6, r: null, hits: 0, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-5-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'B' AS k,9 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,'' AS k,1 AS v,'X' AS g UNION ALL SELECT 3 AS seq,'A' AS k,1 AS v,'Y' AS g UNION ALL SELECT 4 AS seq,'A' AS k,0 AS v,'Y' AS g UNION ALL SELECT 5 AS seq,'東京' AS k,0 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,'東京' AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g), b AS (SELECT 1 AS seq,'A' AS k,-3 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 2 AS seq,'A' AS k,9 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,1 AS v,'X' AS g UNION ALL SELECT 4 AS seq,'東京' AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g UNION ALL SELECT 5 AS seq,'' AS k,9 AS v,'X' AS g UNION ALL SELECT 6 AS seq,'' AS k,0 AS v,'X' AS g UNION ALL SELECT 7 AS seq,CAST(NULL AS STRING) AS k,-3 AS v,'X' AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: 5, hits: 2, rn: 1}, {l: 2, r: 6, hits: 2, rn: 2},
      {l: 3, r: 1, hits: 2, rn: 1}, {l: 3, r: 2, hits: 2, rn: 2}, {l: 4, r: 1, hits: 2, rn: 1},
      {l: 4, r: 2, hits: 2, rn: 2}, {l: 5, r: 4, hits: 1, rn: 1}, {l: 6, r: 4, hits: 1, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-6-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,CAST(NULL AS STRING) AS k,0 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,'東京' AS k,9 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 3 AS seq,'東京' AS k,-1 AS v,'X' AS g UNION ALL SELECT 4 AS seq,CAST(NULL AS STRING) AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g UNION ALL SELECT 5 AS seq,'東京' AS k,2 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,CAST(NULL AS STRING) AS k,0 AS v,'X' AS g), b AS (SELECT 1 AS seq,'' AS k,9 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 2 AS seq,'' AS k,2 AS v,'X' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,-1 AS v,'Y' AS g UNION ALL SELECT 4 AS seq,CAST(NULL AS STRING) AS k,-3 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 5 AS seq,'A' AS k,-3 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 6 AS seq,'B' AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g UNION ALL SELECT 7 AS seq,'C' AS k,CAST(NULL AS NUMBER) AS v,'Y' AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: null, hits: 0, rn: 1}, {l: 3, r: null, hits: 0, rn: 1},
      {l: 4, r: null, hits: 0, rn: 1}, {l: 5, r: null, hits: 0, rn: 1}, {l: 6, r: null, hits: 0, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-7-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'C' AS k,0 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,'B' AS k,-3 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,'A' AS k,0 AS v,'X' AS g UNION ALL SELECT 4 AS seq,'C' AS k,-3 AS v,'Y' AS g UNION ALL SELECT 5 AS seq,'B' AS k,-3 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,'A' AS k,-1 AS v,CAST(NULL AS STRING) AS g), b AS (SELECT 1 AS seq,CAST(NULL AS STRING) AS k,1 AS v,'X' AS g UNION ALL SELECT 2 AS seq,'' AS k,-3 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 3 AS seq,'A' AS k,9 AS v,'X' AS g UNION ALL SELECT 4 AS seq,'B' AS k,-1 AS v,'X' AS g UNION ALL SELECT 5 AS seq,'' AS k,0 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 6 AS seq,'' AS k,1 AS v,'Y' AS g UNION ALL SELECT 7 AS seq,'東京' AS k,-3 AS v,CAST(NULL AS STRING) AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: 4, hits: 1, rn: 1}, {l: 3, r: 3, hits: 1, rn: 1},
      {l: 4, r: null, hits: 0, rn: 1}, {l: 5, r: 4, hits: 1, rn: 1}, {l: 6, r: 3, hits: 1, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-8-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'C' AS k,-1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 2 AS seq,'A' AS k,9 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,'' AS k,-3 AS v,'X' AS g UNION ALL SELECT 4 AS seq,'A' AS k,-1 AS v,'Y' AS g UNION ALL SELECT 5 AS seq,CAST(NULL AS STRING) AS k,9 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,CAST(NULL AS STRING) AS k,1 AS v,CAST(NULL AS STRING) AS g), b AS (SELECT 1 AS seq,'' AS k,2 AS v,'Y' AS g UNION ALL SELECT 2 AS seq,CAST(NULL AS STRING) AS k,1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 3 AS seq,'A' AS k,0 AS v,'Y' AS g UNION ALL SELECT 4 AS seq,'A' AS k,-1 AS v,'Y' AS g UNION ALL SELECT 5 AS seq,'B' AS k,-3 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 6 AS seq,'' AS k,-1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 7 AS seq,'B' AS k,-3 AS v,'X' AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: null, hits: 0, rn: 1}, {l: 2, r: 3, hits: 2, rn: 1}, {l: 2, r: 4, hits: 2, rn: 2},
      {l: 3, r: 1, hits: 2, rn: 1}, {l: 3, r: 6, hits: 2, rn: 2}, {l: 4, r: 3, hits: 2, rn: 1},
      {l: 4, r: 4, hits: 2, rn: 2}, {l: 5, r: null, hits: 0, rn: 1}, {l: 6, r: null, hits: 0, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-9-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'B' AS k,0 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 2 AS seq,CAST(NULL AS STRING) AS k,2 AS v,'Y' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,2 AS v,'Y' AS g UNION ALL SELECT 4 AS seq,'A' AS k,2 AS v,'X' AS g UNION ALL SELECT 5 AS seq,'C' AS k,1 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,'A' AS k,-1 AS v,CAST(NULL AS STRING) AS g), b AS (SELECT 1 AS seq,'A' AS k,1 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 2 AS seq,'A' AS k,2 AS v,CAST(NULL AS STRING) AS g UNION ALL SELECT 3 AS seq,'A' AS k,1 AS v,'X' AS g UNION ALL SELECT 4 AS seq,'A' AS k,9 AS v,'X' AS g UNION ALL SELECT 5 AS seq,CAST(NULL AS STRING) AS k,9 AS v,'Y' AS g UNION ALL SELECT 6 AS seq,'B' AS k,CAST(NULL AS NUMBER) AS v,'X' AS g UNION ALL SELECT 7 AS seq,'A' AS k,9 AS v,'X' AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: 6, hits: 1, rn: 1}, {l: 2, r: null, hits: 0, rn: 1}, {l: 3, r: null, hits: 0, rn: 1},
      {l: 4, r: 1, hits: 5, rn: 1}, {l: 4, r: 2, hits: 5, rn: 2}, {l: 4, r: 3, hits: 5, rn: 3},
      {l: 4, r: 4, hits: 5, rn: 4}, {l: 4, r: 7, hits: 5, rn: 5}, {l: 5, r: null, hits: 0, rn: 1},
      {l: 6, r: 1, hits: 5, rn: 1}, {l: 6, r: 2, hits: 5, rn: 2}, {l: 6, r: 3, hits: 5, rn: 3},
      {l: 6, r: 4, hits: 5, rn: 4}, {l: 6, r: 7, hits: 5, rn: 5},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
  {name: "join-composition-10-window-after-join", format: 'sql',
    text: "WITH a AS (SELECT 1 AS seq,'A' AS k,4 AS v,'X' AS g UNION ALL SELECT 2 AS seq,'A' AS k,-2 AS v,'X' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,0 AS v,'Y' AS g), b AS (SELECT 1 AS seq,'A' AS k,1 AS v,'X' AS g UNION ALL SELECT 2 AS seq,'A' AS k,1 AS v,'X' AS g UNION ALL SELECT 3 AS seq,CAST(NULL AS STRING) AS k,-2 AS v,'Y' AS g) SELECT a.seq AS l,b.seq AS r,COUNT(b.seq) OVER(PARTITION BY a.seq) AS hits,ROW_NUMBER() OVER(PARTITION BY a.seq ORDER BY b.seq NULLS FIRST) AS rn FROM a LEFT JOIN b ON a.k=b.k ORDER BY l,r NULLS FIRST",
    expected: [
      {l: 1, r: 1, hits: 2, rn: 1}, {l: 1, r: 2, hits: 2, rn: 2}, {l: 2, r: 1, hits: 2, rn: 1},
      {l: 2, r: 2, hits: 2, rn: 2}, {l: 3, r: null, hits: 0, rn: 1},
    ], columns: [col('l'), col('r', nullable), col('hits'), col('rn')], hostProfile: 'source-free-syntax', sourceReadCount: 0, sourceReadSessionCount: 0},
];

// Reuse all three input columns and perform 50,500 logical frame memberships.
const windowDigits = Array.from({length: 10}, (_, n) => 'SELECT ' + n + ' AS digit').join(' UNION ALL ');
export const fullInputWindow: Success = {
  name: 'window-all-input-columns-1000-rows', format: 'sql', hostProfile: 'source-free-syntax',
  text: 'WITH d AS (' + windowDigits + '), input_rows AS ('
    + 'SELECT a.digit*100+b.digit*10+c.digit AS id, a.digit AS bucket, b.digit*10+c.digit AS score '
    + 'FROM d a CROSS JOIN d b CROSS JOIN d c) '
    + 'SELECT id, bucket, score, ROW_NUMBER() OVER(PARTITION BY bucket ORDER BY score) AS rn, '
    + 'COUNT(score) OVER(PARTITION BY bucket ORDER BY score ROWS BETWEEN UNBOUNDED PRECEDING '
    + 'AND CURRENT ROW) AS hits FROM input_rows ORDER BY id',
  columns: ['id', 'bucket', 'score', 'rn', 'hits'].map(name => col(name)),
  expected: Array.from({length: 1000}, (_, id) => ({
    id, bucket: Math.floor(id / 100), score: id % 100, rn: id % 100 + 1, hits: id % 100 + 1,
  })),
  sourceReadCount: 0, sourceReadSessionCount: 0,
};

export const explicitAnalyticCapacity = Object.freeze({
  max_analytic_frame_memberships: 1000,
  max_analytic_input_wire_bytes: 1000,
  max_analytic_output_wire_bytes: 1000,
  max_analytic_partition_wire_bytes: 1000,
});

// This payload is retained by SELECT and exceeds the explicit analytic input
// envelope. It must fail the original Run even if no Source IO is needed.
export const analyticInputQuotaFailure = {
  name: 'order-window-retained-input-quota',
  text: "WITH analytic_seed AS (SELECT 1 AS id, '" + 'x'.repeat(1001) + "' AS payload) "
    + 'SELECT id, payload, ROW_NUMBER() OVER (ORDER BY id) AS n FROM analytic_seed',
  format: 'sql' as const, resultNames: ['main'], hostProfile: 'source-free-analytic-small',
  sourceReadCount: 0, sourceReadSessionCount: 0,
  terminal: {code: 'ACTQL_E_EXECUTION_LIMIT', cause: 'analytic.input_wire_bytes'},
};

export const orderWindowExecutionFailures = [analyticInputQuotaFailure];

export const orderWindowSuccesses = [
  ...leftJoinWindowRegressions, fullInputWindow,
  success('independent-json', JSON.stringify(orderWindowProgram), {format: 'json'}),
  success('sql-hidden-call', sql),
  success('string-agg-bounded-frame', "SELECT id FROM records WHERE id > 0 "
    + "ORDER BY STRING_AGG('x', '|') OVER (ORDER BY id ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) DESC, id DESC",
  {expected: [{id: 5}, {id: 4}, {id: 3}, {id: 2}, {id: 1}]}),
  success('pipe-current-input', `FROM records |> WHERE id > 0 |> ORDER BY ROW_NUMBER() OVER (${window}) DESC |> SELECT id`, {format: 'aql-text'}),
  success('select-alias-collision', 'SELECT id, -amount AS amount FROM records WHERE id > 0 '
    + 'ORDER BY ROW_NUMBER() OVER (ORDER BY amount NULLS LAST, id) DESC',
  {expected: aliasRows, columns: [col('id'), col('amount', nullable)]}),
  success('qualified-input-control', 'SELECT id, -amount AS amount FROM records WHERE id > 0 '
    + 'ORDER BY ROW_NUMBER() OVER (ORDER BY records.amount NULLS LAST, id) DESC',
  {expected: [{id: 5, amount: null}, {id: 1, amount: null}, {id: 4, amount: -20},
    {id: 2, amount: -20}, {id: 3, amount: -10}], columns: [col('id'), col('amount', nullable)]}),
  success('pipe-projected-alias', 'FROM records |> WHERE id > 0 |> SELECT id, -amount AS amount '
    + '|> ORDER BY ROW_NUMBER() OVER (ORDER BY amount NULLS LAST, id) DESC |> SELECT *',
  {format: 'aql-text', expected: aliasRows, columns: [col('id'), col('amount', nullable)]}),
  success('nullable-argument-alias', 'SELECT id, -amount AS n FROM records WHERE id > 0 '
    + 'ORDER BY LAG(n) OVER (ORDER BY id) NULLS LAST, id',
  {columns: [col('id'), col('n', nullable)], expected: [{id: 3, n: -10}, {id: 5, n: null},
    {id: 4, n: -20}, {id: 1, n: null}, {id: 2, n: -20}]}),
  success('qualify-after-order-window', 'SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS n '
    + 'FROM records WHERE id > 0 QUALIFY n <> 2 '
    + 'ORDER BY LAG(amount) OVER (ORDER BY id) NULLS LAST, id',
  {columns: [col('id'), col('n')], expected: [{id: 4, n: 4}, {id: 3, n: 3}, {id: 5, n: 5}, {id: 1, n: 1}]}),
  success('group-before-alias-window', 'SELECT amount, COUNT(*) + 1 AS total FROM records '
    + 'WHERE id > 0 GROUP BY amount ORDER BY ROW_NUMBER() OVER (ORDER BY total, amount NULLS LAST) DESC',
  {columns: [col('amount', nullable), col('total')], expected: [{amount: null, total: 3},
    {amount: 20, total: 3}, {amount: 10, total: 2}]}),
  success('pipe-distinct-current-rows', 'FROM records |> WHERE id > 0 |> SELECT DISTINCT amount '
    + '|> ORDER BY ROW_NUMBER() OVER (ORDER BY amount NULLS LAST) DESC |> SELECT *',
  {format: 'aql-text', expected: [{amount: null}, {amount: 20}, {amount: 10}], columns: [col('amount', nullable)]}),
  success('set-combined-duplicates', 'SELECT id FROM records WHERE id > 0 UNION ALL '
    + 'SELECT id FROM records WHERE id > 0 ORDER BY RANK() OVER (ORDER BY id DESC) DESC, id',
  {expected: [{id: 1}, {id: 1}, {id: 2}, {id: 2}, {id: 3}, {id: 3}, {id: 4}, {id: 4}, {id: 5}, {id: 5}]}),
  success('parameter-and-offset', `SELECT id FROM records WHERE id > 0 ORDER BY ROW_NUMBER() OVER (${window}) + @shift DESC LIMIT 3 OFFSET 1`,
  {parameterDeclarations: {shift: number}, parameters: {shift: 7}, expected: [{id: 1}, {id: 3}, {id: 4}]}),
  success('typed-empty', sql, {sourceRows: [], expected: []}),
];
export const orderWindowRefusals: FixtureRefusal[] = [
  {name: 'select-distinct', text: 'SELECT DISTINCT id FROM records ORDER BY ROW_NUMBER() OVER (ORDER BY id)'},
  {name: 'named-window', text: 'SELECT id FROM records WINDOW w AS (ORDER BY id) ORDER BY ROW_NUMBER() OVER w'},
  // UnsupportedAnalytic is disclosed as an implementation limit by the
  // existing bound-input check. Do not broaden generic accepted input codes.
  {name: 'window-alias-nesting', expectedCode: 'ClientProgramImplementationLimit',
    text: 'SELECT ROW_NUMBER() OVER (ORDER BY id) AS n FROM records ORDER BY LAG(n) OVER (ORDER BY id)'},
  {name: 'embedded-window-alias-nesting', expectedCode: 'ClientProgramImplementationLimit',
    text: 'SELECT ROW_NUMBER() OVER (ORDER BY id) + 1 AS n FROM records ORDER BY ROW_NUMBER() OVER (PARTITION BY n ORDER BY id)'},
  {name: 'removed-column', format: 'aql-text' as const, text: 'FROM records |> SELECT id |> ORDER BY ROW_NUMBER() OVER (ORDER BY amount)'},
  {name: 'ranking-arity', expectedCode: 'ClientProgramInvalidInput', text: 'SELECT id FROM records ORDER BY ROW_NUMBER(id) OVER (ORDER BY id)'},
  {name: 'undeclared-parameter', text: 'SELECT id FROM records ORDER BY ROW_NUMBER() OVER (ORDER BY id) + @missing'},
].map<FixtureRefusal>(item => ({format: 'sql', ...item, name: 'order-window-refuse-' + item.name}));

// Schema-supplied star names need not occur as tokens in the source. Preserve
// the authored column even when it folds to the parser's private window name.
const privateRows = (field: string) => [{id: 2, [field]: 10}, {id: 1, [field]: 90}];
const privateDeclarations = (field: string) => ({items: {type: 'array', nullable: false,
  max_items: 3, items: {type: 'object', nullable: false, fields: {
    id: number, [field]: nullable,
  }}}});
export const setWindowPrivateProgram = (field: string) => ({
  version: 'actql/0.1', id: 'fixture.set_window_private', params: privateDeclarations(field),
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {unit: {type: 'boolean', nullable: false}}, rows: [{unit: true}]}, as: 'seed'},
    {from: 'seed', derive: {items: {$param: 'items'}}},
    {unnest: {column: 'items', as: 'element'}},
    {derive: {id: {property: {name: 'id', value: {field: 'element'}}},
      [field]: {property: {name: field, value: {field: 'element'}}}}},
    {select: [field, 'id'], as: 'original'},
    {from: 'original', append: {with: 'original'}, as: 'combined'},
    {from: 'combined', analytic: {partition_by: [], order_by: [
      {field: 'id', dir: 'asc', nulls: 'first'}], functions: {private_rank: {fn: 'row_number'}}}},
    {sort: [{field: 'private_rank', dir: 'desc', nulls: 'last'}]},
    {select: [field, 'id'], as: 'out'}] as const,
  results: {rows: {from: 'out', fields: [field, 'id']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}});
const privateSql = 'SELECT * FROM UNNEST(@items) e UNION ALL SELECT * FROM UNNEST(@items) e '
  + 'ORDER BY ROW_NUMBER() OVER (ORDER BY id) DESC';
const privateExpected = (field: string) => [{[field]: 10, id: 2}, {[field]: 10, id: 2},
  {[field]: 90, id: 1}, {[field]: 90, id: 1}];
const privateSuccess = (name: string, field: string, text = privateSql,
  extra: Partial<Success> = {}) => success('set-private-' + name,
  text, {parameterDeclarations: privateDeclarations(field), parameters: {items: privateRows(field)},
    expected: privateExpected(field), columns: [col(field, nullable), col('id')],
    sourceReadCount: 0, sourceReadSessionCount: 0, ...extra});
const lowerPrivate = 'aql_order_window_0';
const upperPrivate = 'AQL_ORDER_WINDOW_0';
orderWindowSuccesses.push(
  privateSuccess('json-control', lowerPrivate, JSON.stringify(setWindowPrivateProgram(lowerPrivate)),
    {format: 'json', parameterDeclarations: undefined}),
  privateSuccess('star-column', lowerPrivate),
  privateSuccess('case-json-control', upperPrivate, JSON.stringify(setWindowPrivateProgram(upperPrivate)),
    {format: 'json', parameterDeclarations: undefined}),
  privateSuccess('case-star-column', upperPrivate),
  privateSuccess('scalar-window', lowerPrivate, privateSql.replace(') DESC', ') + 1 DESC')),
  privateSuccess('data-binding', lowerPrivate,
    'WITH combined AS (' + privateSql + ') FROM combined |> SELECT * |> RESULT answer', {format: 'aql-text', resultName: 'answer'}),
  privateSuccess('nullable-column', lowerPrivate, privateSql, {
    parameters: {items: [{id: 2, [lowerPrivate]: 10}, {id: 1, [lowerPrivate]: null}]},
    expected: [{[lowerPrivate]: 10, id: 2}, {[lowerPrivate]: 10, id: 2},
      {[lowerPrivate]: null, id: 1}, {[lowerPrivate]: null, id: 1}]}),
  privateSuccess('empty', lowerPrivate, privateSql, {parameters: {items: []}, expected: []}),
  privateSuccess('duplicates', lowerPrivate, privateSql, {
    parameters: {items: [...privateRows(lowerPrivate), {id: 2, [lowerPrivate]: 10}]},
    expected: [{[lowerPrivate]: 10, id: 2}, {[lowerPrivate]: 10, id: 2},
      {[lowerPrivate]: 10, id: 2}, {[lowerPrivate]: 10, id: 2},
      {[lowerPrivate]: 90, id: 1}, {[lowerPrivate]: 90, id: 1}]}),
);
orderWindowRefusals.push({name: 'order-window-refuse-set-private-hidden-slot', format: 'sql',
  text: privateSql + ', aql_set_window_2', parameterDeclarations: privateDeclarations(lowerPrivate),
  parameters: {items: privateRows(lowerPrivate)}, expectedCode: 'ClientProgramInvalidInput'});
// JOIN ORDER-only windows run on the joined input before final projection.
// The output alias and qualified input deliberately yield different orders.
const joinKeys = '(SELECT 1 AS k UNION ALL SELECT 2 AS k UNION ALL SELECT 3 AS k '
  + 'UNION ALL SELECT 4 AS k UNION ALL SELECT 5 AS k) AS keys';
const joinFrom = ' FROM records JOIN ' + joinKeys
  + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 WHERE records.id > 0 ';
const joinHidden = 'SELECT records.id AS id' + joinFrom
  + 'ORDER BY ROW_NUMBER() OVER (ORDER BY records.amount DESC NULLS LAST, records.id) DESC';
const joinAlias = 'SELECT records.id AS id, -records.amount AS amount' + joinFrom
  + 'ORDER BY ROW_NUMBER() OVER (ORDER BY amount NULLS LAST, id) DESC';
const joinQualified = joinAlias.replace('ORDER BY amount NULLS LAST', 'ORDER BY records.amount NULLS LAST');
const joinControl = (orderBy: OrderKey[], projectAlias = false) => ({
  version: 'actql/0.1', id: 'fixture.join_order_window',
  stages: [{id: 'capture', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
    steps: [{from: 'remote', filter: {literal: true}},
      {select: ['amount', 'id'], as: 'captured'}] as const,
    results: {source: {from: 'captured', fields: ['amount', 'id']}}},
  {id: 'main', inputs: {records: {result: {stage: 'capture', result: 'source'}}},
    steps: [{values: {schema: {k: number}, rows: [1, 2, 3, 4, 5].map(k => ({k}))}, as: 'keys'},
      {from: 'records', join: {with: 'keys', kind: 'inner',
        on: [{left: 'id', right: 'k'}], max_output_rows: 10,
        select: {amount: 'left.amount', id: 'left.id', k: 'right.k'}}, as: 'joined'},
      {filter: {gt: [{field: 'id'}, {literal: 0}]}},
      ...(projectAlias ? [{derive: {order_amount: {negate: {field: 'amount'}}}}] : []),
      {analytic: {partition_by: [], order_by: orderBy,
        functions: {position: {fn: 'row_number'}}}},
      {sort: [{field: 'position', dir: 'desc', nulls: 'last'}]},
      {select: projectAlias ? ['id', {amount: 'order_amount'}] : ['id'], as: 'out'}] satisfies [unknown, unknown, unknown, ...unknown[]],
    results: {rows: {from: 'out', fields: projectAlias ? ['id', 'amount'] : ['id']}}}] as const,
  results: {answer: {from: {stage: 'main', result: 'rows'}}}});
export const joinOrderWindowProgram = joinControl([
  {field: 'amount', dir: 'desc', nulls: 'last'}, {field: 'id', dir: 'asc', nulls: 'first'}]);
export const joinOrderAliasProgram = joinControl([
  {field: 'order_amount', dir: 'asc', nulls: 'last'}, {field: 'id', dir: 'asc', nulls: 'first'}], true);
export const joinOrderQualifiedProgram = joinControl([
  {field: 'amount', dir: 'asc', nulls: 'last'}, {field: 'id', dir: 'asc', nulls: 'first'}], true);
const qualifiedRows = [{id: 5, amount: null}, {id: 1, amount: null},
  {id: 4, amount: -20}, {id: 2, amount: -20}, {id: 3, amount: -10}];
orderWindowSuccesses.push(...([
  ['join-independent-json', JSON.stringify(joinOrderWindowProgram), {format: 'json'}],
  ['join-sql-hidden-call', joinHidden, {}],
  ['join-alias-independent-json', JSON.stringify(joinOrderAliasProgram),
    {format: 'json', expected: aliasRows, columns: [col('id'), col('amount', nullable)]}],
  ['join-alias-priority', joinAlias, {expected: aliasRows, columns: [col('id'), col('amount', nullable)]}],
  ['join-qualified-independent-json', JSON.stringify(joinOrderQualifiedProgram),
    {format: 'json', expected: qualifiedRows, columns: [col('id'), col('amount', nullable)]}],
  ['join-qualified-input', joinQualified, {expected: qualifiedRows, columns: [col('id'), col('amount', nullable)]}],
  ['join-pipe-projected-alias', 'FROM records |> JOIN ' + joinKeys
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 |> WHERE records.id > 0'
    + ' |> SELECT records.id AS id, -records.amount AS amount'
    + ' |> ORDER BY ROW_NUMBER() OVER (ORDER BY amount NULLS LAST, id) DESC',
    {format: 'aql-text', expected: aliasRows, columns: [col('id'), col('amount', nullable)]}],
  ['join-parameter-offset', joinHidden.replace(') DESC', ') + @shift DESC') + ' LIMIT 3 OFFSET 1',
    {parameterDeclarations: {shift: number}, parameters: {shift: 7},
      expected: [{id: 1}, {id: 3}, {id: 4}]}],
  ['join-left-preserved', 'SELECT records.id AS id, keys.k AS matched FROM records LEFT JOIN '
    + '(SELECT 2 AS k UNION ALL SELECT 4 AS k) AS keys'
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 WHERE records.id > 0'
    + ' ORDER BY ROW_NUMBER() OVER (ORDER BY records.amount DESC NULLS LAST, records.id) DESC',
    {columns: [col('id'), col('matched', nullable)], expected: [
      {id: 5, matched: null}, {id: 1, matched: null}, {id: 3, matched: null},
      {id: 4, matched: 4}, {id: 2, matched: 2}]}],
  ['join-typed-empty', joinHidden, {sourceRows: [], expected: []}],
  ['join-duplicates', joinHidden, {sourceRows: [...sourceRows, {id: 2, amount: 20}],
    expected: [{id: 5}, {id: 1}, {id: 3}, {id: 4}, {id: 2}, {id: 2}]}],
] satisfies [string, string, Partial<Success>][]).map(([name, text, extra]) =>
  success(name, text, extra)));
orderWindowRefusals.push({name: 'order-window-refuse-join-projected-input',
  format: 'aql-text', expectedCode: 'ClientProgramInvalidInput',
  text: 'FROM records |> JOIN ' + joinKeys
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 |> SELECT records.id AS id'
    + ' |> ORDER BY ROW_NUMBER() OVER (ORDER BY records.amount)'});

// SELECT windows use the joined input scope without requiring QUALIFY. This
// handwritten control keeps the predicate before numbering and sorts the
// evaluated window output before publishing only the declared columns.
export const joinSelectWindowProgram = {
  version: 'actql/0.1', id: 'fixture.join_select_window',
  stages: [{id: 'capture', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
    steps: [{from: 'remote', filter: {literal: true}},
      {select: ['amount', 'id'], as: 'captured'}] as const,
    results: {source: {from: 'captured', fields: ['amount', 'id']}}},
  {id: 'main', inputs: {records: {result: {stage: 'capture', result: 'source'}}},
    steps: [{values: {schema: {k: number}, rows: [1, 2, 3, 4, 5].map(k => ({k}))}, as: 'keys'},
      {from: 'records', join: {with: 'keys', kind: 'inner',
        on: [{left: 'id', right: 'k'}], max_output_rows: 10,
        select: {amount: 'left.amount', id: 'left.id', k: 'right.k'}}, as: 'joined'},
      {filter: {gt: [{field: 'id'}, {literal: 0}]}},
      {analytic: {partition_by: [], order_by: [
        {field: 'amount', dir: 'desc', nulls: 'last'},
        {field: 'id', dir: 'asc', nulls: 'first'}], functions: {pos: {fn: 'row_number'}}}},
      {select: ['id', 'pos']},
      {sort: [{field: 'pos', dir: 'desc', nulls: 'last'}], as: 'out'}] as const,
    results: {rows: {from: 'out', fields: ['id', 'pos']}}}] as const,
  results: {answer: {from: {stage: 'main', result: 'rows'}}}};
const joinSelectRows = [{id: 5, pos: 5}, {id: 1, pos: 4}, {id: 3, pos: 3},
  {id: 4, pos: 2}, {id: 2, pos: 1}];
const joinSelectWindow = 'ROW_NUMBER() OVER (ORDER BY records.amount DESC NULLS LAST, records.id)';
const joinSelect = 'SELECT records.id AS id, ' + joinSelectWindow + ' AS pos'
  + joinFrom + 'ORDER BY pos DESC';
orderWindowSuccesses.push(...([
  ['join-select-independent-json', JSON.stringify(joinSelectWindowProgram), {format: 'json'}],
  ['join-select-sql', joinSelect, {}],
  ['join-select-pipe', 'FROM records |> JOIN ' + joinKeys
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 |> WHERE records.id > 0'
    + ' |> SELECT records.id AS id, ' + joinSelectWindow + ' AS pos |> ORDER BY pos DESC',
    {format: 'aql-text'}],
  ['join-select-scalar-parameter', joinSelect.replace(joinSelectWindow, joinSelectWindow + ' + @shift'),
    {parameterDeclarations: {shift: number}, parameters: {shift: 7},
      expected: [{id: 5, pos: 12}, {id: 1, pos: 11}, {id: 3, pos: 10},
        {id: 4, pos: 9}, {id: 2, pos: 8}]}],
  ['join-select-filter-before-numbering', joinSelect.replace('records.id > 0', 'records.id > 2'),
    {expected: [{id: 5, pos: 3}, {id: 3, pos: 2}, {id: 4, pos: 1}]}],
  ['join-select-left-preserved', 'SELECT records.id AS id, keys.k AS matched, '
    + joinSelectWindow + ' AS pos FROM records LEFT JOIN '
    + '(SELECT 2 AS k UNION ALL SELECT 4 AS k) AS keys'
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 WHERE records.id > 0 ORDER BY pos DESC',
    {columns: [col('id'), col('matched', nullable), col('pos')], expected: [
      {id: 5, matched: null, pos: 5}, {id: 1, matched: null, pos: 4},
      {id: 3, matched: null, pos: 3}, {id: 4, matched: 4, pos: 2}, {id: 2, matched: 2, pos: 1}]}],
  ['join-select-typed-empty', joinSelect, {sourceRows: [], expected: []}],
  ['join-select-duplicates', joinSelect, {sourceRows: [...sourceRows, {id: 2, amount: 20}],
    expected: [{id: 5, pos: 6}, {id: 1, pos: 5}, {id: 3, pos: 4},
      {id: 4, pos: 3}, {id: 2, pos: 2}, {id: 2, pos: 1}]}],
] satisfies [string, string, Partial<Success>][]).map(([name, text, extra]) =>
  success(name, text, {expected: joinSelectRows, columns: [col('id'), col('pos')], ...extra})));
orderWindowRefusals.push(...[
  ['join-select-sibling-alias', 'SELECT records.amount AS invented, '
    + 'ROW_NUMBER() OVER (ORDER BY invented) AS pos' + joinFrom + 'ORDER BY pos'],
  ['join-select-projected-input', 'FROM records |> JOIN ' + joinKeys
    + ' ON records.id = keys.k MAX_OUTPUT_ROWS 10 |> SELECT records.id AS id'
    + ' |> SELECT id, ROW_NUMBER() OVER (ORDER BY records.amount) AS pos |> ORDER BY pos'],
].map<FixtureRefusal>(([name, text]) => ({name: 'order-window-refuse-' + name,
  format: name.endsWith('projected-input') ? 'aql-text' : 'sql',
  expectedCode: 'ClientProgramInvalidInput', text})));
