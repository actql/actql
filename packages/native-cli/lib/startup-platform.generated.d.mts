// The installed Node boundary of physical_operations/startup/launcher_export.
export declare function nativeLauncherPlatform(os: string, arch: string, glibc: unknown): 'darwin-arm64' | 'linux-x64-gnu' | '';
export declare function nativeLibraryAbiKey(platform: string): 'minimumMacOS' | 'minimumGlibc';
export declare function validNativeAbiVersion(version: unknown): boolean;
export declare function firstUnsupportedNativeLibraryAbi(actual: unknown, libraryCount: number, requiredAt: (index: number) => unknown): number;
export declare function nativeExecutableAbiAvailable(platform: string, actual: unknown, required: unknown): boolean;
export declare function nativeRuntimeHttpLibraryName(platform: string, model: boolean): string;
export declare function nativeRuntimeSystemDependency(platform: string, name: string, http: boolean): boolean;
export declare function nativeProjectInitNamedTemplate(value: unknown): value is import('./project-template.mjs').ProjectTemplateName;
export declare function nativeProjectInitSupportWire(explicitHostDefault: unknown, defaultTemplate: unknown, sourceFree: unknown, churnRisk: unknown, dealReview: unknown): string;
export declare function nativeSelectProjectInitTemplate(requested: string, explicitHost: boolean, explicitHostDefault: string, defaultTemplate: boolean, sourceFree: boolean, churnRisk: boolean, dealReview: boolean): import('./project-template.mjs').ProjectTemplateName | '' | undefined;
