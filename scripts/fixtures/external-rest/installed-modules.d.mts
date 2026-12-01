import type {BenchmarkPackageManifest} from '../../node-benchmark-evidence.mjs';

type ArchiveOffer = Pick<BenchmarkPackageManifest['packages'][number], 'name' | 'file' | 'bytes' | 'sha256' | 'integrity'>;
type ModuleSelection = {consumerRoot: string} & ({builtin: 'notion'; connectorPackage?: never} |
  {builtin?: never; connectorPackage: string});
type ModulePaths = Readonly<{node: string; host: string; sdk: string; connector: string | undefined}>;
type LoadedModules = Readonly<{
  connect(input: import('@actql/node').NodeConnectionOptions | string): ReturnType<typeof import('@actql/node').connect>;
  publicSdk: typeof import('@actql/sdk');
  paths: ModulePaths;
  loadedInstallationExports: readonly string[];
}> & (Readonly<{builtin: 'notion'; connectorTable?: never}> |
  Readonly<{builtin?: never; connectorTable: ReturnType<typeof import('@actql/local-node').createInstalledConnectorTable>}>);

type CohortSelection = Readonly<{manifestPath: string; manifestSha256: string; sourceSha: string; sourceTree: string}>;

export const externalInstalledPackages: readonly string[];
export function verifyExternalRestTarballs(manifest: {packages: readonly ArchiveOffer[]}, manifestPath: string, packageNames?: readonly string[]): Promise<readonly {
  name: string; path: string; bytes: number; sha256: string; integrity: string;
}[]>;
export function prepareExternalRestCohort(input: CohortSelection, options?: {external?: boolean}): Promise<{
  manifest: BenchmarkPackageManifest & Pick<CohortSelection, 'sourceSha' | 'sourceTree'>;
  artifactManifestPath: string;
  originalBindings: readonly Readonly<{path: string; bytes: number; sha256: string}>[];
  offeredTarballs: readonly Readonly<{name: string; path: string; bytes: number; sha256: string; integrity: string}>[];
  hostPackageVersion: string;
}>;
export function resolveExternalRestModules(options: ModuleSelection): Promise<ModulePaths>;
export function loadExternalRestModules(options: ModuleSelection): Promise<LoadedModules>;
