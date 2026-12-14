// The installed Node boundary of physical_operations/startup/launcher_export.
export declare function nativeLauncherPlatform(os: string, arch: string, glibc: unknown): 'darwin-arm64' | 'linux-x64-gnu' | '';
export declare function nativeLibraryAbiKey(platform: string): 'minimumMacOS' | 'minimumGlibc';
export declare function validNativeAbiVersion(version: unknown): boolean;
export declare function firstUnsupportedNativeLibraryAbi(actual: unknown, libraryCount: number, requiredAt: (index: number) => unknown): number;
export declare function nativeExecutableAbiAvailable(platform: string, actual: unknown, required: unknown): boolean;
export declare function nativeRuntimeHttpLibraryName(platform: string, model: boolean): string;
export declare function nativeRuntimeSystemDependency(platform: string, name: string, http: boolean): boolean;
