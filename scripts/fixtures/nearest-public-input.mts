// Independent expectations and a public-Client acceptance consumer. The caller
// installs typed sources through the ordinary Host; this module never supplies
// a Catalog, checker, schema override or VecA provider.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {exercisePublicQueryInput, type FixtureRefusal, type PublicQuerySuccess} from './public-query-input.mjs';

type Row = Readonly<Record<string, unknown>>;
type Column = NonNullable<PublicQuerySuccess['columns']>[number];
type NearestResult = {answer: {rows: readonly Row[]; columns: readonly Column[]; unordered: boolean}};
type Success = PublicQuerySuccess & {results: NearestResult};
type Program = {id: string; stages: [{steps: [{values: {rows: Row[]}}, ...Row[]];
  results: {rows: {from: string; fields: string[]}}}, ...Row[]]};
type Expression = {field: string} | {property: {value: Expression; name: string}};
type Order = {field: string; dir: 'asc' | 'desc'; nulls: 'first' | 'last'};
type Exercise = Parameters<typeof exercisePublicQueryInput>;
type FixtureOptions = Pick<Exercise[2], 'requestPrefix' | 'observe'> & {directory: string};

const nearest = `NEAREST candidates AS c
  QUERY KEY (q.request_id) VECTOR q.embedding
  CANDIDATE KEY (c.item_id) VECTOR c.embedding
  METRIC dot K 2`;

export async function nearestPublicInputFixtures(directory: string) {
  const json = async <Value,>(file: string): Promise<Value> => JSON.parse(await readFile(join(directory, file), 'utf8'));
  const program = await json<Program>('common-minimal.program.json');
  const rows = await json<{neighbor: unknown}[]>('expected-rows.json');
  const {columns} = await json<{columns: [Column, Column, Column]}>('expected-schema.json');
  const keptSource = await readFile(join(directory, 'kept.ordered.aql'), 'utf8');
  // These transformations use authored independent fixtures, never product
  // output. An empty Values input retains its declared schema; omitted KEEP
  // projects only the independently specified result object.
  const emptyProgram = structuredClone(program);
  emptyProgram.id += '.empty';
  emptyProgram.stages[0].steps[0].values.rows = [];
  const result = (rows: readonly Row[], columns: readonly Column[], unordered = false): NearestResult => ({
    answer: {rows, columns, unordered},
  });
  const successes: Success[] = [
    {name: 'nearest-json-control', format: 'json', text: JSON.stringify(program),
      results: result(rows, columns, true)},
    {name: 'nearest-json-empty', format: 'json', text: JSON.stringify(emptyProgram),
      results: result([], columns)},
    {name: 'nearest-source-keep', format: 'aql-text', text: keptSource,
      results: result(rows, columns)},
    {name: 'nearest-data-source-keep', format: 'aql-text',
      text: `WITH qs AS (FROM queries) , cs AS (FROM candidates)
        FROM qs AS q |> ${nearest.replace('NEAREST candidates', 'NEAREST cs')}
        KEEP (q.note, c.label) AS neighbor |> ORDER BY neighbor.rank`,
      results: result(rows, columns)},
    {name: 'nearest-source-query-vector-expression', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest.replace('VECTOR q.embedding',
        'VECTOR IF(TRUE, q.embedding, q.embedding)')}
        KEEP (q.note, c.label) AS neighbor |> ORDER BY neighbor.rank`,
      results: result(rows, columns)},
    {name: 'nearest-source-omitted-keep', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} AS neighbor |> ORDER BY neighbor.rank`,
      results: result(rows.map(({neighbor}) => ({neighbor})), [columns[2]])},
    {name: 'nearest-source-empty', format: 'aql-text',
      text: `FROM queries AS q |> WHERE FALSE |> ${nearest}
        KEEP (q.note, c.label) AS neighbor |> ORDER BY neighbor.rank`,
      results: result([], columns)},
  ];
  // Author ordinary post-NEAREST projections from the independent machine
  // input. Do not obtain either expression names or expected rows from lowering.
  const scalar = (type: 'string' | 'number') => ({type, nullable: false});
  const memberRows = [{label: 'first', score: 1}, {label: 'second', score: 0}];
  const memberColumns = [{name: 'label', contract: scalar('string')},
    {name: 'score', contract: scalar('number')}];
  const keyRows = [{request_id: 'q1', item_id: 'a', rank: 1},
    {request_id: 'q1', item_id: 'b', rank: 2}];
  const keyColumns = [{name: 'request_id', contract: scalar('string')},
    {name: 'item_id', contract: scalar('string')},
    {name: 'rank', contract: scalar('number')}];
  const property = (value: Expression, name: string): Expression => ({property: {value, name}});
  const field = (name: string): Expression => ({field: name});
  const member = (name: string) => property(field('neighbor'), name);
  const projection = (id: string, expressions: Record<string, Expression>, ordering: Order[]) => {
    const control = structuredClone(program);
    control.id += id;
    const stage = control.stages[0];
    stage.steps.push({from: 'out', derive: expressions},
      {select: Object.keys(expressions)}, {sort: ordering, as: 'projected'});
    stage.results.rows = {from: 'projected', fields: Object.keys(expressions)};
    return JSON.stringify(control);
  };
  successes.push(
    {name: 'nearest-json-member-control', format: 'json', text: projection('.member',
      {label: field('label'), score: member('score')},
      [{field: 'score', dir: 'desc', nulls: 'last'},
        {field: 'label', dir: 'asc', nulls: 'first'}]),
    results: result(memberRows, memberColumns)},
    {name: 'nearest-source-member-case', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} KEEP (q.note, c.label) AS neighbor
        |> SELECT label, neighbor.SCORE AS score |> ORDER BY score DESC, label`,
      results: result(memberRows, memberColumns)},
    {name: 'nearest-json-key-member-control', format: 'json', text: projection('.key_members',
      {request_id: property(member('query_key'), 'request_id'),
        item_id: property(member('candidate_key'), 'item_id'), rank: member('rank')},
      [{field: 'rank', dir: 'asc', nulls: 'first'}]),
    results: result(keyRows, keyColumns)},
    {name: 'nearest-source-key-member-case', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} KEEP (q.note, c.label) AS neighbor
        |> SELECT neighbor.QUERY_KEY.REQUEST_ID AS request_id,
          neighbor.\`CaNdIdAtE_KeY\`.\`ItEm_Id\` AS item_id, neighbor.RANK AS rank
        |> ORDER BY rank`, results: result(keyRows, keyColumns)},
  );
  const refusals: FixtureRefusal[] = [
    {name: 'nearest-data-forward-candidate', format: 'aql-text',
      text: `WITH matched AS (FROM queries AS q |> NEAREST later AS c
        QUERY KEY (q.request_id) VECTOR q.embedding
        CANDIDATE KEY (c.item_id) VECTOR c.embedding METRIC dot K 2 AS neighbor)
        , later AS (FROM candidates) FROM matched`},
    {name: 'nearest-unknown-result-member', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} AS neighbor |> SELECT neighbor.MISSING`},
    {name: 'nearest-dropped-input', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} AS neighbor |> SELECT q.note`},
    {name: 'nearest-result-name-collision', format: 'aql-text',
      text: `FROM queries AS q |> ${nearest} KEEP (q.note AS neighbor) AS neighbor`},
    {name: 'nearest-unknown-alias', format: 'aql-text',
      text: `FROM missing_nearest_queries AS q |> ${nearest} AS neighbor`},
    {name: 'nearest-missing-query-key', format: 'aql-text',
      text: `FROM queries AS q |> NEAREST candidates AS c
        QUERY KEY (q.missing_key) VECTOR q.embedding
        CANDIDATE KEY (c.item_id) VECTOR c.embedding METRIC dot K 2 AS neighbor`},
  ];
  return {successes, refusals};
}

// Use this unchanged consumer with installed Local and HTTP connect options.
// observe is the existing acceptance counter boundary: acceptedRuns/sourceIo
// and, when supplied, sourceReads/sourceReadSessions. It is not a product API.
export async function exerciseNearestPublicInput(connect: Exercise[0], options: Exercise[1],
  {directory, requestPrefix, observe}: FixtureOptions) {
  const {successes, refusals} = await nearestPublicInputFixtures(directory);
  const expected = new Map(successes.map(test => [test.name, test.results.answer]));
  return exercisePublicQueryInput(connect, options, {
    requestPrefix, observe, successes, refusals,
    async completedCase({name, execution, beforeSubmit, beforeRead}) {
      if (name.startsWith('nearest-json-')) {
        assert.equal(beforeRead.sourceIo, beforeSubmit.sourceIo,
          'closed Values control must not acquire an installed source');
      }
      const before = await observe();
      const contract = expected.get(name);
      assert(contract, name);
      const result = execution.result('answer');
      const description = await result.describe();
      assert.deepEqual(description.ref, execution.ref);
      assert.equal(description.resultName, 'answer');
      assert.equal(description.serialization.format, 'jsonl');
      assert.equal(description.serialization.version, 'actql-jsonl/0.1');
      assert.deepEqual(description.columns, contract.columns);
      const reader = result.rows({signal: AbortSignal.timeout(60_000)});
      const rows = [];
      for await (const row of reader) rows.push(row);
      assert.equal(reader.state(), 'complete');
      if (contract.unordered) {
        // Sort only the test copy by the independently specified unique ranks;
        // the un-ordered JSON control promises a multiset, not delivery order.
        const rank = ({neighbor}: Row) => {
          assert(neighbor && typeof neighbor === 'object' && 'rank' in neighbor && typeof neighbor.rank === 'number');
          return neighbor.rank;
        };
        rows.sort((left, right) => rank(left) - rank(right));
      }
      assert.deepEqual(rows, contract.rows);
      assert.deepEqual(await observe(), before,
        'metadata and streamed rereads must not accept or acquire again');
    },
  });
}
