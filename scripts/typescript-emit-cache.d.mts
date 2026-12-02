export declare const compilerInputPatterns: readonly string[];
export declare function describedByIndex(root: string): boolean;
export declare function emitCacheKey(root: string): string;
export declare function emitLocations(root: string): string[];
export declare function saveArchive(root: string, archive: string, key: string): number;
export declare function restoreArchive(root: string, archive: string, key: string): number;
