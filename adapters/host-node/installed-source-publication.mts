import {createHash, randomUUID} from 'node:crypto';
import {mkdir, readFile, rename, writeFile} from 'node:fs/promises';
import {dirname, isAbsolute} from 'node:path';
import {checked} from '../host-common/runtime-result.mjs';
import {contentCid} from './local-account-config.mjs';
import {invokeScopedCredentialOperation} from '../host-common/owned-invocation-context.mjs';
import type {callHttpsCredentialResource} from '../site-node/https-credential-resource.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {installRowSourceAuthorization, openRowSourceCredentialSite} from './installed-row-source.mjs';
import type {installedConnectorFor} from './installed-connectors.mjs';
import {readBoundedConfigurationText} from './source-profile-json.mjs';

export type PublicationBindings = Readonly<{
  root: string;
  principalId: string;
  moon: unknown;
  installation: ReturnType<typeof installedConnectorFor>;
  profile: unknown;
  resolveSecret?: unknown;
  runtimeBundleCid?: string;
  providerMoon?: unknown;
}>;
type BoundPublication = Readonly<{
  originals: PublicationBindings;
  publish: () => Promise<unknown>;
}>;
type SelectedPublication = Readonly<{profileWire: string; binding: BoundPublication}>;
type SourceDeclarationRuntime = Readonly<{
  clientOpenSourceDeclarationPublication(id: string): object;
  clientSourceDeclarationPublicationId(owner: object): string;
  clientRequireSourceDeclarationPublication(owner: object, signal: () => void,
    observed: unknown): string;
  clientObserveSourceDeclarationProfile(owner: object, profileWire: string): string;
  clientInvalidateSourceDeclarationObservation(owner: object): void;
  clientRetireSourceDeclarationPublication(owner: object): void;
  clientRunSourceDeclarationPublication(owner: object, prepare: () => Promise<SelectedPublication>,
    publish: (binding: BoundPublication) => Promise<unknown>,
    observe: (binding: BoundPublication) => Promise<void>): Promise<unknown>;
}>;

// The installed Source keeps this one request registry and supplies the
// profile reader it already uses to read and select the installed adapter.
export function createInstalledSourcePublicationRequests(readProfile: (path: unknown) => Promise<unknown>) {
  // The connector receives an empty token. The original runtime owns the
  // operation and its bindings, which are never exposed through that token.
  const publicationRequests = new WeakMap<object, Readonly<{
    runtime: SourceDeclarationRuntime; owner: object; path: unknown; signal?: AbortSignal;
  }>>();
  const publicationFailure: (code: string) => never = code => {
    throw Object.assign(new TypeError(code), {code});
  };

  function originalPublicationRequest(request: unknown) {
    const original = request !== null && typeof request === 'object'
      ? publicationRequests.get(request) : undefined;
    if (original === undefined) publicationFailure('ForeignInstalledSourcePublication');
    return original;
  }

  // Read-only lookup, including while original cleanup is pending. This UUID is
  // the Host's original request coordinate, never an issuer or a permission.
  function installedSourcePublicationRequestId(request: unknown) {
    const {runtime, owner} = originalPublicationRequest(request);
    return runtime.clientSourceDeclarationPublicationId(owner);
  }

  // A synchronous fence for the exact trusted installer pair. In particular it
  // can follow an awaited Account/Site/egress/resource check immediately before
  // the same journal claim/send, with no new await or caller boolean admission.
  // Those checks and physical cleanup are independent duties of that Site.
  function assertInstalledSourcePublicationRequest(request: unknown, originals: unknown) {
    const {runtime, owner, signal} = originalPublicationRequest(request);
    const issue = runtime.clientRequireSourceDeclarationPublication(owner, () => signal?.throwIfAborted(), originals);
    if (issue !== '') publicationFailure(issue);
  }

  // Observe only this request's original Host profile. This is not Account,
  // issuer, Site generation, credential, egress or funding authorization. The
  // physical adapter must still check all of those, and then use the synchronous
  // original-pair fence above. No replacement profile is returned to the caller.
  async function observeInstalledSourcePublicationCurrent(request: unknown, originals: unknown) {
    assertInstalledSourcePublicationRequest(request, originals);
    const {runtime, owner, path} = originalPublicationRequest(request);
    try {
      const observed = await readProfile(path);
      assertInstalledSourcePublicationRequest(request, originals);
      const issue = runtime.clientObserveSourceDeclarationProfile(owner, JSON.stringify(observed));
      if (issue !== '') publicationFailure(issue);
    } catch (cause) {
      // Observed replacement/failure cannot reopen this request if a caller later
      // restores equal bytes. Keep the original aliases for its cleanup only.
      runtime.clientInvalidateSourceDeclarationObservation(owner);
      throw cause;
    }
  }

  function openSourcePublication(path: unknown, id: string, moon: unknown, signal?: AbortSignal) {
    const runtime = moon as SourceDeclarationRuntime | undefined;
    if (typeof runtime?.clientOpenSourceDeclarationPublication !== 'function') {
      publicationFailure('InstalledSourcePublicationUnavailable');
    }
    const owner = runtime.clientOpenSourceDeclarationPublication(id);
    const request = Object.freeze({});
    publicationRequests.set(request, {runtime, owner, path, signal});
    return {
      request,
      retire: () => {
        runtime.clientRetireSourceDeclarationPublication(owner);
        publicationRequests.delete(request);
      },
      run: (prepare: () => Promise<SelectedPublication>) =>
        runtime.clientRunSourceDeclarationPublication(owner, prepare, binding => binding.publish(),
          binding => observeInstalledSourcePublicationCurrent(request, binding.originals)),
    };
  }

  return {openSourcePublication, installedSourcePublicationRequestId,
    assertInstalledSourcePublicationRequest, observeInstalledSourcePublicationCurrent};
}

type PublicationSite = Parameters<typeof openRowSourceCredentialSite>[0];
type OriginalPublicationSite = Extract<Awaited<ReturnType<typeof openRowSourceCredentialSite>>,
  {issueReadGrant: (...args: never[]) => unknown}>;
type PublicationAuthorization = Awaited<ReturnType<typeof installRowSourceAuthorization>>;
type PublicationDecision = NonNullable<Awaited<ReturnType<PublicationAuthorization['authorize']>>>;
type PublicationHttpResponse = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type PublicationHttpSite = Pick<PublicationSite, 'profile' | 'principalId' | 'connection' |
  'connectorRegistration' | 'connectorRevision' | 'runtimeBundleCid' | 'commonMoon' | 'ca' | 'responseHeaders'>;

type PublicationSiteDocument = Omit<PublicationHttpSite['profile'], 'resourceOrigin'> &
  Readonly<{apiOrigin: string; tokenEnvironment: string; caPath?: string}>;
export type PublicationSiteRuntime = Readonly<{
  clientSourcePublicationHttpSite(wire: string, version: string, fields: readonly string[]): string | undefined;
}>;
// The explicit publication uses the original Account, Site and credential.
// The codec supplies a request body and consumes the response, without
// receiving credential material, CA bytes, or the request lifetime.
async function openSourcePublicationHttpPorts({
  root, accountConfiguration, site: configuration, secretEnvironment, resolveSecret,
  operation, resource, path, method, subjectCid, publicationPath, signal, request, useSuffix, beforeSend,
}: Readonly<{
  root?: string;
  accountConfiguration: string;
  site: PublicationHttpSite;
  secretEnvironment: string;
  resolveSecret?: PublicationSite['resolveSecret'];
  operation: string;
  resource: string;
  path: string;
  method: Parameters<typeof invokeScopedCredentialOperation>[0]['method'];
  subjectCid: string;
  publicationPath: string;
  signal?: AbortSignal;
  request: PublicationHttpRequest;
  useSuffix: string;
  beforeSend?: () => void;
}>) {
  const {connection, principalId, connectorRegistration} = configuration;
  const authorization = await installRowSourceAuthorization({
    accountConfiguration, principalId, root, connectorRegistration});
  const secret = resolveSecret ?? (async () => {
    const value = process.env[secretEnvironment];
    if (!value) throw Object.assign(new Error('RemoteCredentialSecretUnavailable'),
      {code: 'RemoteCredentialSecretUnavailable'});
    return value;
  });
  const site = await openRowSourceCredentialSite({
    ...configuration, authorization, resolveSecret: secret,
    admitsApprovalTarget: () => false}) as OriginalPublicationSite;
  return {
    authorize: () => authorization.authorize('acquisition',
      {connection, resource, operation: 'read'}, {subjectCid, signal}),
    async send(decision: PublicationDecision) {
      beforeSend?.();
      const nonce = randomUUID();
      const runInvocationCid = 'sha256:' + createHash('sha256')
        .update(connectorRegistration + '-publication:' + nonce).digest('hex');
      const grant = site.issueReadGrant({
        operation, decision, resource, runInvocationCid, dispatchRequestCid: runInvocationCid, maxUses: 1});
      const response = await invokeScopedCredentialOperation({
        ...request, authorization: {...grant, useId: nonce + useSuffix},
        credential: site.credential, callResource: site.callResource, operation, method, path, signal,
      }) as PublicationHttpResponse;
      return {response, nonce};
    },
    async save(bytes: Uint8Array, nonce: string) {
      await mkdir(dirname(publicationPath), {recursive: true});
      const temporary = publicationPath + '.' + nonce;
      await writeFile(temporary, bytes, {mode: 0o600});
      await rename(temporary, publicationPath);
    },
    close: () => site.close(),
    retain: (cause: unknown) => retainInstalledHostInitializationFailure(cause, {sourceProfile: site}),
  };
}

type PublicationHttpRequest = Readonly<{
  body: string;
  headers: readonly (readonly [string, string])[];
  maxRequestBytes: number;
  maxResponseBytes: number;
}>;

type HttpPublicationDefinition = Omit<PublicationHttpRequest, 'body'> & Readonly<{
  siteVersion: string;
  siteFields: readonly string[];
  invalidSiteCode: string;
  invalidBindingCode: string;
  subjectVersion: string;
  operation: string;
  path: string;
  method: Parameters<typeof invokeScopedCredentialOperation>[0]['method'];
  resource: string;
  useSuffix: string;
  views: string;
}>;

export type HttpSourcePublicationProfile = Readonly<{
  accountConfigurationWire: string;
  connectorId: string;
  publicationPath: string;
  siteProfilePath: string;
}>;

type DeclarationProjection = Parameters<typeof import('./installed-row-source.mjs').rowSourceCheckEnvironment>[1] &
  Readonly<{catalog_cid: string}>;
export type HttpPublicationRuntime = PublicationSiteRuntime & Readonly<{
  clientProgramRowSourceRestoreRelationDeclaration(connector: string, registration: string,
    revision: string, views: string, expectedCatalogCid: string | undefined): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  clientPublishHttpSource(ports: Awaited<ReturnType<typeof openSourcePublicationHttpPorts>> &
    Readonly<{observe(accepted: boolean, status: number, body: Uint8Array): unknown}>): Promise<object>;
}>;
export type HttpPublicationProvider = Readonly<{
  installedHttpSourcePublicationDefinition(): string;
  installedHttpSourcePublicationRequest(fields: readonly string[]): string | undefined;
  installedHttpSourcePublicationObserved(origin: string, fields: readonly string[], connectorId: string,
    catalogCid: string, accepted: boolean, status: number, body: Uint8Array,
    maxBytes: number): Readonly<{bytes: Uint8Array; document: object}>;
}>;
type HttpPublicationRegistration = Readonly<{registration?: string; revision?: string;
  responseHeaders?: readonly string[]}>;
type HttpPublicationOptions = Readonly<{
  root: string;
  principalId: PublicationSite['principalId'];
  moon: unknown;
  providerMoon?: unknown;
  runtimeBundleCid?: string;
  resolveSecret?: unknown;
  installation: HttpPublicationRegistration;
  signal?: AbortSignal;
  beforeSend?: () => void;
}>;

const publicationError = (code: string) => Object.assign(new Error(code), {code});
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const absolute = (value: unknown): value is string => text(value) && isAbsolute(value);

export function checkHttpSourcePublicationProfile(profile: unknown): HttpSourcePublicationProfile {
  if (profile === null || typeof profile !== 'object' || Array.isArray(profile)) {
    throw publicationError('InvalidInstalledSourceProfile');
  }
  const original = profile as Record<string, unknown>;
  const {accountConfigurationWire, connectorId, publicationPath, siteProfilePath} = original;
  const originalFields = ['accountConfigurationWire', 'connectorId', 'limits', 'publicationPath', 'siteProfilePath', 'version'];
  if (!Object.keys(original).every(name => originalFields.includes(name)) ||
      !text(accountConfigurationWire) || !text(connectorId) ||
      !absolute(publicationPath) || !absolute(siteProfilePath)) {
    throw publicationError('InvalidInstalledSourceProfile');
  }
  return Object.freeze({...original, accountConfigurationWire, connectorId, publicationPath, siteProfilePath});
}

export function restoreHttpSourcePublicationDeclaration(moon: HttpPublicationRuntime,
  {registration, revision}: Readonly<{registration: string; revision: string}>,
  connectorId: string, views: string, expectedCatalogCid?: string) {
  const declaration = checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, registration, revision, views, expectedCatalogCid));
  const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration)) as DeclarationProjection;
  return {declaration, declared};
}

export function registeredHttpPublicationDefinition(provider: unknown): HttpPublicationDefinition {
  const codec = provider as HttpPublicationProvider | undefined;
  if (typeof codec?.installedHttpSourcePublicationDefinition !== 'function') {
    throw publicationError('InvalidInstalledSourceProfile');
  }
  return JSON.parse(codec.installedHttpSourcePublicationDefinition()) as HttpPublicationDefinition;
}

export async function prepareHttpSourcePublicationSite(moon: PublicationSiteRuntime,
  path: string, registration: string, definition: HttpPublicationDefinition, codec: HttpPublicationProvider) {
  let wire: string;
  try {
    wire = await readBoundedConfigurationText(path, {maxBytes: 1024 * 1024});
  } catch (cause) {
    const failure = Object.assign(new Error(definition.invalidSiteCode, {cause}), {code: definition.invalidSiteCode});
    const original = cause as Readonly<{cleanupHandle?: unknown; cleanupPending?: unknown}> | undefined;
    if (original?.cleanupHandle !== undefined) {
      Object.assign(failure, {cleanupHandle: original.cleanupHandle, cleanupPending: original.cleanupPending});
    }
    throw failure;
  }
  const admitted = moon.clientSourcePublicationHttpSite(wire, definition.siteVersion, definition.siteFields);
  if (admitted === undefined) throw publicationError(definition.invalidSiteCode);
  const {document, fields} = JSON.parse(admitted) as Readonly<{
    document: PublicationSiteDocument;
    fields: Readonly<Partial<Record<string, string>>>;
  }>;
  const selected = definition.siteFields.map(name => fields[name] ?? '');
  const body = codec.installedHttpSourcePublicationRequest(selected);
  if (body === undefined) throw publicationError(definition.invalidBindingCode);
  const authority = document.apiOrigin.slice('https://'.length);
  const target = {fields: selected, body, subject: fields,
    connection: registration + ':' + [authority, ...selected].join('/')};
  const ca = document.caPath === undefined ? undefined : await readFile(document.caPath);
  return {document, target, ca};
}

// Shared Source and Effect publication entry. Both consumers use the
// declaration prepared for the one publication, including its original CID.
export async function publishHttpSourceDeclaration<Document extends object = object>(profile: HttpSourcePublicationProfile,
  {root, principalId, moon, providerMoon, runtimeBundleCid, resolveSecret, installation, signal, beforeSend}: HttpPublicationOptions) {
  const codec = providerMoon as HttpPublicationProvider;
  const definition = registeredHttpPublicationDefinition(codec);
  const {registration, revision, responseHeaders} = installation;
  if (registration === undefined || revision === undefined || runtimeBundleCid === undefined) {
    throw publicationError('InstalledSourcePublicationUnavailable');
  }
  const runtime = moon as HttpPublicationRuntime;
  const {document, target, ca} = await prepareHttpSourcePublicationSite(
    runtime, profile.siteProfilePath, registration, definition, codec);
  const {declaration, declared} = restoreHttpSourcePublicationDeclaration(
    runtime, {registration, revision}, profile.connectorId, definition.views);
  const {apiOrigin, tokenEnvironment} = document;
  const ports = await openSourcePublicationHttpPorts({
    root, accountConfiguration: profile.accountConfigurationWire,
    site: {profile: Object.freeze({...document, resourceOrigin: apiOrigin}), principalId,
      commonMoon: moon, connection: target.connection, ca, runtimeBundleCid,
      connectorRegistration: registration, connectorRevision: revision, responseHeaders: responseHeaders ?? []},
    secretEnvironment: tokenEnvironment, resolveSecret: resolveSecret as PublicationSite['resolveSecret'], signal,
    operation: definition.operation, resource: definition.resource, method: definition.method, path: definition.path,
    subjectCid: contentCid({version: definition.subjectVersion, ...target.subject}),
    publicationPath: profile.publicationPath, useSuffix: definition.useSuffix, beforeSend,
    request: {body: target.body, headers: definition.headers, maxRequestBytes: definition.maxRequestBytes,
      maxResponseBytes: definition.maxResponseBytes},
  });
  const publication = await runtime.clientPublishHttpSource({
    ...ports,
    observe: (accepted, status, body) => codec.installedHttpSourcePublicationObserved(
      apiOrigin, target.fields, profile.connectorId, declared.catalog_cid,
      accepted, status, body, definition.maxResponseBytes),
  });
  return {publication: publication as Document, declaration};
}
