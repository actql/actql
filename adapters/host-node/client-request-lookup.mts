// Project the durable request journal into the public lookup operation. The
// installed Host supplies the current authorized scope; the caller supplies
// only the request ID. Lookup never opens a Run or starts Compute.
import type {WireRequestLookup, WireRunRef} from '../../packages/client-wire/index.js';

type LookupKey = Readonly<Pick<WireRunRef, 'namespaceId' | 'authorityScopeCid'> & {requestId: string}>;
type Found = Pick<Extract<WireRequestLookup, {kind: 'found'}>, 'ref' | 'durability' | 'lookupExpiresAt'>;
type LookupPort = Readonly<{
  clientRequestLookupLabelValid(value: string): boolean;
  clientProjectRequestLookup(namespaceId: string, authorityScopeCid: string, requestId: string,
    read: () => Found | undefined): WireRequestLookup | undefined;
}>;
type ControlPort = LookupPort & Readonly<{clientRequestAdmitRecord: unknown}>;
type LookupInput<Connection> = Readonly<{principalId: string; connection: Connection; requestId: string}>;
type ScopeAnswer = Readonly<{namespaceId?: unknown; authorityScopeCid?: unknown}> | undefined;
type AuthorizedLookup<Connection> = Readonly<{
  moon: unknown;
  lookup(key: LookupKey, actor: LookupInput<Connection>): Found | undefined;
  authorizedScope(input: LookupInput<Connection>): ScopeAnswer | PromiseLike<ScopeAnswer>;
  bindOwnedRequest?(original: LookupInput<Connection>, actor: LookupInput<Connection>): unknown;
}>;
type LookupInstallation<Control, Connection> = Readonly<{
  journal: Readonly<{lookup(key: LookupKey, control: Control): Found | undefined}>;
  control: Control;
  authorizedScope(input: LookupInput<Connection>): ScopeAnswer | PromiseLike<ScopeAnswer>;
}>;

const denied = () => Object.assign(new Error('ClientRequestLookupDenied'),
  {code: 'ClientRequestLookupDenied'});

export function installNodeClientRequestLookup<Control extends ControlPort, Connection>({journal, control,
  authorizedScope}: LookupInstallation<Control, Connection>) {
  if (typeof journal?.lookup !== 'function' ||
      typeof control?.clientRequestAdmitRecord !== 'function') {
    throw new TypeError('InvalidClientRequestLookupInstallation');
  }
  return installAuthorizedClientRequestLookup({moon: control, authorizedScope, lookup: key => journal.lookup(key, control)});
}

export function installAuthorizedClientRequestLookup<Connection>({moon, lookup, authorizedScope,
  bindOwnedRequest}: AuthorizedLookup<Connection>) {
  const core = moon as Partial<LookupPort> | undefined;
  const labelValid = core?.clientRequestLookupLabelValid, project = core?.clientProjectRequestLookup;
  if (typeof lookup !== 'function' || typeof authorizedScope !== 'function' ||
      typeof labelValid !== 'function' || typeof project !== 'function') {
    throw new TypeError('InvalidClientRequestLookupInstallation');
  }
  return async (original: LookupInput<Connection>): Promise<WireRequestLookup> => {
    const {principalId, connection, requestId} = original;
    if (typeof principalId !== 'string' || typeof requestId !== 'string' ||
        !labelValid(principalId) || !labelValid(requestId)) {
      throw new TypeError('InvalidClientRequestLookup');
    }
    // The callback may consult a changing grant store. Its owned answer is
    // copied before physical lookup so an async caller cannot retarget it.
    const actor = Object.freeze({principalId, connection, requestId});
    let selected;
    try {
      if (bindOwnedRequest?.(original, actor) !== undefined) throw denied();
      selected = await authorizedScope(actor);
    } catch {
      throw denied();
    }
    const namespaceId = selected?.namespaceId;
    const authorityScopeCid = selected?.authorityScopeCid;
    if (typeof namespaceId !== 'string' || typeof authorityScopeCid !== 'string') throw denied();
    const answer = project(namespaceId, authorityScopeCid, requestId,
      () => lookup({namespaceId, authorityScopeCid, requestId}, actor));
    if (answer === undefined) throw denied();
    return answer;
  };
}
