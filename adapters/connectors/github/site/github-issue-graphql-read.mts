// The Node boundary lends the existing credential and preserves each original
// response and RowRun ticket. MoonBit owns request, page and stop decisions.
import {types} from 'node:util';
import {releaseConnectorReadPrefix, runNodeConnectorRead} from '../../../host-common/node-connector-read.mjs';
import type {Authorization, Credential, NodeConnectorReadOptions, Ports, Prefix, Preparation,
  ReadOutput, Response} from '../../../host-common/node-connector-read.mjs';

type Method<Result = unknown> = (...args: unknown[]) => Result;
type Repository = Readonly<{nodeId: string; databaseId: number; nameWithOwner: string}>;
type Limits = Readonly<{
  maxPages: number; maxRows: number; maxBytes: number; maxNodes: number; maxDepth: number;
  maxRequestBytes: number; perPage: number; maxSubjects?: number;
}>;
type Filters = Readonly<{state: string; labels?: readonly string[]; since?: string}>;
type Resource = 'issues' | 'pull_requests' | 'issue_comments';
type Runtime = Readonly<{
  githubPrepareRead(...args: unknown[]): Preparation;
  githubRunRead(read: unknown, ports: Ports): Promise<ReadOutput>;
  githubRetireRead(read: unknown): boolean;
}>;
type ReadOptions = NodeConnectorReadOptions & Readonly<{
  moon: Runtime; repository: Repository; filters?: Filters; limits: Limits;
}>;
type Managed = {prefix: Prefix | undefined; escaped: Set<object>; context: unknown; project: Method | undefined};
type ReadSetup = Readonly<{resource: string; nonce: string; runInvocationCid: string;
  dispatchRequestCid: string; signal?: AbortSignal}>;
type SequenceOptions = Readonly<{
  moon: Runtime; site: Readonly<{credential: Credential}>; repository: Repository; preparedRead: ReadSetup;
  originalAuthorization: Authorization; limits: Limits;
  responseCapacity(largestBodyBytes: number, occurrences: number, retainedBodyBytes: bigint,
    previousBodyBytes: bigint, currentBodyBytes: number): unknown;
  retireProjection: (operation: Method, receiver: Runtime, args: readonly unknown[]) => unknown;
}>;
type RetirableSequenceOptions = {[Key in keyof SequenceOptions]: SequenceOptions[Key] | undefined};
type Sequence = Readonly<{
  responseCapacity(bytes: number, body: unknown, target: unknown, retainedBodyBytes: bigint, occurrences: number): unknown;
  read(context: unknown, initialAuthorization: Authorization): Promise<void>;
  retire(): boolean;
}>;

export const GITHUB_GRAPHQL_READ_OPERATION = 'github:graphql:read';
export const GITHUB_GRAPHQL_PATH = '/graphql';

const fail: (code: string, details?: object) => never = (code, details = {}) => {
  throw Object.assign(new Error(code), {code, ...details});
};
export function readGitHubIssuesByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'issues');
}

export function readGitHubPullRequestsByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'pull_requests');
}

export function readGitHubIssueCommentsByNode(options: ReadOptions) {
  return readGitHubRowsByNode(options, 'issue_comments');
}

async function readGitHubRowsByNode(options: ReadOptions, resource: Resource, managed?: Managed) {
  const {moon, repository, filters = {state: 'all'}, credential, callResource, authorizationFor,
    chargePage, consumeObservation, consumePage, limits} = options;
  if (!moon || typeof moon.githubPrepareRead !== 'function' ||
      typeof moon.githubRunRead !== 'function' || typeof moon.githubRetireRead !== 'function' ||
      typeof authorizationFor !== 'function' || !credential || typeof callResource !== 'function' ||
      (chargePage !== undefined && typeof chargePage !== 'function') ||
      (consumeObservation !== undefined && typeof consumeObservation !== 'function')) fail('InvalidGitHubRead');
  const prefix: Prefix = {responses: [], read: undefined};
  if (managed !== undefined) managed.prefix = prefix;
  const invoke = (method: Method, args: unknown[]) => managed === undefined ?
    Reflect.apply(method, moon, args) :
    Reflect.apply(managed.project!, managed.context, [method, moon, args]);
  return runNodeConnectorRead(options, {
    prefix,
    escaped: managed?.escaped,
    collectRows: managed === undefined,
    isolateBodies: managed !== undefined,
    codes: {originalChanged: 'GitHubResponseOriginalChanged', observationNotAdmitted: 'GitHubObservationNotAdmitted'},
    prepare: () => {
      const since = filters.since;
      return invoke(moon.githubPrepareRead, [resource, repository?.nodeId, repository?.databaseId,
        repository?.nameWithOwner, filters.state, filters.labels ?? [], since !== undefined, since,
        limits?.maxPages, limits?.maxRows, limits?.perPage, limits?.maxBytes, limits?.maxNodes,
        limits?.maxDepth, limits?.maxRequestBytes, limits?.maxSubjects,
        chargePage !== undefined && (consumeObservation === undefined || consumePage === undefined)]) as Preparation;
    },
    run: (read, ports) => moon.githubRunRead(read, ports),
    retire: managed === undefined ? read => {
      if (!moon.githubRetireRead(read)) fail('InvalidGitHubDecoderRetirement');
    } : undefined,
    current: managed === undefined ? undefined : () => { invoke(() => undefined, []); },
  });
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
  let phase: 'prepared' | 'running' | 'finished' | 'retired' = 'prepared';
  let largest=0,responses=0,previousBodyBytes=0n,capacity: unknown;
  const sequence=Object.freeze({
    responseCapacity(bytes: number, _body: unknown, _target: unknown, retainedBodyBytes: bigint, occurrences: number) {
      if(this!==sequence||phase!=='running'||!Number.isSafeInteger(bytes)||bytes<0||bytes>limits!.maxBytes||
          responses>=limits!.maxPages||occurrences!==responses+1||typeof retainedBodyBytes!=='bigint')
        fail('InvalidGitHubSourceResponseExtent');
      // The Host's original Reader owns the retained prefix. The largest
      // body still bounds the workspace for one physical response.
      largest=Math.max(largest,bytes);responses=occurrences;
      capacity=responseCapacity!(largest,responses,retainedBodyBytes,previousBodyBytes,bytes);
      previousBodyBytes=retainedBodyBytes;
      return capacity;
    },
    async read(context: unknown,initialAuthorization: Authorization) {
      if(this!==sequence||phase!=='prepared')fail('GitHubSourceReadAlreadyStarted');
      phase='running';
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
      } finally {phase='finished';}
    },
    retire() {
      if(this!==sequence)fail('ForeignGitHubSourceRead');
      if(phase==='running')return false;
      if(phase==='retired')return true;
      const prefix=managed!.prefix;
      if(prefix!==undefined){
        // This is the original constructor-supplied synchronous projector,
        // not context.project's read-current fence. Its existing borrower
        // retains invalid async results; a failure leaves this SAME page for
        // cleanup retry. No new registry, issuer or physical ACK is created.
        if (prefix.read !== undefined) {
          const result = Reflect.apply(retireProjection!, undefined, [moon!.githubRetireRead, moon, [prefix.read]]);
          if (result !== true) fail('InvalidGitHubDecoderRetirement');
          prefix.read = undefined;
        }
        releaseConnectorReadPrefix(prefix, managed!.escaped);
      }
      managed!.context=managed!.project=managed!.prefix=undefined;
      moon=site=repository=preparedRead=originalAuthorization=limits=responseCapacity=retireProjection=credential=capacity=undefined;
      grant=scope=resource=nonce=undefined;
      managed=undefined;phase='retired';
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
