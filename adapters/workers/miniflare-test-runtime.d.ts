// The pinned Workers-only dependency is absent from ordinary root installs.
type WorkerOptions = {
  modules: true;
  cf: false;
  compatibilityDate: string;
  compatibilityFlags: string[];
  script: string;
  outboundService(request: Request): Response;
};

export declare function convertV4MiniflareOptions(options: WorkerOptions): object;
export declare class Miniflare {
  constructor(options: object);
  readonly ready: Promise<URL>;
  dispatchFetch(input: string | URL, init?: RequestInit): Promise<Response>;
  dispose(): Promise<void>;
}
