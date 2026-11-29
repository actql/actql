// Nonsecret, explicit authority for the real-service acceptance harness. This
// is test configuration, not a Source grant, policy attestation or new owner.
import {isAbsolute} from 'node:path';

const fields = ['version', 'project', 'bucket', 'prefix', 'credential',
  'permissions', 'limits', 'costLimitUsd', 'expectedObjects'];
const limitFields = ['maxRequests', 'maxResponseBytes', 'maxDurationMs', 'maxObjectBytes'];
const permissions = ['list', 'read_metadata', 'read_content'];
const closed = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join('\0') === keys.slice().sort().join('\0');
const exact = (value: unknown, maximum: number): value is string => typeof value === 'string' && value.length > 0 &&
  value.isWellFormed() && !/[\u0000-\u001f\u007f]/u.test(value) && Buffer.byteLength(value) <= maximum;
const integer = (value: unknown): value is number => typeof value === 'number' && Number.isSafeInteger(value) && value > 0 && value <= 2147483647;
const cid = (value: unknown): value is string => typeof value === 'string' && /^sha256:[0-9a-f]{64}$/u.test(value);
function fail(reason: string): never { throw Object.assign(new TypeError(`InvalidGcsAcceptanceEnvironment:${reason}`),
  {code: 'InvalidGcsAcceptanceEnvironment', reason});
}

export function checkGcsAcceptanceEnvironment(value: unknown) {
  if (!closed(value, fields) || value.version !== 'actql-gcs-files-content-acceptance/0.1') fail('shape');
  if (typeof value.project !== 'string' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/u.test(value.project) ||
      typeof value.bucket !== 'string' || !/^[a-z0-9][a-z0-9._-]{1,220}[a-z0-9]$/u.test(value.bucket) ||
      !exact(value.prefix, 1024) || !value.prefix.endsWith('/')) fail('scope');
  if (!closed(value.credential, ['kind', 'serviceAccount', 'account', 'executable']) ||
      value.credential.kind !== 'gcloud-impersonation' ||
      !exact(value.credential.account, 256) || !/^[^\s@]+@[^\s@]+$/u.test(value.credential.account) ||
      !exact(value.credential.serviceAccount, 256) ||
      !value.credential.serviceAccount.endsWith(`@${value.project}.iam.gserviceaccount.com`) ||
      value.credential.serviceAccount.split('@').length !== 2 ||
      !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/u.test(value.credential.serviceAccount.split('@')[0]) ||
      !exact(value.credential.executable, 4096) || !isAbsolute(value.credential.executable)) fail('credential');
  const suppliedPermissions = value.permissions;
  if (!Array.isArray(suppliedPermissions) || suppliedPermissions.length !== permissions.length ||
      new Set(suppliedPermissions).size !== permissions.length ||
      !permissions.every(permission => suppliedPermissions.includes(permission))) fail('permissions');
  if (!closed(value.limits, limitFields)) fail('limits');
  const {maxRequests, maxResponseBytes, maxDurationMs, maxObjectBytes} = value.limits;
  if (!integer(maxDurationMs) || !integer(maxRequests) ||
      !integer(maxResponseBytes) || !integer(maxObjectBytes) ||
      maxDurationMs > 900000 || maxRequests > 200 ||
      maxResponseBytes > 10485760 || maxObjectBytes > 1048576) fail('limits');
  if (typeof value.costLimitUsd !== 'number' || !Number.isFinite(value.costLimitUsd) ||
      value.costLimitUsd <= 0 || value.costLimitUsd > 1) fail('cost');
  if (!Array.isArray(value.expectedObjects) || value.expectedObjects.length === 0 ||
      value.expectedObjects.length > 16) fail('objects');
  const names = new Set<string>();
  const expectedObjects: Readonly<{name: string; mediaType: string; contentCid: string; sizeBytes: number}>[] = [];
  const suppliedObjects: readonly unknown[] = value.expectedObjects;
  for (const object of suppliedObjects) {
    if (!closed(object, ['name', 'mediaType', 'contentCid', 'sizeBytes']) ||
        !exact(object.name, 1024) || !object.name.startsWith(value.prefix) || names.has(object.name) ||
        !exact(object.mediaType, 1024) || !/^[a-z0-9!#$&^_.+-]+\/[a-z0-9!#$&^_.+-]+$/u.test(object.mediaType) ||
        !cid(object.contentCid) || typeof object.sizeBytes !== 'number' ||
        !Number.isSafeInteger(object.sizeBytes) || object.sizeBytes < 0 ||
        object.sizeBytes > maxObjectBytes) fail('object');
    names.add(object.name);
    expectedObjects.push(Object.freeze({
      ...object, name: object.name, mediaType: object.mediaType, contentCid: object.contentCid, sizeBytes: object.sizeBytes,
    }));
  }
  if (new Set(expectedObjects.map(object => object.mediaType)).size !== 1) fail('mixed_media_types');
  // Each transport owns a separate listing and exactly two reads per key.
  // Derive finite per-Run ceilings instead of resetting one total for each Run.
  if (maxRequests < 2 * (2 + 2 * expectedObjects.length) ||
      maxResponseBytes < 2 * expectedObjects.reduce((sum, object) => sum + object.sizeBytes, 0) + 32768) {
    fail('insufficient_total_budget');
  }
  return Object.freeze({...value,
    version: value.version, project: value.project, bucket: value.bucket, prefix: value.prefix,
    credential: Object.freeze({...value.credential, kind: value.credential.kind,
      account: value.credential.account, serviceAccount: value.credential.serviceAccount,
      executable: value.credential.executable}),
    permissions: Object.freeze(permissions.slice()),
    limits: Object.freeze({...value.limits, maxRequests, maxResponseBytes, maxDurationMs, maxObjectBytes}),
    costLimitUsd: value.costLimitUsd,
    expectedObjects: Object.freeze(expectedObjects),
  });
}

export function gcsAcceptancePrograms(manifest: unknown, connectorId = 'gcs-acceptance') {
  const checked = checkGcsAcceptanceEnvironment(manifest);
  if (!exact(connectorId, 128)) fail('connector');
  const make = (paths: string[]) => ({version: 'actql/0.1', id: 'gcs-version-fixed-read',
    stages: [{id: 's', inputs: {
      // The common row declaration publishes records explicitly. Omitting the
      // view cannot prove that this selector is an audience-visible Source.
      files: {connector: connectorId, resource: 'files', view: 'records', request: {paths, glob: null}},
      contents: {connector: connectorId, resource: 'contents', view: 'records'},
    }, steps: [
    // The current physical query owner admits scan -> filter -> select.
    // Keep that boundary explicit in the authored Program; it is not a
    // runtime rewrite or a synthetic completed Source observation. All seven
    // listing columns are admitted and captured before keyed content lookup.
    {from: 'files', filter: 'name IS NOT NULL', as: 'listed'},
    {from: 'listed', select: ['resource', 'version', 'name', 'path', 'media_type',
      'size_bytes', 'modified_at'], as: 'listing_capture'},
    {join: {left: 'listing_capture', with: 'contents', kind: 'inner',
      on: [{left: 'resource', right: 'resource'}, {left: 'version', right: 'version'}],
      select: {name: 'left.name', content: 'right.content'}}, as: 'captured'},
    // The Source name is unique within this bucket. Have the existing row
    // assertion verify that fact; sorting must not fabricate a tie-breaker
    // over opaque ContentRefs or infer uniqueness from the expected fixture.
    {from: 'captured', assert_rows: {unique_by: ['name']}, as: 'unique_names'},
    {from: 'unique_names', sort: [{name: 'asc'}], as: 'ordered'}],
    results: {files: {from: 'ordered', fields: ['name', 'content']}}}],
    results: {files: {from: {stage: 's', result: 'files'}}}} as const);
  return {capture: make(checked.expectedObjects.map(object => object.name)), empty: make([])};
}
