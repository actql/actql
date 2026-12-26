import test from 'node:test';
import type {WireConnection, WireSubmissionRef} from './index.js';
import assert from 'node:assert/strict';
import {validSubmissionOutcome, validStoredSubmissionOutcome, validSubmissionLookup} from './index.mjs';
import {submissionCheckWireCorpus} from '../../scripts/fixtures/submission-check-wire-corpus.mjs';

// Independent negative-response fixture; neither Host nor SDK produces it.
const submissionRef: WireSubmissionRef = {epoch: {version: 'actql-submission-epoch/0.1',
  authorityScopeCid: 'sha256:' + 'a'.repeat(64), epochNonce: 'b'.repeat(64),
  notBefore: 1, expiresAt: 2, authenticator: 'c'.repeat(64)}, nonce: 'original'};
const intentCid = 'sha256:' + 'd'.repeat(64);
const observation = {version: 'actql-check-outcome/0.1',
  reason_schema_cid: 'sha256:b76465d38c3fdd2a24ad3c42a5ad04e9aa5fcad23dd2d834019c3d04d7d060f4',
  outcome_schema_cid: 'sha256:cc69bc07407ad96d74916e2c51f74ddddda24e60a267bccd2f13fcc3d56eb463',
  outcome: 'completed', report: {context_ref: 'ctx:independent', scope: {kind: 'bound_input'},
    runnable: {verdict: 'no', reasons: [{code: 'query_syntax_invalid'}]},
    verdict: 'invalid', inputs: [{document_id: 'source', kind: 'text',
      revision: 'rev:' + '4'.repeat(64), byte_length: 6}],
    reasons: [{code: 'query_syntax_invalid', location: {kind: 'text', document_id: 'source',
      revision: 'rev:' + '4'.repeat(64), start_byte: 6, end_byte: 6, precision: 'exact'}}],
    requirements: [], coverage: {limits: [], unresolved: []}}};

for (const kind of ['not_accepted', 'preparation_failed']) {
  test(`submission checking is transient, not stored or reference-only ${kind}`, () => {
    const base = {kind, submissionRef, intentCid,
      problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'}};
    const response = {...base, checkObservation: observation};
    assert.equal(validSubmissionOutcome(response, {} as WireConnection, submissionRef, intentCid), true);
    assert.equal(validStoredSubmissionOutcome(base, submissionRef, intentCid), true);
    assert.equal(validStoredSubmissionOutcome(response, submissionRef, intentCid), false,
      '[check-mutation:submission-check-persistence]');
    assert.equal(validSubmissionLookup(base, {} as WireConnection, submissionRef), true);
    assert.equal(validSubmissionLookup(response, {} as WireConnection, submissionRef), false);
    const malformed = structuredClone(response);
    malformed.checkObservation.report.reasons[0].location.revision = 'rev:' + '5'.repeat(64);
    assert.equal(validSubmissionOutcome(malformed, {} as WireConnection, submissionRef, intentCid), false,
      '[check-mutation:submission-check-semantic]');
  });
}

test('query alias absence wire enforces independent closed facts and current pins', () => {
  const cases = submissionCheckWireCorpus.filter(entry => /query alias absence|previous .* schema/u.test(entry.name));
  assert.equal(cases.length, 9);
  for (const entry of cases) {
    const response = {...entry.value, submissionRef, intentCid};
    assert.equal(validSubmissionOutcome(response, {} as WireConnection, submissionRef, intentCid), entry.expected,
      entry.name + ' [check-mutation:namespace-wire]');
    assert.equal(validStoredSubmissionOutcome(response, submissionRef, intentCid), false);
  }
});

test('current submission checking refuses the previous outcome pin and absent runnable facts', () => {
  const base = {kind: 'not_accepted', submissionRef, intentCid,
    problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'}};
  const current = () => ({...base, checkObservation: structuredClone(observation)});
  assert.equal(validSubmissionOutcome(current(), {} as WireConnection, submissionRef, intentCid), true);
  type Report = Omit<typeof observation.report, 'runnable'> & {
    runnable?: typeof observation.report.runnable | null};
  type Check = Omit<typeof observation, 'report'> & {report: Report};
  for (const change of [
    value => {value.outcome_schema_cid = 'sha256:8963bb2355a4bd563f01695dcc7fc2900b15a219d7afd56375e127322bf9e03a';},
    value => {delete value.report.runnable;},
    value => {value.report.runnable = undefined;},
    value => {value.report.runnable = null;},
    value => {
      const {runnable, ...report} = value.report;
      value.report = Object.assign(Object.create({runnable}), report);
    },
  ] satisfies ((value: Check) => void)[]) {
    const response = current();
    change(response.checkObservation);
    assert.equal(validSubmissionOutcome(response, {} as WireConnection, submissionRef, intentCid), false);
    assert.equal(validStoredSubmissionOutcome(response, submissionRef, intentCid), false);
  }
});

test('volatile Run admission is scoped to the connection and cannot be a stored durable reply', () => {
  const selected: WireConnection = {mode: 'local', owner: 'local', consentRefs: [], runners: [], durability: 'volatile'};
  const ready = {kind: 'ready', submissionRef, intentCid, admission: {
    ref: {namespaceId: 'scope', authorityScopeCid: submissionRef.epoch.authorityScopeCid,
      runDefinitionCid: 'sha256:' + 'e'.repeat(64)}, durability: 'volatile', revision: 1,
  }};
  assert.equal(validSubmissionOutcome(ready, selected, submissionRef, intentCid), true);
  assert.equal(validSubmissionLookup(ready, selected, submissionRef), true);
  assert.equal(validStoredSubmissionOutcome(ready, submissionRef, intentCid), false);
  for (const connection of [{...selected, durability: 'durable'},
    {...selected, mode: 'remote', owner: 'remote', durability: 'durable'}] as const) {
    assert.equal(validSubmissionOutcome(ready, connection, submissionRef, intentCid), false);
    assert.equal(validSubmissionLookup(ready, connection, submissionRef), false);
  }
});
