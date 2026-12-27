// Test harness only: the Worker itself does not import this Node-side module.
// The pinned Miniflare exposes its V4 options converter as an official API.
import {Miniflare, convertV4MiniflareOptions, type V4ModuleDefinition} from 'miniflare';
import {builtinModules} from 'node:module';
import {parse} from 'acorn';
import {walk} from './moon-runtime.mjs';

export const runtimeProfile = Object.freeze({
  // Disable Miniflare's optional Host-side Request.cf metadata fetch. The
  // Worker outboundService alone does not cover harness startup traffic.
  cf: false,
  compatibilityDate: '2026-09-11',
  compatibilityFlags: ['nodejs_compat', 'disable_nodejs_fs_module'],
});

const nodeBuiltins = new Set(builtinModules.map(name => name.replace(/^node:/u, '')));

// Audit the installed Worker bundle even when Workerd implements additional
// builtins under its crypto compatibility profile.
export function checkWorkerNodeBuiltins(source: string) {
  const approvedLookups = new Set<object>();
  const isLookup = (node: {type: string; property?: {type: string; name?: string; value?: unknown}}) =>
    node.type === 'MemberExpression' &&
    (node.property?.type === 'Identifier' && node.property.name === 'getBuiltinModule' ||
      node.property?.type === 'Literal' && node.property.value === 'getBuiltinModule');
  const check = (name: unknown) => {
    if (typeof name !== 'string') throw new Error('WorkersDynamicModuleRejected');
    if (name !== 'node:crypto' && (name.startsWith('node:') || nodeBuiltins.has(name))) {
      throw new Error(`WorkersBuiltinRejected: ${name}`);
    }
  };
  walk(parse(source, {ecmaVersion: 'latest', sourceType: 'module'}), node => {
    if (node.type === 'ImportDeclaration' || node.type === 'ExportAllDeclaration' ||
        node.type === 'ExportNamedDeclaration' && node.source) {
      check(node.source?.value);
    } else if (node.type === 'ImportExpression') {
      check(node.source.type === 'Literal' ? node.source.value : undefined);
    } else if (isLookup(node) && !approvedLookups.has(node)) {
      throw new Error('WorkersIndirectBuiltinLookup');
    } else if (node.type === 'CallExpression') {
      const callee = node.callee;
      const lookup = isLookup(callee);
      if (lookup || callee.type === 'Identifier' && callee.name === 'require') {
        const arg = node.arguments[0];
        check(arg?.type === 'Literal' ? arg.value : undefined);
        if (lookup) approvedLookups.add(callee);
      }
    }
  });
}

type RuntimeOptions = {onOutbound?(request: Request): void; expectedOutbound?: number};
type RuntimeSource = string | {modulesRoot: string; modules: V4ModuleDefinition[]};

export function createTestRuntime(source: RuntimeSource, {onOutbound = () => {}, expectedOutbound = 0}: RuntimeOptions = {}) {
  if (!Number.isSafeInteger(expectedOutbound) || expectedOutbound < 0) {
    throw new TypeError('Expected outbound count must be a nonnegative integer');
  }
  let attempts = 0, disposal: Promise<void> | undefined;
  const runtime = new Miniflare(convertV4MiniflareOptions({
    ...(typeof source === 'string' ? {modules: true, script: source} : source),
    ...runtimeProfile,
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
    dispatchFetch: (...args: Parameters<Miniflare['dispatchFetch']>) => runtime.dispatchFetch(...args),
    get outboundAttempts() { return attempts; },
    dispose() {
      return disposal ??= (async () => {
        const errors: unknown[] = [];
        try { await runtime.dispose(); } catch (error) { errors.push(error); }
        if (attempts !== expectedOutbound) {
          const error = new Error(`UnexpectedOutbound: expected ${expectedOutbound}, observed ${attempts}`);
          (error as NodeJS.ErrnoException).code = 'UnexpectedOutbound';
          errors.push(error);
        }
        if (errors.length === 1) throw errors[0];
        if (errors.length) throw new AggregateError(errors, 'Runtime cleanup and outbound audit failed');
      })();
    },
  });
}
