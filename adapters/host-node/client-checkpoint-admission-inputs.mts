// Original Checkpoint connection input validation and the immutable identity
// projections retained by the installed Host. No operation here grants access.
import {createHash, createPublicKey} from 'node:crypto';
import {canonicalJson, contentCid} from '../../scripts/fixtures/configuration-wire.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {MAX_INSTALLED_EFFECT_PROFILES} from './installed-effect-limits.mjs';

import type {BinaryLike, KeyObject} from 'node:crypto';
import type {createLocalAuthorizationGate} from './local-account-config.mjs';

type GateOptions = NonNullable<Parameters<typeof createLocalAuthorizationGate>[0]>;
type TargetAuthorization = Pick<GateOptions, 'accountConfiguration' | 'accountConstruction'> &
  Readonly<{context: NonNullable<GateOptions['context']>}>;
type TargetSelector = Readonly<{kind: string; target: string; mappingRef: string; mappingCid: string; effectId?: string}>;
export type EffectTarget = Readonly<{selectors: readonly TargetSelector[]; authorization: TargetAuthorization}>;
type Mapping = Readonly<{mappingRef: string; mappingCid: string}>;
type MappingOwner = Mapping & Readonly<{authorization: TargetAuthorization; target: string}>;
type InstalledEffectTarget = {
  readonly authority: TargetAuthorization;
  readonly mappings: readonly Mapping[];
  readonly configuration: Readonly<TargetAuthorization>;
  gate?: Awaited<ReturnType<typeof createLocalAuthorizationGate>>;
};
export type ReviewerInput = Readonly<{
  keyId: string; reviewerId: string; principalId: string; publicKey: Parameters<typeof createPublicKey>[0];
}>;
type TrustedReviewer = Omit<ReviewerInput, 'publicKey'> & Readonly<{publicKey: KeyObject}>;
type CheckedSource = Readonly<{
  sourceRef: string; requirementCid?: string; selectionCid?: string; programCid?: string;
  parametersCid?: string; step?: number;
}>;
export type CapturedOccurrence = Readonly<{
  stage?: number; input?: number; task?: number; physicalBinding?: unknown; installationBinding?: unknown;
  readTuple: Readonly<{operation: string; connection: string; resource: string}>;
  checkedSource: CheckedSource;
}>;
export const IDENTIFIER = /^[A-Za-z0-9._:-]{1,128}$/u;
export function coded(code: string, detail?: unknown) {
  return Object.assign(new Error(code, detail === undefined ? undefined
    : {cause: detail}), {code});
}
export const fail: (code: string, detail?: unknown) => never = (code, detail) => { throw coded(code, detail); };
export const hex = (value: BinaryLike) => createHash('sha256').update(value).digest('hex');
// Captured caller input is opaque data, not an installation identity.
export const capturedValueWire = (value: unknown) => canonicalValueJson(value, {dataKeys: true});
export function installedEffectApprovalClaims(requiredClaims: readonly string[] = []) {
  if (!Array.isArray(requiredClaims) || requiredClaims.some(claim =>
    !['effect_scope_approved', 'partial_application_accepted'].includes(claim))) {
    fail('InvalidEffectApprovalClaims');
  }
  return Object.freeze([...requiredClaims]);
}

export function trustedReviewers(reviewers: readonly ReviewerInput[] | undefined) {
  if (!Array.isArray(reviewers) || reviewers.length === 0) {
    fail('InvalidCheckpointReviewers');
  }
  const byKey = new Map<string, TrustedReviewer>();
  for (const reviewer of reviewers) {
    const keyId = reviewer?.keyId;
    if (typeof keyId !== 'string' || !IDENTIFIER.test(keyId)) {
      fail('InvalidCheckpointReviewers');
    }
    const reviewerId = reviewer.reviewerId;
    if (typeof reviewerId !== 'string' || !IDENTIFIER.test(reviewerId)) {
      fail('InvalidCheckpointReviewers');
    }
    const principalId = reviewer.principalId;
    if (typeof principalId !== 'string' || !principalId || byKey.has(keyId)) {
      fail('InvalidCheckpointReviewers');
    }
    byKey.set(keyId, Object.freeze({keyId, reviewerId, principalId,
      publicKey: createPublicKey(reviewer.publicKey)}));
  }
  return byKey;
}

export function principals(values: readonly string[] | undefined, code: string): Set<string> {
  if (values === undefined) return new Set();
  if (!Array.isArray(values) || values.some(value =>
    typeof value !== 'string' || !value)) fail(code);
  return new Set(values);
}

export function checkpointRoles(owner: string, trusted: ReadonlyMap<string, Pick<TrustedReviewer, 'principalId'>>,
    reviewReaders?: readonly string[]) {
  const readers = principals(reviewReaders, 'InvalidReviewReaders');
  const answerers = new Set([...trusted.values()].map(reviewer => reviewer.principalId));
  return {readers, answerers, canList: (principal: string) =>
    owner === principal || readers.has(principal) || answerers.has(principal)};
}

// The installed adapter's authorization object is an opaque in-process
// selector. Retained identity uses only the checked Mapping and account
// bindings; caller-created lookalikes cannot select an authority.
export function captureEffectTargets(effectTargets: readonly EffectTarget[]): InstalledEffectTarget[] {
  const invalid: () => never = () => fail('InvalidRemoteHostEffectTargets');
  const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
  if (!Array.isArray(effectTargets) ||
      effectTargets.length > MAX_INSTALLED_EFFECT_PROFILES) invalid();
  const authorities = new Set<TargetAuthorization>();
  const byRef = new Map<string, MappingOwner>();
  const byCid = new Map<string, MappingOwner>();
  return Array.from(effectTargets, (item: EffectTarget): InstalledEffectTarget => {
    if (item === null || typeof item !== 'object' || Array.isArray(item)) invalid();
    const {selectors, authorization} = item;
    if (authorization === null || typeof authorization !== 'object' ||
        Array.isArray(authorization) || authorities.has(authorization) ||
        !Array.isArray(selectors) || selectors.length === 0) invalid();
    authorities.add(authorization);
    const mappings = new Map<string, Mapping>();
    for (const selector of selectors) {
      if (!text(selector?.kind) || !text(selector.target) ||
          !text(selector.mappingRef) ||
          !/^sha256:[0-9a-f]{64}$/u.test(selector.mappingCid ?? '') ||
          selector.effectId !== undefined && !text(selector.effectId)) invalid();
      const {mappingRef, mappingCid, target} = selector;
      const previous = byRef.get(mappingRef) ?? byCid.get(mappingCid);
      if (previous !== undefined && (previous.authorization !== authorization ||
          previous.mappingRef !== mappingRef || previous.mappingCid !== mappingCid ||
          previous.target !== target)) invalid();
      const mapping = {authorization, mappingRef, mappingCid, target};
      byRef.set(mappingRef, mapping);
      byCid.set(mappingCid, mapping);
      mappings.set(mappingRef, Object.freeze({mappingRef, mappingCid}));
    }
    // A profile has at least one uniquely owned Mapping, so the common
    // CheckEnvironment member bound also bounds this authority inventory.
    if (byRef.size > MAX_INSTALLED_EFFECT_PROFILES) invalid();
    const context = authorization.context;
    return {authority: authorization,
      mappings: Object.freeze([...mappings.values()]),
      configuration: Object.freeze({
        accountConfiguration: authorization.accountConfiguration,
        accountConstruction: authorization.accountConstruction,
        context: Object.freeze({...context}),
      })};
  });
}
