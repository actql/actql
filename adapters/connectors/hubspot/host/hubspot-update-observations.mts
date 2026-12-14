// HubSpot's existing Native Account/Catalog/target decoders inside the SAME
// installed row Effect's independently authorized physical read slots. This
// adapter does not grant reads, approve a target, claim or send an update.
import {createHash} from 'node:crypto';
import {types as nodeTypes} from 'node:util';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {ownHttpRequest, type HttpRequestValidation} from '../../../host-common/http-exchange.mjs';
import {projectHubSpotAccountIdentity, HUBSPOT_ACCOUNT_DETAILS_OPERATION} from '../site/hubspot-account-read.mjs';
import {HUBSPOT_PROPERTIES_READ_OPERATION} from '../site/hubspot-object-read.mjs';
import {HUBSPOT_OBJECT_BATCH_READ_OPERATION} from '../site/hubspot-target-read.mjs';
import type {HubSpotResourceInput, HubSpotResponse, HubSpotObservationCause} from '../site/hubspot-account-read.mjs';
import type {createHubSpotUpdateRequestAdapter, HubSpotUpdateMember, InstalledHubSpotUpdateMapping} from './hubspot-update-request.mjs';

export type HubSpotEffectHttpRead = Readonly<{
  hubspotRecheckAccountIdentityJson: Parameters<typeof projectHubSpotAccountIdentity>[0]['moon']['hubspotRecheckAccountIdentityJson'];
  hubspotPropertyCatalogObjectType(catalog: unknown): string;
  hubspotRecordReadBody(request: unknown): string;
  hubspotRecheckRecordReadRequest(request: unknown, catalog: unknown, maxProperties: number): unknown;
  hubspotProjectRecordRead(request: unknown, bytes: Uint8Array, maxBytes: number, maxNodes: number,
    maxDepth: number, maxRows: number, maxColumns: number, maxCursorUnits: number, maxValueNodes: number,
    maxValueTextBytes: number, maxOutputBytes: number, maxOutputNodes: number, maxOutputDepth: number): unknown;
  hubspotRecordReadWire(observation: unknown): string;
  hubspotRequireHttpReadStatus(accepted: boolean, status: () => number | undefined, code: string): void;
  hubspotHttpPropertiesPath(objectType: string): string;
  hubspotHttpTargetRequest(objectType: string, body: string, maxBytes: number): Request;
  hubspotHttpEffectReadUsesTargetGate(slot: string, hasGate: boolean): boolean;
  hubspotOpenPropertyHttpRead(catalog: unknown, slot: string, maxBytes: number, maxNodes: number,
    maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
  hubspotPreparePropertyHttpRead(read: unknown, body: Uint8Array): readonly number[];
  hubspotConsumePropertyHttpRead(read: unknown, body: Uint8Array): unknown;
  hubspotRetirePropertyHttpRead(read: unknown): void;
  hubspotRunHttpDescription<Value>(account: () => Promise<unknown>,
    schema: (identity: unknown) => Promise<Value>): Promise<HttpResult<Value>>;
  hubspotRunHttpTargets<Value>(count: number, account: (index: number) => Promise<unknown>,
    schemaBefore: (index: number) => Promise<unknown>, observe: (index: number, fresh: unknown) => Promise<Value>,
    schemaAfter: (index: number) => Promise<unknown>): Promise<HttpResult<readonly Value[]>>;
}>;
type Requests = ReturnType<typeof createHubSpotUpdateRequestAdapter>;
type RequestPorts = Pick<Requests, 'nativeTargetRead' | 'objectType'> &
  Readonly<{requestFacts(request: unknown): Pick<ReturnType<Requests['requestFacts']>, 'target'>}>;
type Limits = Readonly<Record<(typeof limitNames)[number], number>>;
type Options = Readonly<{moon: unknown; portalId: string; installedFor(member: HubSpotUpdateMember): Omit<Selection, 'objectType'> | undefined;
  requests: RequestPorts; limits: unknown; maxRows?: number; requestValidation?: HttpRequestValidation}>;
type CatalogSlot = 'schema' | 'schema-before' | 'schema-after';
export type HubSpotReadSlot = 'account' | CatalogSlot | 'target';
type Request = Readonly<{method: 'GET' | 'POST'; path: string; query: readonly (readonly string[])[];
  headers: readonly (readonly string[])[]; body?: string}>;
type HttpResult<Value> = Readonly<{ok: true; value: Value} | {ok: false; error: unknown}>;
const unwrapHttp = <Value,>(result: HttpResult<Value>): Value => {
  if (!result.ok) throw result.error;
  return result.value;
};
type Preparation = Readonly<{prepare(body: Uint8Array): readonly number[]; retire(): void}>;
type Project<Value> = ((bytes: Uint8Array) => Value) & Readonly<{responsePreparation?: Preparation}>;
type Consume<Value> = ((response: HubSpotResponse) => Value) & Readonly<{responsePreparation?: Preparation}>;
type RequestInput = Pick<HubSpotResourceInput, 'grant' | 'useId' | 'operations' | 'maxRequestBytes' |
  'maxResponseBytes' | 'returnRejectedResponse' | 'signal' | 'currentBeforeSend'>;
export type HubSpotReadAuthorization = Readonly<{useId: string; grant?: unknown; originalAuthorization?: unknown}>;
type ReadScope = Readonly<{authorizationFor(slot: HubSpotReadSlot, row: number): HubSpotReadAuthorization | PromiseLike<HubSpotReadAuthorization>;
  readChild<Value>(authorization: unknown, input: RequestInput, row: number, slot: HubSpotReadSlot,
    consume: Consume<Value>): Value | PromiseLike<Value>;
  readTarget?<Value>(row: number, request: Request, consume: Consume<Value>, verify: () => Promise<void>): Value | PromiseLike<Value>;
  verify(slot: HubSpotReadSlot): unknown; signal?: AbortSignal}>;
type Read = <Value>(slot: HubSpotReadSlot, operation: string, request: Request, rowIndex: number, project: Project<Value>) => Promise<Value>;
type Selection = Pick<InstalledHubSpotUpdateMapping, 'catalog' | 'resource' | 'mappingCid' | 'mappingRef'> &
  Readonly<{objectType: string}>;
export type HubSpotUpdateCurrent = Readonly<{identity: ReturnType<typeof projectHubSpotAccountIdentity>; catalog: unknown}>;
type Describe = ReadScope & Readonly<{member: HubSpotUpdateMember}>;
type ObserveTargets = Describe & Readonly<{current: HubSpotUpdateCurrent; entries: readonly Readonly<{request: unknown}>[]}>;

const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const encode = (value: unknown) => canonicalJson(value, {dataKeys: true});
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(encode(value)).digest('hex');
const limitNames = ['maxResponseBytes', 'maxRequestBytes', 'maxNodes', 'maxDepth', 'maxProperties',
  'maxNameUnits', 'maxRows', 'maxColumns', 'maxCursorUnits', 'maxValueNodes', 'maxValueTextBytes',
  'maxOutputBytes', 'maxOutputNodes', 'maxOutputDepth', 'maxRequestNodes', 'maxRequestDepth'] as const;
const capture = <Key extends string,>(object: unknown, names: readonly Key[]) => {
  if (!object || nodeTypes.isProxy(object)) fail('InvalidHubSpotUpdateObservation');
  return Object.fromEntries(names.map(name => {
    const field = Object.getOwnPropertyDescriptor(object, name);
    if (!field || !Object.hasOwn(field, 'value')) fail('InvalidHubSpotUpdateObservation');
    return [name, field.value];
  })) as Record<Key, unknown>;
};

export class HubSpotUpdateObservationFailure extends Error {
  declare readonly code: unknown;
  declare readonly observations: readonly HubSpotResponse[];

  constructor(cause: HubSpotObservationCause, observations: readonly HubSpotResponse[]) {
    super('HubSpotUpdateObservationFailed', {cause});
    this.code = cause?.code ?? 'HubSpotUpdateObservationFailed';
    Object.defineProperty(this, 'observations', {value: Object.freeze(observations.slice())});
  }
}

export function createHubSpotUpdateObservationAdapter({moon, portalId, installedFor, requests, limits, maxRows, requestValidation}: Options) {
  if (!/^[1-9][0-9]{0,10}$/u.test(portalId ?? '') || typeof installedFor !== 'function' ||
      nodeTypes.isProxy(installedFor) || nodeTypes.isAsyncFunction(installedFor)) fail('InvalidHubSpotUpdateObservation');
  const native = capture(moon, ['hubspotRecheckAccountIdentityJson', 'hubspotPropertyCatalogObjectType',
    'hubspotRecordReadBody', 'hubspotRecheckRecordReadRequest', 'hubspotProjectRecordRead', 'hubspotRecordReadWire',
    'hubspotRequireHttpReadStatus', 'hubspotHttpPropertiesPath', 'hubspotHttpTargetRequest',
    'hubspotHttpEffectReadUsesTargetGate', 'hubspotOpenPropertyHttpRead', 'hubspotPreparePropertyHttpRead',
    'hubspotConsumePropertyHttpRead', 'hubspotRetirePropertyHttpRead', 'hubspotRunHttpDescription',
    'hubspotRunHttpTargets']) as HubSpotEffectHttpRead;
  if (Object.values(native).some(method => typeof method !== 'function' || nodeTypes.isProxy(method) ||
      nodeTypes.isAsyncFunction(method))) fail('InvalidHubSpotUpdateObservation');
  const policy = Object.freeze(capture(limits, limitNames)) as Limits;
  // One physical batch-read decodes one target. The checked member may own
  // several serial target rows, each with its own current/grant/child slots.
  const rowLimit = maxRows === undefined ? policy.maxRows : maxRows;
  if (!Object.values(policy).every(value => Number.isSafeInteger(value) && value > 0 && value <= 2147483647) ||
      policy.maxRows > 100 || !Number.isSafeInteger(rowLimit) || rowLimit < 1 || rowLimit > 100) {
    fail('InvalidHubSpotUpdateObservation');
  }
  const request = Object.freeze(capture(requests, ['requestFacts', 'nativeTargetRead', 'objectType'])) as RequestPorts;
  if (Object.values(request).some(method => typeof method !== 'function')) fail('InvalidHubSpotUpdateObservation');
  const currents = new WeakMap<HubSpotUpdateCurrent, Selection>();
  const selected = (member: HubSpotUpdateMember) => {
    const original = installedFor(member);
    if (!original || !Object.isFrozen(original) || nodeTypes.isProxy(original)) fail('ForeignHubSpotUpdateMapping');
    const fields = capture(original, ['catalog', 'resource', 'mappingCid', 'mappingRef']) as Omit<Selection, 'objectType'>;
    if (member?.kind !== 'update' || fields.resource !== member.resource ||
        fields.mappingCid !== member.mapping?.mappingCid || fields.mappingRef !== member.mapping?.mappingRef) {
      fail('ForeignHubSpotUpdateMapping');
    }
    const objectType = native.hubspotPropertyCatalogObjectType(fields.catalog);
    if (typeof objectType !== 'string' || !objectType || objectType === '.' || objectType === '..' ||
        objectType.length > policy.maxNameUnits) fail('ForeignHubSpotUpdateCatalog');
    return {...fields, objectType};
  };
  const scope = ({authorizationFor, readChild, readTarget, verify, signal}: ReadScope, observations: HubSpotResponse[]) => {
    if ([authorizationFor, readChild, verify].some(value => typeof value !== 'function')) {
      fail('HubSpotUpdateReadChildUnavailable');
    }
    const current = async (slot: HubSpotReadSlot) => {signal?.throwIfAborted(); await verify(slot); signal?.throwIfAborted();};
    return async <Value,>(slot: HubSpotReadSlot, operation: string, request: Request,
      rowIndex: number, project: Project<Value>) => {
      await current(slot);
      const consume = (response: HubSpotResponse) => {
        // The original child retains failed response custody. Snapshot and
        // decode before that child's projection-complete/shrink boundary.
        observations.push(response);
        native.hubspotRequireHttpReadStatus(response.accepted, () => response.statusCode, 'HubSpotUpdateReadRejected');
        return project(response.body);
      };
      if(project.responsePreparation!==undefined)Object.defineProperty(consume,'responsePreparation',
        {value:project.responsePreparation});
      if (native.hubspotHttpEffectReadUsesTargetGate(slot, readTarget !== undefined)) {
        const result = await readTarget!(rowIndex, request, consume, () => current(slot));
        await current(slot);
        return result;
      }
      const selectedAuthorization = await authorizationFor(slot, rowIndex);
      await current(slot);
      if (!selectedAuthorization || nodeTypes.isProxy(selectedAuthorization)) fail('InvalidHubSpotUpdateAuthorization');
      const original = Object.getOwnPropertyDescriptor(selectedAuthorization, 'originalAuthorization');
      // The metadata caller keeps its same Site-issued authorization beside
      // the physical useId. Target rows retain their existing grant entrance.
      if (original !== undefined && (!Object.hasOwn(original, 'value') ||
          !original.value || nodeTypes.isProxy(original.value) || !Object.isFrozen(original.value))) {
        fail('InvalidHubSpotUpdateAuthorization');
      }
      const authorization = original === undefined ? selectedAuthorization : original.value;
      const http = ownHttpRequest(request, undefined, requestValidation);
      const input: RequestInput = {grant: authorization.grant, useId: selectedAuthorization.useId,
        operations: new Map([[operation, Object.freeze({method: http.method, path: http.target,
          headers: http.headers, ...(http.body === undefined ? {} : {body: http.body})})]]),
        maxRequestBytes: policy.maxRequestBytes, maxResponseBytes: policy.maxResponseBytes,
        returnRejectedResponse: true, signal, currentBeforeSend: () => current(slot)};
      const result = await readChild(authorization, input, rowIndex, slot, consume);
      await current(slot);
      return result;
    };
  };
  const account = (read: Read, rowIndex: number) => read('account', HUBSPOT_ACCOUNT_DETAILS_OPERATION,
    {method: 'GET', path: '/account-info/v3/details', query: [], headers: [['accept', 'application/json']]}, rowIndex,
    body => projectHubSpotAccountIdentity({moon: native, body, originalPortalId: portalId, limits: policy}));
  const catalog = (read: Read, slot: CatalogSlot, original: Selection, rowIndex: number) => {
    const path = native.hubspotHttpPropertiesPath(original.objectType);
    const originalRead = native.hubspotOpenPropertyHttpRead(original.catalog, slot, policy.maxResponseBytes,
      policy.maxNodes, policy.maxDepth, policy.maxProperties, policy.maxNameUnits);
    const project = (body: Uint8Array) => checked(native.hubspotConsumePropertyHttpRead(originalRead, body));
    Object.defineProperty(project, 'responsePreparation', {value: Object.freeze({
      prepare(body: Uint8Array) {return native.hubspotPreparePropertyHttpRead(originalRead, body);},
      retire() {native.hubspotRetirePropertyHttpRead(originalRead);},
    })});
    return read(slot, HUBSPOT_PROPERTIES_READ_OPERATION,
      {method: 'GET', path, query: [], headers: [['accept', 'application/json']]}, rowIndex, project);
  };
  return Object.freeze({
    async describe(options: Describe) {
      const original = selected(options.member), observations: HubSpotResponse[] = [];
      try {
        const read = scope(options, observations);
        const result = unwrapHttp(await native.hubspotRunHttpDescription(() => account(read, 0),
          async identity => Object.freeze({identity: identity as HubSpotUpdateCurrent['identity'],
            catalog: await catalog(read, 'schema', original, 0)})));
        currents.set(result, original);
        return result;
      } catch (cause) {throw new HubSpotUpdateObservationFailure(cause as HubSpotObservationCause, observations);}
    },
    async observeTargets(options: ObserveTargets) {
      const original = selected(options.member), prior = currents.get(options.current), observations: HubSpotResponse[] = [];
      if (!prior || prior.catalog !== original.catalog || prior.mappingCid !== original.mappingCid ||
          prior.mappingRef !== original.mappingRef || !Array.isArray(options.entries) ||
          options.entries.length > rowLimit) fail('ForeignHubSpotUpdateCurrent');
      try {
        const read = scope(options, observations);
        return unwrapHttp(await native.hubspotRunHttpTargets(options.entries.length,
          index => account(read, index),
          index => catalog(read, 'schema-before', original, index),
          async (rowIndex, fresh) => {
            const entry = options.entries[rowIndex];
            const facts = request.requestFacts(entry.request);
            if (request.objectType(entry.request) !== original.objectType) fail('ForeignHubSpotUpdateTarget');
            const target = request.nativeTargetRead(entry.request);
            checked(native.hubspotRecheckRecordReadRequest(target, fresh, policy.maxProperties));
            checked(native.hubspotRecheckRecordReadRequest(target, options.current.catalog, policy.maxProperties));
            const body = native.hubspotRecordReadBody(target);
            const targetRequest = native.hubspotHttpTargetRequest(original.objectType, body, policy.maxRequestBytes);
            return read('target', HUBSPOT_OBJECT_BATCH_READ_OPERATION, targetRequest, rowIndex, bytes => {
                const decoded = checked(native.hubspotProjectRecordRead(target, bytes,
                  policy.maxResponseBytes, policy.maxNodes, policy.maxDepth, 1, policy.maxColumns,
                  policy.maxCursorUnits, policy.maxValueNodes, policy.maxValueTextBytes,
                  policy.maxOutputBytes, policy.maxOutputNodes, policy.maxOutputDepth));
                const wire = native.hubspotRecordReadWire(decoded), value = JSON.parse(wire);
                if (JSON.stringify(value) !== wire || !Array.isArray(value) || value.length !== 1 ||
                    value[0].id !== facts.target) fail('ForeignHubSpotUpdateTarget');
                return Object.freeze({identity: facts.target, before: Object.freeze(value[0].properties),
                  versionCid: cid({portalId, objectType: original.objectType, mappingCid: original.mappingCid,
                    mappingRef: original.mappingRef, wire})});
              });
          }, index => catalog(read, 'schema-after', original, index)));
      } catch (cause) {throw new HubSpotUpdateObservationFailure(cause as HubSpotObservationCause, observations);}
    },
  });
}
