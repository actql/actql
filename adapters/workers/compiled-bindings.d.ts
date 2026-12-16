// Static ports for the generated package build inputs, available before their emit.
declare module '*_build/workers/modules/bridge.mjs' {
  export function instantiate(inputs: import('./moon-runtime.mjs').WorkersRuntimeInputs): import('./finite.mjs').WorkersRuntime;
}

declare module '*connectors-workers/strategy.generated.mjs' {
  type Factory = typeof import('../local-node/strategy-bundle.mjs').localStrategyContribution;
  type Runtime = Parameters<Factory>[0] & Readonly<{strategyHostModules(setup: unknown): string[]}>;
  export function installStrategyContributions(moon: Runtime, setup: unknown,
    checked: Parameters<Factory>[2], options?: object): readonly ReturnType<Factory>[];
}

declare module '*_build/workers/modules/fixture.mjs' {
  type Runtime = import('./finite.mjs').WorkersRuntime &
    Parameters<typeof import('../connectors-workers/strategy.generated.mjs').installStrategyContributions>[0];
  type Finite = typeof import('./finite.mjs').bindWorkersFiniteHost;
  type Open = Parameters<Runtime['workersFiniteOpen']>;
  type Handle<Kind extends string> = import('../../packages/run-host-core/workers-finite.d.ts').WorkersFiniteHandle<Kind>;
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
    workersFiniteFixtureAdmission(original: Handle<'fixture-run'>): Open[2];
    workersFiniteFixtureDefinition(original: Handle<'fixture-run'>): Open[3];
    workersFiniteFixtureUsage(ledger: Open[9]): bigint[];
    workersFiniteFixtureOutput(output: Handle<'output'>): [string, string];
    workersFiniteFixtureMaterials(program: Open[0], compilation: Open[1], admission: Open[2],
      definition: Open[3], environmentWire: string, environmentCid: string, document: string): string;
    strategyHostFinished(setup: Setup): boolean;
    strategyHostStop(setup: Setup): void;
    strategyHostCloseOutputs(setup: Setup): void;
    strategyHostOutput(setup: Setup, task: number): unknown;
  }>;
}
