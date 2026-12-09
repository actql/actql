// Reattach to one retained Run without checking or executing its Program.
// Current Host authorization is required even when a durable request exists.
import type {WireRequestLookup, WireRunRef} from '../../packages/client-wire/index.js';
import {installJournalSavedRunAttach} from './client-saved-run-original.mjs';

type RequestControlPort = Readonly<{clientRequestAdmitRecord: unknown; clientNodeAttachRun: NodeRunAttach}>;
type PublicationControlPort = Readonly<{admit: unknown}>;
type Durability = Extract<WireRequestLookup, {kind: 'found'}>['durability'];
type Retained<Definition> = Readonly<{ref: WireRunRef; durability: Durability; revision: number;
  runDefinition: Definition; operationUnavailable?: true}>;
type AttachInput<Connection> = Readonly<{principalId: string; connection: Connection; ref: WireRunRef}>;
type ScopeAnswer = Readonly<{namespaceId?: unknown; authorityScopeCid?: unknown}> | undefined;
type AttachAuthority<Connection, Definition> = Readonly<{
  authorizedScope(input: AttachInput<Connection>): ScopeAnswer | PromiseLike<ScopeAnswer>;
  authorizeRun(input: Readonly<AttachInput<Connection> & {runDefinition: Definition}>): unknown;
}>;
type AttachInstallation<Connection, RequestControl, PublicationControl, Definition> =
  AttachAuthority<Connection, Definition> & Readonly<{
  journal: Readonly<{
    lookupRunDefinition(ref: WireRunRef, requestControl: RequestControl, publicationControl: PublicationControl):
      Retained<Definition> | undefined;
  }>;
  requestControl: RequestControl;
  publicationControl: PublicationControl;
}>;

export type NodeRunAttach = <Connection, Definition>(input: AttachInput<Connection>,
  scope: () => ReturnType<AttachAuthority<Connection, Definition>['authorizedScope']>,
  lookup: () => Retained<Definition> | undefined, authorize: (original: Definition) => unknown,
  current: () => boolean) => Promise<{attachment: Omit<Retained<Definition>, 'runDefinition' | 'operationUnavailable'>} |
    {failure: unknown}>;

export function installNodeClientRunAttach<Connection, RequestControl extends RequestControlPort,
  PublicationControl extends PublicationControlPort, Definition>({journal, requestControl,
  publicationControl, authorizedScope, authorizeRun}: AttachInstallation<Connection, RequestControl, PublicationControl, Definition>) {
  if (typeof journal?.lookupRunDefinition !== 'function' ||
      typeof requestControl?.clientRequestAdmitRecord !== 'function' ||
      typeof publicationControl?.admit !== 'function') {
    throw new TypeError('InvalidClientRunAttachInstallation');
  }
  return installRunAttach(requestControl.clientNodeAttachRun, {authorizedScope, authorizeRun},
    ({ref}: AttachInput<Connection>) => journal.lookupRunDefinition(ref, requestControl, publicationControl));
}

type ValuesAttachRead = typeof installJournalSavedRunAttach;
type ValuesAttachInstallation<Connection> = AttachAuthority<Connection, object> & Readonly<{
  moon: Pick<RequestControlPort, 'clientNodeAttachRun'>;
  journal: Parameters<ValuesAttachRead>[1];
  fund: Parameters<ReturnType<ValuesAttachRead>>[2];
  current(input: AttachInput<Connection>): boolean;
}>;

export function installNodeValuesRunAttach<Connection>({moon, journal, fund, current,
  authorizedScope, authorizeRun}: ValuesAttachInstallation<Connection>) {
  if (typeof current !== 'function' || typeof authorizeRun !== 'function') {
    throw new TypeError('InvalidClientRunAttachInstallation');
  }
  const read = installJournalSavedRunAttach(moon, journal);
  return installRunAttach(moon.clientNodeAttachRun, {authorizedScope, authorizeRun},
    input => read(input.ref, () => current(input), fund), current);
}

function installRunAttach<Connection, Definition>(attach: NodeRunAttach,
  {authorizedScope, authorizeRun}: AttachAuthority<Connection, Definition>,
  lookup: (input: AttachInput<Connection>) => Retained<Definition> | undefined,
  current: (input: AttachInput<Connection>) => boolean = () => true) {
  if (typeof attach !== 'function' || typeof authorizedScope !== 'function' || typeof authorizeRun !== 'function') {
    throw new TypeError('InvalidClientRunAttachInstallation');
  }
  return async ({principalId, connection, ref}: AttachInput<Connection>) => {
    const requested = Object.freeze({...ref});
    const input = () => Object.freeze({principalId, connection, ref: requested});
    const outcome = await attach(input(), () => authorizedScope(input()), () => lookup(input()),
      runDefinition => authorizeRun(Object.freeze({...input(), runDefinition})), () => current(input()));
    if ('failure' in outcome) throw outcome.failure;
    return outcome.attachment;
  };
}
