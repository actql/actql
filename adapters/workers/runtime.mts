// Test harness only: the Worker itself does not import this Node-side module.
// The pinned Miniflare exposes its V4 options converter as an official API.
// Only the Workers check installs this test dependency. Keep the shared
// TypeScript build independent of the optional, locked Workers install.
type Fetch = (input: string | URL, init?: RequestInit) => Promise<Response>;
type TestRuntime = {
  readonly ready: Promise<URL>;
  dispatchFetch: Fetch;
  dispose(): Promise<void>;
};
type WorkerOptions = {
  modules: true;
  cf: false;
  compatibilityDate: string;
  compatibilityFlags: string[];
  script: string;
  outboundService(request: unknown): Response;
};
type PinnedRuntime = {
  Miniflare: new (options: object) => TestRuntime;
  convertV4MiniflareOptions(options: WorkerOptions): object;
};
const runtimePackage = 'miniflare';
const {Miniflare, convertV4MiniflareOptions} = await import(runtimePackage) as PinnedRuntime;

export const runtimeProfile = Object.freeze({
  // Disable Miniflare's optional Host-side Request.cf metadata fetch. The
  // Worker outboundService alone does not cover harness startup traffic.
  cf: false,
  compatibilityDate: '2026-09-11',
  compatibilityFlags: ['no_nodejs_compat', 'no_nodejs_compat_v2'],
});

export function createTestRuntime(script: string,
  {onOutbound = () => {}, expectedOutbound = 0}: {
    onOutbound?(request: unknown): void;
    expectedOutbound?: number;
  } = {}) {
  if (!Number.isSafeInteger(expectedOutbound) || expectedOutbound < 0) {
    throw new TypeError('Expected outbound count must be a nonnegative integer');
  }
  let attempts = 0;
  let disposal: Promise<void> | undefined;
  const runtime = new Miniflare(convertV4MiniflareOptions({
    modules: true,
    ...runtimeProfile,
    script,
    outboundService(request) {
      attempts++;
      onOutbound(request);
      // No real network fallback, including for unknown destinations.
      return new Response('outbound network forbidden by conformance harness', {status: 503});
    },
  }));
  // Audit outside the Worker: catching a failed fetch cannot hide its attempt.
  // Always stop the runtime before reporting violations, including startup
  // failures. All tests use this same finalizer; intentional I/O opts in.
  return Object.freeze({
    get ready() { return runtime.ready; },
    dispatchFetch: (...args: Parameters<Fetch>) => runtime.dispatchFetch(...args),
    get outboundAttempts() { return attempts; },
    dispose() {
      return disposal ??= (async () => {
        const errors: unknown[] = [];
        try { await runtime.dispose(); } catch (error) { errors.push(error); }
        if (attempts !== expectedOutbound) {
          errors.push(Object.assign(
            new Error(`UnexpectedOutbound: expected ${expectedOutbound}, observed ${attempts}`),
            {code: 'UnexpectedOutbound'}));
        }
        if (errors.length === 1) throw errors[0];
        if (errors.length) throw new AggregateError(errors, 'Runtime cleanup and outbound audit failed');
      })();
    },
  });
}
