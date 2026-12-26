// Standard composition entry. Callers cannot replace the runtime, installed
// implementation factories, verification or SQL through execution options.
import {runInstalledStrategy} from '../host-common/strategy.mjs';
import {installStrategyContributions} from '../connectors-builtin/strategy.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {snapshotConfigurations} from './installation.mjs';
import {completionObserver, taskStartObserver} from '../host-common/completion-observer.mjs';
import {preparedManagedIdentityPolicy} from './managed-identity-policy.mjs';
import {enableNodeCompileCache} from './compile-cache.mjs';
import {missingAuthorizationGate} from '../host-common/authorization-gate.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type StrategyOptions = Parameters<typeof runInstalledStrategy>[0];
type StrategyControl = NonNullable<StrategyOptions['control']>;
type InstalledRuntime = StrategyOptions['runtime'];
type StrategyCleanup = NonNullable<StrategyOptions['cleanup']>;
type EntryCore = InstalledRuntime['core'] & Readonly<{
  requireActivation(setup: object): SynchronousRuntimeData;
}>;
type NodeRuntime = Readonly<{
  strategyHostHasEffects(setup: object): boolean;
  strategyHostConfigureManagedIdentity(setup: object, publishCheckedResults: boolean,
    publication: boolean, consumer: boolean, hostPolicy: boolean): boolean;
  clientProgramLocalEffectHostRuntime?(owner: unknown): object | undefined;
}>;
type StandardRuntime = NodeRuntime & Parameters<typeof installStrategyContributions>[0];
type InstallCheck = Parameters<typeof installStrategyContributions>[2];
type InstalledContributions = InstalledRuntime['contributions'] | Awaited<ReturnType<typeof installStrategyContributions>>;
type LoadRuntime<Runtime extends NodeRuntime> = () => Runtime | Promise<Runtime>;
type Install<Runtime extends NodeRuntime> = (moon: Runtime, setup: object, check: InstallCheck,
  configuration: ReturnType<typeof snapshotConfigurations>, signal?: AbortSignal) =>
    InstalledContributions | Promise<InstalledContributions>;
type Composition<Runtime extends NodeRuntime> = Readonly<{loadRuntime: LoadRuntime<Runtime>; install: Install<Runtime>}>;
type EntryControl = Readonly<{signal?: AbortSignal; observer?: unknown; taskObservation?: object;
  relationSample?: StrategyControl['relationSample']; taskControl?: StrategyControl['taskControl']}>;
type CapturedStrategyTarget<Runtime extends NodeRuntime> = Readonly<{
  setup: object;
  options: unknown;
  composition: Composition<Runtime>;
  control?: EntryControl;
  results?: Readonly<{publishCheckedResults?: boolean}>;
  cleanup?: StrategyCleanup;
}>;
type CapturedEffectTarget<Runtime extends NodeRuntime> = Pick<CapturedStrategyTarget<Runtime>, 'options' | 'control' | 'composition' | 'cleanup'> &
  Readonly<{owner: unknown}>;

const runtimeUrl = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);

async function runCapturedStrategyTarget<Runtime extends NodeRuntime>({
  setup,
  options,
  composition: {loadRuntime, install},
  control: {signal, observer, taskObservation, relationSample, taskControl} = {},
  results: {publishCheckedResults} = {},
  cleanup: {retainPreflightCleanup, preparationHolder} = {},
}: CapturedStrategyTarget<Runtime>) {
  signal?.throwIfAborted();
  const observeCompletion = completionObserver(observer);
  const configurations = snapshotConfigurations(options);
  const identityPolicy = preparedManagedIdentityPolicy(
    configurations.managedIdentityPolicy,
  );
  enableNodeCompileCache();
  const moon = await loadRuntime();
  signal?.throwIfAborted();
  if (publishCheckedResults && moon.strategyHostHasEffects(setup)) {
    throw new TypeError('EffectfulProgramRequiresEffectRun');
  }
  if (!moon.strategyHostConfigureManagedIdentity(
    setup,
    publishCheckedResults!,
    identityPolicy.publication,
    identityPolicy.consumer,
    // Mandatory policy is owned by this installed Host entry, not by caller
    // options or connector contributions. This initial Host registers none.
    false,
  )) {
    throw new TypeError('Managed identity policy is not admissible');
  }
  const core = runtimeCore(moon) as EntryCore;
  // Host-installed gate (never Program input). Without one the Host has no
  // account configuration: protected boundaries deny, covered in-process
  // compute still runs.
  const authorization = (configurations.authorization ?? missingAuthorizationGate()) as InstalledRuntime['authorization'];
  // Seal the activation requirement before any contribution is installed.
  core.requireActivation(setup);
  // The selected strategies consume synchronous Common Results through this
  // same decoder. The installed Host validates the returned registrations.
  const installed = await install(moon, setup, checked as InstallCheck, configurations, signal);
  signal?.throwIfAborted();
  return runInstalledStrategy({
    setup,
    runtime: {core, contributions: installed as InstalledRuntime['contributions'],
      sitePolicy: configurations.executionSitePolicy as InstalledRuntime['sitePolicy'], authorization},
    control: {signal, observeCompletion,
      observeTaskStart: taskStartObserver(observer), taskObservation, relationSample, taskControl},
    cleanup: {retainPreflightCleanup, preparationHolder},
  });
}

// Compute an admitted Effect Run through the installed Host without claiming
// apply or publication success. The exact captured owner remains with the
// caller for Result pins, Preview, and subsequent durable Effect progress.
async function runCapturedEffectComputationTarget<Runtime extends NodeRuntime>({
  owner, options, control, composition, cleanup,
}: CapturedEffectTarget<Runtime>) {
  const moon = await composition.loadRuntime();
  if (typeof moon.clientProgramLocalEffectHostRuntime !== 'function') {
    throw new TypeError('Effect computation Host is unavailable');
  }
  let setup: object | undefined;
  try { setup = moon.clientProgramLocalEffectHostRuntime(owner); }
  catch { throw new TypeError('InvalidCapturedEffectComputation'); }
  if (setup === undefined || !moon.strategyHostHasEffects(setup)) {
    throw new TypeError('InvalidCapturedEffectComputation');
  }
  return runCapturedStrategyTarget({setup, options, control, composition,
    results: {publishCheckedResults: false}, cleanup});
}

// Build-time composition selects a concrete MoonBit artifact and its matching
// implementation set. Call options cannot substitute either component.
export function createNodeHostEntry<Runtime extends NodeRuntime>(loadRuntime: LoadRuntime<Runtime>, install: Install<Runtime>) {
  let runtime: ReturnType<LoadRuntime<Runtime>> | undefined;
  const load = () => (runtime ??= loadRuntime());
  // Constructed only by installed composition, never read from caller options.
  const composition = Object.freeze({loadRuntime: load, install});
  return Object.freeze({
    runCapturedStrategy: (setup: object, options: unknown = {}, signal?: AbortSignal, observer?: unknown, cleanup?: StrategyCleanup) =>
      runCapturedStrategyTarget({setup, options, composition,
        control: {signal, observer}, results: {publishCheckedResults: true}, cleanup}),
    runCapturedInternalStrategy: (setup: object, options: unknown = {}, signal?: AbortSignal, observer?: unknown, cleanup?: StrategyCleanup) =>
      runCapturedStrategyTarget({setup, options, composition,
        control: {signal, observer}, results: {publishCheckedResults: false}, cleanup}),
    runCapturedEffectComputation: (
      owner: unknown, options: unknown = {}, signal?: AbortSignal, observer?: unknown, cleanup?: StrategyCleanup,
    ) => runCapturedEffectComputationTarget({owner, options, composition,
      control: {signal, observer}, cleanup}),
  });
}

const standard = createNodeHostEntry<StandardRuntime>(
  () => import(runtimeUrl.href), installStrategyContributions);
export const runCapturedStrategy = standard.runCapturedStrategy;
export const runCapturedInternalStrategy = standard.runCapturedInternalStrategy;
export const runCapturedEffectComputation =
  standard.runCapturedEffectComputation;
