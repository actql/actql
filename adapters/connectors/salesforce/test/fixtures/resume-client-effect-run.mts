// A fresh process recovers the accepted shared Run, never a fixture Plan.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import * as generatedMoon from '../../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {installNodeClientEffectRun} from '../../../../host-node/fixtures/retired-client-effect-run.fixture.mjs';
import {openClientRequestJournal} from '../../../../host-node/client-request-journal.mjs';
import {runCapturedEffectComputation} from '../../../../host-node/entry.mjs';
import {checked} from '../../../../host-common/runtime-result.mjs';

import type {EffectMilliseconds, ResumeEffectInput} from '../effect-run.integration.test.mjs';

type EffectRuntime = Parameters<typeof installNodeClientEffectRun>[0]['moon'];
const moon = generatedMoon as typeof generatedMoon & EffectRuntime;
const input: ResumeEffectInput = JSON.parse(readFileSync(0, 'utf8'));
const environment = moon.clientProgramCheckEnvironment(input.environmentWire,
  JSON.parse(input.environmentWire).evidence_bundle_cid,
  false, false, true, false, false, false, false);
assert.ok(environment);
const prepared = moon.clientProgramEffectPreparationReady(
  moon.clientProgramPrepareEffectComputationWithParameters(input.document,
    'json', environment, undefined, []));
assert.ok(prepared);
const installedContracts = checked(moon.clientPrepareInstalledSequenceContracts(
  input.registry, input.values, undefined, undefined));
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const journal = openClientRequestJournal(input.directory);
let captures = 0;
try {
  const host = installNodeClientEffectRun({moon, journal,
    authorizeRequest: async () => ({executionContextCid: cid('a'),
      hostPolicyCid: cid('b'), createdAt: '2026-09-26T00:00:00.000Z',
      expiresAt: '2098-01-01T00:00:00.000Z'}),
    authorizeRunStart: async () => true,
    async execute({owner}) {
      captures++;
      const setup = moon.clientProgramOpenSourceFreeLocalEffectHost(
        owner, installedContracts, input.values, 1n as EffectMilliseconds,
        0n as EffectMilliseconds, 0n as EffectMilliseconds, 0n as EffectMilliseconds, undefined, undefined);
      assert.ok(setup);
      const execution = await runCapturedEffectComputation(setup);
      await execution.close();
      assert.equal(execution.cleanupPending(), false);
    },
  });
  const handle = await host.accept({prepared, authorityScopeCid: cid('a'),
    requestId: input.requestId, namespaceId: 'namespace-a', principalId: 'caller',
    connection: {mode: 'local', owner: 'local', consentRefs: [], runners: []}, lookupExpiresAt: '2099-01-01T00:00:00.000Z'});
  const result = await host.start(handle);
  process.stdout.write(JSON.stringify({kind: result.kind, captures, ref: result.ref}));
} finally { journal.close(); }
