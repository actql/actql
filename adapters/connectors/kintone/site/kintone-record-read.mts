// The installed readers and Effects share the physical operation identifiers.
import type {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';

export type KintoneResourceCall = typeof callHttpsCredentialResource;
export type KintoneResourceInput = Parameters<KintoneResourceCall>[0];
export type KintoneResponse = Awaited<ReturnType<KintoneResourceCall>>;
export type KintoneObservationCause = Readonly<{code?: unknown; message?: string;
  observation?: KintoneResponse}> | null | undefined;
export type KintoneScope = Readonly<{connectorRegistration?: unknown; operation?: unknown;
  runInvocationCid?: unknown; dispatchRequestCid?: unknown}>;
export type KintoneInvocation<Limits, Callbacks> = Omit<ReturnType<typeof import(
  '../../../host-common/owned-invocation-context.mjs').ownInvocationContext>, 'limits' | 'callbacks' | 'scope'> &
  Readonly<{limits: Limits; callbacks: Callbacks; scope: KintoneScope}>;
export type KintoneFormAndPageRuntime = Readonly<{
  clientProgramKintoneFormLimits(bytes: number, nodes: number, depth: number, fields: number, names: number): unknown;
  clientProgramKintonePageLimits(bytes: number, nodes: number, depth: number, rows: number,
    columns: number, cells: number, tableRows: number): unknown;
}>;
export const KINTONE_FORM_READ_OPERATION = 'kintone:form:read';
export const KINTONE_RECORD_READ_OPERATION = 'kintone:records:read';
