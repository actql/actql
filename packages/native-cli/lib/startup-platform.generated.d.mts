// The installed Node boundary of physical_operations/startup/launcher_export.
interface NativeLauncherPolicy {
  nativeLauncherPlatform(os: string, arch: string, glibc: unknown): 'darwin-arm64' | 'linux-x64-gnu' | '';
  nativeLibraryAbiKey(platform: string): 'minimumMacOS' | 'minimumGlibc';
  validNativeAbiVersion(version: unknown): boolean;
  firstUnsupportedNativeLibraryAbi(actual: unknown, libraryCount: number, requiredAt: (index: number) => unknown): number;
  nativeExecutableAbiAvailable(platform: string, actual: unknown, required: unknown): boolean;
  nativeRuntimeHttpLibraryName(platform: string, model: boolean): string;
  nativeRuntimeSystemDependency(platform: string, name: string, http: boolean): boolean;
  nativeProjectInitNamedTemplate(value: unknown): value is import('./project-template.mjs').ProjectTemplateName;
  nativeProjectInitSupportWire(explicitHostDefault: unknown, defaultTemplate: unknown, sourceFree: unknown, churnRisk: unknown, dealReview: unknown): string;
  nativeSelectProjectInitTemplate(requested: string, explicitHost: boolean, explicitHostDefault: string, defaultTemplate: boolean, sourceFree: boolean, churnRisk: boolean, dealReview: boolean): import('./project-template.mjs').ProjectTemplateName | '' | undefined;
  nativeLocalRuntimeManifestRefusal(wire: string, sourceSha: string, platform: string): 'InvalidManifest' | 'RuntimeHttpMemberRole' | undefined;
}
export declare function instantiate(physical: Readonly<{hashSeed: number}>): NativeLauncherPolicy;
