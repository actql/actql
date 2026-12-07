// GitHub's Issue comment creation at the Site, addressed by the Issue's
// global node ID. Fixed GraphQL documents pass through the typed exchange
// and credential resource: subject check, `addComment`, then confirmation
// of its original Created node. The provider MoonBit decides every meaning.
//
// Comment creation has no idempotency key and notifies watchers, so the
// common Effect owner's durable claim (one `execute` per claimed row, never
// again after the claim) is the only send-once guarantee. This module never
// resends, never infers success from content, and never reads a comment back
// to decide an unknown send. The subject check refuses a pull request,
// another repository or an unreadable node before the send; it does not
// exclude a move between the check and the send.
import {types} from 'node:util';
import type {callHttpsCredentialResource} from
  '../../../site-node/https-credential-resource.mjs';
import {refusedEffectPreparation} from
  '../../../host-common/effect-preparation-result.mjs';
import {GITHUB_GRAPHQL_PATH} from
  './github-issue-graphql-read.mjs';

type Response = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type Headers = Response['headers'];
type Observation = Readonly<{statusCode: number; body: Uint8Array; useCid?: string}>;
type Limits = Readonly<{maxRequestBytes: number; maxResponseBytes: number; maxNodes: number; maxDepth: number}>;
type Repository = Readonly<{nodeId: string; databaseId: number; nameWithOwner: string}>;
type RequestData = Readonly<{origin: string; subjectId: string; body: string}>;
type MarkedRequest = Readonly<ReturnType<typeof prepareGitHubCommentRequest> & {logicalBody: string; requestTag: string}>;
const logicalRequestFields = ['version', 'origin', 'method', 'path', 'subjectId', 'logicalBody'] as const;
const markedRequestFields = [...logicalRequestFields, 'body', 'requestCid', 'requestTag'] as const;
export type LogicalRequestFields = Readonly<Record<typeof logicalRequestFields[number], string>>;
type ProviderEvidence = Readonly<{kind: string; comment_id: number; node_id: string}>;
type WireRequest = Readonly<{body: string; refused?: undefined}> | Readonly<{refused: string; body?: undefined}>;
type WireRefusal = Readonly<{kind: string; type?: string}>;
type SubjectReply = Readonly<{subject: Readonly<{number: number; node_id: string}>; code?: undefined}> |
  Readonly<{code: string; definitive: boolean; refusal?: WireRefusal; failure?: unknown}>;
type OriginalReply = Readonly<{original?: Readonly<{subject_id: string}>; refused?: WireRefusal}>;
type ConfirmedEffect = Readonly<{kind: 'typed-success-response'; outcome: Readonly<{
  state: 'applied'; action: 'created'; result: Readonly<{id: string; node_id: string}>;
}>}>;
type ConfirmationReply = Readonly<{subject_id?: string; observation?: ConfirmedEffect; refused?: string}>;
type CodecLimits = readonly [maxBytes: number, maxNodes: number, maxDepth: number];
type RequestIdentity = Readonly<{githubCommentRequestCid(origin: string, body: string): string | null | undefined}>;
type RequestCodec = RequestIdentity & Readonly<{githubAddCommentRequestJson(subject: string, body: string): string}>;
type FinalizeCodec = Readonly<{githubFinalizeCommentRequestJson(
  origin: string, subject: string, logicalBody: string, requestTag: string): string}>;
type RestoreCodec = Readonly<{githubOriginalMarkedCommentRequestJson(body: Uint8Array, ...args: [...CodecLimits,
  savedBinding: readonly string[], approvedBinding: readonly string[], requestCid: string]): string}>;
type SubjectCodec = Readonly<{
  githubCommentSubjectRequestJson(subject: string): string;
  githubCommentSubjectExchangeJson(accepted: boolean, status: number, names: string[], values: string[],
    body: Uint8Array, ...args: [...CodecLimits, subject: string, nodeId: string, databaseId: number, nameWithOwner: string]): string;
}>;
type ConfirmationCodec = Readonly<{
  githubCommentConfirmationRequestJson(nodeId: string): string;
  githubCommentConfirmationJson(body: Uint8Array, ...args: [...CodecLimits, id: number, commentNode: string,
    subject: string, nodeId: string, databaseId: number, nameWithOwner: string, logicalBody: string, requestTag: string]): string;
}>;
type EffectOutcomeCodec = Readonly<{githubCommentEffectOutcomeJson(status: number, names: string[], values: string[],
  body: Uint8Array, ...args: [...CodecLimits, subject: string, headersObserved: boolean]): string}>;
type CommentEffectProjection = Readonly<{kind: string; providerEvidence?: ProviderEvidence;
  outcome?: Readonly<{state: string; error: Readonly<{code: string; message: string; details: object}>}>}>;
type SubjectInput = Readonly<{moon: SubjectCodec; subjectId: string; repository: Repository; limits: Limits}>;

const REQUEST_VERSION = 'actql-github-comment-create-request/0.1';

// Preview binds this recipe and the logical body. The Host supplies the SAME
// Core-issued DispatchKey CID text only after that exact Preview is fixed.
export const GITHUB_COMMENT_STAMP_RECIPE = Object.freeze({
  separator: '\n\n', prefix: '<!-- actql:effect:', suffix: ' -->',
});

const fail: (code: string, details?: object) => never = (code, details = {}) => {
  throw Object.assign(new Error(code), {code, ...details});
};
const count = (value: number) => Number.isSafeInteger(value) && value > 0;
const pairs = (headers: Headers) => [headers.map(entry => entry[0]),
  headers.map(entry => entry[1])] as const;

function checkLimits(limits: Limits) {
  if (!limits || !count(limits.maxRequestBytes) ||
      !count(limits.maxResponseBytes) || !count(limits.maxNodes) ||
      !count(limits.maxDepth)) {
    fail('InvalidGitHubCommentLimits');
  }
  return limits;
}

// The exact request one comment row sends, and the identity of its exact
// bytes for the Effect Ledger claim. Nothing in it is secret.
export function prepareGitHubCommentRequest({moon, origin, subjectId, body}: RequestData & Readonly<{moon: RequestCodec}>) {
  if (!moon || typeof moon.githubAddCommentRequestJson !== 'function' ||
      typeof moon.githubCommentRequestCid !== 'function' || typeof origin !== 'string' || !origin.startsWith('https://') ||
      typeof subjectId !== 'string' || typeof body !== 'string') {
    fail('InvalidGitHubCommentRequest');
  }
  const prepared = JSON.parse(moon.githubAddCommentRequestJson(subjectId,
    body)) as WireRequest;
  if (prepared.refused !== undefined) {
    fail('InvalidGitHubCommentRequest', {refusal: prepared.refused});
  }
  const requestCid = moon.githubCommentRequestCid(origin, prepared.body);
  if (typeof requestCid !== 'string') fail('InvalidGitHubCommentRequest');
  return Object.freeze({version: REQUEST_VERSION, origin, method: 'POST',
    path: GITHUB_GRAPHQL_PATH, subjectId, body: prepared.body, requestCid});
}

// The Host retains and validates the original logical carrier/key association.
// CID syntax here is DATA validation, not DispatchKey issuance or permission.
// This performs no send, claim, readback, retry or cold request preparation.
export function finalizeGitHubCommentRequest({moon, request, requestTag}:
  Readonly<{moon: FinalizeCodec; request: unknown; requestTag: string}>) {
  const original = ownCommentLogicalRequest(request, 'InvalidGitHubCommentRequest');
  if (typeof requestTag !== 'string' || !/^sha256:[0-9a-f]{64}$/u.test(requestTag) ||
      typeof moon?.githubFinalizeCommentRequestJson !== 'function') {
    fail('InvalidGitHubCommentRequest');
  }
  const finalized = JSON.parse(moon.githubFinalizeCommentRequestJson(original.origin,
    original.subjectId, original.logicalBody, requestTag)) as WireRequest & Readonly<{requestCid?: string}>;
  if (finalized.refused !== undefined || typeof finalized.requestCid !== 'string') {
    fail('InvalidGitHubCommentRequest', {refusal: finalized.refused});
  }
  return Object.freeze({...original, body: finalized.body, requestCid: finalized.requestCid, requestTag});
}

function ownCommentFields<Field extends string>(request: unknown, names: readonly Field[], code: string) {
  if (request === null || typeof request !== 'object' || types.isProxy(request)) {
    fail(code);
  }
  const fields = Object.getOwnPropertyDescriptors(request);
  if (Reflect.ownKeys(fields).length !== names.length || names.some(name =>
    !Object.hasOwn(fields[name] ?? {}, 'value') || !fields[name].enumerable ||
    typeof fields[name].value !== 'string' || !fields[name].value.isWellFormed())) {
    fail(code);
  }
  return Object.fromEntries(names.map(name => [name, fields[name].value])) as Readonly<Record<Field, string>>;
}

function ownCommentLogicalRequest(request: unknown, code: string) {
  const original = ownCommentFields(request, logicalRequestFields, code);
  if (original.version !== REQUEST_VERSION || original.method !== 'POST' ||
      original.path !== GITHUB_GRAPHQL_PATH || !original.origin.startsWith('https://') ||
      original.subjectId.length === 0) fail(code);
  return original;
}

// Restore the original physical wire only after independent original logical
// fields and DispatchKey tag have been selected. No mutation encoder, request
// preparation, replacement tag, credential or send is available here.
export function restoreGitHubCommentRequest({moon, request, logical, requestTag, limits}:
  Readonly<{moon: RestoreCodec; request: unknown; logical: unknown; requestTag: string; limits: Limits}>) {
  const invalid = 'InvalidGitHubOriginalCommentRequest';
  const original = ownCommentFields(request, markedRequestFields, invalid);
  const expected = ownCommentFields(logical, logicalRequestFields, invalid);
  if (typeof requestTag !== 'string' || typeof moon?.githubOriginalMarkedCommentRequestJson !== 'function') {
    fail(invalid);
  }
  const owned = checkLimits(limits);
  if (Buffer.byteLength(original.body) > owned.maxRequestBytes) fail(invalid);
  const savedBinding = [...logicalRequestFields.map(name => original[name]), original.requestTag];
  const approvedBinding = [...logicalRequestFields.map(name => expected[name]), requestTag];
  const admitted = JSON.parse(moon.githubOriginalMarkedCommentRequestJson(
    Buffer.from(original.body, 'utf8'), owned.maxRequestBytes,
    owned.maxNodes, owned.maxDepth, savedBinding, approvedBinding, original.requestCid)) as OriginalReply;
  if (admitted.refused !== undefined || admitted.original?.subject_id !== expected.subjectId) fail(invalid);
  return Object.freeze(request) as MarkedRequest;
}

// Confirmation is an independently authorized read of the exact Created node,
// never another addComment or a repository-history search. The enclosing
// Effect owner retains the original claim, response and physical read child.
export function prepareGitHubCommentConfirmationRequest({moon, providerEvidence}:
  Readonly<{moon: ConfirmationCodec; providerEvidence?: ProviderEvidence}>) {
  if (providerEvidence?.kind !== 'CreatedComment' ||
      !Number.isSafeInteger(providerEvidence.comment_id) ||
      typeof providerEvidence.node_id !== 'string' ||
      typeof moon?.githubCommentConfirmationRequestJson !== 'function') {
    fail('InvalidGitHubCommentConfirmation');
  }
  const request = JSON.parse(moon.githubCommentConfirmationRequestJson(providerEvidence.node_id)) as WireRequest;
  if (request.refused !== undefined || typeof request.body !== 'string') {
    fail('InvalidGitHubCommentConfirmation');
  }
  return request.body;
}

// No successful mutation outcome follows from absence, a failed confirmation
// read or a copied marker. The provider codec must compare the complete
// original object/Issue/repository/logical body/tag before returning DATA.
export function projectGitHubCommentConfirmation({moon, request, providerEvidence,
  repository, limits, accepted, observation}: Readonly<{moon: ConfirmationCodec; request: MarkedRequest;
    providerEvidence?: ProviderEvidence; repository: Repository; limits: Limits; accepted: boolean; observation?: Observation}>) {
  const owned = checkLimits(limits);
  if (!accepted || observation?.statusCode !== 200) return undefined;
  if (!(observation.body instanceof Uint8Array) ||
      providerEvidence?.kind !== 'CreatedComment' ||
      typeof moon?.githubCommentConfirmationJson !== 'function') {
    fail('InvalidGitHubCommentConfirmation');
  }
  const projected = JSON.parse(moon.githubCommentConfirmationJson(observation.body,
    owned.maxResponseBytes, owned.maxNodes, owned.maxDepth,
    providerEvidence.comment_id, providerEvidence.node_id, request.subjectId,
    repository.nodeId, repository.databaseId, repository.nameWithOwner,
    request.logicalBody, request.requestTag)) as ConfirmationReply;
  if (projected.refused !== undefined) return undefined;
  const confirmed = projected.observation;
  if (projected.subject_id !== request.subjectId || confirmed?.kind !== 'typed-success-response' ||
      confirmed.outcome?.state !== 'applied' || confirmed.outcome.action !== 'created' ||
      confirmed.outcome.result?.id !== String(providerEvidence.comment_id) ||
      confirmed.outcome.result.node_id !== providerEvidence.node_id) {
    fail('ForeignGitHubCommentConfirmation');
  }
  Object.freeze(confirmed.outcome.result);
  Object.freeze(confirmed.outcome);
  return Object.freeze(confirmed);
}

// Pure standard declaration hooks. The body hook validates the SAME original
// repository/limits before native construction; the projection hook interprets
// only its already-accounted reply. Neither hook acquires a credential, sends,
// claims a write, creates a cleanup owner or returns an authorization result.
export function prepareGitHubCommentSubjectRequest({moon, subjectId, repository, limits}: SubjectInput) {
  if (!moon || typeof moon.githubCommentSubjectExchangeJson !== 'function' ||
      typeof repository?.nodeId !== 'string' ||
      !Number.isSafeInteger(repository.databaseId) ||
      typeof repository.nameWithOwner !== 'string') {
    fail('InvalidGitHubCommentSubjectCheck');
  }
  checkLimits(limits);
  const request = JSON.parse(moon.githubCommentSubjectRequestJson(subjectId)) as WireRequest;
  if (request.refused !== undefined) {
    fail('InvalidGitHubCommentRequest', {refusal: request.refused});
  }
  return request.body;
}

export function projectGitHubCommentSubjectResponse({moon, subjectId, repository,
  response, limits}: SubjectInput & Readonly<{response: Pick<Response, 'accepted' | 'statusCode' | 'headers' | 'body'>}>) {
  const [names, values] = pairs(response.headers);
  const projected = JSON.parse(moon.githubCommentSubjectExchangeJson(response.accepted,
    response.statusCode ?? 0, names, values, response.body,
    limits.maxResponseBytes, limits.maxNodes, limits.maxDepth, subjectId,
    repository.nodeId, repository.databaseId, repository.nameWithOwner)) as SubjectReply;
  if (projected.code !== undefined) {
    const {code, definitive, ...details} = projected;
    const cause = Object.assign(new Error(code), {code, ...details});
    throw definitive ? refusedEffectPreparation(cause) : cause;
  }
  return Object.freeze({nodeId: projected.subject.node_id, number: projected.subject.number});
}

// Convert the admitted provider result into the Host's observation envelope.
// Keep the original response object for later scoped confirmation.
export function projectGitHubCommentEffectObservation({moon, observation, headers,
  limits, subjectId}: Readonly<{moon: EffectOutcomeCodec; observation: Observation;
    headers?: Headers; limits: Limits; subjectId: string}>) {
  if (!moon || typeof moon.githubCommentEffectOutcomeJson !== 'function' ||
      !observation || !Number.isSafeInteger(observation.statusCode) ||
      !(observation.body instanceof Uint8Array) || typeof subjectId !== 'string') {
    fail('InvalidGitHubCommentObservation');
  }
  const owned = checkLimits(limits);
  const [names, values] = pairs(headers ?? []);
  const projection = JSON.parse(moon.githubCommentEffectOutcomeJson(
    observation.statusCode, names, values, observation.body, owned.maxResponseBytes,
    owned.maxNodes, owned.maxDepth, subjectId, headers !== undefined)) as CommentEffectProjection;
  if (projection.providerEvidence === undefined) return projection;
  return Object.freeze({...projection, observation, providerEvidence: Object.freeze(projection.providerEvidence)});
}
