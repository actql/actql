import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {createWorkersFiniteRuntime, workersFiniteArtifact} from '../../_build/workers/finite-test-runtime.mjs';
import {finiteOriginalMaterials} from './finite-runtime-fixture.mjs';

import {exerciseWorkersFinitePackage} from '../../scripts/fixtures/workers-finite-package-acceptance.mjs';

test('finite runtime metadata describes every exact audited payload byte', () => {
  const bytes = readFileSync(new URL('../../_build/workers/finite-runtime.mjs', import.meta.url));
  assert.deepEqual(workersFiniteArtifact, {
    componentCid: 'sha256:' + createHash('sha256').update(bytes).digest('hex'),
    componentBytes: bytes.length,
  });
  assert.equal(Object.isFrozen(workersFiniteArtifact), true);
  assert.doesNotMatch(bytes.toString(), /workersFiniteFixture|workers_conformance/);
});

test('finite runtime keeps original Run identity across a separate compiled link unit', async () => {
  for (const rows of [[], [{id: 3}, {id: null}, {id: 3}, {id: 1}]]) {
    const input = finiteOriginalMaterials({rows, nullable: true});
    const result = await exerciseWorkersFinitePackage(createWorkersFiniteRuntime, input);
    assert.deepEqual(result.rows, rows);
    assert.equal(result.measurement.rowCount, rows.length);
    assert.deepEqual(result.measurement.columnNullRows, [rows.length ? 1 : 0]);
  }
});

test('finite runtime does not accept a replacement runtime in authorization options', () => {
  const input = finiteOriginalMaterials();
  const assembly = createWorkersFiniteRuntime(0, input.configuration);
  assert.throws(() => assembly.createAuthorizationGate(
    {runtime: {}} as unknown as Parameters<typeof assembly.createAuthorizationGate>[0]),
    /InvalidWorkersFiniteAuthorizationOptions/);
  assert.throws(() => createWorkersFiniteRuntime(0.5, input.configuration),
    /Invalid physical hash seed/);
  assert.equal(typeof assembly.core.remoteBundleControl.prepare, 'function');
});
