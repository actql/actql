// Test-only signatures of the generated conformance fixture and ledger usage.

export type ContractWires = readonly [string, string, string];
export type JoinFixtureRuntime = Readonly<{
  strategyFixtureJoinCreate(environment: string, environmentCid: string, registry: string, values: string,
    fragment: string, query: string, processEvidence: string, program: string): unknown;
  strategyFixtureAcquisition(fixture: unknown): unknown;
  strategyFixtureOpen(fixture: unknown, source: unknown): boolean;
  strategyFixtureResidentDispatch(fixture: unknown): unknown;
  strategyFixtureCostedDispatch(fixture: unknown, nativeMilliseconds: bigint): unknown;
  strategyFixtureDispatch(fixture: unknown): unknown;
  strategyFixtureReplan(fixture: unknown, transferMilliseconds: bigint): boolean;
  strategyFixtureCid(fixture: unknown, task: number): string;
  strategyFixtureCloseOutput(fixture: unknown, task: number): void;
  strategyFixtureConsume(fixture: unknown, task: number, steps: string): string;
  strategyFixtureCooperativeJoin(fixture: unknown,
    physical: ReturnType<typeof import('../cooperative-compute.mjs').bindCooperativeDuckDBCompute>): Promise<string>;
  cooperativeJoinSourcesFixture(environment: string, environmentCid: string, program: string,
    registry: string, values: string, fragment: string, query: string, evidence: string, left: string, right: string,
    allowRight: boolean, nativeMilliseconds: bigint, current: () => boolean,
    leftRead: ReturnType<typeof import('../cooperative-source.mjs').bindCooperativeDuckDBRead>,
    rightRead: ReturnType<typeof import('../cooperative-source.mjs').bindCooperativeDuckDBRead>,
    compute: ReturnType<typeof import('../cooperative-compute.mjs').bindCooperativeDuckDBCompute>, leftPlanning: string,
    observeRelease?: () => Promise<boolean>, sourceCurrent?: () => boolean): Promise<string>;
}>;
export type CapturedUsage = Readonly<{
  heldBytes: bigint;
  reservedExecutionBytes: bigint;
  transferredBytes: bigint;
}>;
