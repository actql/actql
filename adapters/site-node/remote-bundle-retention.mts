import type {remoteBundleControl} from '../host-common/remote-bundle-control.mjs';
import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';
import type {openRuntimeBundleStore} from './runtime-bundle-store.mjs';

type BundleStore = Awaited<ReturnType<typeof openRuntimeBundleStore>>;
type BundleControl = ReturnType<typeof remoteBundleControl>;
type DispatchControl = ReturnType<typeof remoteSiteControl>;
type RetentionScope = Readonly<{
  authorityScopeCid: string;
  coordinatorAuthority: string;
  environment: string;
  runtimeBundleCid: string;
  workspaceId: string;
}>;
type Options = Readonly<{
  bundleStore?: BundleStore;
  bundleControl?: BundleControl;
  dispatchControl?: Pick<DispatchControl, 'managedRuntimeRegistrationScope'>;
  registration?: Readonly<{capability: unknown; issuer: unknown}>;
  scopes?: readonly RetentionScope[];
}>;

// Opt-in custody for already installed members. This does not expose bundle
// installation, activation, draining, or arbitrary hold identifiers.
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const scopeKey = (authority: string, workspace: string, authorityScope: string, environment: string,
  bundle: string) =>
  JSON.stringify([authority, workspace, authorityScope, environment, bundle]);

export function createRemoteBundleRetentionCustodian({
  bundleStore, bundleControl, dispatchControl, registration, scopes,
}: Options = {}) {
  if (typeof bundleStore?.retentionContext !== 'function') fail('InvalidBundleRetentionCustodian');
  for (const name of ['retainMember', 'inspectMemberHold',
    'releaseMember', 'inspect'] as const) {
    if (typeof bundleStore?.[name] !== 'function') fail('InvalidBundleRetentionCustodian');
  }
  if (typeof bundleControl?.admitCustodyRequestJson !== 'function') fail('BundleRetentionUnsupported');
  for (const name of ['custodyRequestIdentity',
    'custodyRequestJson', 'custodyRequestScope', 'custodyRequestBinding',
    'custodyRequestOperation', 'holdScopeProjection', 'holdScopeJson',
    'prepareHoldBindingFromScope', 'prepareCustodyContextResponse',
    'prepareCustodyResponse', 'custodyResponseJson', 'custodyResponseIdentity',
    'projection'] as const) {
    if (typeof bundleControl?.[name] !== 'function') fail('BundleRetentionUnsupported');
  }
  if (typeof dispatchControl?.managedRuntimeRegistrationScope !== 'function' ||
      registration === null || typeof registration !== 'object' ||
      !Array.isArray(scopes)) fail('InvalidBundleRetentionCustodian');
  const registered = Object.freeze([...dispatchControl.managedRuntimeRegistrationScope(
    registration.capability, registration.issuer) as Iterable<unknown>]);
  if (registered.length !== 8 || !registered.every(text) ||
      !/^(0|[1-9][0-9]*)$/.test(registered[1]) ||
      !Number.isSafeInteger(Number(registered[1]))) fail('InvalidBundleRetentionCustodian');
  const allowed = new Set<string>();
  for (const value of scopes) {
    if (value === null || typeof value !== 'object' || Array.isArray(value) ||
        Object.keys(value).sort().join() !== [
          'authorityScopeCid', 'coordinatorAuthority', 'environment',
          'runtimeBundleCid', 'workspaceId'].join()) {
      fail('InvalidBundleRetentionScope');
    }
    const {coordinatorAuthority, workspaceId, authorityScopeCid,
      environment, runtimeBundleCid} = value;
    if (![coordinatorAuthority, workspaceId, authorityScopeCid, environment,
      runtimeBundleCid].every(text) || runtimeBundleCid !== registered[2]) {
      fail('InvalidBundleRetentionScope');
    }
    const key = scopeKey(coordinatorAuthority, workspaceId, authorityScopeCid,
      environment, runtimeBundleCid);
    if (allowed.has(key)) fail('BundleRetentionScopeAmbiguous');
    allowed.add(key);
  }
  const verifyMember = (value: {manifest: unknown} | undefined) => {
    if (value === undefined) return;
    const member = bundleControl.projection(value.manifest);
    if (member[0] !== registered[2] || member[7] !== registered[3] ||
        member[8] !== registered[4] || member[9] !== registered[5]) {
      fail('RemoteRuntimeBundleRegistrationMismatch');
    }
  };
  return Object.freeze({
    siteKey: registered[0], siteGeneration: Number(registered[1]),
    admitRequest: bundleControl.admitCustodyRequestJson,
    responseJson: bundleControl.custodyResponseJson,
    responseIdentity: bundleControl.custodyResponseIdentity,
    async handle(coordinatorAuthority: string, suppliedRequest: unknown, {admissionOpen = true} = {}) {
      // Keep the accepted request independent of caller-owned opaque objects
      // throughout asynchronous verification and response construction.
      const request = bundleControl.admitCustodyRequestJson(
        bundleControl.custodyRequestJson(suppliedRequest),
        bundleControl.custodyRequestIdentity(suppliedRequest));
      const scope = bundleControl.custodyRequestScope(request);
      bundleControl.holdScopeJson(scope);
      const parts = bundleControl.holdScopeProjection(scope);
      if (parts[1] !== coordinatorAuthority || parts[8] !== registered[0] ||
          parts[9] !== registered[1] || parts[7] !== registered[2] ||
          !allowed.has(scopeKey(parts[1], parts[2], parts[3], parts[4], parts[7]))) {
        fail('BundleRetentionAuthorityRejected');
      }
      const operation = bundleControl.custodyRequestOperation(request);
      const binding = bundleControl.custodyRequestBinding(request);
      if (operation === 'retain' && !admissionOpen) fail('BundleRetentionAdmissionClosed');
      verifyMember(bundleStore.inspect(registered[2], bundleControl));
      if (binding === undefined) {
        const context = await bundleStore.retentionContext(registered[2], bundleControl);
        verifyMember(context);
        const selected = bundleControl.prepareHoldBindingFromScope(scope,
          context.catalogIncarnation, context.initialRevision);
        return bundleControl.prepareCustodyContextResponse(request, selected);
      }
      const observation = operation === 'retain'
        ? await bundleStore.retainMember(binding, bundleControl)
        : operation === 'release'
          ? await bundleStore.releaseMember(binding, bundleControl)
          : await bundleStore.inspectMemberHold(binding, bundleControl);
      return bundleControl.prepareCustodyResponse(request, observation);
    },
  });
}
