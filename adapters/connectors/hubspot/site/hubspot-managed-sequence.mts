import {checked} from '../../../host-common/runtime-result.mjs';
import {projectHubSpotAccountIdentity, HUBSPOT_ACCOUNT_DETAILS_OPERATION} from './hubspot-account-read.mjs';
import {HUBSPOT_OBJECT_LIST_OPERATION, HUBSPOT_PROPERTIES_READ_OPERATION} from './hubspot-object-read.mjs';
import type {readHubSpotObjects} from './hubspot-object-read.mjs';
import type {HubSpotResponse} from './hubspot-account-read.mjs';

type ObjectRead = Parameters<typeof readHubSpotObjects>[0];
type MetadataOperation = typeof HUBSPOT_ACCOUNT_DETAILS_OPERATION | typeof HUBSPOT_PROPERTIES_READ_OPERATION;
type Operation = MetadataOperation | typeof HUBSPOT_OBJECT_LIST_OPERATION;
type SuppliedAuthorization = Readonly<{originalAuthorization: unknown; authorization: unknown; verifyCurrent?(): unknown}>;
type Query = readonly (readonly [string, string])[];
type Request = Readonly<{method: string; path: string; query: Query;
  headers: readonly (readonly string[])[]; responseHeaders: readonly string[]}>;
type Response = Pick<HubSpotResponse, 'accepted' | 'statusCode' | 'body'>;
type ReadChild<Value> = Readonly<{operation: Operation; prepare():
  Readonly<{original: object; request: Request; project(response: Response): Value}> &
  Partial<SuppliedAuthorization>}>;
type Row = Readonly<Record<string, unknown> & {id: string}>;
type Context = Readonly<{signal: AbortSignal; readChild<Value>(options: ReadChild<Value>): Promise<Value>;
  consumeObservation(): Promise<void>; consumePage(rows: readonly Row[]): Promise<void>}>;
type RunResult = Readonly<{ok: true} | {ok: false; error: unknown}>;
type Native = Pick<ObjectRead['moon'], 'hubspotRecheckAccountIdentityJson' | 'hubspotProjectObjectPage' |
  'hubspotObjectPageRowsWire'> & Readonly<{
  hubspotOpenManagedHttpRead(original: unknown, objectType: string, selected: readonly string[],
    maxRequests: number, maxPages: number, maxRows: number, perPage: number, maxColumns: number,
    maxBytes: number, maxNodes: number, maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
  hubspotManagedHttpReadCurrent(read: unknown): void;
  hubspotManagedHttpCapacity(read: unknown, bytes: number, body: Uint8Array, path: string, received: string,
    responseCount: number): Readonly<{bodies: readonly number[]; geometry: readonly number[]}>;
  hubspotManagedHttpPropertyCatalog(read: unknown, body: Uint8Array, original: unknown): unknown;
  hubspotManagedHttpCheckRows(read: unknown, page: unknown): void;
  hubspotManagedHttpPageResult(page: unknown, wire: string): unknown;
  hubspotRequireHttpReadStatus(accepted: boolean, status: () => number | undefined, code: string): void;
  hubspotRunManagedHttpRead(read: unknown,
    receive: (operation: Operation, metadata: boolean, index: number, pageRows: number, request: Request) => Promise<unknown>,
    consumeMetadata: () => Promise<void>, consumeRows: (wire: string) => Promise<void>,
    checkCurrent: () => Promise<void>): Promise<RunResult>;
  hubspotRetireManagedHttpRead(read: unknown): boolean;
}>;
type Options = Pick<ObjectRead, 'originalPortalId' | 'originalCatalog' | 'objectType' | 'properties' | 'limits'> &
  Readonly<{moon: Native; authorizeMetadata?(operation: MetadataOperation, index: number, signal: AbortSignal):
    SuppliedAuthorization | PromiseLike<SuppliedAuthorization>;
  responseCapacity(bodies: readonly number[], receivedBytes: bigint, geometry: readonly number[] | undefined): unknown}>;
type Sequence = Readonly<{responseCapacity(bytes: number, body: Uint8Array, path: string, receivedBytes: bigint,
  responseCount: number): unknown; read(context: Context): Promise<void>; retire(): boolean}>;
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const names = ['hubspotRecheckAccountIdentityJson', 'hubspotProjectObjectPage', 'hubspotObjectPageRowsWire',
  'hubspotOpenManagedHttpRead', 'hubspotManagedHttpReadCurrent', 'hubspotManagedHttpCapacity',
  'hubspotManagedHttpPropertyCatalog', 'hubspotManagedHttpCheckRows', 'hubspotManagedHttpPageResult',
  'hubspotRequireHttpReadStatus', 'hubspotRunManagedHttpRead', 'hubspotRetireManagedHttpRead'] as const;

export function prepareHubSpotManagedSequence({moon, originalPortalId, originalCatalog,
  objectType, properties, limits, authorizeMetadata, responseCapacity}: Options) {
  if (names.some(name => typeof moon?.[name] !== 'function') ||
      authorizeMetadata !== undefined && typeof authorizeMetadata !== 'function' ||
      typeof responseCapacity !== 'function' || typeof objectType !== 'string' ||
      !Array.isArray(properties) || properties.some(name => typeof name !== 'string')) fail('InvalidHubSpotManagedSequence');
  const provider = Object.freeze(Object.fromEntries(names.map(name => [name, moon[name]]))) as Native;
  const selected = Object.freeze(properties.slice());
  const read = provider.hubspotOpenManagedHttpRead(originalCatalog, objectType, selected,
    limits.maxRequests, limits.maxPages, limits.maxRows, limits.perPage, limits.maxColumns,
    limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, limits.maxProperties, limits.maxNameUnits);
  const current = () => provider.hubspotManagedHttpReadCurrent(read);
  const requireReceiver = (receiver: unknown) => {
    if (receiver !== sequence) fail('ForeignHubSpotManagedSequence');
  };
  const projectors = Object.freeze({
    [HUBSPOT_ACCOUNT_DETAILS_OPERATION]: (body: Uint8Array) =>
      projectHubSpotAccountIdentity({moon: provider, body, originalPortalId, limits}),
    [HUBSPOT_PROPERTIES_READ_OPERATION]: (body: Uint8Array) =>
      checked(provider.hubspotManagedHttpPropertyCatalog(read, body, originalCatalog)),
    [HUBSPOT_OBJECT_LIST_OPERATION]: (body: Uint8Array, pageRows: number) => {
      const original = checked(provider.hubspotProjectObjectPage(body, originalCatalog, selected,
        limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, pageRows, limits.maxColumns,
        limits.maxCursorUnits, limits.maxValueNodes, limits.maxValueTextBytes));
      const wire = checked(provider.hubspotObjectPageRowsWire(original, limits.maxRowsWireBytes,
        limits.maxRowsWireNodes, limits.maxRowsWireDepth)) as string;
      provider.hubspotManagedHttpCheckRows(read, original);
      return provider.hubspotManagedHttpPageResult(original, wire);
    },
  });
  const sequence: Sequence = Object.freeze({
    responseCapacity(bytes, body, path, receivedBytes, responseCount) {
      requireReceiver(this);
      const {bodies, geometry} = provider.hubspotManagedHttpCapacity(read, bytes, body, path,
        typeof receivedBytes === 'bigint' ? receivedBytes.toString() : '', responseCount);
      return responseCapacity(bodies, receivedBytes, geometry);
    },
    async read(context) {
      requireReceiver(this);
      const checkCurrent = async () => {current(); context.signal.throwIfAborted();};
      const result = await provider.hubspotRunManagedHttpRead(read,
        async (operation, metadata, index, pageRows, request) => {
          const supplied = metadata ? await authorizeMetadata?.(operation as MetadataOperation, index, context.signal) : undefined;
          await checkCurrent();
          return context.readChild({operation, prepare() {
            current();
            return Object.freeze({original: Object.freeze({}), ...supplied, request, project(response) {
              current();
              provider.hubspotRequireHttpReadStatus(response.accepted, () => response.statusCode, 'HubSpotReadRejected');
              return projectors[operation](response.body, pageRows);
            }});
          }});
        },
        async () => {await context.consumeObservation(); current();},
        async wire => {await context.consumePage(JSON.parse(wire) as readonly Row[]); current();},
        checkCurrent);
      if (!result.ok) throw result.error;
    },
    retire() {
      requireReceiver(this);
      return provider.hubspotRetireManagedHttpRead(read);
    },
  });
  return sequence;
}
