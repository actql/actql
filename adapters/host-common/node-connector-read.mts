// A Node read borrows the authorized HTTP exchange and preserves each original
// response and row ticket while the shared MoonBit reader advances.
import {withHttpsCredentialRunResponseOriginal} from '../site-node/https-credential-resource.mjs';
import {invokeScopedCredentialOperation, invocationBindingsMatch} from './owned-invocation-context.mjs';
import {credentialHttpAdmission} from './remote-credential-control.mjs';
import {retainDeclaredReadRefusal, type DeclaredReadRefusal} from './acquisition-outcome.mjs';

type Method<Result = unknown> = (...args: unknown[]) => Result;
export type Transport = Parameters<typeof invokeScopedCredentialOperation>[0];
type ResponsePort = Parameters<typeof withHttpsCredentialRunResponseOriginal>;
export type Response = ResponsePort[0];
type Facts = Parameters<ResponsePort[3]>[0];
type Control = Extract<ResponsePort[1], {identity: Method<unknown>}>;
export type Credential = Readonly<{control: Control; journal: ResponsePort[2]}>;
type Scope = Readonly<{operation?: unknown; runInvocationCid?: unknown; dispatchRequestCid?: unknown}>;
export type Authorization = Readonly<{useId: string; grant: unknown; scope: Scope}>;
type Page = Readonly<{page: number; useCid: string; rows: number}>;
export type Row = Readonly<Record<string, unknown>>;
type CodedCause = Readonly<{code?: string}> | null | undefined;
export type Ports = Readonly<{
  send(index: number, operation: string, method: string, path: string, body: Uint8Array,
    headers: readonly (readonly [string, string])[], responseHeaders: readonly string[],
    maxRequestBytes: number, maxResponseBytes: number): Promise<Response>;
  current(): void;
  observe(): unknown;
  consume(wire: string, page: number): unknown;
}>;
type Stopped = Readonly<{kind: 'stopped'; code: string; detailsWire: string;
  acceptedPages: readonly Page[]; unfetched: Readonly<{page: number; after: string | undefined}>}>;
export type ReadOutput = Readonly<{kind: 'complete'; pages: readonly Page[]}> |
  (Stopped & (Readonly<{hasCause: false; refusal?: DeclaredReadRefusal}> |
    Readonly<{hasCause: true; cause: unknown}>));
export type Prefix = {read: unknown};

export type Preparation = Readonly<{kind: 'ready'; read: unknown} | {kind: 'refused'; code: string}>;
export type NodeConnectorReadOptions = Readonly<{
  credential: Credential; callResource: Transport['callResource']; signal?: AbortSignal;
  authorizationFor(index: number): Authorization | PromiseLike<Authorization>;
  consumeObservation(): unknown;
  consumePage(rows: readonly Row[], page: number): unknown;
}>;
type Execution = Readonly<{
  prefix: Prefix; escaped?: Set<object>;
  originalChanged: string;
  prepare(): Preparation; run(read: unknown, ports: Ports): Promise<ReadOutput>;
  current?(): void;
}>;
const connectorReadError = (code: string, details = {}) =>
  Object.assign(new Error(code), {code, ...details});
const fail: (code: string) => never = code => { throw connectorReadError(code); };
// Escaped failures retain the original read until the Reader retires it.
// Ticket consumption and codec retirement do not release these aliases or ACK
// the Credential/RowRun owners. No public field exposes or manufactures them.
const retainedReads = new WeakMap<object, Prefix>();
const textBody = new TextDecoder('utf-8', {fatal: true});

export function releaseConnectorReadPrefix(prefix: Prefix, escaped: Set<object>) {
  for (const value of escaped) if (retainedReads.get(value) === prefix) retainedReads.delete(value);
  escaped.clear();
}

export async function runNodeConnectorRead({credential, callResource, authorizationFor,
  consumeObservation, consumePage, signal}: NodeConnectorReadOptions,
  {prefix, escaped, originalChanged, prepare, run, current}: Execution) {
  const originalCredential = Object.freeze({...credential, retainRunResponseOriginal: true,
    isolateRunResponseBody: true});
  const {control, journal} = originalCredential;
  const {useProjection, identity: grantIdentity} = control;
  const {clientCredentialHttpTextOriginalMatches: matches} = credentialHttpAdmission(control);
  if (typeof matches !== 'function') {
    fail('CredentialHttpAdmissionUnavailable');
  }
  const remember = (value: unknown) => {
    if (value !== null && ['object', 'function'].includes(typeof value)) {
      retainedReads.set(value as object, prefix);
      escaped?.add(value as object);
    }
  };
  let readFailure: {cause: unknown} | undefined;
  const checkRead = () => {
    if (readFailure !== undefined) throw readFailure.cause;
    try {
      signal?.throwIfAborted();
    } catch (cause) {
      readFailure = {cause}; remember(cause); throw cause;
    }
  };

  let firstScope: Facts['scope'] | undefined;
  const admittedResponses = new WeakSet<Response>();
  const ports: Ports = {
    async send(ordinal, operation, method, path, bytes, headers, responseHeaders, maxRequestBytes, maxResponseBytes) {
      signal?.throwIfAborted();
      const body = textBody.decode(bytes);
      const authorization = await authorizationFor(ordinal);
      checkRead();
      signal?.throwIfAborted();
      const expectedUseId = authorization.useId;
      const expectedGrantCid = Reflect.apply(grantIdentity, control, [authorization.grant]);
      const response = await invokeScopedCredentialOperation({
        authorization, credential: originalCredential, callResource,
        operation, method, path, headers, body, responseHeaders,
        maxRequestBytes, maxResponseBytes, signal,
      }) as Response;
      try {
        const facts = withHttpsCredentialRunResponseOriginal(response, control, journal, value => {
          const use = Reflect.apply(useProjection, control, [value.use]);
          if (value.isolatedBody !== true || value.response !== response ||
              typeof value.requestBodyText !== 'string' || matches!(
                use, response.useCid, expectedGrantCid, expectedUseId,
                value.method, method, value.path, path,
                value.requestBodyBytes, bytes.byteLength, value.requestBodyText, body) !== true ||
              admittedResponses.has(response) ||
              (firstScope !== undefined && !invocationBindingsMatch(value.scope, firstScope, control))) {
            fail(originalChanged);
          }
          return value;
        });
        firstScope ??= facts.scope;
        admittedResponses.add(response);
        return response;
      } catch (cause) {
        readFailure = {cause};
        throw cause;
      }
    },
    current() {
      checkRead();
      current?.();
    },
    observe() {
      return consumeObservation();
    },
    async consume(wire, page) {
      await consumePage(JSON.parse(wire) as readonly Row[], page);
    },
  };
  try {
    const prepared = prepare();
    if (prepared.kind === 'refused') fail(prepared.code);
    prefix.read = prepared.read;
    const output = await run(prefix.read, ports);
    if (output.kind === 'stopped') {
      const code = output.hasCause ? (output.cause as CodedCause)?.code ?? output.code : output.code;
      const failure = connectorReadError(code, {
        stopped: true, ...JSON.parse(output.detailsWire),
        acceptedPages: Object.freeze(output.acceptedPages.map(page => Object.freeze(page))),
        unfetched: Object.freeze(output.unfetched),
        ...(output.hasCause ? {cause: output.cause} : {}),
      });
      if (!output.hasCause && output.refusal !== undefined)
        retainDeclaredReadRefusal(failure, output.refusal);
      throw failure;
    }
    return Object.freeze(output.pages.map(page => Object.freeze(page)));
  } catch (cause) {
    remember(cause);
    throw cause;
  }
}
