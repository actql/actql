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
type RecipeProjection = Readonly<{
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

declare const recipeOriginal: unique symbol;
type RecipeOriginal = Readonly<{[recipeOriginal]: never}>;
export type InstalledEffectRecipeAdmission = readonly [RecipeProjection, RecipeOriginal];

// The physical projection keeps its admitted original through the funded
// control fallback. A spread used for new input must pass recipe admission.
class RecipeOwner {
  #original: RecipeOriginal;
  constructor(original: RecipeOriginal) { this.#original = original; }

  static original(value: unknown): RecipeOriginal | undefined {
    return typeof value === 'object' && value !== null && #original in value ? value.#original : undefined;
  }
}

export type InstalledEffectPlanRecipe = RecipeProjection & RecipeOwner;

function retainRecipe(projection: RecipeProjection, original: RecipeOriginal, controlsPerRow?: object): InstalledEffectPlanRecipe {
  const recipe = Object.assign(new RecipeOwner(original), projection);
  if (controlsPerRow !== undefined) Object.defineProperty(recipe, 'controlsPerRow', {value: controlsPerRow, enumerable: true});
  Object.freeze(recipe);
  return recipe;
}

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
  const admitted = (moon as RecipeAdmissionRuntime).clientAdmitInstalledEffectRecipe(recipe, maxOperations,
    effectLedgerImplementationBounds.maxEntryBytes, effectLedgerImplementationBounds.maxResponseBytes, recipeHost);
  return admitted === undefined ? undefined : retainRecipe(...admitted);
}

type WriteBranchPreview = Readonly<{before?: Readonly<{state: string}>; target_guard?: Readonly<{state: string}>}>;

export type InstalledRegisteredCatalogRead = Readonly<{slot?: string; resource?: string;
  operation: string; checksTarget: boolean; credential: CredentialOperation}>;
type InstalledRegisteredCatalogReads = Readonly<{members: readonly InstalledRegisteredCatalogRead[];
  rows: readonly InstalledRegisteredCatalogRead[]}>;

type RecipeSelectionRuntime = Readonly<{
  clientBorrowRegisteredCatalogEffectReads(recipe: RecipeOriginal, write: string,
    describe: string | undefined, target: string | undefined, targetSlot: string | undefined): InstalledRegisteredCatalogReads | undefined;
  clientSelectInstalledEffectCredentialOperation(recipe: RecipeOriginal,
    phase: string, slot?: string): CredentialOperation | undefined;
  clientSelectInstalledEffectWriteBranch(recipe: RecipeOriginal,
    kind: string, preview: WriteBranchPreview | undefined, refuse: () => never): CredentialOperation | undefined;
}>;

export function selectInstalledEffectCredentialOperation(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  phase: string, slot?: string): CredentialOperation | undefined {
  if (recipe?.credentialOperations === undefined) return undefined;
  const original = RecipeOwner.original(recipe);
  return original && (moon as RecipeSelectionRuntime)
    .clientSelectInstalledEffectCredentialOperation(original, phase, slot);
}

export function borrowInstalledRegisteredCatalogReads(moon: object, recipe: unknown,
  {write, describe, target, targetSlot}: Readonly<{write: string; describe?: string; target?: string; targetSlot?: string}>) {
  const original = RecipeOwner.original(recipe);
  return original && (moon as RecipeSelectionRuntime)
    .clientBorrowRegisteredCatalogEffectReads(original, write, describe, target, targetSlot);
}

export function selectInstalledEffectWriteBranch(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  kind: string, previewRow: WriteBranchPreview | undefined): CredentialOperation | undefined {
  if (recipe?.credentialOperations === undefined) return undefined;
  const original = RecipeOwner.original(recipe);
  return original && (moon as RecipeSelectionRuntime).clientSelectInstalledEffectWriteBranch(
    original, kind, previewRow, () => fail('InvalidInstalledEffectWriteBranch'));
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
  if (recipe === undefined || codec === undefined || !(maxEntryBytes > codec.maxEntryBytes ||
      maxResponseBytes > (codec.maxResponseBytes ?? effectLedgerImplementationBounds.maxResponseBytes))) return recipe;
  const original = RecipeOwner.original(recipe);
  if (original === undefined) return fail('InvalidInstalledEffectPlanRecipe');
  return retainRecipe(recipe, original, codec.fallbackCapacity);
}
