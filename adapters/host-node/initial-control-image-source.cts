'use strict';

declare function loadInitialControlPolicy(): ImagePolicy;

// Internal byte custody only, not an installation admission or a trust factory.
// The selected preload must independently own the recipe, actual module graph,
// backend and complete envelope before it can adopt any captured Source here.
const {openSync, readSync, fstatSync, closeSync, constants} = require('node:fs') as typeof import('node:fs');
const {createHash, Hash} = require('node:crypto') as typeof import('node:crypto');
const {Buffer} = require('node:buffer') as typeof import('node:buffer');
const {TextDecoder} = require('node:util') as typeof import('node:util');
const freeze = Object.freeze, descriptor = Object.getOwnPropertyDescriptor;
const hasOwn = Object.hasOwn, safeInteger = Number.isSafeInteger as (value: unknown) => value is number;
const NativeError = Error, nativeBigInt = BigInt;
const nativeApply = Reflect.apply, hashUpdate = Hash.prototype.update, hashDigest = Hash.prototype.digest;
const allocate = Buffer.allocUnsafe, subarray = Buffer.prototype.subarray;
const hashPattern = /^[0-9a-f]{64}$/u, patternTest = RegExp.prototype.test;
const fileTypeMask = BigInt(constants.S_IFMT), regularFileType = BigInt(constants.S_IFREG);
const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
const decode = TextDecoder.prototype.decode;
const fail: (code: string) => never = code => { const cause = new NativeError(code) as NodeJS.ErrnoException; cause.code = code; throw cause; };
const field = (value: unknown, name: PropertyKey): unknown => {
  if (value === null || typeof value !== 'object') fail('InvalidInitialControlImageFact');
  const property = descriptor(value, name);
  if (property === undefined || !hasOwn(property, 'value')) fail('InvalidInitialControlImageFact');
  return property.value;
};
type FileObservation = Pick<import('node:fs').BigIntStats, 'dev' | 'ino' | 'size' | 'mtimeNs' | 'ctimeNs'>;
type ImageRepresentation = 'source' | 'release' | 'unversioned' | 'changed';
type StartupPackageEdge = Readonly<{name: string; index: () => number; local_link: () => boolean}>;
type StartupPackageImage = Readonly<{
  name: string; version: string; release_version: string | undefined;
  files: number; image: (index: number) => Readonly<{path: string; bytes: number; sha256: string;
    release: Readonly<{version: string; bytes: number; sha256: string}> | undefined}>;
  edges: number; edge: (index: number) => Readonly<{name: string; local_flag: number}>;
}>;
type ImagePolicy = Readonly<{
  startup_files_platform(os: string, arch: string): string;
  startup_registered_sdk_route_budget(registrations: number, usedRoutes: number): number;
  admit_startup_sdk_installation(count: number, bundled: string,
    read: (index: number) => {provider: string; adapter: string; images: boolean},
    routes: (index: number, remaining: number) => number,
    sameImages: (first: number, index: number) => boolean, inspectImages: (index: number) => boolean): boolean;
  validate_startup_registered_sdk_routes(defaultSelector: string, routes: ReadonlyArray<Readonly<{
    selector: string; operation: string; adapter: string; model: string;
  }>>): boolean;
  validate_startup_sdk_lock(version: number, count: number, packageFacts: (index: number) => {
    name: string; version: string; required: readonly string[];
    optional: (name: string) => boolean; optional_peer: (name: string) => boolean;
    dependencies: readonly Readonly<{name: string; target: number}>[];
  }, hasSlot: (slot: string) => boolean, readSlot: (slot: string) => {
    name: string | undefined; version: () => string;
  }): boolean;
  startup_package_edge_index(count: number, edge: StartupPackageEdge, packageName: (index: number) => string): number;
  validate_startup_package_coverage(count: number, captured: (index: number) => boolean,
    packageName: (index: number) => string, dependencies: (index: number) => readonly StartupPackageEdge[],
    unloadedSdk?: StartupPackageEdge, publicNode?: readonly StartupPackageEdge[]): boolean;
  startup_same_package_image(original: StartupPackageImage, selected: StartupPackageImage): boolean;
  concrete_startup_image_path(path: string): boolean;
  startup_image_dependency_name(specifier: string): string;
  startup_image_file_specifier(specifier: string): boolean;
  startup_image_module_format(path: string, packageType: (directory: string) => string): 'module' | 'commonjs' | 'json' | '';
  admit_startup_image_delivery(selected: boolean, covered: () => boolean, checkCurrent: () => void,
    hasFormat: () => boolean, markDelivered: () => void): string;
  admit_startup_image_fact(bytes: number, hasDigest: () => boolean): boolean;
  admit_startup_image_release(bytes: number, hasDigest: () => boolean, versionLength: () => number): boolean;
  select_startup_image_extent(originalBytes: number, releaseBytes: number, regularFile: boolean,
    isSize: (size: number) => boolean): number;
  read_startup_image_extent(size: number, readOnce: (offset: number, length: number) => number,
    hashPrefix: (offset: number, end: number) => void): boolean;
  finish_startup_image_capture(bytes: number, originalBytes: number, releaseBytes: number,
    matchesOriginalDigest: boolean, matchesReleaseDigest: boolean, observedEof: () => boolean,
    inspectGeneration: (compare: (matches: (field: keyof FileObservation) => boolean) => boolean) => boolean): ImageRepresentation;
}>;
let imagePolicy: ImagePolicy | undefined;
function initialControlImagePolicy(): ImagePolicy {
  return imagePolicy ??= freeze(loadInitialControlPolicy());
}
const observedInteger = (value: unknown) => safeInteger(value) ? value : NaN;
const hasDigest = (value: unknown) => typeof value === 'string' && nativeApply(patternTest, hashPattern, [value]);

function captureInitialControlImageSource(path: import('node:fs').PathLike, expected: unknown) {
  // Copy expected DATA before opening. Matching bytes are not original Host,
  // generation, capacity, current authorization or an operational issuer.
  const bytes = field(expected, 'bytes'), sha256 = field(expected, 'sha256');
  const policy = initialControlImagePolicy();
  const originalBytes = observedInteger(bytes);
  if (!policy.admit_startup_image_fact(originalBytes, () => hasDigest(sha256))) fail('InvalidInitialControlImageFact');
  const releaseProperty = descriptor(expected as object, 'npmRelease');
  let releaseBytes = -1, releaseDigest: unknown;
  if (releaseProperty !== undefined) {
    if (!hasOwn(releaseProperty, 'value')) fail('InvalidInitialControlImageFact');
    const value = releaseProperty.value, length = field(value, 'bytes'), digest = field(value, 'sha256');
    const version = field(value, 'version');
    releaseBytes = observedInteger(length);
    if (!policy.admit_startup_image_release(releaseBytes, () => hasDigest(digest),
      () => typeof version === 'string' ? version.length : 0)) {
      fail('InvalidInitialControlImageFact');
    }
    releaseDigest = digest;
  }
  // A substituted pipe/device must not block the preload before its regular
  // file observation. NONBLOCK does not change regular-file read semantics.
  const fd = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  let primary: unknown, failed = false;
  try {
    const first = fstatSync(fd, {bigint: true});
    const actualBytes = policy.select_startup_image_extent(originalBytes, releaseBytes,
      (first.mode & fileTypeMask) === regularFileType, bytes => first.size === nativeBigInt(bytes));
    if (actualBytes < 0) fail('InitialControlImageChanged');
    // The complete original Source backing and immutable decoded String overlap
    // during decoding. The recipe supplies the finite file extent, not a lease.
    const backing = nativeApply(allocate, Buffer, [actualBytes]) as Buffer, lookahead = nativeApply(allocate, Buffer, [1]) as Buffer;
    const hash = createHash('sha256');
    if (!policy.read_startup_image_extent(actualBytes,
      (offset, length) => observedInteger(readSync(fd, backing, offset, length, null)),
      (offset, end) => {nativeApply(hashUpdate, hash, [nativeApply(subarray, backing, [offset, end])]);})) {
      fail('InitialControlImageChanged');
    }
    const actualSha256 = nativeApply(hashDigest, hash, ['hex']) as string;
    const representation = policy.finish_startup_image_capture(actualBytes, originalBytes, releaseBytes,
      actualSha256 === sha256, actualSha256 === releaseDigest, () => readSync(fd, lookahead, 0, 1, null) === 0,
      compare => {
        const last = fstatSync(fd, {bigint: true});
        return compare(field => first[field] === last[field]);
      });
    if (representation === 'changed') fail('InitialControlImageChanged');
    const source = nativeApply(decode, decoder, [backing]) as string;
    return freeze({source, bytes: actualBytes, sha256: actualSha256,
      ...(representation === 'unversioned' ? {} : {representation})});
  } catch (cause) { failed = true; primary = cause; throw cause; }
  finally {
    try {
      // An exception does not establish whether the integer was released.
      if (closeSync(fd) !== undefined) fail('InitialControlImageCleanupPending');
    }
    catch (cause) {
      const errors = freeze([cause]);
      const status = () => freeze({pending: true, errors});
      // Only observe this original unresolved duty. Never issue another close
      // for its numeric FD, inspect a replacement path/FD as an ACK, or reread.
      const retry = () => status();
      const cleanupHandle = freeze({status, retry, primaryFailure: failed ? primary : cause});
      const carrier = new NativeError('InitialControlImageCleanupPending', {cause: failed ? primary : cause}) as
        NodeJS.ErrnoException & {cleanupHandle: typeof cleanupHandle; closeFailure: unknown};
      carrier.code = 'InitialControlImageCleanupPending';
      carrier.cleanupHandle = cleanupHandle;
      carrier.closeFailure = cause;
      throw carrier;
    }
  }
}

const exported = module.exports = {captureInitialControlImageSource, initialControlImagePolicy};
freeze(module.exports);
export = exported as Readonly<typeof exported>;
