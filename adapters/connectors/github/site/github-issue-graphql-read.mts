// The Node boundary lends the existing credential and preserves each original
// response and RowRun ticket. MoonBit owns request, page and stop decisions.
import {types} from 'node:util';
import {withHttpsCredentialRunResponseOriginal} from
  '../../../site-node/https-credential-resource.mjs';
import {invokeScopedCredentialOperation, invocationBindingsMatch} from
  '../../../host-common/owned-invocation-context.mjs';

type Method<Result = unknown> = (...args: unknown[]) => Result;
type Repository = Readonly<{nodeId: string; databaseId: number; nameWithOwner: string}>;
type Limits = Readonly<{
  maxPages: number; maxRows: number; maxBytes: number; maxNodes: number; maxDepth: number;
  maxRequestBytes: number; perPage: number; maxSubjects?: number;
}>;
type Filters = Readonly<{state: string; labels?: readonly string[]; since?: string}>;
type Transport = Parameters<typeof invokeScopedCredentialOperation>[0];
type ResponsePort = Parameters<typeof withHttpsCredentialRunResponseOriginal>;
type Response = ResponsePort[0];
type Facts = Parameters<ResponsePort[3]>[0];
type Control = Extract<ResponsePort[1], {identity: Method<unknown>}>;
type Credential = Readonly<{control: Control; journal: ResponsePort[2]}>;
type Scope = Readonly<{operation?: unknown; runInvocationCid?: unknown; dispatchRequestCid?: unknown}>;
type Authorization = Readonly<{useId: string; grant: unknown; scope: Scope}>;
type Page = Readonly<{page: number; useCid: string; rows: number}>;
type Row = Readonly<Record<string, unknown>>;
type CodedCause = Readonly<{code?: string}> | null | undefined;
type Resource = 'issues' | 'pull_requests' | 'issue_comments';
type Ports = Readonly<{
  send(index: number, operation: string, method: string, path: string, body: Uint8Array,
    headers: readonly (readonly [string, string])[], responseHeaders: readonly string[],
    maxRequestBytes: number, maxResponseBytes: number): Promise<Response>;
  current(): void;
  observe(): unknown;
  consume(wire: string, page: number): unknown;
}>;
type ReadOutput = Readonly<{kind: 'complete'; wire: string}> |
  Readonly<{kind: 'stopped'; code: string; wire: string; hasCause: boolean; cause: unknown}>;
type Runtime = Readonly<{
  githubPrepareRead: Method;
  githubRunRead(read: unknown, ports: Ports): Promise<ReadOutput>;
  githubRetireRead: Method;
}>;
type ReadOptions = Readonly<{
  moon: Runtime; repository: Repository; filters?: Filters; credential: Credential;
  callResource: Transport['callResource']; signal?: AbortSignal; limits: Limits;
  authorizationFor(index: number): Authorization | PromiseLike<Authorization>;
  chargePage?(body: Response['body']): unknown;
  consumeObservation?(charge: unknown): unknown;
  consumePage?(rows: readonly Row[], page: number, ticket: Readonly<{charge: unknown}>): unknown;
}>;
type ResponseEntry = {response: Response; facts?: Facts};
type Prefix = {responses: ResponseEntry[]; read: unknown};
type Managed = {prefix: Prefix | undefined; escaped: Set<object>; context: unknown; project: Method | undefined};
type ReadSetup = Readonly<{resource: string; nonce: string; runInvocationCid: string;
  dispatchRequestCid: string; signal?: AbortSignal}>;
type SequenceOptions = Readonly<{
  moon: Runtime; site: Readonly<{credential: Credential}>; repository: Repository; preparedRead: ReadSetup;
  originalAuthorization: Authorization; limits: Limits; responseCapacity(bytes: number, occurrences: number): unknown;
  retireProjection: (operation: Method, receiver: Runtime, args: readonly unknown[]) => unknown;
}>;
type RetirableSequenceOptions = {[Key in keyof SequenceOptions]: SequenceOptions[Key] | undefined};
type Sequence = Readonly<{
  responseCapacity(bytes: number): unknown; read(context: unknown, initialAuthorization: Authorization): Promise<void>;
  retire(): boolean;
}>;

export const GITHUB_GRAPHQL_READ_OPERATION = 'github:graphql:read';
export const GITHUB_GRAPHQL_PATH = '/graphql';

const fail: (code: string, details?: object) => never = (code, details = {}) => {
  throw Object.assign(new Error(code), {code, ...details});
};
// Escaped results and failures retain this read's bounded original prefix.
// Ticket consumption and codec retirement do not release these aliases or ACK
// the Credential/RowRun owners. No public field exposes or manufactures them.
const retainedReads = new WeakMap<object, Prefix>();
const nativeArrayIsArray = Array.isArray;
const defineOwnData = Object.defineProperty;
const freeze = Object.freeze;
const count = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) > 0;
const textBody = new TextDecoder('utf-8', {fatal: true});

function checkLimits(limits: Limits) {
  if (!limits || !count(limits.maxPages) || limits.maxPages > 2147483647 || !count(limits.maxRows) ||
      !count(limits.maxBytes) || !count(limits.maxNodes) ||
      !count(limits.maxDepth) || !count(limits.perPage) ||
      limits.perPage > 100 || !count(limits.maxRequestBytes)) {
    fail('InvalidGitHubReadLimits');
  }
  return Object.freeze({...limits});
}

export function readGitHubIssuesByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'issues');
}

export function readGitHubPullRequestsByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'pull_requests');
}

export function readGitHubIssueCommentsByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'issue_comments');
}

async function readGitHubRowsByNode({moon, repository, filters = {state: 'all', labels: []},
  credential, callResource, authorizationFor, limits, chargePage, consumeObservation,
  consumePage, signal}: ReadOptions, resource: Resource, managed?: Managed) {
  if (!moon || typeof moon.githubPrepareRead !== 'function' ||
      typeof moon.githubRunRead !== 'function' || typeof moon.githubRetireRead !== 'function' ||
      typeof authorizationFor !== 'function' || !credential ||
      typeof callResource !== 'function' ||
      (chargePage !== undefined && typeof chargePage !== 'function') ||
      (consumeObservation !== undefined && typeof consumeObservation !== 'function') ||
      typeof repository?.nodeId !== 'string' ||
      !Number.isSafeInteger(repository.databaseId) ||
      typeof repository.nameWithOwner !== 'string') fail('InvalidGitHubRead');
  const owned = checkLimits(limits);
  const originalCredential = Object.freeze({...credential, retainRunResponseOriginal: true});
  const {control, journal} = originalCredential;
  const {useProjection, identity: grantIdentity} = control;
  const prefix: Prefix = {responses: [], read: undefined};
  if (managed !== undefined) managed.prefix = prefix;
  const invoke = (method: Method, args: unknown[]) => managed === undefined ?
    Reflect.apply(method, moon, args) :
    Reflect.apply(managed.project!, managed.context, [method, moon, args]);
  const remember = (value: unknown) => {
    if (value !== null && ['object', 'function'].includes(typeof value)) {
      retainedReads.set(value as object, prefix);
      managed?.escaped.add(value as object);
    }
  };
  let prefixFailure: {cause: unknown} | undefined;
  const checkPrefix = (admitted?: ResponseEntry) => {
    if (prefixFailure !== undefined) throw prefixFailure.cause;
    try {
      signal?.throwIfAborted();
      for (const entry of prefix.responses) {
        if (entry === admitted) continue;
        withHttpsCredentialRunResponseOriginal(entry.response, control, journal, facts => {
          if (facts !== entry.facts) fail('GitHubResponseOriginalChanged');
        });
      }
    } catch (cause) {
      prefixFailure = {cause}; remember(cause); throw cause;
    }
  };

  const nodeId = repository.nodeId, databaseId = repository.databaseId,
    nameWithOwner = repository.nameWithOwner;
  let state = 'all', since: string | undefined;
  const labels: string[] = [];
  if (resource === 'issue_comments') {
    for (const name of ['maxSubjects', 'maxRows', 'maxBytes', 'maxNodes', 'maxDepth'] as const) {
      if (!count(owned[name]) || owned[name]! > 2147483647) fail('InvalidGitHubReadLimits');
    }
    if (databaseId < 1 || databaseId > 2147483647) fail('GitHubGraphQLRefused',
      {stopped: true, acceptedPages: [], unfetched: {after: undefined, page: 1}, refusal: {kind: 'InvalidResponse'}});
    if (chargePage !== undefined &&
        (consumeObservation === undefined || consumePage === undefined)) fail('GitHubObservationNotAdmitted');
  } else {
    const inputLabels = filters.labels ?? [];
    state = filters.state;
    since = filters.since;
    const states = resource === 'pull_requests' ? ['open', 'closed', 'merged', 'all'] : ['open', 'closed', 'all'];
    if (!states.includes(state) || !nativeArrayIsArray(inputLabels) ||
        (since !== undefined && (resource === 'pull_requests' || typeof since !== 'string'))) fail('InvalidGitHubReadFilters');
    const labelCount = inputLabels.length;
    if (!Number.isInteger(labelCount) || labelCount < 0 || labelCount > 0xffffffff) fail('InvalidGitHubReadFilters');
    // Snapshot own positions once. Caller iteration and species do not supply data.
    for (let index = 0; index < labelCount; index += 1) {
      defineOwnData(labels, index, {value: inputLabels[index], writable: true, enumerable: true, configurable: true});
    }
    for (let index = 0; index < labelCount; index += 1) {
      if (typeof labels[index] !== 'string') fail('InvalidGitHubReadFilters');
    }
    freeze(labels);
  }

  let charge: unknown;
  const rows: Row[] = [];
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
        if (value.response !== response || value.method !== method || value.path !== path ||
            value.requestBodyText !== body || value.requestBodyBytes !== bytes.byteLength ||
            use[0] !== response.useCid || use[1] !== expectedGrantCid || use[2] !== expectedUseId ||
            prefix.responses.slice(0, -1).some(previous => previous.response === response) ||
            (prefix.responses.length > 1 && !invocationBindingsMatch(value.scope, prefix.responses[0].facts!.scope, control))) {
          fail('GitHubResponseOriginalChanged');
        }
        return value;
      });
      Object.freeze(entry);
      if (chargePage !== undefined) {
        checkPrefix(entry);
        charge = await chargePage(response.body);
      }
      return response;
    },
    current() {
      checkPrefix();
      if (managed !== undefined) invoke(() => undefined, []);
    },
    observe() {
      if (chargePage !== undefined && consumeObservation === undefined) fail('GitHubObservationNotAdmitted');
      return consumeObservation?.(charge);
    },
    async consume(wire, page) {
      const pageRows = JSON.parse(wire) as readonly Row[];
      if (consumePage !== undefined) await consumePage(pageRows, page, Object.freeze({charge}));
      rows.push(...pageRows);
    },

  };
  try {
    prefix.read = invoke(moon.githubPrepareRead, [resource, nodeId, databaseId, nameWithOwner, state,
      labels, since !== undefined, since ?? '', owned.maxPages, owned.maxRows, owned.perPage,
      owned.maxBytes, owned.maxNodes, owned.maxDepth, owned.maxRequestBytes, owned.maxSubjects ?? 1]);
    if (prefix.read === undefined || prefix.read === null) fail('InvalidGitHubRead');
    // The async MoonBit driver owns the entire progression. The same Reader's
    // synchronous borrower guards preparation and each post-I/O projection.
    const output = await moon.githubRunRead(prefix.read, ports);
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
    const result = Object.freeze({rows: Object.freeze(rows), pages: Object.freeze(pages.map(page => Object.freeze(page))), complete: true});
    remember(result);
    return result;
  } catch (cause) {
    remember(cause);
    throw cause;
  } finally {
    if (managed === undefined && prefix.read !== undefined) {
      moon.githubRetireRead(prefix.read);
      prefix.read = undefined;
    }
  }
}

// The normal Source keeps its existing native protocol inside the SAME bound
// Reader. This constructor prepares original facts only; no credential call,
// parser, request issuer or replacement resource owner runs here.
export function prepareGitHubSourceReadSequence(options: SequenceOptions): Sequence;
export function prepareGitHubSourceReadSequence(options: SequenceOptions | undefined): Sequence {
  let {moon,site,repository,preparedRead,originalAuthorization,limits,responseCapacity,retireProjection}=options as RetirableSequenceOptions;
  options=undefined;
  let resource=preparedRead?.resource,nonce=preparedRead?.nonce;
  if (!['issues','pull_requests','issue_comments'].includes(resource as string) ||
      typeof nonce!=='string'||!nonce||typeof responseCapacity!=='function'||
      typeof retireProjection!=='function'||types.isProxy(retireProjection)) fail('InvalidGitHubSourceRead');
  let grant=originalAuthorization?.grant,scope=originalAuthorization?.scope;
  if (grant===undefined||scope?.operation!==GITHUB_GRAPHQL_READ_OPERATION ||
      scope.runInvocationCid!==preparedRead!.runInvocationCid ||
      scope.dispatchRequestCid!==preparedRead!.dispatchRequestCid) fail('ForeignGitHubSourceRead');
  let credential: Credential | undefined=site!.credential,
    managed: Managed | undefined={prefix:undefined,escaped:new Set(),context:undefined,project:undefined};
  let pending=false,started=false,retired=false,largest=0,responses=0,capacity: unknown;
  const sequence=Object.freeze({
    responseCapacity(bytes: number) {
      if(this!==sequence||!pending||retired||!Number.isSafeInteger(bytes)||bytes<0||bytes>limits!.maxBytes||responses>=limits!.maxPages)
        fail('InvalidGitHubSourceResponseExtent');
      // Every original response remains in this reader's prefix, including
      // equal-sized pages. Quote it before decoding, together with the next
      // request; a peak byte size alone cannot describe the held prefix.
      largest=Math.max(largest,bytes);responses++;
      capacity=responseCapacity!(largest,responses);
      return capacity;
    },
    async read(context: unknown,initialAuthorization: Authorization) {
      if(this!==sequence||started||retired)fail('GitHubSourceReadAlreadyStarted');
      started=true;pending=true;
      try {
        if(initialAuthorization?.grant!==grant||initialAuthorization.scope!==scope ||
            initialAuthorization.useId!==`${nonce}-read-0`)fail('ForeignGitHubSourceRead');
        managed!.context=context;managed!.project=githubReadMethod(context,'project');
        const consumePage=githubReadMethod(context,'consumePage');
        const consumeObservation=githubReadMethod(context,'consumeObservation');
        await readGitHubRowsByNode({moon: moon!,repository: repository!,filters:{state:'all',labels:[]},credential: credential!,
          limits: limits!,signal:preparedRead!.signal,
          authorizationFor:index=>Object.freeze({...initialAuthorization,useId:`${nonce}-read-${index}`}),
          callResource:(input: unknown)=>readGitHubSourceChild(context,originalAuthorization!,input),
          // The bound Reader already charges the actual response exactly once.
          // The existing codec still decides whether it is an observation or
          // a complete row page; no original ticket is synthesized here.
          consumeObservation:()=>Reflect.apply(consumeObservation,context,[]),
          consumePage:rows=>Reflect.apply(consumePage,context,[rows]),
        },resource as Resource,managed!);
      } finally {pending=false;}
    },
    retire() {
      if(this!==sequence)fail('ForeignGitHubSourceRead');
      if(pending)return false;
      if(retired)return true;
      const prefix=managed!.prefix;
      if(prefix!==undefined){
        // This is the original constructor-supplied synchronous projector,
        // not context.project's read-current fence. Its existing borrower
        // retains invalid async results; a failure leaves this SAME page for
        // cleanup retry. No new registry, issuer or physical ACK is created.
        if (prefix.read !== undefined) {
          const result = Reflect.apply(retireProjection!, undefined, [moon!.githubRetireRead, moon, [prefix.read]]);
          if (result !== undefined) fail('InvalidGitHubDecoderRetirement');
          prefix.read = undefined;
        }
        prefix.responses.length = 0;
      }
      for(const value of managed!.escaped)if(retainedReads.get(value)===prefix)retainedReads.delete(value);
      managed!.escaped.clear();managed!.context=managed!.project=managed!.prefix=undefined;
      moon=site=repository=preparedRead=originalAuthorization=limits=responseCapacity=retireProjection=credential=capacity=undefined;
      grant=scope=resource=nonce=undefined;
      managed=undefined;retired=true;
      return true;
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
