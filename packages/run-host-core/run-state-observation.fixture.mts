// Complete a portable candidate through the actual original Run journal.
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../../adapters/host-common/runtime-core.mjs';
import {openClientRequestJournal} from '../../adapters/host-node/client-request-journal.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {validRunState} from '../client-wire/index.mjs';
import {privateRunDefinition, requestFields} from './index.mjs';

export async function originalRunStateObservations(
  t: TestContext,
  request: Parameters<typeof requestFields>[0],
  definition: Parameters<typeof privateRunDefinition>[0],
) {
  const scratch = await createOwnedScratch({parent: fileURLToPath(new URL(
    '../../_build/run-host-state-observations/', import.meta.url)),
  prefix: 'original-', label: 'Run Host original state observation'});
  const journal = openClientRequestJournal(scratch.path);
  let reader: DatabaseSync | undefined;
  t.after(() => {
    try { reader?.close(); } finally { journal.close(); }
    scratch.passed();
  });
  const control = runtimeCore(moon).publicationControl;
  const fields = requestFields(request);
  const identity = moon.clientRequestAdmitRecord(fields.authorityScopeCid,
    fields.requestId, fields.programDefinitionCid, fields.parameterValuesCid,
    fields.callerInputIntentCid, fields.logicalRequestScopeCid, fields.intentFingerprintCid);
  assert(identity);
  const original = privateRunDefinition(definition);
  const admitted = control.admit('run_definition', original.wire,
    {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 64});
  // This acceptance supplies no retained Submission or epoch route.
  const requestControl = moon as Parameters<typeof journal.acceptDefinition>[2];
  const ref = journal.acceptDefinition(identity, {namespaceId: 'portable-state',
    runDefinition: admitted, resultNames: ['answer'],
    // Lookup retention is independent of the unchanged Run execution interval.
    lookupExpiresAt: '2099-01-01T00:00:00.000Z'},
    requestControl, control).ref;
  const originalReader = new DatabaseSync(join(scratch.path, 'client-requests.sqlite3'), {readOnly: true});
  reader = originalReader;
  return Object.freeze({publish(candidateWire: string) {
    const candidate: unknown = JSON.parse(candidateWire);
    assert(candidate && typeof candidate === 'object');
    assert.equal(Object.hasOwn(candidate, 'revision'), false);
    assert.equal(validRunState(candidate), false, 'An unpublished candidate is not a public observation');
    const frame = journal.lookupRunDefinition(ref, moon, control);
    assert(frame);
    const completed: unknown = JSON.parse(journal.publishRunState(frame, candidate, moon, control));
    assert(completed && typeof completed === 'object' && 'revision' in completed);
    const saved = originalReader.prepare(`SELECT state_revision, state_observation_key FROM client_requests
      WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`)
      .get(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid);
    assert(saved);
    assert.equal(completed.revision, saved.state_revision);
    assert.equal(typeof saved.state_observation_key, 'string');
    const facts = (value: object) => Object.fromEntries(Object.entries(value)
      .filter(([key]) => !['revision', 'control'].includes(key)));
    assert.deepEqual(facts(completed), facts(candidate), 'Keep the same original candidate facts');
    return completed;
  }});
}
