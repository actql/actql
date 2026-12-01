import type {readInstalledModelExecution} from '../../adapters/host-node/installed-model.mjs';

type ModelInstallation = Parameters<typeof readInstalledModelExecution>[2];
type Installation = ModelInstallation & {
  executionContracts: NonNullable<ModelInstallation['executionContracts']>;
  dependencyBodies: NonNullable<ModelInstallation['dependencyBodies']>;
};
type CompositionEntry = Readonly<{localMock?: unknown; quantityCapacity?: unknown;
  bindingOriginals: {configuration: {wire: string}};
  physicalPreflight(request: unknown): {cleanup(): boolean; start(): {_1: {send(): unknown}}};
}>;
export function modelConfiguration(baseEnvironment: object): Promise<{taskCid: string; installation: Installation}>;
export function registerCompositionModel(moon: object, taskCid: string, record: (score: number | null) => unknown,
  options: {cleanup?: () => boolean; installation: Installation; runtimeSource: Uint8Array;
    publicationControl: {readInstalledModelResponseProfile(wire: string, cid: string): object}}): CompositionEntry[];
