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

// An installed member's Catalog read and its row target reads occupy
// different construction slots. Every required port has an exact phase.
export function installedEffectRegisteredCatalogRecipe(moon: object, recipe: InstalledEffectPlanRecipe | undefined,
  operations: Readonly<{describe?: string; target?: string; targetSlot?: string; write: string}>) {
  const {describe, target, targetSlot, write} = operations;
  if (recipe?.captureConstruction === undefined ||
      recipe.recoveryConstruction?.inputExtent === undefined ||
      recipe.requestConstruction === undefined || recipe.physicalWrite !== undefined ||
      describe === target || describe === write || target === write ||
      recipe.captureConstruction.operationIndex === recipe.recoveryConstruction.operationIndex ||
      recipe.memberOperations[recipe.captureConstruction.operationIndex]?.operation !== operations.write ||
      recipe.memberOperations[recipe.recoveryConstruction.operationIndex]?.operation !== operations.write ||
      recipe.rowOperations[recipe.requestConstruction.operationIndex]?.operation !== operations.write) return false;

  const phases: {phase: string; perRow: boolean; operation: string; slot?: string}[] =
    [{phase: 'write', perRow: true, operation: write}];
  if (describe !== undefined) {
    phases.push({phase: 'capture-describe', perRow: false, operation: describe},
      {phase: 'resume-describe', perRow: false, operation: describe});
  } else if (selectInstalledEffectCredentialOperation(moon, recipe, 'capture-describe') !== undefined ||
      selectInstalledEffectCredentialOperation(moon, recipe, 'resume-describe') !== undefined) return false;
  if (target !== undefined) {
    phases.push({phase: 'capture-target', perRow: true, operation: target, slot: targetSlot},
      {phase: 'resume-target', perRow: true, operation: target, slot: targetSlot});
  } else if (selectInstalledEffectCredentialOperation(moon, recipe, 'capture-target') !== undefined ||
      selectInstalledEffectCredentialOperation(moon, recipe, 'resume-target') !== undefined) return false;
  const seen = new Set<string>();
  return phases.every(({phase, perRow, operation, slot: slotName}) => {
    const slot = selectInstalledEffectCredentialOperation(moon, recipe, phase, slotName);
    const selected = perRow ? recipe.rowOperations : recipe.memberOperations;
    if (slot === undefined || (slot.perRow ?? true) !== perRow ||
        selected[slot.operationIndex]?.operation !== operation ||
        (phase !== 'write' && slot.responseExtent === undefined)) return false;
    const occurrence = `${perRow}:${slot.operationIndex}`;
    if (seen.has(occurrence)) return false;
    seen.add(occurrence);
    return true;
  });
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
