'use strict';

declare function loadInitialControlPolicy(): StartupPhasePolicy;

// Selected-recipe accounting DATA, never an operational issuer. The actual
// early preload owns the runtime/module original and adopts this finite
// disposition before image capture. Importing this file supplies no scope.
const freeze = Object.freeze, descriptor = Object.getOwnPropertyDescriptor;
const hasOwn = Object.hasOwn, integer = Number.isSafeInteger as (value: unknown) => value is number, array = Array.isArray;
const ownKeys = Reflect.ownKeys;
const NativeError = Error;
const MiB = 1024 * 1024;
const mockAnswerReadLimits = freeze({contractDepth:64,contractNodes:4096,contractTextBytes:65536,
  maxBytes:65536,maxDepth:64,maxEntries:128,maxMembers:256,maxNodes:4096,
  maxTasks:128,maxWork:2097152,valueDepth:64,valueNodes:4096,valueTextBytes:65536});

// This is a bounded selected-control implementation, not a public API limit,
// normal resource profile, general RSS guarantee or business-Run allowance.
// A retired installation does not replenish the process-lifetime counters.
const limits = freeze({imageFiles: 2048, packages: 64, dependencyEdges: 512,
  sourceBytes: 128 * MiB, imageBytes: 64 * MiB, pathCodeUnits: 4096,
  generations: 1, preparations: 1, projectTasks: 128,
  configurationBytes: 65536, taskBytes: 65536, sourceNodes: 4096,
  sourceDepth: 64, taskWork: 2097152, opaqueCallerAliases: 0,
  // Installation-time definition DATA only. Each answer selection rereads its
  // original Task and retains a separate answer document. Neither document,
  // checked value nor a typed mock Provider supplies Model invocation funds.
  mockAnswerDocuments: 128, mockAnswerTaskRereads: 128, mockAnswerReadLimits,
  // External child backing is separate from the managed/native assumption.
  // The existing journal inspectors enforce combined DB+WAL extent BEFORE
  // creating their isolated copy. The source and copy coexist; their original
  // FDs/Dir/SQLite connection and pending close remain with that child Owner.
  journalInspectionBytes: 64 * MiB, journalInspectionEntries: 100000,
  journalCopyReadBufferBytes: 65536, journalMarkerBackingBytes: MiB,
  // Actual selected V8 heap ceiling is read by the early runtime original;
  // these distinct native/compiler terms are declared runtime assumptions.
  // They are not obtained from heap usage, a source CID or an unused arena.
  heapCeilingBytes: 5 * 1024 * MiB,
  fixedNativeBytes: 256 * MiB, compilerBytesPerSourceByte: 16,
  moduleNativeBytes: 65536,
  // Forty-eight simultaneous/cumulatively retained external encodings per
  // bounded Task/configuration/registry and per additional Task reread/answer
  // document. No old Task allowance is reassigned to these extra originals.
  // Managed decoded/checked trees, writer Strings, original records, Provider
  // definitions, clocks/callbacks and escaped closures share the one heap.
  preparationExternalBytes: (128 + 2 + 128 + 128) * 65536 * 48});

const unavailable: () => never = () => {
  const cause = new NativeError('NodeInitialControlEnvelopeUnavailable') as NodeJS.ErrnoException;
  cause.code = 'NodeInitialControlEnvelopeUnavailable';
  throw cause;
};
const own = (value: unknown, name: PropertyKey): unknown => {
  const field = value === null || typeof value !== 'object' ? undefined : descriptor(value, name);
  if (field === undefined || !hasOwn(field, 'value')) unavailable();
  return field.value;
};

type PhaseLimit = Exclude<keyof typeof limits, 'mockAnswerReadLimits'>;
type StartupInventoryBudget = object;
type StartupPhasePolicy = Readonly<{
  declare_startup_envelope(heapBytes: number, ordinary: boolean, limit: (name: PhaseLimit) => number,
    emit: (compilerBytes: number, moduleNativeBytes: number, sourceBackingBytes: number, nativeBytes: number,
      journalExternalBytes: number, total: number) => void): boolean;
  match_ordinary_startup_declaration(sameText: (name: 'recipe' | 'compilation', expected: string) => boolean,
    isEagerDisabled: () => boolean): boolean;
  match_startup_environment(sameField: (name: string) => boolean,
    inspectLibraries: (compare: (currentCount: number, declaredCount: number,
      sameLibrary: (index: number) => boolean) => boolean) => boolean): boolean;
  select_startup_environment(ordinary: boolean, hasInventory: boolean, profileCount: () => number,
    matchesDefault: (name: string) => boolean, matchesProfile: (index: number) => boolean): boolean;
  create_startup_inventory_budget(imageFileLimit: number, imageByteLimit: number, sourceByteLimit: number,
    pathLimit: number, dependencyLimit: number): StartupInventoryBudget;
  admit_startup_inventory_packages(packages: number, external: number, limit: number): boolean;
  charge_startup_inventory_images(budget: StartupInventoryBudget, count: number): boolean;
  charge_startup_inventory_image(budget: StartupInventoryBudget, originalBytes: number,
    releaseBytes: (manifestName: string) => number, pathUnits: () => number): boolean;
  charge_startup_inventory_dependencies(budget: StartupInventoryBudget, count: number): boolean;
  read_startup_inventory_usage(budget: StartupInventoryBudget,
    emit: (images: number, dependencyEdges: number, sourceBytes: number) => void): void;
}>;
let phasePolicy: StartupPhasePolicy | undefined;
const observedInteger = (value: unknown) => integer(value) ? value : NaN;

function declarePhaseEnvelope(heapCeilingBytes: unknown, ordinary: boolean) {
  // Declare the WHOLE supported recipe before reading its generated inventory.
  // Smaller actual source facts do not retroactively issue capacity or create
  // free credit. Buffer slabs are conservatively retained per image through
  // process end, including a separate small backing and lookahead allocation.
  const heapBytes = observedInteger(heapCeilingBytes);
  const buildDeclaration = (compilerBytes: number, moduleNativeBytes: number, sourceBackingBytes: number,
    nativeBytes: number, journalExternalBytes: number, bytes: number) => freeze({limits, heapCeilingBytes: heapBytes,
    compilerBytes, moduleNativeBytes, sourceBackingBytes, nativeBytes, preparationExternalBytes: limits.preparationExternalBytes,
    mockAnswerPreparation:freeze({documents:limits.mockAnswerDocuments,
      taskRereads:limits.mockAnswerTaskRereads,readLimits:mockAnswerReadLimits,
      additionalExternalBytes:256*65536*48,
      lifetime:'same-original-preparation-and-all-escaped-definition-aliases',
      coversInvocation:false}),
    journalExternalBytes, bytes,
    journalInspection: freeze({pinnedSourceBytes: limits.journalInspectionBytes,
      isolatedCopyBytes: limits.journalInspectionBytes,
      readBufferBytes: limits.journalCopyReadBufferBytes,
      names: limits.journalInspectionEntries, sequential: true,
      lifetime: 'same-original-physical-child-until-its-close-acknowledgement'}),
    lifetime: 'original-process-and-escaped-module-lifetime'});
  let declaration: ReturnType<typeof buildDeclaration> | undefined;
  const policy = phasePolicy ??= loadInitialControlPolicy();
  if (!policy.declare_startup_envelope(heapBytes, ordinary, name => limits[name],
    (compilerBytes, moduleNativeBytes, sourceBackingBytes, nativeBytes, journalExternalBytes, bytes) => {
      declaration = buildDeclaration(compilerBytes, moduleNativeBytes, sourceBackingBytes, nativeBytes, journalExternalBytes, bytes);
    })) unavailable();
  return declaration!;
}

function declareInitialControlPhaseEnvelope(heapCeilingBytes: unknown) {
  return declarePhaseEnvelope(heapCeilingBytes, false);
}

function declareOrdinaryInitialControlPhaseEnvelope(heapCeilingBytes: unknown) {
  // Ordinary import has no eager-bytecode original. Retain a separate finite
  // lazy compilation/tiering/cache disposition for the selected package code
  // and all escaped functions through process end. This is the selected
  // runtime premise, not a measured free-credit or universal V8/RSS claim.
  return freeze({...declarePhaseEnvelope(heapCeilingBytes, true),
    recipe:'ordinary-installed-public-prefix',compilation:'ordinary-lazy',eager:false});
}

type PhaseDeclaration = {readonly limits?: unknown};
type OrdinaryPhaseDeclaration = PhaseDeclaration & {
  readonly recipe?: unknown;
  readonly eager?: unknown;
  readonly compilation?: unknown;
};

function inspectInitialControlPhaseEnvelope<Declaration extends PhaseDeclaration, Runtime>(
  inventory: unknown, declaration: Declaration, runtimeOriginal: Runtime) {
  return inspectPhaseEnvelope(inventory, declaration, runtimeOriginal, false);
}

function inspectOrdinaryInitialControlPhaseEnvelope<Declaration extends OrdinaryPhaseDeclaration, Runtime>(
  inventory: unknown, declaration: Declaration, runtimeOriginal: Runtime, externalPackages: readonly unknown[] = []) {
  const policy = phasePolicy ??= loadInitialControlPolicy();
  if (!policy.match_ordinary_startup_declaration((name, expected) => declaration?.[name] === expected,
    () => declaration.eager === false)) unavailable();
  return inspectPhaseEnvelope(inventory, declaration, runtimeOriginal, true, externalPackages);
}

function requireEngine(policy: StartupPhasePolicy, inventory: unknown, runtimeOriginal: unknown, ordinary: boolean) {
  function matchesEngine(engine: unknown) {
    return policy.match_startup_environment(name => own(engine, name) === own(runtimeOriginal, name), compare => {
      const libraries = own(engine, 'libraries'), originalLibraries = own(runtimeOriginal, 'libraries');
      if (libraries === null || typeof libraries !== 'object' || array(libraries)) unavailable();
      const names = ownKeys(originalLibraries as object), declaredNames = ownKeys(libraries);
      return compare(names.length, declaredNames.length, index => {
        const name = names[index];
        return typeof name === 'string' && declaredNames[index] === name &&
          own(libraries, name) === own(originalLibraries, name);
      });
    });
  }
  let profiles: unknown;
  if (!policy.select_startup_environment(ordinary, inventory !== null && typeof inventory === 'object', () => {
    if (descriptor(inventory as object, 'engineProfiles') === undefined) return -1;
    profiles = own(inventory, 'engineProfiles');
    return array(profiles) ? profiles.length : NaN;
  }, name => matchesEngine(own(inventory, name)), index =>
    matchesEngine(own(own(profiles, index), 'ordinaryEngine')))) unavailable();
}

function inspectPhaseEnvelope<Declaration extends PhaseDeclaration, Runtime>(
  inventory: unknown, declaration: Declaration, runtimeOriginal: Runtime, ordinary: boolean,
  externalPackages: readonly unknown[] = []) {
  if (declaration?.limits !== limits) unavailable();
  // Engine facts describe the actual selected backend before image capture.
  // The operational lifetime and image checks still belong to the original
  // loader. This comparison does not authenticate a caller factory.
  const policy = phasePolicy ??= loadInitialControlPolicy();
  requireEngine(policy, inventory, runtimeOriginal, ordinary);
  const packages = own(inventory, 'packages');
  if (!array(packages) || !policy.admit_startup_inventory_packages(packages.length, externalPackages.length,
    limits.packages)) unavailable();
  const budget = policy.create_startup_inventory_budget(limits.imageFiles, limits.imageBytes, limits.sourceBytes,
    limits.pathCodeUnits, limits.dependencyEdges);
  function images(values: unknown) {
    if (!array(values) || !policy.charge_startup_inventory_images(budget, values.length)) unavailable();
    for (let index = 0; index < values.length; index++) {
      const value = values[index], originalBytes = own(value, 'bytes'), path = own(value, 'path');
      if (!policy.charge_startup_inventory_image(budget, observedInteger(originalBytes), manifestName => {
        const alternative = descriptor(value, 'npmRelease');
        if (alternative === undefined) return Infinity;
        if (!hasOwn(alternative, 'value') || path !== manifestName) return NaN;
        return observedInteger(own(alternative.value, 'bytes'));
      }, () => typeof path === 'string' ? path.length : NaN)) unavailable();
    }
  }
  function dependencies(values: unknown) {
    if (!array(values) || !policy.charge_startup_inventory_dependencies(budget, values.length)) unavailable();
  }
  images(own(inventory, 'images'));
  dependencies(own(inventory, 'dependencies'));
  for (let index = 0; index < packages.length; index++) {
    images(own(packages[index], 'images'));
    dependencies(own(packages[index], 'dependencies'));
  }
  for (const external of externalPackages) {
    images(own(external, 'images'));
    dependencies(own(external, 'dependencies'));
  }
  const publicNode = own(inventory, 'publicNode');
  if (publicNode !== null) {
    images(own(publicNode, 'images'));
    dependencies(own(publicNode, 'dependencies'));
  }
  // The actual facts select only a member of the already declared finite
  // runtime/control recipe. They authenticate no operational admission.
  const buildInspection = (images: number, dependencyEdges: number, sourceBytes: number) =>
    freeze({limits, images, packages: packages.length + externalPackages.length, dependencyEdges,
      sourceBytes, declaration, runtimeOriginal});
  let inspection: ReturnType<typeof buildInspection> | undefined;
  policy.read_startup_inventory_usage(budget, (images, dependencyEdges, sourceBytes) => {
    inspection = buildInspection(images, dependencyEdges, sourceBytes);
  });
  return inspection!;
}

const exported = module.exports = {declareInitialControlPhaseEnvelope, inspectInitialControlPhaseEnvelope,
  declareOrdinaryInitialControlPhaseEnvelope, inspectOrdinaryInitialControlPhaseEnvelope};
freeze(module.exports);
export = exported as Readonly<typeof exported>;
