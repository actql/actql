import type {ownInvocationContext} from '../../../host-common/owned-invocation-context.mjs';
import type {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';

export const SLACK_USER_LIST_OPERATION = 'slack:users:list';
export const SLACK_WORKSPACE_IDENTITY_OPERATION = 'slack:workspace:identity';
export type SlackListResponse = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
export type SlackListTransportOptions = Parameters<typeof callHttpsCredentialResource>[0];
export type SlackListPhase = 'ready' | 'reading' | 'succeeded' | 'failed';
export type ListPageProjection = (body: Uint8Array, maxBytes: number, maxNodes: number, maxDepth: number,
  maxRows: number, maxCursorBytes: number, maxValueNodes: number, maxValueTextBytes: number) => unknown;
export type WorkspaceIdentityProvider = {
  slackProjectWorkspaceIdentity(body: Uint8Array, maxBytes: number, maxNodes: number, maxDepth: number,
    maxIdentityBytes: number): unknown;
  slackWorkspaceIdentityMatches(identity: unknown, workspaceId: string): boolean;
};
export type SlackListLimits = Readonly<{
  maxResponseBytes: number;
  maxTotalResponseBytes: number;
  maxNodes: number;
  maxDepth: number;
  maxRows: number;
  maxTotalRows: number;
  maxPages: number;
  pageSize: number;
  maxCursorBytes: number;
  maxIdentityBytes: number;
  maxTargetBytes: number;
  maxValueNodes: number;
  maxValueTextBytes: number;
  maxRowsWireBytes: number;
  maxRowsWireNodes: number;
  maxRowsWireDepth: number;
}>;
type ListCallbacks<Operation extends string> = {
  authorizationFor(original: Readonly<{operation: Operation; index: number}>): unknown;
  current(operation: Operation): unknown;
  chargeResponse(body: SlackListResponse['body']): unknown;
  consumeObservation(charge: unknown): unknown;
  consumePage(rows: readonly unknown[], original: Readonly<{charge: unknown; originalPage?: object}>): unknown;
};
export type SlackListOptions<Provider, Operation extends string> = ListCallbacks<Operation> & Readonly<{
  moon: Provider; workspaceId: string; names: readonly string[]; initialAuthorization: unknown;
  credential: object; limits: SlackListLimits; signal?: AbortSignal;
}>;
export type SlackListContext<Operation extends string> = Omit<ReturnType<typeof ownInvocationContext>,
  'callbacks' | 'limits'> & Readonly<{callbacks: ListCallbacks<Operation>; limits: SlackListLimits}>;
