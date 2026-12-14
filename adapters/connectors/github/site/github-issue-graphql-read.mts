// The Node boundary lends the existing credential and preserves each original
// response and RowRun ticket. MoonBit owns request, page and stop decisions.
import {types} from 'node:util';
import {releaseConnectorReadPrefix, runNodeConnectorRead} from '../../../host-common/node-connector-read.mjs';
import type {Authorization, Credential, Ports, Prefix, Preparation,
  ReadOutput, Response} from '../../../host-common/node-connector-read.mjs';

type Method<Result = unknown> = (...args: unknown[]) => Result;
type Repository = Readonly<{nodeId: string; databaseId: number; nameWithOwner: string}>;
type Limits = Readonly<{
  maxPages: number; maxRows: number; maxBytes: number; maxNodes: number; maxDepth: number;
  maxRequestBytes: number; perPage: number; maxSubjects?: number;
}>;
type Runtime = Readonly<{
  githubPrepareRead(...args: unknown[]): Preparation;
  githubRunRead(read: unknown, ports: Ports): Promise<ReadOutput>;
  githubRetireRead(read: unknown): boolean;
  githubDeclaresReadResource(resource: string): boolean;
  githubOpenSourceReader(prepared: ReadSetup, original: Authorization, maxBytes: number,
    maxResponses: number, validPorts: boolean): ReaderPreparation;
}>;
type ReadSetup = Readonly<{resource: string; nonce: string; runInvocationCid: string;
  dispatchRequestCid: string; signal?: AbortSignal}>;
type ReadFilters = Readonly<{state: string; labels?: readonly string[]; since?: string}>;
type QuoteResponse = (largestBodyBytes: number, occurrences: number, retainedBodyBytes: bigint,
  previousBodyBytes: bigint, currentBodyBytes: number) => unknown;
type Reader = Readonly<{
  resource: string;
  begin(sameReceiver: boolean): void;
  requireAuthorization(initial: Authorization): void;
  useId(index: number): string;
  capacity(sameReceiver: boolean, bytes: number, retainedBodyBytes: bigint, occurrences: number,
    quote: QuoteResponse): unknown;
  finish(): void;
  retire(sameReceiver: boolean, release: () => void): boolean;
}>;
type ReaderPreparation = Readonly<{kind: 'ready'; read: Reader} | {kind: 'refused'; code: string}>;
type SequenceOptions = Readonly<{
  moon: Runtime; site: Readonly<{credential: Credential}>; repository: Repository; preparedRead: ReadSetup;
  originalAuthorization: Authorization; limits: Limits;
  responseCapacity: QuoteResponse;
  retireProjection: (operation: Method, receiver: Runtime, args: readonly unknown[]) => unknown;
}>;
type Borrow = Omit<SequenceOptions, 'site'> & Readonly<{
  credential: Credential;
  prefix: Prefix;
  escaped: Set<object>;
}>;
type Sequence = Readonly<{
  responseCapacity(bytes: number, body: unknown, target: unknown, retainedBodyBytes: bigint, occurrences: number): unknown;
  read(context: unknown, initialAuthorization: Authorization): Promise<void>;
  retire(): boolean;
}>;

export const GITHUB_GRAPHQL_READ_OPERATION = 'github:graphql:read';
export const GITHUB_GRAPHQL_PATH = '/graphql';

export function prepareGitHubRead(moon: Runtime, resource: string, repository: Repository,
  limits: Limits, filters: ReadFilters, missingAccounting: boolean, project: (method: Method, args: unknown[]) => unknown) {
  return project(moon.githubPrepareRead, [resource, repository?.nodeId, repository?.databaseId,
    repository?.nameWithOwner, filters.state, filters.labels ?? [], filters.since !== undefined, filters.since,
    limits?.maxPages, limits?.maxRows, limits?.perPage, limits?.maxBytes, limits?.maxNodes,
    limits?.maxDepth, limits?.maxRequestBytes, limits?.maxSubjects, missingAccounting]) as Preparation;
}

const fail: (code: string, details?: object) => never = (code, details = {}) => {
  throw Object.assign(new Error(code), {code, ...details});
};
// The normal Source keeps its existing native protocol inside the SAME bound
// Reader. This constructor prepares original facts only; no credential call,
// parser, request issuer or replacement resource owner runs here.
export function prepareGitHubSourceReadSequence({moon, site, repository, preparedRead,
  originalAuthorization, limits, responseCapacity, retireProjection}: SequenceOptions): Sequence {
  const prepared = moon.githubOpenSourceReader(preparedRead, originalAuthorization, limits.maxBytes,
    limits.maxPages, typeof responseCapacity === 'function' && typeof retireProjection === 'function' &&
      !types.isProxy(retireProjection));
  if (prepared.kind === 'refused') fail(prepared.code);
  const reader = prepared.read;
  let borrowed: Borrow | undefined = {
    moon, repository, preparedRead, originalAuthorization, limits, responseCapacity, retireProjection,
    credential: site.credential, prefix: {read: undefined}, escaped: new Set(),
  };
  const quote: QuoteResponse = (...measurements) => {
    const {responseCapacity} = borrowed!;
    return responseCapacity(...measurements);
  };
  const sequence = Object.freeze({
    responseCapacity(bytes: number, _body: unknown, _target: unknown, retainedBodyBytes: bigint, occurrences: number) {
      return reader.capacity(this === sequence, bytes, retainedBodyBytes, occurrences, quote);
    },
    async read(context: unknown, initialAuthorization: Authorization) {
      reader.begin(this === sequence);
      try {
        reader.requireAuthorization(initialAuthorization);
        const {moon, preparedRead, repository, limits, originalAuthorization, credential, prefix, escaped} = borrowed!;
        const project = githubReadMethod(context, 'project');
        const consumePage = githubReadMethod(context, 'consumePage');
        const consumeObservation = githubReadMethod(context, 'consumeObservation');
        if (typeof moon.githubPrepareRead !== 'function' ||
            typeof moon.githubRunRead !== 'function' || typeof moon.githubRetireRead !== 'function' ||
            !credential) fail('InvalidGitHubRead');
        const invoke = (method: Method, args: unknown[]) =>
          Reflect.apply(project, context, [method, moon, args]);
        await runNodeConnectorRead({credential,
          signal: preparedRead.signal,
          authorizationFor: index => Object.freeze({...initialAuthorization, useId: reader.useId(index)}),
          callResource: (input: unknown) => readGitHubSourceChild(context, originalAuthorization, input),
          // The bound Reader already charges the actual response exactly once.
          // The existing codec still decides whether it is an observation or
          // a complete row page; no original ticket is synthesized here.
          consumeObservation:()=>Reflect.apply(consumeObservation,context,[]),
          consumePage:rows=>Reflect.apply(consumePage,context,[rows]),
        }, {
          prefix, escaped, originalChanged: 'GitHubResponseOriginalChanged',
          prepare: () => prepareGitHubRead(moon, reader.resource, repository, limits, {state: 'all'}, false, invoke),
          run: (read, ports) => moon.githubRunRead(read, ports),
          current: () => { invoke(() => undefined, []); },
        });
      } finally {
        reader.finish();
      }
    },
    retire() {
      return reader.retire(this === sequence, () => {
        const {moon, retireProjection, prefix, escaped} = borrowed!;
        // This is the original constructor-supplied synchronous projector,
        // not context.project's read-current fence. Its existing borrower
        // retains invalid async results; a failure leaves this SAME page for
        // cleanup retry. No new registry, issuer or physical ACK is created.
        if (prefix.read !== undefined) {
          const result = retireProjection(moon.githubRetireRead, moon, [prefix.read]);
          if (result !== true) fail('InvalidGitHubDecoderRetirement');
          prefix.read = undefined;
        }
        releaseConnectorReadPrefix(prefix, escaped);
        borrowed = undefined;
      });
    },
  });
  return sequence;
}

// Same Site grant, scope and immutable native operation request. The original
// invocation packet itself is the occurrence key; labels/counters are not a
// substitute for the bound Reader's checked child authorization.
function readGitHubSourceChild(context: unknown,originalAuthorization: Authorization,input: unknown) {
  const grant=githubReadField(originalAuthorization,'grant'),scope=githubReadField(originalAuthorization,'scope');
  const supplied=githubReadField(input,'scope');
  if(githubReadField(input,'grant')!==grant||supplied===null||typeof supplied!=='object'||types.isProxy(supplied) ||
      Reflect.ownKeys(supplied).length!==Reflect.ownKeys(scope as object).length ||
      Reflect.ownKeys(scope as object).some(name=>githubReadField(supplied,name)!==githubReadField(scope,name)))fail('ForeignGitHubSourceReadChild');
  const operations=githubReadField(input,'operations');
  if(!(operations instanceof Map)||types.isProxy(operations)||operations.size!==1||!operations.has(GITHUB_GRAPHQL_READ_OPERATION))
    fail('InvalidGitHubSourceReadChild');
  const request=operations.get(GITHUB_GRAPHQL_READ_OPERATION) as object;
  if(githubReadField(request,'method')!=='POST'||githubReadField(request,'path')!==GITHUB_GRAPHQL_PATH||
      typeof githubReadField(request,'body')!=='string' ||
      Object.hasOwn(request,'bodyBytes'))fail('InvalidGitHubSourceReadChild');
  const authorization=Object.freeze({grant,scope,useId:githubReadField(input,'useId')});
  return Reflect.apply(githubReadMethod(context,'readChild'),context,[{operation:GITHUB_GRAPHQL_READ_OPERATION,prepare(){
    return Object.freeze({original:input,originalAuthorization,authorization,request,project:(response: Response)=>response});
  }}]);
}

function githubReadField(value: unknown,name: PropertyKey): unknown {
  if(value===null||typeof value!=='object'||types.isProxy(value))fail('InvalidGitHubSourceRead');
  const field=Object.getOwnPropertyDescriptor(value,name);
  if(!field||!Object.hasOwn(field,'value'))fail('InvalidGitHubSourceRead');
  return field.value;
}
function githubReadMethod(value: unknown,name: PropertyKey): Method {
  const method=githubReadField(value,name);
  if(typeof method!=='function'||types.isProxy(method))fail('InvalidGitHubSourceRead');
  return method as Method;
}
