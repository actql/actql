import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {workersFiniteArtifact} from '../../_build/workers/finite-test-runtime.mjs';

test('finite runtime metadata describes every exact audited payload byte', () => {
  const bytes = readFileSync(new URL('../../_build/workers/finite-runtime.mjs', import.meta.url));
  assert.deepEqual(workersFiniteArtifact, {
    componentCid: 'sha256:' + createHash('sha256').update(bytes).digest('hex'),
    componentBytes: bytes.length,
  });
  assert.equal(Object.isFrozen(workersFiniteArtifact), true);
  assert.doesNotMatch(bytes.toString(), /workersFiniteFixture|workers_conformance/);
});
