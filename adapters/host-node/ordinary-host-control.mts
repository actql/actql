import {openSync, fstatSync, readSync, closeSync} from 'node:fs';
import {resolve, relative, isAbsolute} from 'node:path';
import {fileURLToPath} from 'node:url';
import packageCustody from './initial-control-package-custody.cjs';
import {snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy, snapshotRequestMemory}
  from './installed-host-policy.mjs';

type AssetBudget = object;
type HostAssetPolicy = Readonly<{
  create_ordinary_asset_budget(): AssetBudget;
  admit_ordinary_asset_entry(retainedEntries: number): boolean;
  read_ordinary_asset(regularFile: boolean, observedSize: number, readOnce: (requested: number) => number,
    retainPrefix: (count: number) => void): number;
  retain_ordinary_asset_text(budget: AssetBudget, codeUnits: number): boolean;
}>;

type Configuration = Readonly<Record<PropertyKey, unknown>>;
type Originals = Readonly<Record<typeof names[number], unknown>>;
type CloseObservation = Readonly<{
  pending: boolean;
  retainedPreparations: number;
  pendingFileClose: boolean;
}>;
type ChildCleanup = Readonly<{status(): unknown; retry(): unknown}>;
type ChildDuty = Readonly<{releaseReferences(original: object): undefined}>;
type Preparation = {
  record: object;
  handle?: ChildCleanup;
  status?: ChildCleanup['status'];
  retry?: ChildCleanup['retry'];
  duty?: ChildDuty;
  acknowledged: boolean;
  released: boolean;
};
type HostState = {
  originals?: Originals;
  input?: Configuration;
  modelSdk?: unknown;
  children: Map<object, Preparation>;
  assets: Map<string, string>;
  assetPolicy?: HostAssetPolicy;
  assetBudget?: AssetBudget;
  closing: boolean;
  closed: boolean;
  flight?: Promise<CloseObservation>;
  fileCloseUnknown: boolean;
};
type HostControl = Readonly<{
  retainPreparation(record: object, cleanupHandle?: ChildCleanup): ChildDuty;
  status(): CloseObservation;
  close(): Promise<CloseObservation>;
}>;

// Ordinary in-process initialization trusts the supported platform and caller.
// This registry retains Host-owned configuration and explicit cleanup, not a
// sandbox, a startup provenance issuer, a numerical pool or business authority.
const scopes = new WeakMap<object, HostState>();
const packageRoot = fileURLToPath(new URL('../../', import.meta.url));
const assetRuntime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url);
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const names = ['host', 'installation', 'generation', 'supplier', 'moduleLifetime'] as const;

function copyOwnValues(value: object): Configuration {
  // Retain copied own configuration, not a live caller prototype. In
  // particular, a field absent at the synchronous snapshot cannot appear
  // through an inherited getter during initialization's await.
  const result: Record<PropertyKey, unknown> = Object.create(null);
  for (const name of Reflect.ownKeys(value)) {
    const property = Object.getOwnPropertyDescriptor(value, name);
    // Documented trusted getters are evaluated once, before any await. Keep
    // unknown fields for the existing semantic validator; do not drop them.
    const supplied = (value as Configuration)[name];
    const field = name === 'hostCapacityPolicy' ? snapshotHostCapacityPolicy(supplied)
      : name === 'hostLookupExecutionPolicy' ? snapshotHostLookupExecutionPolicy(supplied)
      : name === 'requestMemory' ? snapshotRequestMemory(supplied) : supplied;
    Object.defineProperty(result, name, {value: (['consentRefs', 'runners', 'sourceProfilePaths', 'effectProfilePaths'] as readonly PropertyKey[]).includes(name) &&
      Array.isArray(field) ? Object.freeze([...field]) : field, enumerable: property!.enumerable,
      writable: false, configurable: false});
  }
  return result;
}

function snapshot(input: unknown): Configuration {
  if (input === undefined) return Object.freeze({});
  if (input === null || typeof input !== 'object' || Array.isArray(input)) {
    fail('InvalidConnectionOptions');
  }
  const value = copyOwnValues(input);
  const installation = Object.getOwnPropertyDescriptor(value, 'installation');
  if (installation?.value !== undefined && installation.value !== null &&
      typeof installation.value === 'object' && !Array.isArray(installation.value)) {
    const selected = copyOwnValues(installation.value);
    const replacements = {
      hostCapacityPolicy: snapshotHostCapacityPolicy(selected.hostCapacityPolicy),
      hostLookupExecutionPolicy: snapshotHostLookupExecutionPolicy(selected.hostLookupExecutionPolicy),
    };
    const copied: Record<PropertyKey, unknown> = Object.create(null);
    for (const name of Reflect.ownKeys(selected)) {
      Object.defineProperty(copied, name, {value: Object.hasOwn(replacements, name)
        ? replacements[name as keyof typeof replacements] : selected[name], enumerable: Object.getOwnPropertyDescriptor(selected, name)!.enumerable});
    }
    const packet: Record<PropertyKey, unknown> = Object.create(null);
    for (const name of Reflect.ownKeys(value)) {
      Object.defineProperty(packet, name, {value: name === 'installation' ? Object.freeze(copied) : value[name],
        enumerable: Object.getOwnPropertyDescriptor(value, name)!.enumerable});
    }
    return Object.freeze(packet);
  }
  return Object.freeze(value);
}

function stateFor(scope: object, originals: Originals, allowClosing = false) {
  const state = scopes.get(scope);
  if (state === undefined || state.closed || !allowClosing && state.closing ||
      names.some(name => originals?.[name] !== state.originals![name])) fail('InstalledHostPreparationChanged');
  return state;
}

function observation(state: HostState): CloseObservation {
  return Object.freeze({pending: !state.closed,
    retainedPreparations: state.children.size, pendingFileClose: state.fileCloseUnknown});
}

async function close(state: HostState): Promise<CloseObservation> {
  if (state.closed) return observation(state);
  if (state.flight !== undefined) return state.flight;
  state.closing = true;
  const flight = Promise.resolve().then(async () => {
    if (state.fileCloseUnknown) return observation(state);
    for (const child of state.children.values()) {
      if (child.handle !== undefined && !child.acknowledged) {
        // Retry only the same explicit object cleanup, never a consumed
        // numeric close. Currentness is not required for original cleanup.
        try {await Reflect.apply(child.retry!, child.handle, []);} catch {}
        const result = Reflect.apply(child.status!, child.handle, []);
        const pending = result !== null && typeof result === 'object'
          ? Object.getOwnPropertyDescriptor(result, 'pending') : undefined;
        child.acknowledged = pending !== undefined && Object.hasOwn(pending, 'value') && pending.value === false;
      }
      if (!child.released || !child.acknowledged) return observation(state);
    }
    state.children.clear(); state.assets.clear(); state.input = state.modelSdk = undefined;
    state.assetPolicy = undefined;
    state.closed = true; state.originals = undefined;
    return observation(state);
  });
  state.flight = flight;
  try {return await flight;} finally {if (state.flight === flight) state.flight = undefined;}
}

export function beginOrdinaryHostControl(originals: Originals, input?: unknown): HostControl {
  if (originals === null || typeof originals !== 'object' || names.some(name => originals[name] === undefined)) {
    fail('InstalledHostPreparationChanged');
  }
  const held = Object.freeze(Object.fromEntries(names.map(name => [name, originals[name]]))) as Originals;
  const packet = snapshot(input);
  const state: HostState = {originals: held, input: packet, modelSdk: packageCustody.ordinaryModelSdkInstallation((packet.installation as Configuration | undefined)?.modelSdkRegistrations),
    children: new Map(), assets: new Map(),
    closing: false, closed: false, flight: undefined, fileCloseUnknown: false};
  const scope: HostControl = Object.freeze({
    retainPreparation(record: object, cleanupHandle?: ChildCleanup) {
      stateFor(scope, held);
      if (record === null || typeof record !== 'object' && typeof record !== 'function') {
        fail('InstalledHostPreparationChanged');
      }
      let child = state.children.get(record);
      if (child === undefined) {
        if (state.children.size === 64) fail('InstalledHostPreparationLimit');
        child = {record, handle: undefined, acknowledged: true, released: false};
        state.children.set(record, child);
      }
      if (child.released) fail('InstalledHostPreparationChanged');
      if (cleanupHandle !== undefined && child.handle !== cleanupHandle) {
        if (child.handle !== undefined) fail('InstalledHostPreparationChanged');
        child.handle = cleanupHandle; child.acknowledged = false;
        child.status = cleanupHandle.status; child.retry = cleanupHandle.retry;
        if (typeof child.status !== 'function' || typeof child.retry !== 'function') {
          fail('InstalledHostPreparationCleanupPending');
        }
      }
      return child.duty ??= Object.freeze({releaseReferences(original: object): undefined {
        if (original !== record || state.closed) fail('InstalledHostPreparationChanged');
        child.released = true;
      }});
    },
    status: () => observation(state), close: () => close(state),
  });
  scopes.set(scope, state);
  return scope;
}

export function beginOrdinaryHostControlWithAssets(originals: Originals, input?: unknown): Promise<HostControl> {
  const scope = beginOrdinaryHostControl(originals, input);
  const state = scopes.get(scope)!;
  // Capture the caller input before linking the Host runtime. The module
  // itself remains synchronous, as do asset reads after initialization.
  return import(assetRuntime.href).then((policy: HostAssetPolicy) => {
    state.assetPolicy = policy;
    return scope;
  });
}

export function isOrdinaryHostControl(scope: unknown): scope is HostControl {return scopes.has(scope as object);}
export function assertOrdinaryHostControlCurrent(scope: object, originals: Originals) {stateFor(scope, originals);}
export function ordinaryHostControlInput(scope: object, originals: Originals) {return stateFor(scope, originals).input!;}
export function ordinaryHostControlModelSdk(scope: object, originals: Originals) {
  return stateFor(scope, originals).modelSdk;
}

export function readOrdinaryHostAsset(scope: object, originals: Originals, path: string) {
  const state = stateFor(scope, originals);
  if (typeof path !== 'string' || !path.startsWith('spec/') || path.includes('\0') ||
      isAbsolute(path) || relative(packageRoot, resolve(packageRoot, path)).startsWith('..')) {
    fail('InstalledHostAssetUnavailable');
  }
  if (state.assets.has(path)) return state.assets.get(path)!;
  const policy = state.assetPolicy ?? fail('InstalledHostAssetUnavailable');
  if (!policy.admit_ordinary_asset_entry(state.assets.size)) fail('InstalledHostAssetLimit');
  const fd = openSync(resolve(packageRoot, path), 'r');
  let primary: unknown, failed = false, output: string | undefined;
  try {
    const info = fstatSync(fd);
    const chunks: Buffer[] = [];
    let backing: Buffer | undefined;
    const bytes = policy.read_ordinary_asset(info.isFile(), info.size, requested => {
      const buffer = Buffer.allocUnsafe(requested);
      const count = readSync(fd, buffer, 0, buffer.length, null);
      if (count !== 0) backing = buffer;
      return count;
    }, count => {
      chunks.push(backing!.subarray(0, count));
      backing = undefined;
    });
    if (bytes < 0) fail('InstalledHostAssetUnavailable');
    output = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(Buffer.concat(chunks, bytes));
  } catch (cause) {primary = cause; failed = true;}
  // A numeric close is attempted once. Unknown may retain the Host duty,
  // but no retry can close an integer subsequently reused by the process.
  try {closeSync(fd);} catch (cause) {
    state.fileCloseUnknown = true;
    const error = Object.assign(new Error('InstalledHostAssetCleanupPending', {cause: failed ? primary : cause}),
      {code: 'InstalledHostAssetCleanupPending'}) as Error & {cleanupHandle?: ChildCleanup};
    error.cleanupHandle = Object.freeze({status: () => observation(state), retry: () => close(state)});
    throw error;
  }
  if (failed) throw primary;
  const budget = state.assetBudget ??= policy.create_ordinary_asset_budget();
  if (!policy.retain_ordinary_asset_text(budget, output!.length)) fail('InstalledHostAssetLimit');
  stateFor(scope, originals); state.assets.set(path, output!);
  return output!;
}
