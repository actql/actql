// Node ports for the registered GitHub comment Effect.
import {readFile} from 'node:fs/promises';
import {isAbsolute} from 'node:path';
import {retainInstalledHostInitializationFailure} from
  '../../../host-node/installed-host-cleanup.mjs';
import {createInstalledRowEffect} from
  '../../../host-node/installed-row-effect.mjs';
import {captureInstalledStandardCreateLimits} from
  '../../../host-node/installed-effect-plan.mjs';
import {rowSourceCheckEnvironment, rowSourceMapping} from
  '../../../host-node/installed-row-source.mjs';
import {captureConfigurationReaders} from '../../../host-node/source-profile-json.mjs';
import {prepareGitHubCommentSubjectRequest,
  projectGitHubCommentSubjectResponse, prepareGitHubCommentLogicalRequest,
  GITHUB_COMMENT_STAMP_RECIPE, finalizeGitHubCommentRequest, restoreGitHubCommentRequest,
  prepareGitHubCommentConfirmationRequest, projectGitHubCommentConfirmation,
  projectGitHubCommentEffectObservation} from '../site/github-comment-create.mjs';
import {openGitHubSite, publishGitHubRepository, readGitHubPublication,
  readGitHubSite, restoreGitHubDeclaration} from
  './installed-github-source.mjs';

type EffectOptions = Parameters<typeof createInstalledRowEffect>[0];
type SourcePublish = Parameters<typeof publishGitHubRepository>[1];
type Common = SourcePublish['moon'] & Parameters<typeof rowSourceMapping>[0];
type PublishOptions = Omit<SourcePublish, 'moon'> & Readonly<{moon: Common}>;
type CommentProvider = SourcePublish['providerMoon'] &
  Parameters<typeof prepareGitHubCommentSubjectRequest>[0]['moon'] &
  Parameters<typeof finalizeGitHubCommentRequest>[0]['moon'] &
  Parameters<typeof restoreGitHubCommentRequest>[0]['moon'] &
  Parameters<typeof projectGitHubCommentConfirmation>[0]['moon'] &
  Parameters<typeof projectGitHubCommentEffectObservation>[0]['moon'] &
  Readonly<{
    githubInstallCommentEffect(ports: InstallationPorts): Promise<InstalledEffect>;
    githubCheckEffectProfile(profile: unknown, isAbsolute: (path: string) => boolean): Profile;
    githubCommentExchangeJson(origin: string, create: boolean): string;
    githubCommentBindingCids(contextCid: string, origin: string, repositoryNodeId: string, repositoryId: number,
      owner: string, repo: string, siteKey: string, siteGeneration: number, namespaceId: string, environment: string,
      credentialAuthorityId: string, credentialKeyId: string): readonly string[];
  }>;
type Site = Awaited<ReturnType<typeof readGitHubSite>>;
type Publication = Awaited<ReturnType<typeof readGitHubPublication>>;
type OpenedSite = Awaited<ReturnType<typeof openGitHubSite>>;
type InstalledEffect = Awaited<ReturnType<typeof createInstalledRowEffect>>;
type PreparedEffect = Awaited<ReturnType<typeof restoreGitHubDeclaration>> & Readonly<{
  mappings: NonNullable<EffectOptions['mappings']>;
  environment: Readonly<{wire: string}>;
}>;
type InstallationPorts = Readonly<{
  readSite(): Promise<Site>;
  readPublication(site: Site): Promise<Publication>;
  prepare(publication: Publication): Promise<PreparedEffect>;
  openSite(site: Site, publication: Publication): Promise<OpenedSite>;
  install(site: Site, publication: Publication, prepared: PreparedEffect, opened: OpenedSite): Promise<InstalledEffect>;
  retainFailure(opened: OpenedSite, cause: unknown): Promise<unknown>;
}>;
type InstallOptions = Omit<PublishOptions, 'providerMoon' | 'installation'> & Readonly<{
  providerMoon: CommentProvider; baseEnvironmentWire: string; ledgerRoot: string;
  installation?: EffectOptions['installation'] & Pick<NonNullable<SourcePublish['installation']>, 'responseHeaders'>;
  configurationReader?: unknown; installationServices?: object; sourceInitialization?: object;
}>;
type Field = Readonly<{target: string; field: string; null_behavior: string}>;
type Write = Readonly<{resource: string; sources: readonly Field[]}>;
type Profile = Parameters<typeof publishGitHubRepository>[0] & Readonly<{writes: readonly Write[]}>;
type Registration = Readonly<{registration: string; revision: string}>;
type Read = (path: string, options: Readonly<{maxBytes: number}>) => unknown;
type ReadText = NonNullable<Parameters<typeof restoreGitHubDeclaration>[4]>;
type Configuration = ReturnType<typeof captureConfigurationReaders> &
  NonNullable<Parameters<typeof readGitHubPublication>[3]> & Readonly<{readOriginalText?: ReadText}>;
type LegacyMapping = ReturnType<typeof rowSourceMapping> & Readonly<{resource: string}>;
type Prepared = Readonly<{mappings: NonNullable<EffectOptions['mappings']>;
  environment?: Readonly<{wire: string}>}>;
type Comment = Readonly<{subject_id: string; body: string}>;
type CommentExchange = Readonly<{operation: string; http: Readonly<{
  origin: string; method: 'POST'; path: string; headers: readonly (readonly [string, string])[];
  responseHeaders: readonly string[]; maxRequestBytes: number; maxResponseBytes: number;
}>}>;
type Finalize = Omit<Parameters<typeof finalizeGitHubCommentRequest>[0], 'moon'>;
type Restore = Pick<Parameters<typeof restoreGitHubCommentRequest>[0], 'request' | 'logical' | 'requestTag'>;
type Confirmation = Omit<Parameters<typeof projectGitHubCommentConfirmation>[0], 'moon' | 'repository' | 'limits'>;
type ConfirmationRequest = Pick<Confirmation, 'providerEvidence'>;
type SubjectRequest = Readonly<{request: Readonly<{subjectId: string}>}>;
type SubjectResponse = Parameters<typeof projectGitHubCommentSubjectResponse>[0]['response'];
type SubjectObservation = SubjectRequest & Pick<SubjectResponse, 'accepted' | 'headers'> &
  Readonly<{observation: Pick<SubjectResponse, 'body' | 'statusCode'>}>;
type Classify = Pick<Parameters<typeof projectGitHubCommentEffectObservation>[0], 'observation' | 'headers'> & SubjectRequest;

const writesUrl = new URL('../../../../src/connectors/github/writes.json',
  import.meta.url);
const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const absolute = (value: unknown): value is string => text(value) && isAbsolute(value);
const sameKeys = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');

// The parts of this installation's identity: the Host profile with its
// account configuration as a document, the Site profile and the publication.
async function identityParts(checked: Profile, read: Read) {
  return [
    {...checked, accountConfigurationWire: JSON.parse(checked.accountConfigurationWire)},
    await read(checked.siteProfilePath, {maxBytes: 1024 * 1024}),
    await read(checked.publicationPath, {maxBytes: 1024 * 1024}),
  ];
}

// The installed writes' Mappings, generated by the common runtime from the
// declaration and GitHub's declared writes.
function mappingsOf(moon: Common, declaration: unknown, writes: readonly Write[]): Promise<{mappings: readonly LegacyMapping[]}>;
function mappingsOf(moon: Common, declaration: unknown, writes: readonly Write[], sourceInitialization?: object,
  readOriginalText?: ReadText): Promise<Prepared>;
async function mappingsOf(moon: Common, declaration: unknown, writes: readonly Write[], sourceInitialization?: object,
  readOriginalText: ReadText = path => readFile(path, 'utf8')): Promise<Prepared> {
  const constructor = sourceInitialization === undefined ? undefined
    : Object.getOwnPropertyDescriptor(sourceInitialization, 'prepareMappings');
  if (sourceInitialization !== undefined && (!constructor || !Object.hasOwn(constructor, 'value') ||
      typeof constructor.value !== 'function')) fail('InstalledGitHubInitializationUnavailable');
  const writesJson = await readOriginalText(writesUrl);
  if (constructor !== undefined) return Reflect.apply(constructor.value, sourceInitialization, [writesJson, writes]) as Prepared;
  return {mappings: writes.map(write => {
    const mapping = rowSourceMapping(moon, declaration, writesJson, write.resource, write.sources);
    return Object.freeze({...mapping, resource: mapping.target.split('/').at(-1)!});
  })};
}

// The explicit publication step: bind the repository exactly as the GitHub
// source does, and report the Mappings a Program targets.
async function publish(checked: Profile, options: PublishOptions) {
  const publication = await publishGitHubRepository(checked, options);
  const {declaration} = await restoreGitHubDeclaration(options.moon,
    checked.connectorId, publication.catalogCid);
  const {mappings} = await mappingsOf(options.moon, declaration,
    checked.writes);
  return Object.freeze({...publication,
    mappings: Object.freeze(mappings.map(mapping => Object.freeze({
      resource: mapping.target.split('/').at(-1), kind: 'create',
      target: mapping.target, mappingRef: mapping.mappingRef,
      mappingCid: mapping.mappingCid})))});
}

// The comment value of one row: exactly the Issue node ID and the body.
function commentValue(resource: string, value: unknown): Comment {
  if (resource !== 'issue_comments' ||
      !sameKeys(value, ['body', 'subject_id']) ||
      typeof value.subject_id !== 'string' || typeof value.body !== 'string') {
    fail('GitHubCommentValueRefused');
  }
  return value as Comment;
}

// Load the installed GitHub Effect: restore its declaration, Mappings and
// repository binding without provider I/O.
async function load(provider: CommentProvider, registration: Registration, checked: Profile, {root, principalId,
  moon, providerMoon, baseEnvironmentWire, runtimeBundleCid, resolveSecret,
  ledgerRoot, installation, installationServices, configurationReader, sourceInitialization}: InstallOptions) {
  if (!text(baseEnvironmentWire) || !absolute(ledgerRoot)) {
    fail('InvalidInstalledEffectOptions');
  }
  const commentLimits = captureInstalledStandardCreateLimits(providerMoon);
  const readers = captureConfigurationReaders(configurationReader, undefined,
    () => fail('InstalledGitHubConfigurationReaderUnavailable')) as Configuration;
  if (configurationReader !== undefined && readers.readOriginalText === undefined) {
    fail('InstalledGitHubConfigurationReaderUnavailable');
  }
  return provider.githubInstallCommentEffect({
    readSite: () => readGitHubSite(checked.siteProfilePath, configurationReader, providerMoon),
    readPublication: site => readGitHubPublication(checked, site, providerMoon, readers),
    async prepare(publication) {
      const original = await restoreGitHubDeclaration(moon, checked.connectorId,
        publication.catalogCid, sourceInitialization, readers.readOriginalText);
      const prepared = await mappingsOf(moon, original.declaration, checked.writes,
        sourceInitialization, readers.readOriginalText);
      const environment = sourceInitialization === undefined ? rowSourceCheckEnvironment(baseEnvironmentWire,
        original.declared, prepared.mappings.map(mapping => mapping.body)) : prepared.environment!;
      return {...original, mappings: prepared.mappings, environment};
    },
    openSite: (site, publication) => openGitHubSite(checked, site, {root, principalId,
      moon, runtimeBundleCid, resolveSecret, publication, installation, sourceInitialization}, installationServices),
    install(site, publication, prepared, opened) {
      const repository = Object.freeze({nodeId: publication.repository.node_id,
        databaseId: publication.repository.id, nameWithOwner: `${site.owner}/${site.repo}`});
      const [bindingCid, boundaryCid] = providerMoon.githubCommentBindingCids(
        opened.authorization.context.contextCid, site.apiOrigin, repository.nodeId, repository.databaseId,
        site.owner, site.repo, site.siteKey, site.siteGeneration, site.namespaceId, site.environment,
        site.credentialAuthorityId, site.credentialKeyId);
      if (bindingCid === undefined || boundaryCid === undefined) fail('InvalidGitHubEffectBinding');
      return createInstalledRowEffect({moon, providerMoon, ...prepared, sourceInitialization,
        environmentWire: prepared.environment.wire, connectorId: checked.connectorId,
        connectorRegistration: registration.registration, connectorRevision: registration.revision,
        connection: opened.connection, site: opened.site,
        authorization: opened.authorization, runtimeBundleCid, bindingCid, ledgerRoot, installation,
        write: commentWrite(providerMoon, site.apiOrigin, repository, commentLimits, boundaryCid),
      });
    },
    retainFailure: (opened, cause) => retainInstalledHostInitializationFailure(cause, {installedEffect: opened.site}),
  });
}

// The row Host consumes this same driver declaration on every installed path.
export function commentWrite(providerMoon: CommentProvider, origin: string,
  repository: Parameters<typeof projectGitHubCommentConfirmation>[0]['repository'],
  commentLimits: Parameters<typeof projectGitHubCommentConfirmation>[0]['limits'], boundaryCid: string): NonNullable<EffectOptions['write']> {
  const createExchange = JSON.parse(providerMoon.githubCommentExchangeJson(origin, true)) as CommentExchange;
  const readExchange = JSON.parse(providerMoon.githubCommentExchangeJson(origin, false)) as CommentExchange;
  return {
    kind: 'create', ...createExchange, resourceKind: 'issue_comment', boundaryCid,
    request({resource, value}: Readonly<{resource: string; value: unknown}>) {
      if (typeof providerMoon.githubCommentEffectOutcomeJson !== 'function') fail('InvalidGitHubCommentSend');
      const comment = commentValue(resource, value);
      return prepareGitHubCommentLogicalRequest({
        origin, subjectId: comment.subject_id,
        body: comment.body});
    },
    finalization: {recipe: GITHUB_COMMENT_STAMP_RECIPE,
      finalize: ({request, requestTag}: Finalize) => finalizeGitHubCommentRequest({moon: providerMoon, request, requestTag}),
      restore: ({request, logical, requestTag}: Restore) => restoreGitHubCommentRequest({moon: providerMoon,
        request, logical, requestTag, limits: commentLimits})},
    confirmation: {resource: 'issue_comments', ...readExchange,
      body: ({providerEvidence}: ConfirmationRequest) => prepareGitHubCommentConfirmationRequest({moon: providerMoon, providerEvidence}),
      project: ({request, providerEvidence, observation, accepted}: Confirmation) => projectGitHubCommentConfirmation({
        moon: providerMoon, request, providerEvidence, repository, limits: commentLimits, observation, accepted})},
    check: {resource: 'issues', ...readExchange,
      body: ({request}: SubjectRequest) => prepareGitHubCommentSubjectRequest({moon: providerMoon,
        subjectId: request.subjectId, repository, limits: commentLimits}),
      project({request, observation, headers, accepted}: SubjectObservation) {
        projectGitHubCommentSubjectResponse({moon: providerMoon,
          subjectId: request.subjectId, repository, limits: commentLimits,
          response: {accepted, ...observation, headers}});
      }},
    classify: ({request, observation, headers}: Classify) => projectGitHubCommentEffectObservation({
      moon: providerMoon, observation, headers, limits: commentLimits, subjectId: request.subjectId}),
  };
}

export function bindEffect(provider: CommentProvider, registration: Registration) {
  const check = (profile: unknown) => provider.githubCheckEffectProfile(profile, isAbsolute);
  return Object.freeze({check,
    identityParts: (profile: unknown, read: Read) => identityParts(check(profile), read),
    publish: (profile: Profile, options: PublishOptions) => publish(check(profile), options),
    load: (profile: Profile, options: InstallOptions) => load(provider, registration, check(profile), options),
  });
}
