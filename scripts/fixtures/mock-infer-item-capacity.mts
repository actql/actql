import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

export const mockInferItemCases = [
  {name: 'plain-1', count: 1, join: false, maxItems: null, sent: 1},
  {name: 'plain-100', count: 100, join: false, maxItems: null, sent: 100},
  {name: 'join-100', count: 100, join: true, maxItems: null, sent: 100},
  {name: 'plain-101', count: 101, join: false, maxItems: null, sent: 101},
  {name: 'join-101', count: 101, join: true, maxItems: null, sent: 101},
  {name: 'plain-400', count: 400, join: false, maxItems: null, sent: 400},
  {name: 'join-400', count: 400, join: true, maxItems: null, sent: 400},
  {name: 'plain-1000', count: 1000, join: false, maxItems: null, sent: 1000},
  {name: 'join-1000', count: 1000, join: true, maxItems: null, sent: 1000},
  {name: 'plain-1001', count: 1001, join: false, maxItems: null, sent: 0},
  {name: 'join-1001', count: 1001, join: true, maxItems: null, sent: 0},
  {name: 'plain-max-items', count: 101, join: false, maxItems: 100, sent: 0},
  {name: 'join-max-items', count: 101, join: true, maxItems: 100, sent: 0},
] as const;

const idAt = (index: number) => '001Probe' + String(index + 1).padStart(5, '0');

export async function prepareMockInferItemCase(project: string, value: typeof mockInferItemCases[number]) {
  const fixtureRows = Array.from({length: value.count}, (_, index) => ({
    id: idAt(index), notes: 'usage', active_users: '1', trend: 'down',
  }));
  if (value.join) {
    const file = join(project, 'mock/data.json');
    const original = JSON.parse(await readFile(file, 'utf8'));
    original.salesforce.Account.rows = fixtureRows.map(row => ({
      id: row.id, name: 'Fixture Account', description: row.notes,
      Churn_Risk__c: 'low', Risk_Reason__c: null,
    }));
    original.snowflake.usage_30d.rows = fixtureRows.map(row => ({
      account_id: row.id, active_users: 1, trend: row.trend,
    }));
    await writeFile(file, JSON.stringify(original));
  }
  if (value.join && value.maxItems === null) {
    return {format: 'aql' as const, text:
      'SELECT a.id AS id, a.description AS notes, u.active_users, u.trend ' +
      'FROM salesforce.accounts AS a JOIN snowflake.usage_30d AS u ON a.id = u.account_id' +
      '\n|> INFER `model-task:churn-risk.v1` INPUT (notes, active_users, trend) AS risk' +
      '\n|> RESULT updates;'};
  }
  const inputs = value.join ? {accounts: {connector: 'salesforce', resource: 'Account'},
    usage: {connector: 'snowflake', resource: 'usage_30d'}} : {};
  const prefix = value.join ? {from: 'accounts', join: {with: 'usage', kind: 'inner',
    on: [{left: 'id', right: 'account_id'}],
    select: {id: 'left.id', notes: 'left.description', active_users: 'right.active_users', trend: 'right.trend'}}}
    : {values: {schema: {
      id: {type: 'string', nullable: false}, notes: {type: 'string', nullable: false},
      active_users: {type: 'int64', nullable: false}, trend: {type: 'string', nullable: false},
    }, rows: fixtureRows}};
  const fields = ['id', 'outcome', 'value'];
  // Use the existing structured author guard, and feed VALUES directly to
  // INFER to avoid the SQL projection's synthetic post-Model key join.
  return {format: 'json' as const, text: JSON.stringify({
    version: 'actql/0.1', id: 'fixture.mock_infer_item_capacity',
    stages: [{id: 'main', inputs, steps: [
      {...prefix, as: 'seed'}, {assert_rows: {unique_by: ['id']}},
      {infer: {contract: 'model-task:churn-risk.v1', key: 'id',
        ...(value.maxItems === null ? {} : {max_items: value.maxItems}),
        input: {notes: {field: 'notes'}, active_users: {field: 'active_users'}, trend: {field: 'trend'}}}, as: 'inferred'},
      {from: 'inferred', select: fields, as: 'out'},
    ], results: {rows: {from: 'out', fields}}}],
    results: {updates: {from: {stage: 'main', result: 'rows'}}},
  })};
}

export function assertMockInferItemRows(rows: Array<Record<string, unknown>>, count: number) {
  const actual = rows.map(row => (row.risk ?? {
    input_key: {id: row.id}, outcome: row.outcome, value: row.value,
  }) as {input_key: {id: string}});
  actual.sort((a, b) => a.input_key.id.localeCompare(b.input_key.id));
  assert.deepEqual(actual, Array.from({length: count}, (_, index) => ({
    input_key: {id: idAt(index)}, outcome: 'ok', value: {level: 'low', reason: 'stable usage'},
  })));
}

export function mockInferItemJournal(project: string) {
  const database = new DatabaseSync(join(project, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const count = database.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
    function rows(namespace: string): number {
      const value = count.get(namespace)?.n;
      assert.equal(typeof value, 'number');
      return value as number;
    }
    return {runs: rows('client_runs'), publications: rows('public_index'),
      decisions: rows('client_run_execution_decisions'), entries: rows('client_model_call_originals'),
      settlements: rows('client_model_call_settlements')};
  } finally { database.close(); }
}
