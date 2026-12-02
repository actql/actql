import type { TestContext } from 'node:test';

type Source = {close(): unknown};
type SourceProfile = {connectorId: string};
type InitialInput = Readonly<{root: string; moon: unknown; installation: unknown;
  runtimeBundleCid: string; baseEnvironmentWire: string}>;
type InitialSource = Readonly<{installation: unknown; installationServices: unknown; configurationReader: unknown;
  load<P extends SourceProfile, O extends object, S extends Source>(
    factory: (profile: unknown, options: O) => Promise<S>, profile: P, options: O): Promise<S>}>;

export declare function installedSourceFixtureLifetime(t: TestContext): Readonly<{
  transportContext: Pick<TestContext, 'after' | 'diagnostic'>;
  sources: Source[];
  open(input: InitialInput): InitialSource;
}>;
