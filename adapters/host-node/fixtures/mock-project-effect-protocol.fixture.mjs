// Authored public Mock fixture protocol. Importing this module performs no
// connection, source preparation, submission, publication or cleanup.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync, readFileSync} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';

const cid = /^sha256:[0-9a-f]{64}$/u;
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const json = bytes => JSON.parse(Buffer.from(bytes).toString('utf8'));

// Inspect the fixture's physical custody on the same read-only snapshot. The
// active owner is JSON. A returned owner's revision 1 body is a tombstone.
export function mockEffectInputCustody(db, resultsDirectory, ref, checkpointCid, before) {
  const payloadPath = key => {
    assert.match(key, cid);
    return join(resultsDirectory, 'payload-' + key.slice(7));
  };
  if (before === undefined) {
    const rows = db.prepare(`WITH active_owner AS MATERIALIZED (
        SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'effect_result_payload_owner' AND revision = 0
      ), original_run AS MATERIALIZED (
        SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'
      )
      SELECT h.record_key, h.revision, h.body, p.revision AS payload_revision,
        p.body AS payload_body, c.reserved_bytes, c.reserved_objects, r.record_key AS request_key
      FROM active_owner h
      JOIN actql_records p ON p.namespace = 'publication_payload' AND p.record_key = h.record_key
      JOIN actql_capacity c ON c.namespace = p.namespace AND c.reservation_key = p.record_key
      JOIN original_run r
        ON json_extract(json_extract(CAST(r.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
      WHERE json_extract(CAST(h.body AS TEXT), '$[1]') = ?
        AND json_extract(CAST(h.body AS TEXT), '$[2]') = r.record_key
        AND json_extract(CAST(h.body AS TEXT), '$[3]') = ?
      ORDER BY h.record_key`).all(ref.runDefinitionCid, ref.runDefinitionCid, checkpointCid);
    return rows.map(row => {
      const payload = json(row.payload_body);
      const request = JSON.parse(payload.request_json);
      assert.deepEqual(json(row.body), ['actql-native-effect-result-payload-owner/0.1',
        ref.runDefinitionCid, row.request_key, checkpointCid, payload.request_cid]);
      assert.equal(payload.state, 'sealed');
      assert.equal(request.material_generation_cid, row.record_key);
      assert.equal(Number(request.row_count), 2);
      assert.equal(Number(request.max_bytes), row.reserved_bytes);
      assert.equal(Number(payload.actual_bytes), row.reserved_bytes);
      const bytes = readFileSync(payloadPath(row.record_key));
      assert.equal(bytes.byteLength, row.reserved_bytes);
      assert.equal('sha256:' + digest(bytes), payload.physical_digest);
      return {key: row.record_key, revision: row.revision, bodySha: digest(row.body),
        payloadRevision: row.payload_revision, payloadSha: digest(row.payload_body),
        bytes: row.reserved_bytes, objects: row.reserved_objects, requestCid: payload.request_cid,
        requestSha: digest(payload.request_json), physicalDigest: payload.physical_digest,
        resultDefinition: request.result_definition_cid, logicalResult: request.logical_relation_cid,
        schema: request.result_schema_cid, ref, checkpointCid};
    });
  }

  assert.equal(before.length, 1);
  const [original] = before;
  assert.deepEqual(original.ref, ref);
  assert.equal(original.checkpointCid, checkpointCid);
  const record = db.prepare('SELECT record_key, revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
  const owner = record.get('effect_result_payload_owner', original.key);
  const payloadRow = record.get('publication_payload', original.key);
  assert(owner && payloadRow);
  assert.equal(owner.revision, original.revision + 1);
  assert.equal(Buffer.from(owner.body).toString('utf8'), 'retired');
  assert.equal(payloadRow.revision, original.payloadRevision + 2);
  const payload = json(payloadRow.body);
  assert.equal(payload.state, 'reclaimed');
  assert.equal(payload.request_cid, original.requestCid);
  assert.equal(digest(payload.request_json), original.requestSha);
  assert.equal(payload.physical_digest, original.physicalDigest);
  assert.equal(Number(payload.actual_bytes), original.bytes);
  assert.equal(db.prepare(`SELECT 1 FROM actql_capacity
    WHERE namespace = 'publication_payload' AND reservation_key = ?`).get(original.key), undefined);
  assert(!existsSync(payloadPath(original.key)));

  const heads = db.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'public_index' AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).all(ref.runDefinitionCid);
  assert.equal(heads.length, 1);
  const [head] = heads;
  const [headFormat, root] = json(head.body);
  assert.equal(headFormat, 'committed-publication-head-v1');
  assert.deepEqual(root.slice(0, 3), [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid]);
  assert.match(root[3], cid);
  const result = record.get('committed_result', digest(JSON.stringify([root[3], 'updates'])));
  assert(result);
  const parts = json(result.body);
  assert.deepEqual(parts.slice(0, 4), ['committed-result-record-v1', root, 'updates', original.resultDefinition]);
  assert.deepEqual(parts.slice(6, 8), [original.logicalResult, original.schema]);
  const generation = parts[12];
  assert.notEqual(generation, original.key);
  assert.deepEqual(parts.slice(18, 20), ['complete', 2]);
  const bytes = readFileSync(payloadPath(generation));
  assert.equal(bytes.byteLength, parts[20]);
  assert.equal(digest(bytes), parts[15]);
  const snapshot = row => ({key: row.record_key, revision: row.revision, bodySha: digest(row.body)});
  return {owner: snapshot(owner), payload: snapshot(payloadRow), head: snapshot(head), result: snapshot(result), generation};
}

export async function mockProjectWorkflowChecks({template = 'churn-risk-mock', variant = 'readme'} = {}) {
  assert.ok(['churn-risk-mock', 'deal-review-mock'].includes(template));
  const dealReview = template === 'deal-review-mock', multipleTargets = variant === 'multiple-targets';
  assert.ok(variant === 'readme' || multipleTargets && !dealReview ||
    ['two-models', 'two-models-whole', 'two-models-mixed', 'two-models-joined-whole', 'two-models-joined-inputs'].includes(variant) && dealReview);
  const twoModels = variant !== 'readme' && !multipleTargets;
  const {checkMultipleTargetMockRows, checkMultipleTargetMockReview, multipleTargetMockExpectedBytes} = multipleTargets
    ? await import('./mock-multiple-targets.fixture.mjs') : {};
  const C = /^sha256:[0-9a-f]{64}$/u;
  const expected = Object.freeze(dealReview ? {
    '006Acme': {changed: true, stage: 'Negotiation', next_step: 'Send revised pricing by Friday'},
    '006Globex': {changed: true, stage: 'Closed Lost', next_step: 'Revisit next fiscal year'},
  } : {
    '001Acme': {level: 'high', reason: 'falling usage and a competitor evaluation'},
    '001Globex': {level: 'high', reason: 'support tickets about pricing'},
  });
  const originalRisk = Object.freeze({'001Acme': 'low', '001Globex': 'medium'});
  const originalDeal = Object.freeze({
    '006Acme': {StageName: 'Proposal', NextStep: null},
    '006Globex': {StageName: 'Negotiation', NextStep: 'Legal review'},
  });
  function checkRows(rows) {
    if (multipleTargets) return checkMultipleTargetMockRows(rows);
    assert.equal(rows.length, 2);
    assert.deepEqual(rows.map(row => row.id).sort(), Object.keys(expected).sort());
    for (const row of rows) {
      if (dealReview) {
        assert.equal(row.review.outcome, 'ok');
        assert.deepEqual(row.review.value, expected[row.id]);
        assert.equal(row.StageName, originalDeal[row.id].StageName);
        assert.equal(row.NextStep, originalDeal[row.id].NextStep);
        if (twoModels) {
          assert.equal(row.confirmation.outcome, 'ok');
          assert.deepEqual(row.confirmation.value, {confirmed: true,
            stage: expected[row.id].stage, next_step: expected[row.id].next_step});
        }
      } else {
        assert.equal(row.risk.outcome, 'ok');
        assert.deepEqual(row.risk.value, expected[row.id]);
        assert.equal(row.active_users, row.id === '001Acme' ? '4' : '12');
      }
    }
  }

  // Independent authored oracle for the separately named joined-Unit fixture.
  // Version goldens bind the literal physical row and its declared revision.
  // Opaque authority CIDs are checked as nominal DATA, never recreated as grants.

  function checkReview(review, summary, ref) {
    assert.deepEqual(Object.keys(review).sort(), ['version', 'review_projection_cid',
      'effect_preview_cid', 'authority_scope_cid', 'approval_claims', 'authoring_context_cid',
      'redaction_policy_cid', 'sensitivity', 'retention_class', 'encryption_required',
      'displayed_scope', 'displayed_permissions', 'displayed_rows',
      'displayed_authoring_context'].sort());
    assert.equal(review.version, 'actql-review-projection/0.1');
    assert.equal(review.review_projection_cid, summary.reviewProjectionCid);
    assert.equal(review.effect_preview_cid, summary.requiredArtifact.cid);
    assert.equal(review.authority_scope_cid, ref.authorityScopeCid);
    assert.deepEqual(review.approval_claims, summary.requirements);
    assert.equal(review.sensitivity, 'restricted');
    assert.equal(review.retention_class, 'approval-evidence');
    assert.equal(review.encryption_required, true);
    if (multipleTargets) return checkMultipleTargetMockReview(review);
    assert.deepEqual(review.displayed_scope.effects.map(({kind, target, count}) =>
      ({kind, target, count})), [{kind: 'update', target: dealReview
        ? 'connector://salesforce/Opportunity' : 'connector://salesforce/Account', count: 2}]);
    assert.equal(review.displayed_rows.length, 2);
    assert.deepEqual(review.displayed_rows.map(row => row.target_row_identity).sort(),
      Object.keys(expected).sort());
    for (const row of review.displayed_rows) {
      const id = row.target_row_identity, answer = expected[id];
      assert.match(row.row_preview_cid, C);
      assert.equal(row.preview_strength, 'full_diff');
      assert.equal(row.target_guard.state, 'version');
      assert.match(row.target_guard.version_cid, C);
      assert.equal(row.before.state, 'present');
      assert.equal(row.before.value.id, id);
      if (dealReview) {
        assert.equal(row.before.value.StageName, originalDeal[id].StageName);
        assert.equal(row.before.value.NextStep, originalDeal[id].NextStep);
        const changes = {StageName: answer.stage, NextStep: answer.next_step};
        assert.deepEqual(row.intended_changes, {state: 'present', value: changes});
        assert.deepEqual(row.after, {state: 'present', value: changes});
      } else {
        assert.equal(row.before.value.Churn_Risk__c, originalRisk[id]);
        assert.equal(row.before.value.Risk_Reason__c, null);
        assert.deepEqual(row.intended_changes, {state: 'present', value: {
          Churn_Risk__c: answer.level, Risk_Reason__c: answer.reason}});
        // The original full-diff after/change omits unchanged fields. The sealed
        // review preserves that original value rather than expanding the row.
        assert.deepEqual(row.after, {state: 'present', value: {
          Churn_Risk__c: answer.level, Risk_Reason__c: answer.reason}});
      }
    }
  }
  function expectedBytes(before) {
    if (multipleTargets) return multipleTargetMockExpectedBytes(before);
    if (dealReview) {
      // Select each edit in the original authored bytes. Acme's new stage is
      // Globex's old stage; a sequential search in changed bytes would edit it twice.
      const edits = [];
      for (const id of Object.keys(expected)) {
        for (const [field, value] of Object.entries({StageName: expected[id].stage,
          NextStep: expected[id].next_step})) {
          const prior = JSON.stringify(field) + ': ' + JSON.stringify(originalDeal[id][field]);
          assert.equal(before.split(prior).length, 2);
          edits.push({start: before.indexOf(prior), length: prior.length,
            next: JSON.stringify(field) + ': ' + JSON.stringify(value)});
        }
      }
      return edits.sort((a, b) => b.start - a.start).reduce((bytes, edit) =>
        bytes.slice(0, edit.start) + edit.next + bytes.slice(edit.start + edit.length), before);
    }
    let result = before;
    for (const id of Object.keys(expected)) {
      const prior = `"Churn_Risk__c": "${originalRisk[id]}"`;
      assert.equal(result.split(prior).length, 2);
      result = result.replace(prior, '"Churn_Risk__c": "high"');
      const reason = '"Risk_Reason__c": null';
      assert.ok(result.includes(reason));
      result = result.replace(reason, '"Risk_Reason__c": ' + JSON.stringify(expected[id].reason));
    }
    return result;
  }
  return {expected, checkRows, checkReview, expectedBytes};
}

export function checkMixedApplyOutcome(value) {
  assert.equal(value.outcome, 'completed');
  assert.equal(value.report.verdict, 'verified');
  assert.equal(value.report.scope.kind, 'bound_input');
  assert.deepEqual(value.report.runnable, {verdict: 'yes', reasons: []});
  assert.deepEqual(value.report.coverage, {limits: [], unresolved: []});
  assert.deepEqual(value.report.reasons, []);
}

// Keep the original returned reference before any wait, review or close.
// Explicit filesystem/SDK ports qualify this fixture boundary without running
// a business workflow in its source-only controls.
export async function startMockProjectSource({client, template, variant, handoffPath, step,
  readProgram = readFile, writeHandoff = writeFile, save}) {
  const dealReview = template === 'deal-review-mock', multipleTargets = variant === 'multiple-targets';
  const twoModels = variant !== 'readme' && !multipleTargets;
  const source = await step('read original README program', () =>
    readProgram(multipleTargets ? 'multiple-targets.program.json' : twoModels ? 'deal-review.program.json' : dealReview ? 'deal-review.aql' : 'churn-risk.aql', 'utf8'));
  if (variant === 'two-models-mixed') {
    await step('check original mixed Apply inputs', async () => {
      checkMixedApplyOutcome(await client.check(JSON.parse(source), {kind: 'program', scope: 'bound_input'}));
    });
  }
  const execution = await step('README startSource', () =>
    client.startSource(source, {format: twoModels || multipleTargets ? 'json' : 'aql', stopBefore: 'commit'}));
  const retain = save ?? ((path, value) => writeHandoff(path, JSON.stringify(value) + '\n',
    {encoding: 'utf8', mode: 0o600, flag: 'wx'}));
  await step('retain original accepted reference before wait', () =>
    retain(handoffPath + '.started', {ref: execution.ref, template, variant}));
  return execution;
}
