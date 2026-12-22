import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledConnectorTable, installedConnectorForTable} from
  './installed-connectors.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';

const unused = () => { assert.fail('Provider work must remain unused'); };
const driver = {kinds: ['create'], prepareRequest: unused, requestFacts: unused,
  writeOperation: unused, send: unused, project: unused, footprint: unused};
const identityProfile = () => ({
  continuation: 'actql-installed-example-effect-continuation/0.1',
  continuationBinding: 'publication_generation_cid',
  dispatch: 'actql-installed-example-effect-dispatch/0.1',
  recovery: 'actql-installed-example-effect-recovery/0.1',
  source: 'actql-installed-example-effect-source/0.1',
  targetCheck: 'actql-installed-example-effect-check/0.1',
  unit: 'actql-installed-example-effect-unit/0.1',
});
const entry = () => ({name: 'example', registration: 'example',
  revision: 'example/0.1', effect: {
    profileVersion: 'actql-installed-example-effect/0.1',
    identityProfile: identityProfile(), load: unused}});
const selected = raw => installedConnectorForTable(
  createInstalledConnectorTable([raw]), 'effect',
  {version: raw.effect.profileVersion});

test('row Effects reject raw, frozen and copied entries even with valid identity profiles', async () => {
  const raw = entry();
  const admitted = selected(raw);
  const sourceOnly = installedConnectorForTable(createInstalledConnectorTable([
    {name: 'example', source: {
      profileVersion: 'actql-installed-example-source/0.1', load: unused}},
  ]), 'source', {version: 'actql-installed-example-source/0.1'});
  for (const installation of [raw, Object.freeze(entry()),
    Object.freeze({...admitted}), Object.create(admitted), sourceOnly]) {
    await assert.rejects(createInstalledRowEffect({driver, installation}),
      {code: 'InvalidInstalledRowEffectInstallation'});
  }
  // Admission passes this check; the remaining missing creation arguments
  // are rejected independently and cannot cause provider work.
  await assert.rejects(createInstalledRowEffect({driver, installation: admitted}),
    {code: 'InvalidInstalledRowEffect'});
});
