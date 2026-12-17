import type {installedConnectorFor} from './installed-connectors.mjs';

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
