import {createRequire} from 'node:module';
import {types as nodeTypes} from 'node:util';
import {effectLedgerImplementationBounds} from './effect-ledger-implementation-bounds.mjs';

type Operation = Readonly<{operation: string; extent: object}>;
type CapturedCallback = (...args: never[]) => unknown;
type Construction = Readonly<{operationIndex: number; inputExtent?: CapturedCallback}>;
type OwnedConstruction = Readonly<{receiver: object; method: CapturedCallback; capacity: object}>;
type SavedControlCodec = Readonly<{maxEntryBytes: number; maxResponseBytes?: number; fallbackCapacity: object}>;
type CredentialOperation = Readonly<{
  phase: string;
  operationIndex: number;
  maxRequestBytes: number;
  maxResponseBytes: number;
  maxTargetBytes?: number;
  perRow?: boolean;
  slot?: string;
  resource?: string;
  responseExtent?: CapturedCallback;
  discardResponseProjection?: true;
}>;
type OwnedReadOperation = Readonly<{phase: string; operationIndex: number}>;
type PhysicalWrite = Readonly<{operationIndex: number; transferBytes: bigint;
  inputExtent?: (bytes: number, requestUnits: number) => unknown}>;
export type InstalledEffectPlanRecipe = Readonly<{
  memberOperations: readonly Operation[];
  rowOperations: readonly Operation[];
  controlsPerRow?: object;
  savedControlCodec?: SavedControlCodec;
  requestConstruction?: Construction;
  requestFinalization?: Readonly<{operationIndex: number}>;
  captureConstruction?: Construction;
  recoveryConstruction?: Construction;
  footprintConstruction?: Construction;
  grantConstruction?: OwnedConstruction;
  projectConstruction?: OwnedConstruction;
  credentialOperations?: readonly CredentialOperation[];
  ownedReadOperations?: readonly OwnedReadOperation[];
  physicalWrite?: PhysicalWrite;
}>;

const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;

export {fail as rejectInstalledEffectPlan, text as installedEffectPlanText};

const requireRecipeRuntime = createRequire(import.meta.url);

const recipeHost = Object.freeze({
  isProxy: nodeTypes.isProxy,
  isAsyncFunction: nodeTypes.isAsyncFunction,
  refuse: () => fail('InvalidInstalledEffectPlanRecipe'),
});

export function captureInstalledEffectPlanRecipe(recipe: object, maxOperations: number): InstalledEffectPlanRecipe;
export function captureInstalledEffectPlanRecipe(recipe: unknown, maxOperations: number): InstalledEffectPlanRecipe | undefined;
export function captureInstalledEffectPlanRecipe(recipe: unknown, maxOperations: number): InstalledEffectPlanRecipe | undefined {
  // Loading the recipe adapter alone does not start the compiled Host runtime.
  const {clientAdmitInstalledEffectRecipe} = requireRecipeRuntime(
    '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  ) as typeof import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  return clientAdmitInstalledEffectRecipe(recipe, maxOperations,
    effectLedgerImplementationBounds.maxEntryBytes, effectLedgerImplementationBounds.maxResponseBytes, recipeHost);
}

// Select immutable recipe DATA only. A slot cannot issue a grant, make an
// observation current, share another slot's token or enlarge its bounds.
export function selectInstalledEffectCredentialOperation(recipe: InstalledEffectPlanRecipe | undefined, phase: string,
  slot?: string): CredentialOperation | undefined {
  return recipe?.credentialOperations?.find(entry => entry.phase === phase && entry.slot === slot);
}

type WriteBranchPreview = Readonly<{before?: Readonly<{state: string}>; target_guard?: Readonly<{state: string}>}>;

// The caller supplies the already admitted original Preview row.
export function selectInstalledEffectWriteBranch(recipe: InstalledEffectPlanRecipe | undefined, kind: string,
  previewRow: WriteBranchPreview | undefined): CredentialOperation | undefined {
  if (selectInstalledEffectCredentialOperation(recipe, 'write', 'absent') === undefined) return undefined;
  const presence = previewRow?.before?.state;
  const guard = previewRow?.target_guard?.state;
  if (kind !== 'upsert' || (presence === 'absent' ? guard !== 'not_applicable'
      : presence !== 'present' || guard !== 'version')) fail('InvalidInstalledEffectWriteBranch');
  const selected = selectInstalledEffectCredentialOperation(recipe, 'write', presence);
  if (selected === undefined) fail('InvalidInstalledEffectWriteBranch');
  return selected;
}

// A composed generic owner keeps its original codec and full control quote.
export function installedEffectSavedControlEntryLimit(recipes: readonly (InstalledEffectPlanRecipe | undefined)[]) {
  return Math.max(...recipes.map(recipe => recipe?.savedControlCodec?.maxEntryBytes ??
    effectLedgerImplementationBounds.maxEntryBytes));
}
export function installedEffectSavedControlResponseLimit(recipes: readonly (InstalledEffectPlanRecipe | undefined)[]) {
  return Math.max(...recipes.map(recipe => recipe?.savedControlCodec?.maxResponseBytes ??
    effectLedgerImplementationBounds.maxResponseBytes));
}
export function installedEffectRecipeForControlEntryLimit(recipe: InstalledEffectPlanRecipe | undefined, maxEntryBytes: number,
  maxResponseBytes: number = effectLedgerImplementationBounds.maxResponseBytes): InstalledEffectPlanRecipe | undefined {
  const codec = recipe?.savedControlCodec;
  return codec !== undefined && (maxEntryBytes > codec.maxEntryBytes ||
    maxResponseBytes > (codec.maxResponseBytes ?? effectLedgerImplementationBounds.maxResponseBytes))
    ? Object.freeze({...recipe!, controlsPerRow: recipe!.savedControlCodec!.fallbackCapacity}) : recipe;
}
