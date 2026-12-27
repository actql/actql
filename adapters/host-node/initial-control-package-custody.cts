'use strict';

type ImageSource = ReturnType<typeof import('./initial-control-image-source.cjs').captureInitialControlImageSource>;
type ImageDependency = Readonly<{name: string; root: string}>;
type ImageGroup = Readonly<{
  root: string;
  name: string;
  images: readonly Readonly<{path: string; captured: ImageSource}>[];
  version: unknown;
  dependencies: readonly ImageDependency[];
}>;
type ImageFact = Readonly<{packageName: unknown; version: unknown; path: unknown; cid: unknown}>;
type ExternalPackage = Readonly<{
  name: string; version: string;
  images: readonly Readonly<{path: string; bytes: number; sha256: string}>[];
  dependencies: readonly Readonly<{name: string; package: number}>[];
}>;
type SdkImageRegistration = Readonly<{
  adapter: ImageFact;
  lock: ImageFact;
  sdk: ImageFact;
  packageImages?: readonly ExternalPackage[];
}>;
type SdkCapabilitySupport = 'supported' | 'experimental' | 'unsupported' | 'unavailable';
type SdkRoute = Readonly<{
  selector: string; modelId: string; apiMode: string; endpoint: string;
  structuredCapability: Readonly<{operation: 'structured_generate'; adapter: SdkCapabilitySupport; model: SdkCapabilitySupport}>;
  providerOptions: unknown;
  credential?: Readonly<{reference: unknown; header: unknown}>;
}>;
type SdkRegistration = SdkImageRegistration & Readonly<{
  providerId: string; defaultSelector: string; routes: readonly SdkRoute[];
}>;
type VerifiedSdkImages = Readonly<{adapter: unknown; sdk: unknown}>;
type VerifiedHostComponent = Readonly<{module: unknown; componentCid: string; assertCurrent(): void}>;
type ImageCustody = ReturnType<typeof captureOrdinaryInitialControlPackageCustody>;
type SelectedSdkInstallation = Readonly<{
  verifiedSdkInstallations: ReadonlyMap<string, SdkRegistration>;
  sdkImageCustody: ImageCustody;
}>;
type NativeLoader = typeof import('./host-journal-native-image.cjs').loadOrdinaryLocalFilesNative;
type NativeOriginal = Readonly<{
  root: string;
  images: unknown;
  load: NativeLoader;
  limits: Readonly<{maxImageBytes: number; temporaryDirectory: string}>;
}>;

// Private installed-image custody, not an operational issuer. Only the actual
// selected startup may adopt these Sources, namespace and loader originals;
// their complete runtime/intake envelope and bootstrap provenance remain its
// independent responsibility. No caller packet can obtain a scope here.
const NodeModule = require('node:module') as typeof import('node:module');
const {createRequire} = NodeModule;
const {dirname, join, isAbsolute} = require('node:path') as typeof import('node:path');
const {existsSync, realpathSync} = require('node:fs') as typeof import('node:fs');
const {captureInitialControlImageSource, initialControlImagePolicy} = require('./initial-control-image-source.cjs') as typeof import('./initial-control-image-source.cjs');
const {installOrdinaryInitialControlImageLoader} = require('./initial-control-image-loader.cjs') as typeof import('./initial-control-image-loader.cjs');
const {getHeapStatistics} = require('node:v8') as typeof import('node:v8');
const {tmpdir} = require('node:os') as typeof import('node:os');
const {types: nodeTypes} = require('node:util') as typeof import('node:util');
const {declareOrdinaryInitialControlPhaseEnvelope, inspectOrdinaryInitialControlPhaseEnvelope}
  = require('./initial-control-phase-envelope.cjs') as typeof import('./initial-control-phase-envelope.cjs');
const freeze = Object.freeze, descriptor = Object.getOwnPropertyDescriptor, hasOwn = Object.hasOwn;
const apply = Reflect.apply, array = Array.isArray as (value: unknown) => value is unknown[],
  integer = Number.isSafeInteger as (value: unknown) => value is number;
const preloading = descriptor(NodeModule.prototype, 'isPreloading')?.get;
const parse = JSON.parse, NativeMap = Map, NativeSet = Set, NativeError = Error;
const mapGet = Map.prototype.get, mapSet = Map.prototype.set, mapHas = Map.prototype.has;
const setHas = Set.prototype.has, setAdd = Set.prototype.add;
type SdkImageReads = {
  read(registration: SdkImageRegistration): VerifiedSdkImages;
  preparation(): unknown;
};
const sdkImages = new WeakMap<ImageCustody, SdkImageReads>();
const sdkImageGet = WeakMap.prototype.get, sdkImageSet = WeakMap.prototype.set;
const invalidSdkRegistration = 'InvalidInstalledModelSdkInstallation';
const unavailableLocalTransport = 'InitialControlLocalTransportImageUnavailable';
const hostComponentPath = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
const fail: (code: string) => never = code => { const cause = new NativeError(code) as NodeJS.ErrnoException; cause.code = code; throw cause; };
const own = (value: unknown, name: PropertyKey): unknown => {
  if (value === null || typeof value !== 'object') fail('InvalidInitialControlPackageImage');
  const property = descriptor(value, name);
  if (property === undefined || !hasOwn(property, 'value')) fail('InvalidInitialControlPackageImage');
  return property.value;
};
const optionalField = (value: unknown, name: PropertyKey): unknown => {
  const property = descriptor(value, name);
  if (property === undefined) return undefined;
  if (!hasOwn(property, 'value')) fail('InvalidInitialControlPackageImage');
  return property.value;
};
const concrete = (value: unknown): value is string => typeof value === 'string' &&
  !isAbsolute(value) && initialControlImagePolicy().concrete_startup_image_path(value);

// The installed public prefix establishes the ordinary runtime and finite
// phase before capturing the original package images.
function captureOrdinaryInitialControlPackageCustody(inventory: unknown, localRoot: string, consumerEntry?: unknown,
  initialSdkRegistrations?: Iterable<SdkImageRegistration>) {
  if (typeof preloading !== 'function' || apply(preloading, module, []) !== false) {
    fail('InitialControlPackageCustodyUnavailable');
  }
  const root = realpathSync(localRoot), images = own(inventory, 'images');
  // The inventory array checks below also establish the package array used by the inner functions.
  const packages = own(inventory, 'packages') as readonly unknown[], dependencies = own(inventory, 'dependencies');
  const hostModule = 'shared-local-host.mjs', hostValidator = 'connectSharedLocal';
  const localPublicModule = own(inventory, 'localPublicModule');
  const publicNode = own(inventory, 'publicNode'), publicNodeCoverage = own(inventory, 'publicNodeCoverage');
  if (!array(images) || !array(packages) || !array(dependencies) ||
      own(inventory, 'hostModule') !== hostModule ||
      localPublicModule !== 'index.mjs' ||
      own(inventory, 'hostValidator') !== hostValidator) fail('InvalidInitialControlPackageImage');
  const groups: ImageGroup[] = [], actualPackages: string[] = [], groupDependencies = new NativeMap<string, ImageDependency[]>(),
    mainSources = new NativeMap<string, ImageSource>(), capturedGroups = new NativeMap<string, ImageGroup>(),
    manifests = new NativeMap<string, unknown>(), capturedOriginalPackages = new NativeMap<string, unknown>();
  function captureGroup(directory: string, facts: unknown, expectedName: string, expectedVersion: unknown,
    expectedReleaseVersion: unknown, expectedRepresentation?: ImageSource['representation'], external = false) {
    if (apply(mapHas, groupDependencies, [directory])) fail('InitialControlPackageImageChanged');
    if (!array(facts) || facts.length === 0) fail('InvalidInitialControlPackageImage');
    const selected: ImageGroup['images'][number][] = [], names = new NativeSet<string>();
    let manifest: unknown, representation: ImageSource['representation'];
    for (let index = 0; index < facts.length; index++) {
      const fact = facts[index], path = own(fact, 'path');
      if (!concrete(path) || apply(setHas, names, [path])) fail('InvalidInitialControlPackageImage');
      apply(setAdd, names, [path]);
      const release = optionalField(fact, 'npmRelease');
      if (release !== undefined && (path !== 'package.json' ||
          expectedReleaseVersion === undefined || own(release, 'version') !== expectedReleaseVersion)) {
        fail('InvalidInitialControlPackageImage');
      }
      const filename = join(directory, path);
      if (external && (path.split('/').includes('node_modules') || realpathSync(filename) !== filename)) {
        fail('InitialControlPackageImageChanged');
      }
      const captured = captureInitialControlImageSource(filename, fact);
      selected[selected.length] = freeze({path, captured});
      if (directory === root) apply(mapSet, mainSources, [path, captured]);
      if (path === 'package.json') {
        manifest = parse(captured.source);
        representation = captured.representation ?? 'source';
      }
    }
    const version = representation === 'release' ? expectedReleaseVersion : expectedVersion;
    if (manifest === undefined || own(manifest, 'name') !== expectedName ||
        version !== undefined && own(manifest, 'version') !== version ||
        expectedReleaseVersion !== undefined && expectedRepresentation !== undefined &&
          representation !== expectedRepresentation) {
      fail('InitialControlPackageImageChanged');
    }
    const dependencies: ImageDependency[] = [];
    apply(mapSet, groupDependencies, [directory, dependencies]);
    const group = freeze({root: directory, name: expectedName, images: freeze(selected),
      version: optionalField(manifest, 'version'), dependencies});
    groups[groups.length] = group;
    apply(mapSet, capturedGroups, [directory, group]);
    apply(mapSet, manifests, [directory, manifest]);
    return {manifest, representation};
  }
  const local = captureGroup(root, images, '@actql/local-node', optionalField(inventory, 'localVersion'),
    optionalField(inventory, 'localReleaseVersion'));
  function resolvePackage(name: string, from: string): string {
    const originalRequire = createRequire(join(from, 'package.json'));
    let entry;
    try { entry = originalRequire.resolve(name); }
    catch (cause) {
      if ((cause as NodeJS.ErrnoException).code !== 'MODULE_NOT_FOUND' &&
          (cause as NodeJS.ErrnoException).code !== 'ERR_PACKAGE_PATH_NOT_EXPORTED') throw cause;
      // Type-only selected dependencies can have no executable entry. Resolve
      // only through Node's same actual package search, never a supplied root.
      const paths = originalRequire.resolve.paths(name);
      if (!array(paths)) throw cause;
      for (let index = 0; index < paths.length; index++) {
        const candidate = join(paths[index], name);
        if (existsSync(join(candidate, 'package.json'))) return realpathSync(candidate);
      }
      throw cause;
    }
    let directory = dirname(realpathSync(entry));
    for (;;) {
      if (existsSync(join(directory, 'package.json'))) return directory;
      const parent = dirname(directory);
      if (parent === directory) fail('InitialControlPackageImageChanged');
      directory = parent;
    }
  }
  function bindEdge(importer: string, name: string, root: string, append: boolean) {
    const edges = apply(mapGet, groupDependencies, [importer]) as ImageDependency[];
    const previous = edges.find(edge => edge.name === name);
    if (previous === undefined && append) edges[edges.length] = freeze({name, root});
    else if (previous?.root !== root) fail('InitialControlPackageImageChanged');
  }
  function sharesCapturedImages(held: ImageGroup, facts: readonly unknown[]) {
    if (held.images.length !== facts.length) return false;
    const directories = new NativeMap<string, ImageSource>();
    for (const image of held.images) apply(mapSet, directories, [image.path, image.captured]);
    return facts.every(fact => {
      const captured = apply(mapGet, directories, [own(fact, 'path')]) as ImageSource | undefined;
      return captured !== undefined && captured.bytes === own(fact, 'bytes') && captured.sha256 === own(fact, 'sha256');
    });
  }
  function sameOrdinaryPackageImage(original: unknown, selected: unknown, images: readonly unknown[],
    edges: readonly unknown[]) {
    if (original === undefined || own(original, 'name') !== own(selected, 'name') ||
        own(original, 'version') !== own(selected, 'version') ||
        optionalField(original, 'releaseVersion') !== optionalField(selected, 'releaseVersion')) return false;
    const firstImages = own(original, 'images'), firstEdges = own(original, 'dependencies');
    if (!array(firstImages) || firstImages.length !== images.length ||
        !array(firstEdges) || firstEdges.length !== edges.length) return false;
    for (let index = 0; index < images.length; index++) {
      const first = firstImages[index], fact = images[index];
      if (own(first, 'path') !== own(fact, 'path') || own(first, 'bytes') !== own(fact, 'bytes') ||
          own(first, 'sha256') !== own(fact, 'sha256')) return false;
      const firstRelease = optionalField(first, 'npmRelease'), release = optionalField(fact, 'npmRelease');
      if (firstRelease === undefined && release === undefined) continue;
      if (firstRelease === undefined || release === undefined ||
          own(firstRelease, 'version') !== own(release, 'version') ||
          own(firstRelease, 'bytes') !== own(release, 'bytes') ||
          own(firstRelease, 'sha256') !== own(release, 'sha256')) return false;
    }
    return edges.every((edge, index) => own(edge, 'name') === own(firstEdges[index], 'name') &&
      optionalField(edge, 'local') === optionalField(firstEdges[index], 'local'));
  }
  function captureDependency(binding: unknown, from: string, importer: string | undefined,
    graph = packages, actual = actualPackages, external = false, append = true): string {
    const name = own(binding, 'name'), index = own(binding, 'package');
    if (typeof name !== 'string' || !integer(index) || index < 0 || index >= graph.length) {
      fail('InvalidInitialControlPackageImage');
    }
    const selected = graph[index];
    if (own(selected, 'name') !== name) fail('InvalidInitialControlPackageImage');
    const directory = resolvePackage(name, from);
    if (importer !== undefined) bindEdge(importer, name, directory, append);
    const previous = actual[index];
    if (previous !== undefined) {
      if (previous !== directory) fail('InitialControlPackageImageChanged');
      return directory;
    }
    actual[index] = directory;
    const facts = own(selected, 'images'), next = own(selected, 'dependencies');
    if (!array(next) || !array(facts)) fail('InvalidInitialControlPackageImage');
    const held = apply(mapGet, capturedGroups, [directory]) as ImageGroup | undefined;
    if (held === undefined) {
      captureGroup(directory, facts, name, own(selected, 'version'),
        optionalField(selected, 'releaseVersion'), local.representation, external);
      if (!external) apply(mapSet, capturedOriginalPackages, [directory, selected]);
    } else {
      // npm can resolve several published graph entries to one installed
      // directory. Reuse the physical capture only for matching originals.
      // The walk below still checks each edge against its captured root.
      const samePackage = external
        ? held.name === name && held.version === own(selected, 'version') && sharesCapturedImages(held, facts)
        : sameOrdinaryPackageImage(apply(mapGet, capturedOriginalPackages, [directory]),
          selected, facts, next);
      if (!samePackage || held.dependencies.length !== next.length) fail('InitialControlPackageImageChanged');
    }
    for (let item = 0; item < next.length; item++) {
      const child = next[item];
      if (!external && name === sdkPackage && own(child, 'name') === '@actql/local-node') {
        if (own(child, 'local') !== true || resolvePackage('@actql/local-node', directory) !== root) {
          fail('InitialControlPackageImageChanged');
        }
        bindEdge(directory, '@actql/local-node', root, held === undefined);
      } else captureDependency(child, directory, directory, graph, actual, external, held === undefined);
    }
    return directory;
  }
  let localUndici: string | undefined;
  for (let index = 0; index < dependencies.length; index++) {
    const binding = dependencies[index], directory = captureDependency(binding, root, root);
    if (own(binding, 'name') === 'undici') {
      if (localUndici !== undefined) fail(unavailableLocalTransport);
      localUndici = directory;
    }
  }
  const localTransport = groups.find(value => value.root === localUndici);
  if (localTransport === undefined ||
      own(own(local.manifest, 'dependencies'), 'undici') !== localTransport.version) {
    fail(unavailableLocalTransport);
  }
  const optional = own(inventory, 'optionalSdk'), optionalCoverage = own(inventory, 'optionalSdkCoverage');
  const sdkAdapterRoots = new NativeMap<string, string>();
  const sdkRegistrations = initialSdkRegistrations === undefined ? undefined : [...initialSdkRegistrations];
  // Ordinary registered adapters share the physical preparation owned by the
  // bundled SDK package. Selecting an external adapter still needs that image.
  const requiresBundled = (sdkRegistrations?.length ?? 0) > 0;
  const selectedConsumer = () => {
    if (typeof consumerEntry !== 'string' || !isAbsolute(consumerEntry)) fail('InvalidInitialControlPackageImage');
    return dirname(consumerEntry);
  };
  let bundled = false;
  if (optionalCoverage === 'prepared') {
    if (requiresBundled) {
      const directory = captureDependency({name: sdkPackage, package: optional}, selectedConsumer(), undefined);
      const group = apply(mapGet, capturedGroups, [directory]) as ImageGroup;
      if (group.dependencies.find(edge => edge.name === 'undici')?.root !== localUndici) {
        fail(invalidSdkRegistration);
      }
      bundled = true;
      apply(mapSet, sdkAdapterRoots, [sdkPackage, directory]);
    }
  } else if (optional !== null || optionalCoverage !== 'absent' && optionalCoverage !== 'unprepared') {
    fail('InvalidInitialControlPackageImage');
  }
  const unselectedPackages = new NativeSet<number>();
  function markUnselected(binding: unknown) {
    const name = own(binding, 'name');
    const index = own(binding, 'package');
    if (!integer(index) || index < 0 || index >= packages.length ||
        own(packages[index], 'name') !== name) fail('InvalidInitialControlPackageImage');
    if (apply(setHas, unselectedPackages, [index])) return;
    apply(setAdd, unselectedPackages, [index]);
    const children = own(packages[index], 'dependencies');
    if (!array(children)) fail('InvalidInitialControlPackageImage');
    for (let item = 0; item < children.length; item++) {
      const child = children[item];
      if (name === sdkPackage && own(child, 'name') === '@actql/local-node') {
        if (own(child, 'local') !== true) fail('InvalidInitialControlPackageImage');
      } else markUnselected(child);
    }
  }
  if (!bundled && optionalCoverage === 'prepared') markUnselected({name: sdkPackage, package: optional});
  if (publicNodeCoverage === 'prepared') {
    if (own(publicNode, 'name') !== '@actql/node') fail('InvalidInitialControlPackageImage');
    const next = own(publicNode, 'dependencies');
    if (!array(next)) fail('InvalidInitialControlPackageImage');
    // Validate the unloaded Node facade's graph without acquiring its Sources.
    let localBound = false;
    function markPublicDependency(binding: unknown) {
      if (own(binding, 'name') === '@actql/local-node') {
        if (own(binding, 'local') !== true) fail('InvalidInitialControlPackageImage');
        localBound = true;
      } else markUnselected(binding);
    }
    for (let index = 0; index < next.length; index++) {
      markPublicDependency(next[index]);
    }
    if (!localBound) fail('InvalidInitialControlPackageImage');
  } else if (publicNode !== null || publicNodeCoverage !== 'absent' && publicNodeCoverage !== 'unprepared') {
    fail('InvalidInitialControlPackageImage');
  }
  for (let index = 0; index < packages.length; index++) {
    if (actualPackages[index] === undefined && !apply(setHas, unselectedPackages, [index])) {
      fail('InvalidInitialControlPackageImage');
    }
  }
  if (!apply(mapHas, mainSources, [hostModule]) || !apply(mapHas, mainSources, [localPublicModule])) {
    fail('InvalidInitialControlPackageImage');
  }
  const externalGraphs = new NativeMap<string, readonly ExternalPackage[]>();
  for (const registration of sdkRegistrations ?? []) {
    const {packageImages, adapter} = registration;
    if (packageImages === undefined) continue;
    const first = packageImages[0];
    if (first === undefined || first.name !== adapter.packageName || first.version !== adapter.version || first.name === sdkPackage) {
      fail(invalidSdkRegistration);
    }
    const previous = apply(mapGet, externalGraphs, [first.name]);
    if (previous !== undefined) {
      if (previous !== packageImages) fail(invalidSdkRegistration);
      continue;
    }
    const actual: string[] = [];
    const directory = captureDependency({name: first.name, package: 0}, selectedConsumer(), undefined, packageImages, actual, true);
    if (packageImages.some((_, index) => actual[index] === undefined)) fail(invalidSdkRegistration);
    validateExternalLock(registration, packageImages, actual);
    apply(mapSet, externalGraphs, [first.name, packageImages]);
    apply(mapSet, sdkAdapterRoots, [first.name, directory]);
  }
  function validateExternalLock(registration: SdkImageRegistration, graph: readonly ExternalPackage[], actual: readonly string[]) {
    const {lock} = registration;
    const adapterGroup = apply(mapGet, capturedGroups, [actual[0]]) as ImageGroup;
    const original = adapterGroup.images.find(image => image.path === 'npm-shrinkwrap.json');
    if (lock.packageName !== graph[0].name || lock.version !== graph[0].version ||
        original === undefined || lock.path !== original.path || lock.cid !== 'sha256:' + original.captured.sha256) fail(invalidSdkRegistration);
    const body: unknown = parse(original.captured.source), records = own(body, 'packages');
    const declared = own(records, '');
    if (own(body, 'lockfileVersion') !== 3 || own(declared, 'name') !== graph[0].name ||
        own(declared, 'version') !== graph[0].version) fail(invalidSdkRegistration);
    const checked = new NativeMap<string, number>();
    function verify(index: number, slot: string) {
      const previous = apply(mapGet, checked, [slot]);
      if (previous !== undefined) {
        if (previous !== index) fail(invalidSdkRegistration);
        return;
      }
      if (checked.size >= graph.length) fail(invalidSdkRegistration);
      apply(mapSet, checked, [slot, index]);
      const selected = graph[index];
      const manifest = apply(mapGet, manifests, [actual[index]]);
      const required = {...optionalField(manifest, 'dependencies') as object,
        ...optionalField(manifest, 'peerDependencies') as object};
      const optional = (optionalField(manifest, 'optionalDependencies') ?? {}) as object;
      const optionalPeer = optionalField(manifest, 'peerDependenciesMeta') as Record<string, {optional?: boolean}> | undefined;
      const record = own(records, slot), name = optionalField(record, 'name');
      if (name !== undefined && name !== selected.name || own(record, 'version') !== selected.version ||
          Object.keys(required).some(name => !hasOwn(optional, name) && optionalPeer?.[name]?.optional !== true &&
            !selected.dependencies.some(edge => edge.name === name))) fail(invalidSdkRegistration);
      const names = new NativeSet<string>();
      for (const edge of selected.dependencies) {
        if ((!hasOwn(required, edge.name) && !hasOwn(optional, edge.name)) || apply(setHas, names, [edge.name])) fail(invalidSdkRegistration);
        apply(setAdd, names, [edge.name]);
        let parent = slot;
        for (;;) {
          const target = parent ? parent + '/node_modules/' + edge.name : 'node_modules/' + edge.name;
          if (hasOwn(records as object, target)) {
            verify(edge.package, target);
            break;
          }
          if (parent === '') fail(invalidSdkRegistration);
          const cut = parent.lastIndexOf('/node_modules/');
          parent = cut < 0 ? '' : parent.slice(0, cut);
        }
      }
    }
    verify(0, '');
  }
  function selectSdkImages(registration: SdkImageRegistration, refusal?: string) {
    const {adapter, sdk, lock} = registration;
    const adapterRoot = apply(mapGet, sdkAdapterRoots, [adapter.packageName]) as string | undefined;
    if (adapterRoot === undefined || apply(mapGet, externalGraphs, [adapter.packageName]) !== registration.packageImages ||
        lock.packageName !== adapter.packageName ||
        lock.version !== adapter.version || lock.path !== 'npm-shrinkwrap.json') {
      fail(refusal ?? 'InitialControlSdkImageUnavailable');
    }
    const adapterGroup = groups.find(value => value.root === adapterRoot)!;
    const sdkEdge = adapterGroup.dependencies.find(edge => edge.name === sdk.packageName);
    if (sdkEdge === undefined) fail(refusal ?? 'InitialControlSdkImageUnavailable');
    const sdkGroup = groups.find(value => value.root === sdkEdge.root)!;
    function select(group: ImageGroup, fact: ImageFact) {
      if (!concrete(fact.path) || typeof fact.cid !== 'string' || !/^sha256:[a-f0-9]{64}$/u.test(fact.cid) ||
          fact.version !== group.version) fail(refusal ?? 'InitialControlPackageImageChanged');
      const image = group.images.find(value => value.path === fact.path);
      if (image === undefined || 'sha256:' + image.captured.sha256 !== fact.cid) {
        fail(refusal ?? 'InitialControlPackageImageChanged');
      }
      return {filename: join(group.root, image.path), sha256: image.captured.sha256};
    }
    select(adapterGroup, lock);
    return {adapter: select(adapterGroup, adapter), sdk: select(sdkGroup, sdk)};
  }
  let requiredModules: string[] | undefined;
  if (sdkRegistrations !== undefined) {
    requiredModules = [];
    for (const registration of sdkRegistrations) {
      const {adapter, sdk} = selectSdkImages(registration, invalidSdkRegistration);
      requiredModules.push(sdk.filename, adapter.filename);
    }
  }
  manifests.clear();
  const loader = installOrdinaryInitialControlImageLoader(groups, requiredModules);
  const originalRequire = createRequire(join(root, 'package.json'));
  let namespace: unknown, registeredSdkPreparation: unknown, initialized = false, selectedSdk = false;
  let hostComponent: VerifiedHostComponent | undefined;

  function requireStartupPhase() {
    if (apply(preloading!, module, []) !== false) fail('InitialControlPackageCustodyUnavailable');
  }

  function loadCapturedLocalModule(path: string, unavailable: string) {
    const source = apply(mapGet, mainSources, [path]) as ImageSource | undefined;
    if (source === undefined) fail(unavailable);
    return loader.loadSelectedModule(join(root, path), source.sha256);
  }

  function initializeHostNamespace() {
    requireStartupPhase();
    loader.assertCurrent();
    if (initialized) return namespace;
    if (selectedSdk || requiredModules !== undefined && bundled) {
      // Compile the fixed optional package entrance with the same selected
      // modules. Its CommonJS dependencies must land before the cache seal.
      const directory = apply(mapGet, sdkAdapterRoots, ['@actql/provider-ai-sdk']) as string;
      const group = groups.find(value => value.root === directory)!;
      const entry = group.images.find(value => value.path === 'index.mjs');
      if (entry === undefined) fail('InitialControlSdkImageUnavailable');
      const physical = group.images.find(value => value.path === '_internal/shared-registered-call.mjs');
      if (physical !== undefined) {
        const sdkPort = loader.loadSelectedModule(join(directory, physical.path), physical.captured.sha256) as object;
        registeredSdkPreparation = descriptor(sdkPort, 'prepareSharedRegisteredSdkCall')?.value;
      }
      loader.loadSelectedModule(join(directory, entry.path), entry.captured.sha256);
    }
    if (localTransport !== undefined) {
      // The pinned Undici HTTP/1 transport loads these two parser variants
      // lazily. Give both their original verified Source before closing the
      // CommonJS cache, without establishing a socket or invoking an SDK.
      for (const path of ['lib/llhttp/llhttp-wasm.js', 'lib/llhttp/llhttp_simd-wasm.js']) {
        const parser = localTransport.images.find(value => value.path === path);
        if (parser === undefined) fail(unavailableLocalTransport);
        loader.loadSelectedModule(join(localTransport.root, path), parser.captured.sha256, 'wasm-parser');
      }
      // The later direct HTTP adapter and any explicitly selected SDK reuse
      // the same CommonJS cache entry, including both selected parser buffers.
      const entry = join(localTransport.root, 'index.js');
      if (realpathSync(originalRequire.resolve('undici')) !== entry) fail(unavailableLocalTransport);
      originalRequire('undici');
      loadCapturedLocalModule('adapters/host-node/original-model-http-transport.mjs', unavailableLocalTransport);
    }
    // Actual Source delivery precedes this compilation. Do not capture a
    // mutable pathname later or initialize a replacement caller namespace.
    const loaded = originalRequire(join(root, hostModule));
    if (typeof descriptor(loaded, hostValidator)?.value !== 'function') {
      fail('InitialControlPackageImageChanged');
    }
    // The public facade is already being linked by Node. Its installed prefix
    // owns that namespace while this loader delivers the Host and dependencies.
    if (requiredModules !== undefined) {
      const source = apply(mapGet, mainSources, [hostComponentPath]) as ImageSource | undefined;
      if (source !== undefined) {
        // Bind the digest to the module actually delivered by this loader before
        // its cache seal. The Host can then open without registering another hook.
        const module = loader.loadSelectedModule(join(root, hostComponentPath), source.sha256);
        if (typeof descriptor(module as object, 'instantiate')?.value !== 'function') {
          fail('InitialControlPackageImageChanged');
        }
        hostComponent = freeze({module, componentCid: 'sha256:' + source.sha256, assertCurrent});
      }
    }
    loader.captureLoadedModules();
    namespace = loaded;
    initialized = true;
    return namespace;
  }
  function assertCurrent() {
    loader.assertCurrent();
    if (!initialized) fail('InitialControlPackageCustodyUnavailable');
  }
  function readHostComponent() {
    assertCurrent();
    if (hostComponent === undefined) fail('InitialControlPackageImageChanged');
    return hostComponent;
  }
  function readAsset(path: unknown) {
    assertCurrent();
    if (typeof path !== 'string') fail('InitialControlPackageCustodyUnavailable');
    return (apply(mapGet, mainSources, [path]) as ImageSource | undefined)?.source;
  }
  function readSdkImages(registration: SdkImageRegistration): VerifiedSdkImages {
    loader.assertCurrent();
    const {adapter, sdk} = selectSdkImages(registration);
    const namespaces = freeze({sdk: loader.loadSelectedModule(sdk.filename, sdk.sha256),
      adapter: loader.loadSelectedModule(adapter.filename, adapter.sha256)});
    if (!initialized && registration.adapter.packageName === sdkPackage) selectedSdk = true;
    loader.assertCurrent();
    return namespaces;
  }
  // Held Sources, module/namespace records, loader hooks and caches remain the
  // original process/module lifetime, including escaped Strings. This table
  // issues no scope and has no synthetic close/GC/capacity acknowledgement.
  const custody = freeze({initializeHostNamespace, assertCurrent, readAsset, readHostComponent});
  apply(sdkImageSet, sdkImages, [custody, freeze({
    read: readSdkImages,
    preparation() {
      assertCurrent();
      if (typeof registeredSdkPreparation !== 'function') fail('InitialControlSdkImageUnavailable');
      return registeredSdkPreparation;
    },
  })]);
  return custody;
}

function readVerifiedSdkImages(custody: unknown, registration: SdkImageRegistration) {
  const original = apply(sdkImageGet, sdkImages, [custody]) as SdkImageReads | undefined;
  if (original === undefined) fail('InitialControlSdkImageUnavailable');
  return original.read(registration);
}

function readVerifiedSdkPreparation(custody: unknown) {
  const original = apply(sdkImageGet, sdkImages, [custody]) as SdkImageReads | undefined;
  if (original === undefined) fail('InitialControlSdkImageUnavailable');
  return original.preparation();
}

const sdkPackage = '@actql/provider-ai-sdk';
const ordinarySdkPreparations = new WeakMap<object, SelectedSdkInstallation>();
let ordinarySdkImages: ImageCustody | undefined, ordinaryNativeOriginal: NativeOriginal | undefined,
  sdkImageFailure: Readonly<{cause: unknown; blocksOrdinary: boolean}> | undefined, sdkImageStarting = false;

const requireFrozenSdkData: (value: unknown, keys: readonly PropertyKey[], optional?: readonly PropertyKey[]) =>
    asserts value is Readonly<Record<PropertyKey, unknown>> = (value, keys, optional = []) => {
  if (value === null || typeof value !== 'object' || nodeTypes.isProxy(value) ||
      Object.getPrototypeOf(value) !== Object.prototype || !Object.isFrozen(value) ||
      Reflect.ownKeys(value).some(key => !keys.includes(key) && !optional.includes(key)) ||
      [...keys, ...optional.filter(key => Object.hasOwn(value, key))].some(key => {
        const field = Object.getOwnPropertyDescriptor(value, key);
        return !field?.enumerable || !Object.hasOwn(field, 'value');
      })) fail(invalidSdkRegistration);
};
function frozenList(value: unknown, maximum: number): readonly unknown[] {
  if (!array(value) || nodeTypes.isProxy(value) || !Object.isFrozen(value) ||
      Object.getPrototypeOf(value) !== Array.prototype || value.length > maximum ||
      Reflect.ownKeys(value).length !== value.length + 1) fail(invalidSdkRegistration);
  for (let index = 0; index < value.length; index++) {
    const member = descriptor(value, index);
    if (!member?.enumerable || !hasOwn(member, 'value')) fail(invalidSdkRegistration);
  }
  return value;
}

type SdkRouteSelection = Readonly<{defaultSelector: string; routes: readonly SdkRoute[]}>;
const registeredSdkRouteSelections = new WeakMap<object, SdkRouteSelection>();

// The selection is DATA from the exact frozen registration. Settings and the
// installed adapter/SDK images have separate checks in the consuming Host.
function readRegisteredSdkRouteSelection(registration: object,
  maximumRoutes = initialControlImagePolicy().startup_registered_sdk_route_budget(1, 0)): SdkRouteSelection {
  const previous = apply(sdkImageGet, registeredSdkRouteSelections, [registration]) as SdkRouteSelection | undefined;
  if (previous !== undefined) {
    if (previous.routes.length > maximumRoutes) fail(invalidSdkRegistration);
    return previous;
  }
  if (registration === null || typeof registration !== 'object' || nodeTypes.isProxy(registration) ||
      Object.getPrototypeOf(registration) !== Object.prototype || !Object.isFrozen(registration)) {
    fail(invalidSdkRegistration);
  }
  const routesField = descriptor(registration, 'routes');
  const defaultField = descriptor(registration, 'defaultSelector');
  if (!routesField?.enumerable || !hasOwn(routesField, 'value') ||
      !defaultField?.enumerable || !hasOwn(defaultField, 'value') || typeof defaultField.value !== 'string') {
    fail(invalidSdkRegistration);
  }
  const routes = frozenList(routesField.value, maximumRoutes);
  type RouteFacts = Parameters<ReturnType<typeof initialControlImagePolicy>['validate_startup_registered_sdk_routes']>[1][number];
  const facts: RouteFacts[] = [];
  for (let index = 0; index < routes.length; index++) {
    const route = routes[index];
    requireFrozenSdkData(route, ['selector', 'modelId', 'apiMode', 'endpoint', 'structuredCapability', 'providerOptions'], ['credential']);
    if (hasOwn(route, 'credential')) requireFrozenSdkData(route.credential, ['reference', 'header']);
    const capability = route.structuredCapability;
    requireFrozenSdkData(capability, ['operation', 'adapter', 'model']);
    const {selector} = route;
    const {operation, adapter, model} = capability;
    if (typeof selector !== 'string' || typeof operation !== 'string' ||
        typeof adapter !== 'string' || typeof model !== 'string') fail(invalidSdkRegistration);
    facts[index] = {selector, operation, adapter, model};
  }
  const defaultSelector = defaultField.value as string;
  if (!initialControlImagePolicy().validate_startup_registered_sdk_routes(defaultSelector, facts)) {
    fail(invalidSdkRegistration);
  }
  const selected = freeze({defaultSelector, routes: routes as readonly SdkRoute[]});
  apply(sdkImageSet, registeredSdkRouteSelections, [registration, selected]);
  return selected;
}

function prepareOrdinaryModelSdkInstallation(source: unknown) {
  if (source === undefined) return undefined;
  if (!Array.isArray(source) || nodeTypes.isProxy(source) || !Object.isFrozen(source)) {
    fail(invalidSdkRegistration);
  }
  const {startup_registered_sdk_route_budget: routeBudget} = initialControlImagePolicy();
  if (!routeBudget(source.length, 0)) fail(invalidSdkRegistration);
  const closures = new Map<unknown, unknown>();
  const externalPackages: ExternalPackage[] = [];
  const previous = ordinarySdkPreparations.get(source);
  if (previous !== undefined) {
    previous.sdkImageCustody.assertCurrent();
    return;
  }
  // The same recipe funds caller DATA and combined installed Sources.
  const envelope = declareOrdinaryInitialControlPhaseEnvelope(getHeapStatistics().heap_size_limit);
  const {limits} = envelope;
  let remainingImages = limits.imageFiles, remainingEdges = limits.dependencyEdges;
  const registrations = new Map<string, SdkRegistration>();
  let usedRoutes = 0;
  for (let index = 0; index < source.length; index++) {
    const field = Object.getOwnPropertyDescriptor(source, index);
    if (field === undefined || !Object.hasOwn(field, 'value')) fail(invalidSdkRegistration);
    const original: unknown = field.value;
    requireFrozenSdkData(original, ['providerId', 'adapter', 'sdk', 'lock', 'defaultSelector', 'routes'], ['packageImages']);
    requireFrozenSdkData(original.adapter, ['path', 'cid', 'packageName', 'version']);
    requireFrozenSdkData(original.sdk, ['path', 'cid', 'packageName', 'version', 'exportName']);
    requireFrozenSdkData(original.lock, ['path', 'cid', 'packageName', 'version']);
    const id = original.providerId;
    if (typeof id !== 'string' || id.length === 0 || id.length > 256 || registrations.has(id)) {
      fail(invalidSdkRegistration);
    }
    const selected = readRegisteredSdkRouteSelection(original, routeBudget(source.length, usedRoutes));
    usedRoutes += selected.routes.length;
    if (Object.hasOwn(original, 'packageImages')) {
      const adapterName = original.adapter.packageName, graph = original.packageImages;
      const admitted = closures.get(adapterName);
      if (admitted === undefined) {
        const selected = frozenList(graph, limits.packages - externalPackages.length);
        if (selected.length === 0 || adapterName === sdkPackage) fail(invalidSdkRegistration);
        for (const item of selected) {
          requireFrozenSdkData(item, ['name', 'version', 'images', 'dependencies']);
          if (typeof item.name !== 'string' || !/^(?:@[a-z0-9][a-z0-9._-]*\/)?[a-z0-9][a-z0-9._-]*$/u.test(item.name) ||
              item.name.length > 214 || typeof item.version !== 'string' || item.version.length === 0 ||
              item.version.length > 256) fail(invalidSdkRegistration);
          const paths = new Set();
          for (const image of frozenList(item.images, remainingImages)) {
            requireFrozenSdkData(image, ['path', 'bytes', 'sha256']);
            if (!concrete(image.path) || image.path.length > limits.pathCodeUnits || paths.has(image.path) ||
                !integer(image.bytes) || image.bytes < 0 || typeof image.sha256 !== 'string' ||
                !/^[a-f0-9]{64}$/u.test(image.sha256)) fail(invalidSdkRegistration);
            paths.add(image.path);
            remainingImages--;
          }
          const names = new Set();
          for (const edge of frozenList(item.dependencies, remainingEdges)) {
            requireFrozenSdkData(edge, ['name', 'package']);
            if (typeof edge.name !== 'string' || names.has(edge.name) || !integer(edge.package) ||
                edge.package < 0 || edge.package >= selected.length) fail(invalidSdkRegistration);
            names.add(edge.name);
            remainingEdges--;
          }
          externalPackages.push(item as ExternalPackage);
        }
        closures.set(adapterName, graph);
      } else if (admitted !== graph) fail(invalidSdkRegistration);
    } else if (original.adapter.packageName !== sdkPackage) fail(invalidSdkRegistration);
    registrations.set(id, original as unknown as SdkRegistration);
  }
  if (sdkImageFailure !== undefined) throw sdkImageFailure.cause;
  if (sdkImageStarting) fail('InitialControlSdkImageStarting');
  const initialize = ordinarySdkImages === undefined;
  let nativeOriginal: NativeOriginal | undefined, capturing = false;
  try {
    if (initialize) {
      sdkImageStarting = true;
      // Adopt the existing installed-image envelope before borrowing any bytes
      // or compiling the selected module. The original package owns this
      // cache for the process lifetime, including after Host close.
      const {imageInventory} = require('./initial-control-package-original.cjs') as
        {imageInventory?: Readonly<{optionalSdkCoverage?: unknown}>};
      if (imageInventory === undefined || [...registrations.values()].some(original =>
          original.adapter.packageName === sdkPackage) && imageInventory.optionalSdkCoverage !== 'prepared') {
        fail('InitialControlSdkImageUnavailable');
      }
      const runtime = Object.freeze({node: process.versions.node, v8: process.versions.v8,
        openssl: process.versions.openssl, platform: process.platform, arch: process.arch,
        eager: false, libraries: Object.freeze({...process.versions})});
      inspectOrdinaryInitialControlPhaseEnvelope(imageInventory, envelope, runtime, externalPackages);
      const root = join(__dirname, '../..');
      const {loadOrdinaryLocalFilesNative, ordinaryLocalFilesImageByteLimit} =
        require('./host-journal-native-image.cjs') as typeof import('./host-journal-native-image.cjs');
      nativeOriginal = freeze({root, images: own(imageInventory, 'nativeImages'),
        load: loadOrdinaryLocalFilesNative,
        limits: freeze({maxImageBytes: ordinaryLocalFilesImageByteLimit, temporaryDirectory: tmpdir()})});
      capturing = true;
      ordinarySdkImages = captureOrdinaryInitialControlPackageCustody(imageInventory, root, process.argv[1],
        registrations.values());
    }
    for (const original of registrations.values()) {
      readVerifiedSdkImages(ordinarySdkImages, original);
    }
    // This closes first selections. Subsequent Hosts may borrow these same
    // namespaces, and a newly requested module fails before registration.
    if (initialize) ordinarySdkImages!.initializeHostNamespace();
    ordinarySdkImages!.assertCurrent();
    if (initialize) ordinaryNativeOriginal = nativeOriginal;
    ordinarySdkPreparations.set(source, freeze({verifiedSdkInstallations: registrations, sdkImageCustody: ordinarySdkImages!}));
  } catch (cause) {
    // Descriptor preflight runs before any hooks or namespace acquisition.
    // An installed-image failure after entering capture remains fail-closed
    // on the default filesystem route, including partial loader activation.
    if (initialize && (ordinarySdkImages !== undefined || (cause as NodeJS.ErrnoException | undefined)?.code !== invalidSdkRegistration)) {
      sdkImageFailure = freeze({cause, blocksOrdinary: capturing});
    }
    throw cause;
  } finally {
    if (initialize) sdkImageStarting = false;
  }
}

function ordinaryModelSdkInstallation(source: unknown) {
  if (sdkImageFailure?.blocksOrdinary) throw sdkImageFailure.cause;
  if (source === undefined) return undefined;
  const selected = ordinarySdkPreparations.get(source as object);
  if (selected === undefined) fail('InitialControlSdkImageUnavailable');
  selected.sdkImageCustody.assertCurrent();
  return selected;
}

function ordinaryInstalledHostComponent() {
  if (sdkImageFailure?.blocksOrdinary) throw sdkImageFailure.cause;
  return ordinarySdkImages?.readHostComponent();
}

function ordinaryLocalFilesNative() {
  if (sdkImageFailure?.blocksOrdinary) throw sdkImageFailure.cause;
  if (ordinaryNativeOriginal === undefined) return undefined;
  const {root, images, limits, load} = ordinaryNativeOriginal;
  // The Store's ordinary acquisition borrows the native owner's exact module.
  // A binary never enters the JavaScript Source resolver or its cache seal.
  return load(root, images, limits, ordinarySdkImages!.assertCurrent).operations;
}

const exported = module.exports = {captureOrdinaryInitialControlPackageCustody,
  readVerifiedSdkImages, readVerifiedSdkPreparation, readRegisteredSdkRouteSelection,
  prepareOrdinaryModelSdkInstallation, ordinaryModelSdkInstallation,
  ordinaryInstalledHostComponent, ordinaryLocalFilesNative};
freeze(module.exports);
export = exported;
