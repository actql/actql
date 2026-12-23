import assert from 'node:assert/strict';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {boundedPrimarySql} from './client-request-journal-sql.mjs';

test('selected Journal metadata envelope derives durable/inspection policy and SQL operands share one total', async () => {
  const {default: recipe} = await import('./host-journal-service-recipe.cjs');
  const selected = recipe.declareHostJournalServiceRecipe(Object.freeze({}));
  assert.equal(selected.numericalBackingClaim, false);
  const limits = selected.journal;
  assert.equal(limits.primaryExecutionLimits.maxParameterBytes,
    Math.min(limits.maxDatabaseBytes, limits.maxInspectionBytes));
  assert.equal(limits.maxRunDefinitionWireBytes, limits.primaryExecutionLimits.maxParameterBytes);
  const database = new DatabaseSync(':memory:');
  const sql = boundedPrimarySql(database,
    {maxPreparedStatements: 1, maxSqlBytes: 64, maxTotalSqlBytes: 64},
    {maxParameters: 4, maxParameterBytes: 16, maxResultRows: 1});
  try {
    const statement = sql.database.prepare('SELECT ? AS left_value, ? AS right_value');
    assert.equal(statement.get('12345678', '12345678').right_value, '12345678');
    assert.throws(() => statement.get('12345678', '123456789'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(statement.get('猫'.repeat(5), 'x').right_value, 'x');
    assert.throws(() => statement.get('猫'.repeat(5), 'xx'), {code: 'ClientRequestJournalSqlUnavailable'});
  } finally {
    database.close();
    sql.retireClosedNativeAliases();
  }
});
