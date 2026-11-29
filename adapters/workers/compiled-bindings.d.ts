// Static ports for the generated package build inputs, available before their emit.
declare module '*_build/workers/modules/bridge.mjs' {
  export function instantiate(hashSeed: number): import('./finite.mjs').WorkersRuntime;
}

declare module '*_build/workers/modules/fixture.mjs' {
  type Probe = import('../reference-compute-node/async-probe.mjs').ProbeOperations;
  type Runtime = import('./finite.mjs').WorkersRuntime;
  type Binding = typeof import('./finite.mjs').bindWorkersFiniteHost;
  type Host = ReturnType<Binding>;
  type Original = Parameters<Host['open']>[1];
  type Fixture = Runtime & Probe & Readonly<{
    prepareAsyncScenario(): unknown;
    asyncScenarioHost(scenario: unknown): object;
    closeAsyncScenario(scenario: unknown): unknown;
    prepareWorkersScenario(rows: string[], nullable: boolean, maxRows: number, filter: string): unknown;
    workersScenarioHost(scenario: unknown): object;
    closeWorkersScenario(scenario: unknown): unknown;
    workersOutputRows(output: unknown): unknown;
    workersOutputIdentity(output: unknown): string;
    workersFailureText(cause: unknown): unknown;
    workersArithmeticFailure(scenario: unknown): unknown;
    workersRejectInvalidProgram(): unknown;
    workersForeignDispatch(): unknown;
    workersFiniteFixtureContracts(): unknown;
    workersFiniteFixtureExecution(): Parameters<Binding>[1]['execution'];
    workersFiniteFixtureOriginal(program: object, compilation: object): object;
    workersFiniteFixtureAdmission(original: object): Original['admission'];
    workersFiniteFixtureDefinition(original: object): Original['definition'];
    workersFiniteFixtureMaterials(program: object, compilation: object, admission: Original['admission'],
      definition: Original['definition'], environmentWire: string, environmentCid: string, document: string): string;
    workersFiniteFixtureUsage(ledger: Original['ledger']): bigint[];
    workersFiniteFixtureOutput(output: object): [string, string];
    strategyHostFinished(setup: ReturnType<Host['open']>): boolean;
    strategyHostOutput(setup: ReturnType<Host['open']>, task: number): unknown;
    strategyHostStop(setup: ReturnType<Host['open']>): unknown;
    strategyHostCloseOutputs(setup: ReturnType<Host['open']>): unknown;
  }>;
  export function instantiate(hashSeed: number): Fixture;
}

declare module '*connectors-workers/strategy.generated.mjs' {
  type Factory = typeof import('../local-node/strategy-bundle.mjs').localStrategyContribution;
  type Runtime = Parameters<Factory>[0] & Readonly<{strategyHostModules(setup: unknown): string[]}>;
  export function installStrategyContributions(moon: Runtime, setup: unknown,
    checked: Parameters<Factory>[2], options?: object): readonly ReturnType<Factory>[];
}
