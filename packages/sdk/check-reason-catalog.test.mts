import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {verifyIdentity} from '../../scripts/check-canonical-json.mjs';
import {getCheckReasonCatalogInfo, getCheckReasonCatalogEntry, explainCheckReason} from './index.mjs';
// Independent fixed migration pins: not generated from this catalog.
const reasonCid = 'sha256:1aa2b591972a9cd816826b6500f62ea38f8a4f5282e016b0d1153f8bb68e0742';
const current = (JSON.parse(readFileSync(new URL('../../scripts/fixtures/check-domain-carrier-identities.json', import.meta.url), 'utf8')) as typeof import('../../scripts/fixtures/check-domain-carrier-identities.json')).checkSchemas.reason;
const previous: typeof import('../../portability/corpus/text-enumeration-identities.json') = JSON.parse(readFileSync(new URL('../../portability/corpus/text-enumeration-identities.json', import.meta.url), 'utf8'));
test('public check catalog exposes separate readonly presentation metadata without authority', () => {
  assert.equal(previous.checkSchemas.previousOriginal.reasonCid, reasonCid);
  verifyIdentity(current.body, current.cid, current.canonicalPreimage);
  assert.deepEqual(getCheckReasonCatalogInfo(), {version: 'actql-check-reason-catalog/0.1',
    revision: '2026-12-28.1', reasonSchemaCid: current.cid});
  const entry = getCheckReasonCatalogEntry('parameter_value_required')!;
  assert.equal(entry.family, 'requirement');
  assert.equal(entry.default_severity, 'info');
  assert.equal(entry.facts_schema, '#/reason_schema');
  assert.ok(Object.isFrozen(entry.presentation.variants));
  assert.throws(() => {(entry as {default_severity: string}).default_severity = 'error';}, TypeError);
  assert.equal(Object.hasOwn(entry, 'verified'), false);
  assert.equal(Object.hasOwn(entry, 'next'), false);
  for (const code of ['future_reason', 'constructor', '__proto__', null, {}]) {
    assert.equal(getCheckReasonCatalogEntry(code), undefined);
  }
});
test('catalog selection preserves specific safe advice and unknown fallbacks', () => {
  assert.deepEqual(explainCheckReason({code: 'implementation_limit', facts: {issue: 'function_lowering_unresolved'}}),
    {kind: 'known', summary: 'The expression lowerer cannot classify or support this function form.',
      hint: 'Ask the checking-context owner to review function support at the original expression; this is not a proven function-name violation.'});
  assert.equal(explainCheckReason({code: 'binding_json_invalid', facts: {document: 'private', issue: 'invalid_number'}}).kind, 'unknown');
  assert.equal(explainCheckReason({code: 'graph_operation_invalid', facts: {operation: 'subgraph', issue: 'invalid_kind'}}).kind, 'unknown');
  assert.equal((explainCheckReason({code: 'operation_parameter_invalid', facts: {domain: 'signed_milliseconds'}}) as {hint: string}).hint,
    'Supply integer milliseconds from -9007199254740991 through 9007199254740991 without negative zero, or a positive duration string.');
  assert.deepEqual(explainCheckReason({code: 'future_reason', facts: {private: 'hidden'}}),
    {kind: 'unknown', summary: 'No supported explanation is available for this reason.'});
});

test('the three signed integer rejections have distinct public explanations', () => {
  for (const [issue, summary] of [
    ['avg_int64_unsupported', 'AVG accepts NUMBER input. The supplied argument has type INT64.'],
    ['int64_to_number_unsupported', 'CAST from INT64 to NUMBER is unsupported.'],
    ['int64_to_decimal_unsupported', 'CAST from INT64 to DECIMAL is unsupported.'],
  ]) {
    const explanation = explainCheckReason({code: 'query_expression_invalid', facts: {issue}});
    assert.equal(explanation.kind, 'known');
    assert.equal(explanation.summary, summary);
  }
});

test('text-time ceiling advice distinguishes input, output and replacements', () => {
  const codes = ['text_time_input_ceiling', 'text_time_output_ceiling', 'text_time_replacement_ceiling'];
  const explanations = codes.map(code => {
    const entry = getCheckReasonCatalogEntry(code)!;
    assert.equal(entry.family, 'limit');
    assert.deepEqual(entry.locations, []);
    return explainCheckReason({code});
  });
  assert.deepEqual(explanations.map(value => value.kind), ['known', 'known', 'known']);
  assert.equal(new Set(explanations.map(value => value.summary)).size, codes.length);
});
