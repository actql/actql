import assert from 'node:assert/strict';
import type {CheckOutcome, Client} from '@actql/sdk';

type Location = {document_id: 'source'; kind: 'text'; precision: 'exact'; start_byte: number; end_byte: number}
  | {document_id: 'program' | 'parameters'; kind: 'structured'; pointer: string};
type Diagnostic = {code: string; facts?: unknown; location?: Location};
type Case = {name: string; diagnostic: Diagnostic} & (
  {source: string; parameters?: {n: string | null}} | {program: Record<string, unknown>});

const span = (start_byte: number, end_byte: number): Location =>
  ({document_id: 'source', kind: 'text', precision: 'exact', start_byte, end_byte});
const pointer = (document_id: 'program' | 'parameters', field: string): Location =>
  ({document_id, kind: 'structured', pointer: field});
const program = {version: 'actql/0.1', id: 'public-diagnostics', stages: [], results: {}};

const cases: readonly Case[] = [
  {name: 'function argument type', source: 'SELECT UPPER(1)',
    diagnostic: {code: 'expression_type_mismatch', facts: {expected_type: 'string'}}},
  {name: 'function arity', source: 'SELECT UPPER()',
    diagnostic: {code: 'query_expression_invalid', facts: {issue: 'invalid_arguments'}, location: span(7, 14)}},
  {name: 'invalid window frame', source: 'SELECT SUM(1) OVER (ROWS BETWEEN 2 FOLLOWING AND 1 PRECEDING)',
    diagnostic: {code: 'program_invalid'}},
  {name: 'nonpositive LIMIT', source: 'SELECT 1 LIMIT 0',
    diagnostic: {code: 'query_syntax_invalid', location: span(15, 15)}},
  {name: 'unfinished expression', source: 'SELECT 1 +',
    diagnostic: {code: 'query_syntax_invalid', location: span(10, 10)}},
  {name: 'parameter has another type', source: 'SELECT @n', parameters: {n: 'wrong'},
    diagnostic: {code: 'supplied_value_type_mismatch', facts: {actual_type: 'string', expected_type: 'number', parameter: 'n'},
      location: pointer('parameters', '/n')}},
  {name: 'parameter forbids null', source: 'SELECT @n', parameters: {n: null},
    diagnostic: {code: 'supplied_value_type_mismatch', facts: {actual_type: 'null', expected_type: 'number', parameter: 'n'},
      location: pointer('parameters', '/n')}},
  {name: 'JSON Program id type', program: {...program, id: 12},
    diagnostic: {code: 'program_structure_invalid', facts: {issue: 'wrong_type'}, location: pointer('program', '/id')}},
  {name: 'JSON Program version', program: {...program, version: 'unsupported-version'},
    diagnostic: {code: 'program_structure_invalid', facts: {issue: 'invalid_structure'}, location: pointer('program', '/version')}},
  {name: 'JSON Program stages null', program: {...program, stages: null},
    diagnostic: {code: 'program_structure_invalid', facts: {issue: 'unexpected_null'}, location: pointer('program', '/stages')}},
];

export async function exercisePublicCheckDiagnostics(client: Pick<Client, 'check'>,
  inputFor: (outcome: CheckOutcome, documentId: string) => {revision: string} | undefined) {
  for (const fixture of cases) {
    const outcome = 'source' in fixture
      ? await client.check(fixture.source, {kind: 'text', scope: 'bound_input', format: 'sql',
        ...(fixture.parameters && {parameters: fixture.parameters,
          parameterDeclarations: {n: {type: 'number', nullable: false}}})})
      : await client.check(fixture.program, {kind: 'program', scope: 'bound_input'});
    assert.equal(outcome.outcome, 'completed', fixture.name);
    assert.equal(outcome.report.verdict, 'invalid', fixture.name);
    assert.deepEqual(outcome.report.coverage, {limits: [], unresolved: []}, fixture.name);
    assert.equal(outcome.report.reasons.length, 1, fixture.name);
    const [reason] = outcome.report.reasons;
    assert(reason, fixture.name);
    const expected = fixture.diagnostic;
    assert.equal(reason.code, expected.code, fixture.name);
    assert.deepEqual(reason.facts, expected.facts, fixture.name);
    if (expected.location) {
      const original = inputFor(outcome, expected.location.document_id);
      assert(original, fixture.name);
      assert.deepEqual(reason.location, {...expected.location, revision: original.revision}, fixture.name);
    }
  }
}
