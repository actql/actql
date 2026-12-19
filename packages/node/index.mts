import type * as Public from './index.js';
import type {CheckpointSigner, CheckpointSummary, Client, ConnectionStringOptions, SignedCheckpointAnswer} from '@actql/sdk';
// Static views of the same original SDK/provider namespaces. Runtime options,
// provider/module resolution and installed Host admission remain unchanged.
type SDKPort = {connect(options:unknown,stringOptions?:unknown):Promise<Client>;
  signCheckpointAnswer: typeof import('@actql/sdk').signCheckpointAnswer};
type ProviderPort = {connect(options:unknown):Client|Promise<Client>};
type UncheckedFields = Record<PropertyKey,unknown>;
import {resolve} from 'node:path';
import {createRequire} from 'node:module';
import {ClientError, RequestHeld} from '@actql/sdk/_internal/client-errors';

// Remote connections need no Local provider or process-wide bootstrap.
const requireSdk = createRequire(import.meta.url);
type StartupDispatch = Readonly<{selectedInitialControlHostPreparation?:
  (kind: 'open' | 'connect', options: unknown) => Promise<Public.LocalSession> | undefined}>;
const startupDispatch = process.execArgv.includes('@actql/local-node/selected-infer-startup')
  ? '@actql/local-node/_internal/initial-control-public-dispatch'
  : process.execArgv.includes('@actql/node/selected-infer-startup') ? './initial-control-public-dispatch.cjs' : undefined;
const selectedStartup = startupDispatch === undefined ? undefined :
  (requireSdk(startupDispatch) as StartupDispatch).selectedInitialControlHostPreparation;
let sdk:SDKPort|undefined;
function connectHost(...args:[unknown,unknown?]) {
  sdk ??= requireSdk('@actql/sdk') as SDKPort;
  return sdk.connect(...args);
}

export {ClientError, RequestHeld};

export function signCheckpointAnswer(checkpoint: CheckpointSummary,
  decision: 'approved' | 'rejected', signer: CheckpointSigner): Promise<SignedCheckpointAnswer> {
  sdk ??= requireSdk('@actql/sdk') as SDKPort;
  return sdk.signCheckpointAnswer(checkpoint, decision, signer);
}

// Trusted application options are captured before lazy provider acquisition.
// Keep callbacks and opaque installation originals, rather than cloning their
// backing objects or treating a copied value as authority. Unknown own fields
// and symbols survive for the Host's existing closed validation.
function captureOptions(original:object, captured = new Map<PropertyKey,unknown>()):UncheckedFields {
  const fields = Object.getOwnPropertyDescriptors(original) as Record<PropertyKey,PropertyDescriptor>;
  for (const key of Reflect.ownKeys(fields)) {
    const field = fields[key];
    fields[key] = {value: captured.has(key) ? captured.get(key) :
      Reflect.get(original, key), enumerable: field.enumerable,
      configurable: false, writable: false};
  }
  return Object.freeze(Object.create(Object.getPrototypeOf(original), fields)) as UncheckedFields;
}

function assertOwnModelSdkSelection(installation: unknown) {
  if (installation != null && typeof installation === 'object' &&
      !Object.hasOwn(installation, 'modelSdkRegistrations') && 'modelSdkRegistrations' in installation) {
    throw new ClientError('InvalidInstalledModelSdkInstallation');
  }
}

// The standard installation has one fixed Local provider slot. Resolution
// does not load Local code for a connected Host and never installs packages.
async function localProvider(modelSdkRegistrations: unknown): Promise<ProviderPort> {
  let resolved;
  try {
    resolved = import.meta.resolve('@actql/local-node');
  } catch (cause) {
    if ((cause as {code?:unknown}|null)?.code !== 'ERR_MODULE_NOT_FOUND') throw cause;
    throw new ClientError('LocalProviderNotInstalled', {
      hint: 'Install the standard Local provider package before selecting embedded Local.',
      cause,
    });
  }
  // Enable only the existing optional V8 cache before Local's static Host
  // graph loads. This private helper belongs to the same resolved package;
  // it supplies no ActQL admission, checking result, or execution authority.
  const cache = await import('@actql/local-node/_internal/compile-cache');
  cache.enableNodeCompileCache();
  if (modelSdkRegistrations !== undefined) {
    // The selected image owner must deliver Host and SDK sources before
    // Local's ordinary static import can populate Node's JSON/module cache.
    // @ts-expect-error TS7016: the initial-control dispatch bootstrap still has a CommonJS authored entry.
    const {default: startup} = await import('@actql/local-node/_internal/initial-control-public-dispatch') as {
      default: {prepareOrdinaryModelSdkInstallation(registrations: unknown): unknown};
    };
    startup.prepareOrdinaryModelSdkInstallation(modelSdkRegistrations);
  }
  const provider = await import(resolved) as {connect?: unknown};
  if (typeof provider.connect !== 'function') {
    throw new ClientError('InvalidLocalProvider');
  }
  return provider as ProviderPort;
}

export function connect(options:Public.NodeConnectionOptions):Promise<Client>;
export function connect(connectionString:string,options?:ConnectionStringOptions):Promise<Client>;
export async function connect(options:unknown, stringOptions?:unknown):Promise<Client> {
  if (typeof options === 'string') return connectHost(options, stringOptions);
  if (stringOptions === undefined) {
    const prepared = selectedStartup?.('connect', options);
    if (prepared !== undefined) return prepared;
  }
  const hint = "For embedded Local, use open() without a Host or token. For Remote, use connect({mode: 'remote', endpoint: 'https://host.example/', token: getAccessToken}).";
  if (stringOptions !== undefined) throw new ClientError('InvalidConnectionOptions', {hint});
  let embeddedLocal, mode, owner, endpoint;
  try {
    mode = (options as UncheckedFields|null|undefined)?.mode;
    owner = (options as UncheckedFields|null|undefined)?.owner;
    endpoint = (options as UncheckedFields|null|undefined)?.endpoint;
    embeddedLocal = mode === 'local' && endpoint === undefined;
  } catch { throw new ClientError('InvalidConnectionOptions', {hint}); }
  if (mode === 'hybrid' && owner === 'local' && endpoint === undefined) {
    throw new ClientError('LocalHybridUnavailable');
  }
  if (embeddedLocal) {
    let modelSdkRegistrations: unknown;
    // Detach this new Host-only value before lazy provider loading. Admission
    // stays with the installed Host; connected Remote loads no Local module.
    try {
      // Only an explicitly captured caller profile can consent to initial
      // Mock setup. A discovered Project profile is not this selection.
      if ('profile' in (options as object) && !Object.hasOwn(options as object, 'profile')) {
        throw new ClientError('InvalidConnectionOptions', {hint});
      }
      options = captureOptions(options as object, new Map<PropertyKey,unknown>([
        ['mode', mode], ['owner', owner], ['endpoint', endpoint],
      ]));
      let installation = (options as UncheckedFields).installation;
      if (installation !== undefined && installation !== null &&
          typeof installation === 'object' && !Array.isArray(installation)) {
        assertOwnModelSdkSelection(installation);
        installation = captureOptions(installation);
        modelSdkRegistrations = Object.getOwnPropertyDescriptor(installation, 'modelSdkRegistrations')?.value;
        const selected = (installation as UncheckedFields).hostCapacityPolicy;
        // Capture omission as well as selection. Later caller mutations must
        // not choose a different Host policy while the provider is loading.
        let hostCapacityPolicy:unknown;
        if (selected !== undefined) {
          // Cloning must not turn an inadmissible class instance or null-
          // prototype object into a plain policy before Host admission.
          if (selected === null || typeof selected !== 'object' ||
              Object.getPrototypeOf(selected) !== Object.prototype) {
            throw new TypeError('PolicyShape');
          }
          hostCapacityPolicy = Object.freeze(structuredClone(selected));
        }
        const fields = Object.getOwnPropertyDescriptors(installation);
        fields.hostCapacityPolicy = {value: hostCapacityPolicy, enumerable: true};
        installation = Object.freeze(Object.create(Object.getPrototypeOf(installation), fields));
      }
      const fields = Object.getOwnPropertyDescriptors(options as object);
      fields.installation = {value: installation, enumerable: true};
      options = Object.freeze(Object.create(Object.getPrototypeOf(options as object), fields));
    } catch (error) {
      if (error instanceof ClientError) throw error;
      throw new ClientError('InvalidInstalledHostCapacityPolicy');
    }
    return (await localProvider(modelSdkRegistrations)).connect(options);
  }
  return connectHost(options);
}

// The new short Local entry chooses a project-local state directory explicitly.
// Existing connect() retains its environment/home-directory defaults.
export async function open(options?:Public.OpenOptions):Promise<Public.LocalSession> {
  const prepared = selectedStartup?.('open', options);
  if (prepared !== undefined) return prepared;
  if (options === undefined) options = {};
  if (options === null || typeof options !== 'object' || Array.isArray(options)) {
    throw new ClientError('InvalidOpenOptions');
  }
  const fields = ['stateDir', 'installation', 'durability', 'consentRefs', 'profile'];
  const keys = Reflect.ownKeys(options);
  if (keys.some(key => !fields.includes(key as string))) {
    throw new ClientError('InvalidOpenOptions');
  }
  for (const key of fields) {
    if (!keys.includes(key) && key in options) {
      throw new ClientError('InvalidOpenOptions');
    }
  }

  // Capture the closed set of own descriptors before invoking any getter.
  // An accessor can mutate the input without changing the other originals.
  const descriptors: [PropertyKey, PropertyDescriptor][] = [];
  for (const key of keys) {
    const field = Object.getOwnPropertyDescriptor(options, key);
    if (field === undefined) throw new ClientError('InvalidOpenOptions');
    descriptors.push([key, field]);
  }
  const captured = Object.create(null) as Record<PropertyKey, unknown>;
  for (const [key, field] of descriptors) {
    if (Object.hasOwn(field, 'value')) captured[key] = field.value;
    else captured[key] = field.get === undefined ? undefined : Reflect.apply(field.get, options, []);
  }
  options = captured as Public.OpenOptions;
  if (
      options.stateDir !== undefined &&
        (typeof options.stateDir !== 'string' || !options.stateDir) ||
      options.profile !== undefined &&
        (typeof options.profile !== 'string' || !options.profile) ||
      options.installation !== undefined &&
        (options.installation === null || typeof options.installation !== 'object' ||
        Array.isArray(options.installation) ||
        Object.hasOwn(options.installation, 'directory'))) {
    throw new ClientError('InvalidOpenOptions');
  }
  assertOwnModelSdkSelection(options.installation);
  const stateDir = resolve(options.stateDir ?? '.actql');
  const client = await connect({mode: 'local', owner: 'local',
    ...(Object.hasOwn(options, 'profile') ? {profile: options.profile} : {}),
    ...(options.durability === undefined ? {} : {durability: options.durability}),
    ...(options.consentRefs === undefined ? {} : {consentRefs: options.consentRefs}),
    installation: {...options.installation, directory: stateDir}});
  return Object.freeze({...client, info: Object.freeze({stateDir})});
}
