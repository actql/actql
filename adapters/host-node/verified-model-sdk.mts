import {types as nodeTypes} from 'node:util';
import packageCustody from './initial-control-package-custody.cjs';

type SdkInstallation = NonNullable<ReturnType<typeof packageCustody.ordinaryModelSdkInstallation>>;

type VerifiedImageGroup = NonNullable<ReturnType<SdkInstallation['verifiedSdkInstallations']['get']>>;
export type VerifiedSdk = VerifiedImageGroup & Readonly<{
  sdk: VerifiedImageGroup['sdk'] & Readonly<{packageName: string; version: string; exportName: string}>;
}>;
export type VerifiedRoute = VerifiedSdk['routes'][number];
type SdkAdapter = Readonly<{createLanguageModel?: unknown; verifyRequest?: unknown; sdkProvider?: unknown;
  readReportedUsage?: unknown; readReportedResponse?: unknown; optionNamespace?: unknown;
  optionSchema?: unknown; credentialBinding?: unknown}>;
export type Credentials = Readonly<{transport: object; profile: object}>;

const fail: (code: string) => never = code => { throw Object.assign(new TypeError(code), {code}); };
const invalidSdkInstallation = 'InvalidInstalledModelSdkInstallation';
const plainSdkRecord = (value: unknown): value is Readonly<Record<PropertyKey, unknown>> => value !== null && typeof value === 'object' &&
  !nodeTypes.isProxy(value) && Object.getPrototypeOf(value) === Object.prototype;

export function originalSdkRecord(value: unknown, keys: readonly PropertyKey[], optional: readonly PropertyKey[] = []) {
  if (!plainSdkRecord(value) || !Object.isFrozen(value) ||
      Reflect.ownKeys(value).some(key => !keys.includes(key) && !optional.includes(key)) ||
      [...keys, ...optional.filter(key => Object.hasOwn(value, key))].some(key => {
        const field = Object.getOwnPropertyDescriptor(value, key);
        return !field?.enumerable || !Object.hasOwn(field, 'value');
      })) fail(invalidSdkInstallation);
  return value;
}

interface RegisteredRouteData {
  sdkProvider: string;
  modelId: string;
  apiMode: string;
  endpoint: string;
  namespace: string;
  count: number;
  key(index: number): string;
  option(index: number): {value: unknown; allowed: readonly unknown[]};
  binding(): {source: object; declared: object} | undefined;
}

// Keep the JS descriptor checks next to the original images. The Host requests
// option values only after admitting their count and names.
function verifiedRouteData(source: VerifiedRoute, adapter: SdkAdapter, sdkProvider: string,
  validate: RegisteredSdkValidation) {
  const {modelId, apiMode, endpoint, providerOptions: values} = source;
  const {optionNamespace: namespace, optionSchema: schema} = adapter;
  if (typeof modelId !== 'string' || typeof apiMode !== 'string' || typeof endpoint !== 'string' ||
      typeof namespace !== 'string' || !plainSdkRecord(values) || !Object.isFrozen(values) ||
      !plainSdkRecord(schema) || !Object.isFrozen(schema)) fail(invalidSdkInstallation);
  const keys = Reflect.ownKeys(values as object);
  const snapshot: Record<string, unknown> = {};
  let credential: Credentials | undefined;
  const issue = validate.clientValidateInstalledRegisteredSdkRoute({
    modelId, apiMode, endpoint, sdkProvider, namespace: namespace as string, count: keys.length,
    key(index) {
      const key = keys[index];
      if (typeof key !== 'string' || Object.hasOwn(Object.prototype, key)) return fail(invalidSdkInstallation);
      return key;
    },
    option(index) {
      const key = keys[index];
      const field = Object.getOwnPropertyDescriptor(values, key);
      const rule = Object.getOwnPropertyDescriptor(schema, key);
      if (!field?.enumerable || !Object.hasOwn(field, 'value') ||
          !rule?.enumerable || !Object.hasOwn(rule, 'value') ||
          !Array.isArray(rule.value) || nodeTypes.isProxy(rule.value) || !Object.isFrozen(rule.value)) {
        return fail('UnsupportedInstalledModelSdkOption');
      }
      snapshot[key as string] = field.value;
      return {value: field.value, allowed: rule.value};
    },
    binding() {
      if (source.credential === undefined) return undefined;
      const declared = originalSdkRecord(adapter.credentialBinding,
        ['reference', 'header', 'endpoint', 'prefix', 'placeholder']);
      if ([declared.reference, declared.header, declared.endpoint, source.credential.reference, source.credential.header]
        .some(value => typeof value !== 'string')) return fail('RegisteredSdkCredentialMismatch');
      credential = Object.freeze({transport: declared,
        profile: Object.freeze({reference: declared.reference, header: declared.header,
          endpoint: declared.endpoint, prefix: declared.prefix})});
      return {source: source.credential, declared};
    },
  });
  if (issue !== '') fail(issue);
  return {providerOptions: Object.freeze({[namespace as string]: Object.freeze(snapshot)}), credential};
}

// The retained package image owns the SDK factory, codec and exact option
// snapshot. Selection and credentials are supplied by the consuming Host.
export function readVerifiedRegisteredSdkProvider(
  sdkImageCustody: SdkInstallation['sdkImageCustody'] | undefined, original: VerifiedSdk,
  providerId: string, validate: RegisteredSdkValidation, checkPreparation: () => void, checkOriginal: () => void,
) {
  const selected = packageCustody.readVerifiedSdkImages(sdkImageCustody, original);
  checkPreparation();
  const sdk = selected.sdk as Readonly<Record<string, unknown>>;
  const adapter = selected.adapter as SdkAdapter;
  sdkImageCustody!.assertCurrent();
  const factory = sdk[original.sdk.exportName];
  const {createLanguageModel, verifyRequest, sdkProvider, readReportedUsage, readReportedResponse} = adapter;
  if (!Object.hasOwn(sdk, original.sdk.exportName) || typeof factory !== 'function' ||
      typeof createLanguageModel !== 'function' || typeof verifyRequest !== 'function' ||
      typeof sdkProvider !== 'string' ||
      readReportedUsage !== undefined && typeof readReportedUsage !== 'function' ||
      readReportedResponse !== undefined && typeof readReportedResponse !== 'function') {
    fail(invalidSdkInstallation);
  }
  const selection = packageCustody.readRegisteredSdkRouteSelection(original);
  const routes = Array.from({length: selection.routes.length}, (_, index) => {
    const source = selection.routes[index];
    const {selector, modelId, apiMode, endpoint} = source;
    const route = Object.freeze({providerId, selector, modelId, apiMode, endpoint});
    const {providerOptions, credential} = verifiedRouteData(source, adapter, sdkProvider as string, validate);
    return Object.freeze({route, structuredCapability: source.structuredCapability, providerOptions, sdkProvider,
      readReportedUsage, readReportedResponse,
      ...(credential === undefined ? {} : {credential}),
      sdkPackage: original.sdk.packageName,
      sdkVersion: original.sdk.version, sdkArtifactCid: original.sdk.cid,
      adapterArtifactCid: original.adapter.cid, lockArtifactCid: original.lock.cid,
      createLanguageModel(fetch: unknown) {
        checkOriginal();
        sdkImageCustody!.assertCurrent();
        return createLanguageModel(factory, modelId, fetch, route);
      },
      verifyRequest(wire: string, call: unknown) {
        checkOriginal();
        sdkImageCustody!.assertCurrent();
        return verifyRequest(wire, call, route, providerOptions);
      }});
  });
  checkPreparation();
  return Object.freeze({defaultSelector: selection.defaultSelector, routes: Object.freeze(routes)});
}

type PhysicalInput = Readonly<{
  moon: {clientProgramAdmittedStructuredSdkRouteMatches(admission: unknown, selector: string,
    modelId: string, apiMode: string, endpoint: string): boolean};
  admission: unknown;
  instructions: string;
  inputWire: string;
  schemaWire: string;
  generation: unknown;
  request: Readonly<{maxBytes: number; maxHeaderBytes: number; maxHeaders: number}>;
  response: Readonly<{maxBytes: number; maxChunkBytes: number; maxChunks: number;
    maxHeaderBytes: number; observedHeaders: readonly string[]}>;
}>;
type PhysicalOriginal = ReturnType<typeof readVerifiedRegisteredSdkProvider>['routes'][number];
type PhysicalPreparation = (input: PhysicalInput & Readonly<{
  registered: PhysicalOriginal; credential: string; maxSecretBytes: number;
}>) => unknown;

interface SharedProviderOptions {
  providerId: string;
  dataHandlingContractWire: string;
  generation: unknown;
  modelGeneration?: readonly unknown[];
  budget: unknown;
  maxSecretBytes: number;
  transportTimeouts: TransportTimeouts;
}
type TransportTimeouts = Readonly<{connectMs: number; headersMs: number; bodyMs: number; callMs: number}>;
type SharedRegistration = (runtime: object, context: object) => unknown;
interface RegisteredSdkValidation {
  clientValidateInstalledRegisteredSdkRoute(data: RegisteredRouteData): string;
  clientValidateInstalledRegisteredSdkBatch(count: number, read: (index: number) => string): boolean;
  clientValidateInstalledRegisteredSdkOptions(options: {
    providerId: string; dataHandlingContractWire: string; maxSecretBytes: number | undefined;
    generation: unknown; budget: unknown; transportTimeouts: unknown;
  }, acceptSecretLimit: (limit: number) => void): string;
  clientValidateInstalledRegisteredSdkGeneration(count: number, maxTokens: bigint,
    read: (index: number) => unknown): boolean;
}

// Accept configuration only from the ordinary provider's callback. The
// operation used at execution comes from the captured package image.
export async function loadSharedRegisteredSdkInstallation(source: unknown, transport: SharedRegistration,
  validate: RegisteredSdkValidation) {
  const installation = packageCustody.ordinaryModelSdkInstallation(source);
  if (installation === undefined) fail(invalidSdkInstallation);
  const physical = packageCustody.readVerifiedSdkPreparation(installation.sdkImageCustody) as PhysicalPreparation;
  const providers = new Map<string, {
    original: ReturnType<typeof readVerifiedRegisteredSdkProvider>;
    options: SharedProviderOptions;
  }>();
  let open = true;
  try {
    await transport(Object.freeze({}), Object.freeze({
      validateSharedRegisteredSdkBatch(count: number, read: (index: number) => string) {
        if (!open) fail(invalidSdkInstallation);
        return validate.clientValidateInstalledRegisteredSdkBatch(count, read);
      },
      validateSharedRegisteredSdkOptions(...args: Parameters<RegisteredSdkValidation['clientValidateInstalledRegisteredSdkOptions']>) {
        if (!open) fail(invalidSdkInstallation);
        return validate.clientValidateInstalledRegisteredSdkOptions(...args);
      },
      validateSharedRegisteredSdkGeneration(count: number, maxTokens: bigint, read: (index: number) => unknown) {
        if (!open) fail(invalidSdkInstallation);
        return validate.clientValidateInstalledRegisteredSdkGeneration(count, maxTokens, read);
      },
      registeredSdkSelected(id: string) {
        return open && installation.verifiedSdkInstallations.has(id);
      },
      installSharedRegisteredSdk(entries: readonly SharedProviderOptions[], prepare: PhysicalPreparation) {
        if (!open || providers.size !== 0 || !Array.isArray(entries) || !Object.isFrozen(entries) ||
            entries.length !== installation.verifiedSdkInstallations.size || prepare !== physical) {
          fail(invalidSdkInstallation);
        }
        for (const options of entries) {
          const id = options.providerId;
          const verified = installation.verifiedSdkInstallations.get(id) as VerifiedSdk | undefined;
          if (verified === undefined || providers.has(id)) fail(invalidSdkInstallation);
          const original = readVerifiedRegisteredSdkProvider(
            installation.sdkImageCustody, verified, id, validate,
            () => installation.sdkImageCustody.assertCurrent(),
            () => installation.sdkImageCustody.assertCurrent());
          providers.set(id, {original, options});
        }
      },
    }));
  } finally {open = false;}
  if (providers.size !== installation.verifiedSdkInstallations.size) fail(invalidSdkInstallation);

  const originals = new Map([...providers.entries()].map(([providerId, {original, options}]) => {
    const {generation, modelGeneration, dataHandlingContractWire, transportTimeouts, budget} = options;
    const wire = JSON.stringify({providerId, defaultSelector: original.defaultSelector, generation, modelGeneration,
      dataHandlingContractWire, transportTimeouts, budget, routes: original.routes.map(route => ({
        ...route.route, structuredCapability: route.structuredCapability, providerOptions: route.providerOptions,
        sdkPackage: route.sdkPackage, sdkVersion: route.sdkVersion, lockArtifactCid: route.lockArtifactCid,
        adapterArtifactCid: route.adapterArtifactCid, sdkArtifactCid: route.sdkArtifactCid,
        credential: route.credential?.profile,
      }))}, (_key, value) => typeof value === 'bigint' ? String(value) : value);
    return [providerId, wire] as const;
  }));
  return Object.freeze({
    providerOriginal: (id: string) => originals.get(id),
    prepare(providerId: string, selector: string, credential: string, input: PhysicalInput) {
      const provider = providers.get(providerId);
      const route = provider?.original.routes.find(item => item.route.selector === selector);
      if (provider === undefined || route?.credential === undefined) fail(invalidSdkInstallation);
      installation.sdkImageCustody.assertCurrent();
      return physical({...input, registered: route, credential, maxSecretBytes: provider.options.maxSecretBytes});
    },
  });
}
