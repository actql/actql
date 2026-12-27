// Static ports for the generated package build inputs, available before their emit.
declare module '*_build/workers/modules/bridge.mjs' {
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): import('./installed-host.mjs').WorkerdInstalledRuntime;
}

declare module '*_build/workers/modules/fixture.mjs' {
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): Readonly<{
    workersSavedRunStatus(mode: string): Promise<string>;
    workersSavedResult(mode: string): Promise<string>;
    workersCheckResourceAliases(environment: string, environmentCid: string,
      sourceRef: string, viewCid: string, catalogCid: string): number[][];
    workersControlOperationLookup(reference: string, history: string, receipt: string, maxNodes: number): string;
  }>;
}
