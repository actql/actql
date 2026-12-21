import assert from 'node:assert/strict';
import type {Client} from '@actql/node';
import type {CheckOutcome} from '@actql/sdk';
import type {FixtureRefusal, PublicQuerySuccess} from './public-query-input.mjs';

type CompletedCheck = Extract<CheckOutcome, {outcome: 'completed'}>;

// Independent values and ordered contracts; no compiler-generated oracle.
const id = {name: 'id', contract: {type: 'number', nullable: false}};
const common = {sourceReadCount: 0, sourceReadSessionCount: 0};
export const publicAqlFormatCases = Object.freeze({
  successes: Object.freeze([
    {name: 'aql-parameter', format: 'aql', text: 'SELECT @p AS id',
      parameterDeclarations: {p: {type: 'number', nullable: false}}, parameters: {p: 1},
      expected: [{id: 1}], columns: [id], ...common},
    {name: 'aql-with-pipe', format: 'aql',
      text: 'WITH records AS (SELECT 2 AS id UNION ALL SELECT 1 AS id UNION ALL SELECT 2 AS id) FROM records |> WHERE id > 0 |> SELECT id |> ORDER BY id',
      expected: [{id: 1}, {id: 2}, {id: 2}], columns: [id], ...common},
    {name: 'aql-null', format: 'aql', text: 'SELECT CAST(NULL AS FLOAT64) AS id',
      expected: [{id: null}], columns: [{name: 'id', contract: {type: 'number', nullable: true}}], ...common},
    {name: 'aql-json-control', format: 'json', text: JSON.stringify({version: 'actql/0.1',
      id: 'fixture.public_aql_format', stages: [{id: 'main', inputs: {}, steps: [
        {values: {schema: {id: id.contract}, rows: [{id: 1}]}, as: 'rows'},
      ], results: {rows: {from: 'rows', fields: ['id']}}}],
      results: {answer: {from: {stage: 'main', result: 'rows'}}}}),
      expected: [{id: 1}], columns: [id], ...common},
  ] satisfies PublicQuerySuccess[]),
  refusals: Object.freeze([
    {name: 'aql-retired-data', format: 'aql', text: 'DATA rows = SELECT 1 AS id; FROM rows |> SELECT id',
      expectedCode: 'ClientProgramInvalidInput'},
    {name: 'aql-undeclared', format: 'aql', text: 'SELECT @missing AS id',
      expectedCode: 'ClientProgramParameterUndeclared'},
  ] satisfies FixtureRefusal[]),
});


export async function exercisePublicAqlFormatCheck(client: Pick<Client, 'check'>,
  {getCheckInput, resolveCheckLocation}: Pick<typeof import('@actql/sdk'),
    'getCheckInput' | 'resolveCheckLocation'>): Promise<readonly [CompletedCheck, CompletedCheck]> {
  const source = 'SELECT @p AS id';
  const verified = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'aql',
    parameterDeclarations: {p: {type: 'number', nullable: false}}, parameters: {p: 1}});
  assert.equal(verified.outcome, 'completed');
  assert.equal(verified.report.verdict, 'verified');
  assert.deepEqual(verified.report.reasons, []);
  const verifiedInput = getCheckInput(verified, 'source');
  assert.ok(verifiedInput?.kind === 'text');
  assert.equal(verifiedInput.text, source);

  const invalidSource = 'SELECT ';
  const invalid = await client.check(invalidSource, {kind: 'text', scope: 'bound_input', format: 'aql'});
  assert.equal(invalid.outcome, 'completed');
  assert.equal(invalid.report.verdict, 'invalid');
  const reason = invalid.report.reasons.find(value => value.code === 'query_syntax_invalid');
  assert.ok(reason);
  const invalidInput = getCheckInput(invalid, 'source');
  assert.equal(resolveCheckLocation(invalid, reason.location)!.input, invalidInput);
  assert.ok(invalidInput?.kind === 'text');
  assert.equal(invalidInput.text, invalidSource);
  return [verified, invalid];
}
