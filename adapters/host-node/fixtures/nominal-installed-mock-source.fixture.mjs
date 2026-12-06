import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {installPreparedProjectMockSources} from '../../local-node/installed-project-mock.mjs';
import {createInstalledHostServices, retireInstalledSourceInitialization} from '../installed-host-services.mjs';

// Nominal Resource and Environment ports for the real Mock profile. No
// physical reader, Core admission, or Source authority is issued here.
export async function openNominalInstalledMockSource({moon, assertCurrent, prepareManagedModelRun}) {
  const ok = value => ({$tag: 1, _0: value});
  const initial = {}, input = {}, unit = {}, capacity = {};
  Object.assign(moon, {
    clientProgramInstalledSourceConstructionCapacity: () => ok({}),
    clientProgramComposeInstalledSourceConstructionCapacity: (quote, providers) => ok({quote, providers}),
    clientProgramInstalledSourceRetainedConstructionCapacity: quote => ok(quote),
    clientProgramTakeHostInitializationSourceCapacity(actual) {
      assert.strictEqual(actual, initial);
      return ok({_0: input, _1: unit});
    },
    clientProgramContinueInstalledSourceMaterial: () => ok(capacity),
    clientProgramRetireInstalledSourceMaterial: () => ok(true),
    clientProgramCheckEnvironmentWireConstructionCapacity: () => ({}),
    clientProgramReadCheckEnvironmentWire: () => ({}),
    clientProgramCheckEnvironmentFromWireConstructionCapacity: () => ({}),
    clientProgramCheckEnvironmentFromWire: () => ({}),
    clientProgramRowSourceRestoreRelationDeclaration() {assert.fail('No declaration restoration');},
    clientProgramRowSourceDeclarationJson() {assert.fail('No declaration projection');},
  });
  for (const name of ['ReserveInstalledSourceConstruction', 'ReconcileInstalledSourceConstruction',
    'CompleteInstalledSourceMaterial', 'BorrowInstalledSourceMaterial', 'BorrowedInstalledSourceEnvironment',
    'ReturnInstalledSourceMaterial', 'AbortUncontinuedSourceMaterial', 'BeginInstalledSourceIo',
    'ChargeInstalledSourceIo', 'MarkInstalledSourceIoTransferUncertain',
    'FinishInstalledSourceIoAfterCleanup']) moon['clientProgram' + name] = () => ok();

  const services = createInstalledHostServices({root: '/component/mock-retention', principalId: 'component',
    moon, initialPreparation: initial, assertCurrent});
  const wire = readFileSync(new URL('../../../spec/local-check-environment.json', import.meta.url), 'utf8').trimEnd();
  const declaration = {}, original = {
    declaration, wire: 'explicit-declaration', catalogue: {connection: 'fixture', queryAliases: []},
    fileBindings: [], physical: [],
    sourcePrepared: {declaration, wire: 'explicit-declaration', declared: {views: []}, environment: {wire}},
    sourceMember: {async load() {return {environmentWire: wire, connectorBindings: [], close() {}};}},
  };
  const bundle = {sources: [original], dataPath: '/component/mock-data', catalog: {fileReadDeclarations: []}};
  const profile = await installPreparedProjectMockSources({moon, installationServices: services,
    mockPreparation: {originalsForRuntime(runtime) {assert.strictEqual(runtime, moon); return bundle;}},
    sourceManaged: {assertCurrent, prepareRead() {assert.fail('No Source acquisition');}},
    baseEnvironmentWire: wire, authorizationFor: async () => ({}), readAsset() {assert.fail('No data read');},
    prepareManagedSourceRun() {assert.fail('No Source Run');},
    prepareManagedModelRun,
  }).catch(error => {throw error.primaryFailure ?? error;});
  return {profile, async close() {
    await profile.close();
    assert.equal(retireInstalledSourceInitialization(services), true);
  }};
}
