// Static ports for the generated package build inputs, available before their emit.
declare module '*_build/workers/modules/bridge.mjs' {
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): import('./installed-host.mjs').WorkerdInstalledRuntime;
}

declare module '*_build/workers/modules/finite_bridge.mjs' {
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): import('./finite.mjs').WorkersRuntime;
}

declare module '*_build/workers/finite-test-runtime.mjs' {
  export const createWorkersFiniteRuntime: typeof import('./finite-runtime.mjs').createWorkersFiniteRuntime;
  export const workersFiniteArtifact: Readonly<{componentCid: string; componentBytes: number}>;
}

declare module '*_build/workers/modules/fixture.mjs' {
  type Runtime = import('./finite.mjs').WorkersRuntime;
  type Finite = typeof import('./finite.mjs').bindWorkersFiniteHost;
  type Open = Parameters<Runtime['workersFiniteOpen']>;
  type Handle<Kind extends string> = import('./workers-finite.d.ts').WorkersFiniteHandle<Kind>;
  type Setup = Parameters<ReturnType<Finite>['withExecution']>[0];
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): Runtime & Readonly<{
    prepareWorkersScenario(rows: readonly string[], nullable: boolean, maxRows: number, filter: string): unknown;
    workersScenarioHost(scenario: unknown): Setup;
    closeWorkersScenario(scenario: unknown): void;
    workersOutputIdentity(output: unknown): string;
    workersOutputRows(output: unknown): number;
    workersSavedRunStatus(mode: string): Promise<string>;
    workersSavedResult(mode: string): Promise<string>;
    workersCheckResourceAliases(environment: string, environmentCid: string,
      sourceRef: string, viewCid: string, catalogCid: string): number[][];
    workersControlOperationLookup(reference: string, history: string, receipt: string, maxNodes: number): string;
    workersFailureText(cause: unknown): string;
    workersArithmeticFailure(scenario: unknown): number[];
    workersRejectInvalidProgram(): unknown;
    workersForeignDispatch(): unknown;
    prepareAsyncScenario(): unknown;
    asyncScenarioHost(scenario: unknown): Setup;
    beginAsyncProbe(setup: unknown, task: unknown): unknown;
    executeAsyncProbe(work: unknown): unknown;
    settleAsyncProbe(work: unknown): unknown;
    completeAsyncProbe(work: unknown): unknown;
    closeAsyncProbe(work: unknown): unknown;
    closeAsyncScenario(scenario: unknown): void;
    workersFiniteFixtureContracts(): unknown;
    workersFiniteFixtureExecution(): Parameters<Finite>[1]['execution'];
    workersFiniteFixtureOriginal(program: Open[0], compilation: Open[1]): Handle<'fixture-run'>;
    workersFiniteFixtureShape(program: Open[0]): [number, number];
    workersFiniteFixtureAdmission(original: Handle<'fixture-run'>): Open[2];
    workersFiniteFixtureDefinition(original: Handle<'fixture-run'>): Open[3];
    workersFiniteFixtureUsage(ledger: Open[9]): bigint[];
    workersFiniteFixtureOutput(output: Handle<'output'>): [string, string];
    workersFiniteFixtureMaterials(program: Open[0], compilation: Open[1], admission: Open[2],
      definition: Open[3], environmentWire: string, environmentCid: string, document: string,
      numericProfileCid?: string): string;
    strategyHostFinished(setup: Setup): boolean;
    strategyHostStop(setup: Setup): void;
    strategyHostCloseOutputs(setup: Setup): void;
    strategyHostOutput(setup: Setup, task: number): unknown;
  }>;
}
