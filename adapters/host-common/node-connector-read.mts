// A Node read borrows the authorized HTTP exchange and preserves each original
// response and row ticket while the shared MoonBit reader advances.
import {withHttpsCredentialRunResponseOriginal} from '../site-node/https-credential-resource.mjs';
import {invokeScopedCredentialOperation, invocationBindingsMatch} from './owned-invocation-context.mjs';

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
export type ReadOutput = Readonly<{kind: 'complete'; wire: string}> |
  Readonly<{kind: 'stopped'; code: string; wire: string; hasCause: boolean; cause: unknown}>;
type ResponseEntry = {response: Response; facts?: Facts};
export type Prefix = {responses: ResponseEntry[]; read: unknown};

export type Preparation = Readonly<{kind: 'ready'; read: unknown} | {kind: 'refused'; code: string}>;
export type NodeConnectorReadOptions = Readonly<{
  credential: Credential; callResource: Transport['callResource']; signal?: AbortSignal;
  authorizationFor(index: number): Authorization | PromiseLike<Authorization>;
  chargePage?(body: Response['body']): unknown;
  consumeObservation?(charge: unknown): unknown;
  consumePage?(rows: readonly Row[], page: number, ticket: Readonly<{charge: unknown}>): unknown;
}>;
type Execution = Readonly<{
  prefix: Prefix; escaped?: Set<object>;
  collectRows: boolean;
  isolateBodies: boolean;
  codes: Readonly<{originalChanged: string; observationNotAdmitted: string}>;
  prepare(): Preparation; run(read: unknown, ports: Ports): Promise<ReadOutput>;
  retire?(read: unknown): void; current?(): void;
}>;
const fail: (code: string, details?: object) => never = (code, details = {}) => {
  throw Object.assign(new Error(code), {code, ...details});
};
// Escaped results and failures retain this read's bounded original prefix.
// Ticket consumption and codec retirement do not release these aliases or ACK
// the Credential/RowRun owners. No public field exposes or manufactures them.
const retainedReads = new WeakMap<object, Prefix>();
const textBody = new TextDecoder('utf-8', {fatal: true});

export function releaseConnectorReadPrefix(prefix: Prefix, escaped: Set<object>) {
  prefix.responses.length = 0;
  for (const value of escaped) if (retainedReads.get(value) === prefix) retainedReads.delete(value);
  escaped.clear();
}

export async function runNodeConnectorRead({credential, callResource, authorizationFor, chargePage,
  consumeObservation, consumePage, signal}: NodeConnectorReadOptions,
  {prefix, escaped, collectRows, isolateBodies, codes, prepare, run, retire, current}: Execution) {
  const originalCredential = Object.freeze({...credential, retainRunResponseOriginal: true,
    ...(isolateBodies ? {isolateRunResponseBody: true} : {})});
  const {control, journal} = originalCredential;
  const {useProjection, identity: grantIdentity} = control;
  const remember = (value: unknown) => {
    if (value !== null && ['object', 'function'].includes(typeof value)) {
      retainedReads.set(value as object, prefix);
      escaped?.add(value as object);
    }
  };
  let prefixFailure: {cause: unknown} | undefined;
  const checkPrefix = (admitted?: ResponseEntry) => {
    if (prefixFailure !== undefined) throw prefixFailure.cause;
    try {
      signal?.throwIfAborted();
      // Admitted bodies held exclusively by the Credential owner cannot change.
      if (isolateBodies) return;
      for (const entry of prefix.responses) {
        if (entry === admitted) continue;
        withHttpsCredentialRunResponseOriginal(entry.response, control, journal, facts => {
          if (facts !== entry.facts) fail(codes.originalChanged);
        });
      }
    } catch (cause) {
      prefixFailure = {cause}; remember(cause); throw cause;
    }
  };

  let charge: unknown;
  const admittedResponses = new WeakSet<Response>();
  const rows: Row[] | undefined = collectRows ? [] : undefined;
  const ports: Ports = {
    async send(ordinal, operation, method, path, bytes, headers, responseHeaders, maxRequestBytes, maxResponseBytes) {
      signal?.throwIfAborted();
      const body = textBody.decode(bytes);
      const authorization = await authorizationFor(ordinal);
      checkPrefix();
      signal?.throwIfAborted();
      const expectedUseId = authorization.useId;
      const expectedGrantCid = Reflect.apply(grantIdentity, control, [authorization.grant]);
      const response = await invokeScopedCredentialOperation({
        authorization, credential: originalCredential, callResource,
        operation, method, path, headers, body, responseHeaders,
        maxRequestBytes, maxResponseBytes, signal,
      }) as Response;
      const entry: ResponseEntry = {response, facts: undefined};
      prefix.responses.push(entry);
      entry.facts = withHttpsCredentialRunResponseOriginal(response, control, journal, value => {
        const use = Reflect.apply(useProjection, control, [value.use]);
        if ((isolateBodies && value.isolatedBody !== true) ||
            value.response !== response || value.method !== method || value.path !== path ||
            value.requestBodyText !== body || value.requestBodyBytes !== bytes.byteLength ||
            use[0] !== response.useCid || use[1] !== expectedGrantCid || use[2] !== expectedUseId ||
            admittedResponses.has(response) ||
            (prefix.responses.length > 1 && !invocationBindingsMatch(value.scope, prefix.responses[0].facts!.scope, control))) {
          fail(codes.originalChanged);
        }
        return value;
      });
      admittedResponses.add(response);
      Object.freeze(entry);
      if (chargePage !== undefined) {
        checkPrefix(entry);
        charge = await chargePage(response.body);
      }
      return response;
    },
    current() {
      checkPrefix();
      current?.();
    },
    observe() {
      if (chargePage !== undefined && consumeObservation === undefined) fail(codes.observationNotAdmitted);
      return consumeObservation?.(charge);
    },
    async consume(wire, page) {
      const pageRows = JSON.parse(wire) as readonly Row[];
      if (consumePage !== undefined) await consumePage(pageRows, page, Object.freeze({charge}));
      if (rows !== undefined) for (const row of pageRows) rows.push(row);
    },
  };
  try {
    const prepared = prepare();
    if (prepared.kind === 'refused') fail(prepared.code);
    prefix.read = prepared.read;
    const output = await run(prefix.read, ports);
    if (output.kind === 'stopped') {
      const {code, wire, hasCause, cause} = output;
      const facts = JSON.parse(wire);
      if (facts.unfetched.after === null) facts.unfetched.after = undefined;
      fail(hasCause ? (cause as CodedCause)?.code ?? code : code, {
        stopped: true, ...facts,
        acceptedPages: Object.freeze(facts.acceptedPages.map((page: Page) => Object.freeze(page))),
        unfetched: Object.freeze(facts.unfetched),
        ...(hasCause ? {cause} : {}),
      });
    }
    const pages: Page[] = JSON.parse(output.wire);
    const result = Object.freeze({rows: Object.freeze(rows ?? []), pages: Object.freeze(pages.map(page => Object.freeze(page))), complete: true});
    remember(result);
    return result;
  } catch (cause) {
    remember(cause);
    throw cause;
  } finally {
    if (retire !== undefined && prefix.read !== undefined) {
      retire(prefix.read);
      prefix.read = undefined;
    }
  }
}
