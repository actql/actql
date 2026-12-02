import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readHistoricalJson, type JsonValue} from '../historical-json.mjs';
import type {Schema} from '../google-scalar-expression-contract.mjs';

type JsonObject = {[key: string]: JsonValue};
type ExpressionContract = JsonObject & {laws: JsonObject; grammar_sha256: string};
type ContractHistory = {contracts: {id: string; cid: string; body: JsonValue}[]};
type Preimage = {canonical: string; cid: string};

type History = ContractHistory & {
  source_revision: string;
  source_revision_kind: string;
  recovery_revision: string;
  source_tree: string;
  expression_fragments: {cases: (Preimage & {id: string; body: JsonValue; bytes: number})[]};
  ordered_fragment: {preimages: (Preimage & {id: string})[]} & JsonObject;
  policy_candidates: {body: JsonValue; expected_cid: string};
};

type RetainedPreimages = {
  source_revision: string;
  expression_contract_cid: string;
  sources: {source: string; body: JsonValue; cid: string}[];
  identity_envelopes: {name?: string; envelope: JsonValue; canonical: string; expected_cid: string}[];
};

export function canonical(value: JsonValue): string {
  if (Array.isArray(value)) return '[' + value.map(canonical).join(',') + ']';
  if (value !== null && typeof value === 'object') {
    return '{' + Object.keys(value).sort().map(key =>
      JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}';
  }
  return JSON.stringify(value);
}

export const cid = (value: JsonValue) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');

export function readHistory(path: string): History {
  return readHistoricalJson(path) as History;
}

export function readPreimages(path: string): RetainedPreimages {
  return readHistoricalJson(path) as RetainedPreimages;
}

export function readContractBodies(path: string) {
  return contractBodies(readHistoricalJson(path) as ContractHistory);
}

export function contractBodies(history: ContractHistory): JsonObject & {expression_contract: ExpressionContract} {
  const bodies = Object.fromEntries(history.contracts.map(item => [item.id, item.body]));
  return {...bodies, expression_contract: bodies.expression_contract as ExpressionContract,
    program_schema: bodies.program_schema};
}

// Compare original JSON bodies independently of the expression generators.
export function removeClosedAlternatives(
  value: JsonValue,
  names: ReadonlySet<string>,
  check: (name: string, body: Schema) => void,
): JsonValue {
  if (Array.isArray(value)) return value.map(child => removeClosedAlternatives(child, names, check));
  if (value === null || typeof value !== 'object') return value;
  const result = Object.fromEntries(Object.entries(value).map(([key, child]) =>
    [key, removeClosedAlternatives(child, names, check)]));
  if (Array.isArray(result.oneOf)) {
    result.oneOf = (result.oneOf as (JsonValue & Schema)[]).filter(shape => {
      const name = shape.properties?.op?.const ?? (shape.required?.length === 1 ? shape.required[0] : null);
      if (typeof name !== 'string' || !names.has(name)) return true;
      const node = Boolean(shape.properties?.op);
      const body = shape.properties?.[node ? 'body' : name];
      assert.ok(body, name);
      assert.equal(shape.additionalProperties, false);
      assert.deepEqual(shape.required, node ? ['op', 'body'] : [name]);
      check(name, body);
      return false;
    });
  }
  return result;
}

export function withoutExpressionLaws(expression: ExpressionContract, names: ReadonlySet<string>,
  previousGrammar: string, remove: (value: JsonValue) => JsonValue): ExpressionContract {
  const before = remove(expression) as ExpressionContract;
  for (const name of names) {
    assert.ok(expression.laws[name]);
    delete before.laws[name];
  }
  before.grammar_sha256 = previousGrammar;
  return before;
}
