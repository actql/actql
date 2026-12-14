import {execFile} from 'node:child_process';
import {performance} from 'node:perf_hooks';
import {promisify} from 'node:util';

import type {ExecFileOptionsWithStringEncoding} from 'node:child_process';

type Invoke = (executable: string, args: readonly string[], options: ExecFileOptionsWithStringEncoding) =>
  PromiseLike<Readonly<{stdout: string}>>;
type Settings = Readonly<{executable?: string; timeoutMs?: number; maxOutputBytes?: number;
  invoke?: Invoke; signal?: AbortSignal}>;
type Connection = Readonly<{alias: string; orgId: string; username: string; instanceOrigin: string}>;
type Scope = Readonly<{principal?: unknown; namespaceId?: unknown; environment?: unknown; siteKey?: unknown;
  siteGeneration?: unknown; connectorRegistration?: unknown; resourceOrigin?: unknown}>;
type OAuthResult = Readonly<{ok: true; token: string}> | Readonly<{ok: false; cause: unknown}>;
type OAuthRuntime = Readonly<{
  credentialOauthRefreshOpen(): unknown;
  credentialOauthRefreshResolve(cache: unknown, reuseMs: number, clock: () => number,
    renew: () => Promise<string>, clockIssue: string, invalidationIssue: string,
    renewalIssue: string): Promise<OAuthResult>;
  credentialOauthRefreshInvalidate(cache: unknown, token?: string): boolean;
}>;
type ResolverSettings = Settings & Readonly<{connection?: Connection; principal?: string; namespaceId?: string;
  environment?: string; siteKey?: string; siteGeneration?: number; tokenReuseMs?: number;
  monotonicNow?: () => number; runtime?: unknown}>;
type CliFailure = Readonly<{code?: unknown; killed?: unknown; signal?: unknown}> | null | undefined;

const execute = promisify(execFile);
const aliasPattern = /^[A-Za-z][A-Za-z0-9_.-]{0,255}$/u;
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const positive = (value: number) => Number.isSafeInteger(value) && value > 0;
const sameConnection = (left: Connection, right: Connection) =>
  left.orgId === right.orgId && left.username === right.username &&
  left.instanceOrigin === right.instanceOrigin;

function fail(code: string): never {
  // CLI output and errors can contain an access token. Never retain them.
  throw Object.assign(new Error(code), {code});
}

function origin(value: unknown) {
  if (!text(value)) fail('SalesforceCliInvalidConnection');
  let parsed;
  try { parsed = new URL(value); }
  catch { fail('SalesforceCliInvalidConnection'); }
  if (parsed.protocol !== 'https:' || parsed.username !== '' ||
      parsed.password !== '' || parsed.pathname !== '/' ||
      parsed.search !== '' || parsed.hash !== '') {
    fail('SalesforceCliInvalidConnection');
  }
  return parsed.origin;
}

// A cold `sf` start was measured at about 11 s against a live org (about 3 s
// warm); a token refresh runs three commands in sequence.
function options({executable = 'sf', timeoutMs = 30_000,
  maxOutputBytes = 65_536, invoke = execute}: Settings = {}) {
  if (!text(executable) || !positive(timeoutMs) || timeoutMs > 60_000 ||
      !positive(maxOutputBytes) || maxOutputBytes > 1_048_576 ||
      typeof invoke !== 'function') {
    fail('SalesforceCliInvalidConfiguration');
  }
  return {executable, timeoutMs, maxOutputBytes, invoke};
}

async function command(args: readonly string[], config: ReturnType<typeof options>, signal?: AbortSignal) {
  signal?.throwIfAborted();
  let output;
  try {
    output = await config.invoke(config.executable, args, {
        encoding: 'utf8', timeout: config.timeoutMs,
        maxBuffer: config.maxOutputBytes, killSignal: 'SIGKILL',
        signal, env: {...process.env, SF_TEMP_SHOW_SECRETS: 'false'},
      });
  } catch (error) {
    if (signal?.aborted) fail('SalesforceCliCancelled');
    if ((error as CliFailure)?.code === 'ENOENT') fail('SalesforceCliUnavailable');
    if ((error as CliFailure)?.code === 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER') {
      fail('SalesforceCliOutputLimit');
    }
    if ((error as CliFailure)?.killed || (error as CliFailure)?.signal === 'SIGKILL') {
      fail('SalesforceCliTimeout');
    }
    fail('SalesforceCliAuthenticationFailed');
  }
  if (typeof output?.stdout !== 'string') {
    fail('SalesforceCliMalformedOutput');
  }
  if (Buffer.byteLength(output.stdout, 'utf8') > config.maxOutputBytes) {
    fail('SalesforceCliOutputLimit');
  }
  if (output.stdout.length === 0) fail('SalesforceCliMalformedOutput');
  let parsed: {status?: unknown; result?: Record<string, unknown>};
  try { parsed = JSON.parse(output.stdout); }
  catch { fail('SalesforceCliMalformedOutput'); }
  if (parsed?.status !== 0) fail('SalesforceCliAuthenticationFailed');
  if (!parsed.result || typeof parsed.result !== 'object') {
    fail('SalesforceCliMalformedOutput');
  }
  return parsed.result;
}

async function display(alias: string, config: ReturnType<typeof options>, signal?: AbortSignal) {
  if (!aliasPattern.test(alias)) fail('SalesforceCliInvalidAlias');
  const result = await command(
    ['org', 'display', '--target-org', alias, '--json'], config, signal);
  if (result.alias !== alias || !text(result.id) ||
      !text(result.username) || !text(result.instanceUrl)) {
    fail('SalesforceCliMalformedOutput');
  }
  if ((result.connectedStatus !== undefined &&
       result.connectedStatus !== 'Connected') ||
      (result.status !== undefined && result.status !== 'Active')) {
    fail('SalesforceCliAuthenticationFailed');
  }
  return Object.freeze({alias, orgId: result.id,
    username: result.username, instanceOrigin: origin(result.instanceUrl)});
}

async function accessToken(username: string, config: ReturnType<typeof options>, signal?: AbortSignal) {
  const result = await command(['org', 'auth', 'show-access-token',
    '--target-org', username, '--json'], config, signal);
  if (!text(result.accessToken)) fail('SalesforceCliMalformedOutput');
  return result.accessToken;
}

function waitFor<Value>(promise: Promise<Value>, signal?: AbortSignal) {
  if (!signal) return promise;
  if (signal.aborted) fail('SalesforceCliCancelled');
  return new Promise<Value>((resolve, reject) => {
    const onAbort = () => {
      signal.removeEventListener('abort', onAbort);
      reject(Object.assign(new Error('SalesforceCliCancelled'),
        {code: 'SalesforceCliCancelled'}));
    };
    signal.addEventListener('abort', onAbort, {once: true});
    promise.then(value => {
      signal.removeEventListener('abort', onAbort);
      resolve(value);
    }, error => {
      signal.removeEventListener('abort', onAbort);
      reject(error);
    });
  });
}

/// Resolve the non-secret binding to persist at connection admission.
/// Calling this does not grant access to a Run or authorize an HTTP operation.
export async function inspectSalesforceCliConnection(alias: string, settings: Settings = {}) {
  const config = options(settings);
  return await display(alias, config, settings.signal);
}

/// Supply a token only to the Site credential boundary. A persisted connection
/// must carry the exact org, user, and instance discovered at admission.
export function createSalesforceCliSecretResolver({
  connection, principal, namespaceId, environment, siteKey, siteGeneration,
  tokenReuseMs = 30_000, monotonicNow = () => performance.now(), runtime,
  ...settings
}: ResolverSettings = {}) {
  const config = options(settings);
  if (!connection || !aliasPattern.test(connection.alias) ||
      !text(connection.orgId) || !text(connection.username) ||
      !text(principal) || !text(namespaceId) || !text(environment) ||
      !text(siteKey) || !Number.isSafeInteger(siteGeneration) ||
      siteGeneration! < 0 || !positive(tokenReuseMs) ||
      tokenReuseMs > 300_000 || typeof monotonicNow !== 'function') {
    fail('SalesforceCliInvalidConnection');
  }
  const expectedOrigin = origin(connection.instanceOrigin);
  const expected = Object.freeze({alias: connection.alias,
    orgId: connection.orgId, username: connection.username,
    instanceOrigin: expectedOrigin});
  const oauth = runtime as OAuthRuntime | undefined;
  if (typeof oauth?.credentialOauthRefreshOpen !== 'function' ||
      typeof oauth.credentialOauthRefreshResolve !== 'function' ||
      typeof oauth.credentialOauthRefreshInvalidate !== 'function') {
    fail('SalesforceCliAuthenticationFailed');
  }
  const resolveRefresh = oauth.credentialOauthRefreshResolve.bind(oauth);
  const invalidateRefresh = oauth.credentialOauthRefreshInvalidate.bind(oauth);
  const cache = oauth.credentialOauthRefreshOpen();
  async function refresh() {
    const before = await display(expected.alias, config);
    if (!sameConnection(before, expected)) {
      fail('SalesforceCliConnectionMismatch');
    }
    const token = await accessToken(expected.username, config);
    const after = await display(expected.alias, config);
    if (!sameConnection(after, expected)) {
      fail('SalesforceCliConnectionMismatch');
    }
    return token;
  }
  async function resolveSecret(scope: Scope | undefined, signal?: AbortSignal) {
    if (scope?.principal !== principal || scope?.namespaceId !== namespaceId ||
        scope?.environment !== environment ||
        scope?.siteKey !== siteKey ||
        scope?.siteGeneration !== siteGeneration ||
        scope?.connectorRegistration !== 'salesforce' ||
        scope?.resourceOrigin !== expectedOrigin) {
      fail('SalesforceCliConnectionMismatch');
    }
    if (signal?.aborted) fail('SalesforceCliCancelled');
    const resolved = resolveRefresh(cache, tokenReuseMs, monotonicNow, refresh,
      'SalesforceCliInvalidClock', 'SalesforceCliSessionInvalidated', 'SalesforceCliAuthenticationFailed');
    const result = await waitFor(resolved, signal);
    if (!result.ok) throw result.cause;
    return result.token;
  }
  resolveSecret.invalidate = (token?: string) => invalidateRefresh(cache, token);
  Object.defineProperty(resolveSecret, 'connectionOrgId', {
    value: expected.orgId, enumerable: true,
  });
  return Object.freeze(resolveSecret) as typeof resolveSecret & Readonly<{connectionOrgId: string}>;
}
