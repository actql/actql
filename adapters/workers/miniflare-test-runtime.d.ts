// The pinned Workers-only dependency is absent from ordinary root installs.
export type V4ModuleDefinition = {type: 'ESModule'; path: string};

type WorkerOptions = {
  cf: false;
  compatibilityDate: string;
  compatibilityFlags: string[];
  outboundService?(request: Request): Response | Promise<Response>;
} & ({modules: true; script: string} | {modulesRoot: string; modules: V4ModuleDefinition[]});

export declare function convertV4MiniflareOptions(options: WorkerOptions): object;
export declare class Miniflare {
  constructor(options: object);
  readonly ready: Promise<URL>;
  dispatchFetch(input: string | URL, init?: RequestInit): Promise<Response>;
  dispose(): Promise<void>;
}
