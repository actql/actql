// Public Resource discovery over installed Salesforce Sites. Each Site answers
// from the observation of its published declaration (explicitly published,
// or restored from the published generation); discovery never syncs or
// describes the provider itself. Listing and inspection check current read
// disclosure per Resource; a preview needs its own read dispatch. The caller
// must be the principal the Site was installed for.
import {createHash} from 'node:crypto';
import type {loadInstalledSalesforceSite} from './installed-salesforce-site.mjs';

type Target = Readonly<{resource: string; maxBytes: number; signal?: AbortSignal}>;
type Peek = Target & Readonly<{fields: readonly string[]; maxRows: number}>;
type Site = Pick<Awaited<ReturnType<typeof loadInstalledSalesforceSite>>, 'authorization' | 'connection' | 'peek'>;
type Scope = Readonly<{principalId: string; resourceConnection: string}>;
type List = Scope & Readonly<{query?: string; limit?: number; signal?: AbortSignal}>;
type ServiceError = Readonly<{code?: unknown}> | null | undefined;

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(JSON.stringify(value)).digest('hex')}`;
const utf8Bytes = (text: string) => Buffer.byteLength(text, 'utf8');
// Denials and malformed Resource names keep their public meaning; nothing is
// revealed about why a Resource is not visible.
const denied: (code: string, error: unknown) => never = (code, error) => {
  if ((error as ServiceError)?.code === 'ExecutionAuthorizationDenied' ||
      (error as ServiceError)?.code === 'SalesforcePeekNotAuthorized') fail(code, error);
  if ((error as ServiceError)?.code === 'InvalidSalesforcePeek') fail('InvalidClientRequest', error);
  throw error;
};

type Disclose = (resource: string, subjectCid: string) => Promise<boolean>;
type Refusal = Readonly<{code: string; cause?: unknown}>;
type Listing = Readonly<{observationCid: string; resources: readonly {name: string; outcome: string}[];
  snapshotTruncated: boolean; snapshotComplete: boolean; resultTruncated: boolean}>;
type Inspection = Readonly<{observationCid: string} & (
  {status: 'ready'; summaryJson: string} | {status: 'catalog_required'; reason: string})>;
type ResourceCatalogRuntime = Readonly<{
  clientProgramListSalesforceResources(catalog: object, principal: string, connection: string,
    query: string, maxResults: number, disclose: Disclose): Promise<Listing | Refusal>;
  clientProgramInspectSalesforceResource(catalog: object, principal: string, connection: string,
    resource: string, maxBytes: number, disclose: Disclose): Promise<Inspection | Refusal>;
  clientProgramSalesforceResourceDisclosureIssue(catalog: object, principal: string, connection: string): string | undefined;
}>;

function disclosureResult<T extends object>(value: T | Refusal) {
  if ('code' in value) {
    if (value.code === '') throw value.cause;
    fail(value.code, value.cause);
  }
  return value;
}

export function serveSalesforceResourceCatalog({moon, site, resourceCatalog}:
  Readonly<{moon: ResourceCatalogRuntime; site: Site;
    resourceCatalog: object}>) {
  const disclosure = (signal: AbortSignal | undefined): Disclose => async (resource, subjectCid) => {
    signal?.throwIfAborted();
    const decision = await site.authorization.authorize('acquisition',
      {connection: site.connection, resource, operation: 'read'}, {subjectCid, signal});
    if (decision.action === 'dispatch') signal?.throwIfAborted();
    return decision.action === 'dispatch';
  };
  return Object.freeze({
    async resources({principalId, resourceConnection, query = '', limit = 100, signal}: List) {
      const listing = disclosureResult(await moon.clientProgramListSalesforceResources(
        resourceCatalog, principalId, resourceConnection, query, limit, disclosure(signal)));
      return Object.freeze({resourceConnection, ...listing});
    },
    async inspectResource({principalId, resourceConnection, resource, maxBytes, signal}: Scope & Target) {
      const inspected = disclosureResult(await moon.clientProgramInspectSalesforceResource(
        resourceCatalog, principalId, resourceConnection, resource, maxBytes, disclosure(signal)));
      return Object.freeze({resourceConnection, resource, ...inspected});
    },
    async peekResource({principalId, resourceConnection, resource, fields,
      maxRows, maxBytes, signal}: Scope & Peek) {
      const code = moon.clientProgramSalesforceResourceDisclosureIssue(resourceCatalog, principalId, resourceConnection);
      if (code !== undefined) fail(code);
      return peekInstalledSalesforceResource(site, {principalId, resourceConnection, resource,
        fields, maxRows, maxBytes, signal});
    },
  });
}

async function peekInstalledSalesforceResource(site: Site,
  {principalId, resourceConnection, resource, fields, maxRows, maxBytes, signal}: Scope & Peek) {
  const decision = await site.authorization.authorize('acquisition', {
    connection: site.connection, resource, operation: 'read'}, {
    subjectCid: cid({version: 'actql-resource-peek-request/0.1',
      principalId, resourceConnection, resource, fields, maxRows}), signal});
  if (decision.action !== 'dispatch') fail('ResourcePeekDenied');
  let preview;
  try {
    preview = await site.peek({decision, resource, fields, maxRows, maxBytes, signal});
  } catch (error) { denied('ResourcePeekDenied', error); }
  const rowsJson = JSON.stringify(preview.rows);
  if (utf8Bytes(rowsJson) > maxBytes) fail('ResourcePeekTooLarge');
  return Object.freeze({resourceConnection, resource, observationCid: preview.observationCid,
    fields: preview.fields, rowsJson, limited: preview.limited});
}
