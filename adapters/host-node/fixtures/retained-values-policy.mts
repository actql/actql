import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {nativeFixtureContractCid} from '../../../scripts/fixtures/native-finite-run-policy.mjs';

type TimedValues = Readonly<{
  pid: number;
  ref: {runDefinitionCid: string};
  definition: string;
  policy: string;
}>;

// The operator authors this profile before adoption. The accepted Run owns
// the actual issue time and retention bytes across both observations.
export async function assertRetainedValuesPolicy(directory: string, first: TimedValues, reopened: TimedValues) {
  assert(Number.isSafeInteger(first.pid) && Number.isSafeInteger(reopened.pid));
  assert.notEqual(first.pid, reopened.pid);
  assert.equal(typeof first.policy, 'string');
  assert.equal(reopened.policy, first.policy);
  const original = JSON.parse(first.policy);
  assert.equal(original.version, 'actql-local-run-policy-original/0.1');
  assert.equal(original.run_definition_cid, first.ref.runDefinitionCid);
  assert.equal(original.issued_at, JSON.parse(first.definition).created_at);

  const profile = JSON.parse(await readFile(join(directory, 'host', 'source', 'profile.json'), 'utf8'));
  assert.deepEqual(JSON.parse(original.profile_wire), profile);
  const {effective_retention_policy_cid: cid, ...retained} = JSON.parse(original.retention_policy_wire);
  assert.equal(retained.version, 'actql-result-retention-policy/0.1');
  assert.equal(cid, nativeFixtureContractCid(retained));
  for (const name of ['clock_contract_cid', 'retention_contract_cid', 'metadata_retention_policy_cid', 'effective_data_policy_cid']) {
    assert.match(profile[name], /^sha256:[0-9a-f]{64}$/u);
    assert.equal(retained[name], profile[name]);
  }
}
