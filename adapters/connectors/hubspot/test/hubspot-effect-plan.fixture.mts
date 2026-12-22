// Explicit-port recipe fixtures shared with real Common constructor checks.
import assert from 'node:assert/strict';
import {clientAdmitInstalledEffectRecipe} from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {captureHubSpotUpdateConstruction} from '../host/hubspot-effect-plan.mjs';
import {bindInstalledDeclaredUpdatePlan, installedDeclaredUpdatePlan} from '../../../host-node/installed-effect-plan.mjs';
const ok = <Value,>(value: Value) => ({$tag: 1, _0: value});
const freeze = <Value,>(value: Value) => Object.freeze(value);
type Quote = Readonly<{kind: number; input: readonly number[]; output: readonly number[]; counts: readonly (number | bigint)[]}>;
type Composition = {
  original: readonly Readonly<{_0: Quote; _1?: unknown; _2?: unknown}>[];
  finalization: Quote;
  limits: number[];
  units: bigint;
  quantum: number;
  control: number;
  host: number;
};
type Capacity = Readonly<{index: number; call: Composition}>;
type ReadExtent = Readonly<{capacity: Capacity; emptyHeaders: number; discardedProjection?: unknown}>;
type Operation = Readonly<{operation: string; extent: object}>;
type Indexed = Readonly<{operationIndex: number}>;
type SavedRequest = Readonly<{memberIndex: number; wire: string}>;
type CredentialOperation = Indexed & Readonly<{
  phase: string;
  resource?: string;
  slot?: string;
  perRow?: boolean;
  maxTargetBytes: number;
  responseExtent?: (bytes: number, body: Uint8Array, geometry?: readonly number[]) => ReadExtent;
}>;
type FixtureRecipe = Readonly<{
  memberOperations: readonly Operation[];
  rowOperations: readonly Operation[];
  credentialOperations: readonly CredentialOperation[];
  requestConstruction: Indexed;
  requestFinalization: Indexed;
  captureConstruction: Indexed;
  footprintConstruction: Indexed;
  recoveryConstruction: Indexed & Readonly<{
    inputExtent(body: string, entries: readonly SavedRequest[], memberIndex: number): Readonly<{capacities: readonly Capacity[]}>;
  }>;
}>;
export function hubSpotEffectPlanFixture() {
  const quotes: Quote[] = [], compositions: Composition[] = [], moon = {
    clientAdmitInstalledEffectRecipe,
    clientProgramHubSpotEffectConstructorCapacity(kind: number, input: readonly number[], output: readonly number[],
      counts: readonly (number | bigint)[]) {
      const value = freeze({kind, input: [...input], output: [...output], counts: [...counts]}); quotes.push(value); return value;
    },
    clientProgramHubSpotEffectRecipeCapacities(original: Composition['original'], finalization: Quote,
      limits: readonly number[], units: bigint, quantum: number, control: number, host: number) {
      assert.equal(original.length, 4); assert.equal(finalization.kind, 6); assert.equal(limits.length, 18);
      assert.equal(typeof units, 'bigint'); assert(quantum > 0);
      for (const tuple of original) {assert(tuple._0); assert.equal(tuple._1, undefined); assert.equal(tuple._2, undefined);}
      const call = {original, finalization, limits: [...limits], units, quantum, control, host}; compositions.push(call);
      return ok(Array.from({length: 8}, (_, index) => freeze({index, call})));
    },
    clientProgramInstalledOpaqueBoundaryFootprintCapacity(origin: string, account: string, units: number) {return freeze({opaqueBoundary: true, origin, account, units});},
    clientProgramInstalledEffectControlWireBound() {return ok(4096);},
    clientProgramInstalledSourceConstructionCapacity(...counts: bigint[]) {return ok(freeze({counts}));},
    clientProgramComposeInstalledSourceConstructionCapacity(original: unknown, targets: readonly unknown[]) {
      assert.equal(targets.length, 1);
      return ok(freeze({original, target: targets[0]}));
    },
    clientProgramInstalledEffectOperationDiscardedProjectionExtentPrepare(original: object, remaining: unknown) {
      return ok(freeze({...original, discardedProjection:remaining}));
    },
    clientProgramInstalledEffectOperationEmptyResponseHeadersExtentPrepare(original: Readonly<{physical: boolean}>, limit: number) {
      assert.equal(original.physical, true); return ok(freeze({...original, emptyHeaders:limit}));
    },
    clientProgramInstalledEffectOperationResponseHeadersRequire:assert.fail,
    clientProgramInstalledEffectOperationStagedExtentPrepare(initial: unknown, maximum: unknown) {return ok(freeze({initial, maximum}));},
    clientProgramInstalledEffectOperationExtentFromCapacityPrepare(operation: string, capacity: unknown, transfer: bigint, physical: boolean) {
      return ok(freeze({operation, capacity, transfer, physical}));
    },
    clientProgramInstalledEffectHostInputCaptureRecipeExtentPrepare(operation: string, capacities: readonly unknown[], ...limits: number[]) {
      assert.equal(capacities.length, 6); return ok(freeze({operation, capacities, limits}));
    },
  };
  const limits = {
    body: {maxInputBytes: 8192, maxNodes: 2000, maxDepth: 24, maxFields: 16, maxNameBytes: 256,
      maxValueNodes: 2000, maxValueTextBytes: 8192, maxComparisonWork: 20000,
      maxOutputBytes: 8192, maxOutputNodes: 2000, maxOutputDepth: 24},
    request: {maxRows: 100, maxProperties: 100, maxTraceBytes: 128,
      maxBodyBytes: 20000, maxBodyNodes: 3000, maxBodyDepth: 24},
    read: {maxResponseBytes: 30000, maxRequestBytes: 10000, maxNodes: 3000, maxDepth: 24,
      maxProperties: 100, maxNameUnits: 256, maxRows: 10, maxColumns: 10, maxCursorUnits: 256,
      maxValueNodes: 3000, maxValueTextBytes: 8192, maxOutputBytes: 10000, maxOutputNodes: 3000,
      maxOutputDepth: 24, maxRequestNodes: 3000, maxRequestDepth: 24},
    write: {maxRequestBytes: 20000, maxResponseBytes: 30000, maxNodes: 3000, maxDepth: 24, maxRows: 1},
  };
  const options = {mappings: freeze([freeze({resource: 'companies', mappingRef: 'mapping:hubspot/update.v1',
    mappingCid: 'sha256:' + 'a'.repeat(64), fields: freeze(['amount', 'tags'])})]),
    origin: 'https://hubspot.invalid', portalId: '7', objectTypeUnits: 9, metadataResources: {account: 'account', properties: 'properties'},
    credentialSite: {construction: {scope: {namespaceId: 'original', resourceOrigin: 'https://hubspot.invalid'},
      issuer: {keyId: 'original-key'}, limits: {maxSecretBytes: 256}}},
    limits, maxRecoveryBytes: 65536, inputLimits: {
      body: {maxBytes: 65536, maxNodes: 10000, maxDepth: 100},
      preview: {maxWireBytes: 1000000, maxNodes: 10000, maxDepth: 100}}};
  const prepare = captureHubSpotUpdateConstruction({moon});
  const buildOriginal = (input: Parameters<typeof prepare>[0]) => {
    const writer = freeze({kind: 'update'});
    const site = Object.freeze({});
    bindInstalledDeclaredUpdatePlan(moon, writer, site, prepare(input));
    const recipe = installedDeclaredUpdatePlan(writer, site, 64);
    assert(recipe !== undefined);
    return recipe;
  };
  const build = (input: Parameters<typeof prepare>[0]) => buildOriginal(input) as unknown as FixtureRecipe;
  return {moon, options, quotes, compositions, build, buildOriginal};
}
