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

export type RecipeAdmissionRuntime = Pick<
  typeof import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
  'clientAdmitInstalledEffectRecipe'>;

export function captureInstalledEffectRecipeRuntime(moon: object): RecipeAdmissionRuntime {
  const {clientAdmitInstalledEffectRecipe} = moon as RecipeAdmissionRuntime;
  return Object.freeze({clientAdmitInstalledEffectRecipe: clientAdmitInstalledEffectRecipe.bind(moon)});
}

const recipeHost = Object.freeze({
  isProxy: nodeTypes.isProxy,
  isAsyncFunction: nodeTypes.isAsyncFunction,
  refuse: () => fail('InvalidInstalledEffectPlanRecipe'),
});

export function captureInstalledEffectPlanRecipe(moon: object, recipe: object, maxOperations: number): InstalledEffectPlanRecipe;
export function captureInstalledEffectPlanRecipe(moon: object, recipe: unknown, maxOperations: number): InstalledEffectPlanRecipe | undefined;
export function captureInstalledEffectPlanRecipe(moon: object, recipe: unknown, maxOperations: number): InstalledEffectPlanRecipe | undefined {
  return (moon as RecipeAdmissionRuntime).clientAdmitInstalledEffectRecipe(recipe, maxOperations,
    effectLedgerImplementationBounds.maxEntryBytes, effectLedgerImplementationBounds.maxResponseBytes, recipeHost);
}

type WriteBranchPreview = Readonly<{before?: Readonly<{state: string}>; target_guard?: Readonly<{state: string}>}>;

type RecipeSelectionRuntime = Readonly<{
  clientCheckRegisteredCatalogEffectRecipe(recipe: InstalledEffectPlanRecipe, write: string,
    describe: string | undefined, target: string | undefined, targetSlot: string | undefined): boolean;
  clientSelectInstalledEffectCredentialOperation(operations: readonly CredentialOperation[],
    phase: string, slot?: string): CredentialOperation | undefined;
  clientSelectInstalledEffectWriteBranch(operations: readonly CredentialOperation[],
    kind: string, preview: WriteBranchPreview | undefined, refuse: () => never): CredentialOperation | undefined;
}>;

export function selectInstalledEffectCredentialOperation(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  phase: string, slot?: string): CredentialOperation | undefined {
  const operations = recipe?.credentialOperations;
  return operations && (moon as RecipeSelectionRuntime)
    .clientSelectInstalledEffectCredentialOperation(operations, phase, slot);
}

export function installedEffectRegisteredCatalogRecipe(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  {write, describe, target, targetSlot}: Readonly<{describe?: string; target?: string; targetSlot?: string; write: string}>) {
  return recipe !== undefined && (moon as RecipeSelectionRuntime)
    .clientCheckRegisteredCatalogEffectRecipe(recipe, write, describe, target, targetSlot);
}

export function selectInstalledEffectWriteBranch(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  kind: string, previewRow: WriteBranchPreview | undefined): CredentialOperation | undefined {
  const operations = recipe?.credentialOperations;
  return operations && (moon as RecipeSelectionRuntime).clientSelectInstalledEffectWriteBranch(
    operations, kind, previewRow, () => fail('InvalidInstalledEffectWriteBranch'));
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
