// Runtime integration uses full coverage; reviewed prose has a docs-only lane.
// An exact maintenance inventory may omit whole unrelated job families.
// Selected evidence campaigns retain their complete three-target contract.
import assert from 'node:assert/strict';
import {focusedPattern, eligibleFocusedChanges, readFocusedTests, validateFocusedTests} from './ci-focused-tests.mjs';
import {appendFileSync, readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {createRequire} from 'node:module';
import {isDeepStrictEqual} from 'node:util';
import {fileURLToPath} from 'node:url';
import {moonGraphCandidate, readMoonTestPlan, validateMoonTestPlan, nonMoonRequirements} from './ci-moon-test-plan.mjs';
import type {MoonTestPlan} from './ci-moon-test-plan.mjs';
import {readmeQuickstart} from './readme-quickstart.mjs';
import {readCiInput} from './ci-input.mjs';
import {releaseVersion} from './release-version.mjs';

type GitRead = (args: string[]) => string;
type ChangeInventory = Parameters<typeof validateFocusedTests>[1];
type FocusedTestPlan = Parameters<typeof validateFocusedTests>[2];
type PlatformChanges = {wheels: boolean; workloads: boolean};
type SelectionOptions = {
  draft?: boolean | null;
  event?: string;
  mainIntegration?: boolean;
  nativeMacos?: boolean;
  failure?: string | null;
  targetSensitiveDiff?: boolean;
  maintenanceChanges?: ChangeInventory | null;
  focusedChanges?: ChangeInventory | null;
  focusedTests?: FocusedTestPlan | null;
  moonTests?: MoonTestPlan | null;
  moonGraphFailure?: string | null;
  darwinWorkflowChanges?: PlatformChanges | null;
};
type SelectionProfile = 'full' | 'documentation' | 'maintenance' | 'tooling' | 'focused-tests' | 'draft' | 'draft-focused';
type CoreTarget = 'js' | 'wasm' | 'native';
type Selection = {
  schema: 'actql-ci-targets/0.1';
  targets: CoreTarget[];
  reason: string;
  macos: boolean;
  darwinWheels: boolean;
  profile: SelectionProfile;
  event: string;
  paths: string[];
  maintenanceChanges: ChangeInventory | null;
  focusedChanges: ChangeInventory | null;
  focusedTests: FocusedTestPlan | null;
  moonTests?: MoonTestPlan;
};
export type CiPlan = {sourceRevision: string; selection: Selection};
type GateResults = Record<string, {result?: string; outputs?: Record<string, string>} | undefined>;
type GitHubEvent = {action?: string; pull_request?: {base?: {sha?: string}; draft?: boolean};
  ref?: string; before?: string; after?: string};
type ReviewedChanges = {paths: string[]; targetSensitiveDiff?: boolean; maintenanceChanges?: ChangeInventory | null;
  focusedChanges?: ChangeInventory | null; focusedTests?: FocusedTestPlan | null; darwinWorkflowChanges?: PlatformChanges | null};
type WorkflowJob = {'runs-on'?: unknown; steps?: unknown; env?: unknown; defaults?: unknown;
  container?: unknown; services?: unknown};
type Workflow = {jobs: Record<string, WorkflowJob>; env?: unknown; defaults?: unknown};

const all: CoreTarget[] = ['js', 'wasm', 'native'];
const ciWorkflow = '.github/workflows/ci.yml';
const sha = /^[0-9a-f]{40}$/u;
// Exact prose owners with no compiler, generator, proof or executable-example
// consumer. Keep README/Quickstart, normative specs and generated references out.
// Adding a semantic consumer requires removing or re-reviewing its entry here.
export const documentationFiles = Object.freeze([
  'docs/reference/status.md', 'docs/contributing/README.md',
  'docs/ci-client.md', 'docs/ci-artifact-analysis.md', 'docs/verification-actions.md',
]);
const documentation = new Set(documentationFiles);
// Reviewed callers are retained lint tests or manual reporting commands only.
// These files are not runtime/proof semantic inputs (generic checkout identity
// still changes). A new runtime/build/proof caller must remove or re-review its
// registration here before merge; a full run alone does not preserve isolation.
// README is excluded: packed acceptance executes its literal Quickstart blocks.
export const maintenanceFiles = Object.freeze([
  // Prose-only contribution/CI guidance. Generic links/examples remain in spec.
  'CONTRIBUTING.md', 'docs/contributing/README.md', 'docs/ci-client.md',
  'docs/development.md', 'docs/ci-artifact-analysis.md', 'docs/verification-actions.md',
  // Reviewed prose only: no runtime, build, generator or proof-oracle callers.
  // Generic links, Program examples and version scans remain required in spec
  // and preflight. Adding a semantic consumer requires re-review here.
  'docs/reviews/2026-10-03-graph-host-acquired-input-handoff.md',
  'docs/reviews/2026-10-03-graph-host-owner-fixtures.md',
  'scripts/ci-evidence.mjs', 'scripts/ci-evidence.test.mjs', 'scripts/ci-review.mjs',
  'scripts/ci-timing.mts', 'scripts/ci-artifacts.mts', 'scripts/ci-artifacts.test.mts',
  // The parser implementation also selects original Native compiler commands
  // and scoped profiles, so only its reporting tests remain maintenance-only.
  'scripts/verification-actions.test.mts',
  'scripts/worktree-inventory.mts', 'scripts/worktree-inventory.test.mts',
  // Reviewed callback-only units. Their implementation helpers are also used
  // by packed/public consumers and deliberately remain full-coverage inputs.
  'examples/infer-evaluation/evaluate.test.mjs',
  'examples/infer-evaluation/compare-source-instructions.test.mjs',
  // Pure report assessment and synthetic oracle tests, all owned by lint.
  // No runtime, compiler, normal producer or proof imports this implementation.
  'scripts/operation-performance.mjs', 'scripts/operation-performance-sample-summary.mts',
  'scripts/operation-performance.test.mjs',
  'scripts/operation-performance-policy.test.mjs',
]);
const maintenance = new Set(maintenanceFiles);
// Roots whose files no product build, package, generator, release step or
// runtime test reads. Only the proof jobs execute `proofs`; a normal pack copies
// the proof modules that the compiler configuration lists, and lint checks that
// the emitted proof modules are exactly those. Prose, benchmarks, review data,
// script tests and fixtures are NOT here: runtime, packed or performance jobs
// read them. A pull request confined to these roots runs admission, lint, the
// specification checks and the proof jobs, and omits the product families.
// Adding a root requires reviewing every reader of it first.
export const toolingRoots = Object.freeze(['proofs/']);
function toolingOnly(paths: readonly string[]) {
  return paths.length > 0 && paths.every(path => toolingRoots.some(root => path.startsWith(root)));
}
export const gateJobs = Object.freeze(['select-targets', 'preflight', 'lint', 'core', 'host', 'client',
  'native-cli-installed', 'native-cli-linux-local', 'native-cli-linux-local-installed', 'native-cli-linux-local-mock', 'native', 'spec', 'proof-checks', 'pipeline-differential', 'native-macos', 'python-wheels',
  'native-separated-network', 'workers', 'connector-addition', 'duckdb-node', 'focused-tests', 'main-performance', 'health-quick', 'client-readme-packed', 'client-direct-model']);
const validPath = (path: unknown): path is string => typeof path === 'string' && path.length > 0 && !/[\0\r\n]/u.test(path)
  && !path.startsWith('/') && !path.split('/').some(part => ['', '.', '..'].includes(part));
// Canonical identity, runtime ownership, platform/FFI and build changes keep
// every core target. The Mac workloads and wheels have separate inputs.
const sensitive = /^(?:\.github\/|vendor\/|proofs\/|spec\/|portability\/|docs\/(?:spec|reviews)\/)|^(?:toolchain\.json|moon\.mod|package(?:-lock)?\.json)$|(?:^|\/)(?:moon\.pkg|package(?:-lock)?\.json|[^/]*(?:build|link)[^/]*|[^/]*(?:native|wasm|_js\.|ffi|identity|canonical|custody|ownership|owner|owned|publication|lifetime|recovery|capacity|resource|memory|allocation|cleanup|retained|scratch|sqlite|sha256)[^/]*)|^src\/(?:cmd\/|platform_native\/|managed_[^/]+\/|bounded_[^/]+\/|execution_relation\/|connectors\/local\/|(?:encode|decode)_[^/]+\/|value_(?:contract|admission)\/)|\.(?:c|h|cc|cpp|a|so|dylib|wasm)$/iu;
// Eligibility is an exact, reviewed inventory, never a directory or extension
// heuristic. New files and configuration files stay full until reviewed here.
// source_span/span.mbt is the portable Span data declaration; its manifest
// enables all three targets without imports or target-specific source.
// worktree-inventory.mts is standalone, read-only metadata reporting.
const reviewedPortableFiles = new Set([
  'README.md', 'LICENSE', 'CONTRIBUTING.md', 'AGENTS.md', 'CLAUDE.md',
  'src/source_span/span.mbt',
  'scripts/worktree-inventory.mts',
]);
// A Ready PR that changes none of these runs JS core only; main integration
// runs every target and catches a remaining cross-target regression there.
// The policy is a short directory list: Core source, vendored code, specs,
// portability and proof inputs, workflows, and the Python SDK and Local
// Runtime. Manifests, the toolchain pin, native sources and binaries, and this
// selector also keep every target. Ordinary scripts, including fixtures and
// test drivers, do not: a regression there can first fail on main.
function coreTargetInput(path: string) {
  return /^(?:src|vendor|spec|portability|proofs|\.github|packages\/python-sdk|packages\/python-local-runtime)\//u.test(path)
    || /(?:^|\/)(?:moon\.mod|moon\.pkg|toolchain\.json|package(?:-lock)?\.json)$/u.test(path)
    || /\.(?:c|h|cc|cpp|inc|s|a|so|dylib|wasm)$/iu.test(path)
    || path === 'scripts/ci-targets.mjs' || path === 'scripts/ci-targets.mts';
}
// The differential pipeline run materializes its own workspaces from the
// source snapshot declared in proofs/relation-pipeline/inventory.mts: all of
// `src` and `vendor` plus the listed build and test-runtime files. Its harness
// is a white-box test of src/query_integration, which links most of Core, so
// the whole source roots stay inputs. The proof tooling, the modules it imports
// from `scripts`, the compiler configuration that emits it, and the workflow,
// its actions and this selector complete the inventory. Scheduling only: an
// unselected run is not a passed proof claim.
const differentialInputFiles = new Set([
  'toolchain.json', 'moon.mod', 'moon.lock', 'package.json', 'package-lock.json',
  'tsconfig.base.json', 'tsconfig.tooling.json',
  'scripts/native-cxx-link-driver.sh', 'scripts/ar',
  'docs/spec/language.md', 'docs/spec/execution.md',
  'scripts/owned-scratch.mts', 'scripts/owned-scratch.mjs', 'scripts/portable-core.mts', 'scripts/portable-core.mjs',
  'adapters/host-node/ordinary-node-resource-runtime.cts', 'adapters/host-node/ordinary-node-resource-runtime.cjs',
  ciWorkflow, 'scripts/ci-targets.mts', 'scripts/ci-targets.mjs',
]);
export function differentialInput(path: string) {
  return /^(?:src|vendor|proofs|\.github\/actions)\//u.test(path) || differentialInputFiles.has(path);
}
// Scheduled, manual and main integration runs and an unknown diff always run
// the differential. A pull request runs it for a changed input only.
export function deepProofRequired(selection: Selection) {
  validateSelection(selection);
  if (!['full', 'tooling'].includes(selection.profile)) return false;
  if (selection.event !== 'pull_request' || !selection.paths.length) return true;
  return selection.paths.some(differentialInput);
}
export function gateJobRequired(selection: Selection, name: string) {
  if (['select-targets', 'preflight', 'lint', 'spec'].includes(name)) return true;
  if (selection.profile === 'documentation') return false;
  if (selection.profile === 'tooling') return name === 'proof-checks'
    || name === 'pipeline-differential' && deepProofRequired(selection);
  if (name === 'client-readme-packed' || name === 'client-direct-model') return selection.profile === 'full';
  if (name === 'main-performance') return selection.profile === 'full' &&
    ['schedule', 'pull_request'].includes(selection.event);
  if (name === 'health-quick') return selection.profile === 'full' && selection.event === 'schedule';
  if (name === 'focused-tests') return ['focused-tests', 'draft-focused'].includes(selection.profile);
  if (name === 'python-wheels') return pythonWheelAcceptanceRequired(selection);
  if (name === 'pipeline-differential') return deepProofRequired(selection);
  return selection.profile === 'full' && (name !== 'native-macos' || selection.macos);
}

// A targeted Draft acceptance lane, not a claim of complete Draft product coverage.
// Shared core changes still receive full applicable verification when Ready/main.
const pythonWheelInputs = new Set([
  '.github/workflows/ci.yml', '.github/actions/setup-toolchain/action.yml',
  'scripts/ci-targets.mjs', 'scripts/ci-targets.mts', 'scripts/ci-targets.test.mjs', 'scripts/ci-preflight.mts',
  'scripts/ci-preflight.test.mts', 'scripts/ci-focused-tests.mts',
  'scripts/ci-python-wheels.py', 'scripts/test_ci_python_wheels.py',
  'scripts/ci-python-file-mock.py', 'scripts/prepare-python-model-crypto.py',
  'scripts/ci-supported-python.py', 'scripts/test_ci_supported_python.py',
  'scripts/fixtures/ci-python-installed-audit.py', 'scripts/fixtures/ci-python-installed-health.py',
  'scripts/fixtures/ci-python-installed-run.py',
  'scripts/fixtures/python-product-installed.py', 'scripts/fixtures/python-local-duckdb-physical.py',
  'scripts/fixtures/python-local-platform-vm-original.py',
  'scripts/fixtures/python-local-submission-observation-abi.py',
  'scripts/fixtures/python-local-public-cancellation-abi.py',
  'scripts/fixtures/python-local-saved-state-abi.py',
  'scripts/fixtures/python-local-public-success-abi.py',
  'scripts/fixtures/python_local_platform_image.py',
  'scripts/fixtures/python_local_task_drive_trace.py',
  'scripts/build-python-product-wheels.py', 'scripts/produce-python-local-runtime.py',
  'scripts/compile-python-local-image.py', 'scripts/python_release_cohort.py',
  'scripts/prepare-python-local-runtime.py', 'scripts/generate-local-wasm-abi.py',
  'scripts/python_interface_inventory.py', 'scripts/release-version.mjs', 'scripts/release-version.mts',
  'scripts/setup-moonbit.mjs', 'scripts/setup-moonbit.mts', 'toolchain.json', 'moon.mod', 'package.json', 'package-lock.json',
]);
const wheelPlatforms = Object.freeze([
  Object.freeze({platform: 'linux-x64', runner: 'ubuntu-24.04', system: 'Linux', architecture: 'x86_64'}),
  Object.freeze({platform: 'darwin-arm64', runner: 'macos-15', system: 'Darwin', architecture: 'arm64'}),
]);
const platformBuildInputs = new Set([
  '.github/actions/setup-toolchain/action.yml',
  'scripts/setup-moonbit.mjs', 'scripts/setup-moonbit.mts',
  'scripts/moonbit-installation.mjs', 'scripts/moonbit-installation.mts',
  'toolchain.json', 'moon.mod', 'moon.lock',
]);
const wheelBuildInputs = new Set([
  'scripts/ci-python-wheels.py', 'scripts/ci-supported-python.py', 'scripts/prepare-python-model-crypto.py',
  'scripts/build-python-product-wheels.py', 'scripts/produce-python-local-runtime.py',
  'scripts/compile-python-local-image.py', 'scripts/python_release_cohort.py',
  'scripts/prepare-python-local-runtime.py', 'scripts/generate-local-wasm-abi.py',
  'scripts/python_interface_inventory.py', 'scripts/python_wasm_table_geometry.py',
  'scripts/release-version.mjs', 'scripts/release-version.mts', 'spec/contracts/core-wasm-abi.generated.json',
]);

function darwinWheelInput(path: string) {
  return platformBuildInputs.has(path) || wheelBuildInputs.has(path)
    || /^src\/client_host_wasm\//u.test(path)
    || /^packages\/local-node\/MOONBIT-CORE-(?:LICENSE|NOTICE)$/u.test(path)
    || /^packages\/python-(?:sdk|product)\/pyproject\.toml$/u.test(path)
    || /^packages\/python-local-runtime\/(?:native\/|[^/]+\.(?:toml|json)$|WASMTIME-LICENSE$)/u.test(path)
    || /^packages\/python-sdk\/src\/actql_sdk\/_local_(?:core|distribution|engine|image_recipe|native(?:_[^/]+)?|wasm_abi|worker_slot)\.py$/u.test(path);
}

function darwinWorkloadInput(path: string) {
  return platformBuildInputs.has(path)
    || path.startsWith('packages/sqlite-binding/')
    || path === 'scripts/test-sqlite-binding.py' || path === '.github/actions/test-sqlite-binding/action.yml'
    || /^src\/(?:platform_native\/|native_[^/]+\/|cmd\/native_[^/]+\/)/u.test(path)
    || /^(?:src|adapters|vendor)\/.*\.(?:c|cc|cpp|h|inc|s|a|dylib)$/iu.test(path)
    || /^src\/.+\/moon\.pkg$/u.test(path)
    || /^adapters\/(?:host-node\/native\/|connectors\/duckdb\/node\/)/u.test(path)
    || /^packages\/python-local-runtime\/native\/(?:crypto|sqlite)-component\//u.test(path)
    || /^scripts\/(?:ci-native-background-groups\.|local-checks(?:-guard|-policy|-hook)?\.|verification-actions\.m[jt]s$|(?:prepare-|produce-|test-)?native-)/u.test(path);
}

// The shared workflow also changes when unrelated job routing is edited. Check
// the exact old/new inputs of the Mac consumers and the paired wheel producers.
function readDarwinWorkflowChanges(base: string, head: string, git: GitRead) {
  try {
    const {parse}: typeof import('yaml') = createRequire(import.meta.url)('yaml');
    const [before, after]: Workflow[] = [base, head].map(revision => parse(git(['show', `${revision}:${ciWorkflow}`])));
    const changed = (job: string) => {
      const inputs = (workflow: Workflow) => {
        const {'runs-on': runner, steps, env, defaults, container, services} = workflow.jobs[job];
        assert(runner && Array.isArray(steps) && steps.length);
        return [workflow.env, workflow.defaults, runner, steps, env, defaults, container, services];
      };
      return !isDeepStrictEqual(inputs(before), inputs(after));
    };
    const pairedProducerChanged = ['python-runtime-preparation', 'python-shared-wheels']
      .some(job => !isDeepStrictEqual(before.jobs[job], after.jobs[job]));
    return {wheels: changed('python-wheels') || pairedProducerChanged, workloads: changed('native-macos-workloads')};
  } catch {
    // Unsupported, removed or unavailable workflow preimages retain both jobs.
    return {wheels: true, workloads: true};
  }
}

function requiresPairedPythonWheels(packageVersion: string | undefined) {
  return packageVersion?.split('-')[0] === '0.0.3';
}

export function pythonWheelPreparationOnly(selection: Selection, packageVersion?: string) {
  return requiresPairedPythonWheels(packageVersion) && selection.profile.startsWith('draft')
    && pythonWheelAcceptanceRequired(selection);
}

export function pythonWheelMatrix(selection: Selection, packageVersion?: string) {
  if (!pythonWheelAcceptanceRequired(selection)) return {include: []};
  const paired = !pythonWheelPreparationOnly(selection, packageVersion)
    && (selection.darwinWheels || selection.profile === 'full' && requiresPairedPythonWheels(packageVersion));
  return {include: paired ? wheelPlatforms : wheelPlatforms.slice(0, 1)};
}

export function pythonWheelAcceptanceRequired(selection: Selection) {
  validateSelection(selection);
  if (selection.profile === 'full') return true;
  if (!selection.profile.startsWith('draft')) return false;
  // Failed/unavailable diff cannot silently omit the lane. --no-renames keeps
  // deleted old paths and added new paths in this same source-bound inventory.
  return selection.paths.length === 0 || selection.paths.some(path => pythonWheelInputs.has(path)
    || /^packages\/python-(?:product|sdk|local-runtime)\//u.test(path)
    || path.startsWith('scripts/fixtures/python-file-mock-acceptance/'));
}

export function pullRequestDraft(event: string | undefined, payload: GitHubEvent | null) {
  if (event !== 'pull_request') return null;
  assert(['opened', 'synchronize', 'reopened', 'ready_for_review', 'converted_to_draft'].includes(payload?.action!), 'Unsupported PR lifecycle event');
  const draft = payload?.pull_request?.draft;
  assert.equal(typeof draft, 'boolean', 'Missing PR draft state');
  if (payload!.action === 'ready_for_review') assert.equal(draft, false, 'Inconsistent ready event');
  if (payload!.action === 'converted_to_draft') assert.equal(draft, true, 'Inconsistent draft event');
  return draft!;
}
export function selectTargets(paths: unknown, {draft = null, event = 'pull_request', mainIntegration = event === 'push', nativeMacos = false, failure = null,
  targetSensitiveDiff = false, maintenanceChanges = null, focusedChanges = null, focusedTests = null,
  moonTests = null, moonGraphFailure = null, darwinWorkflowChanges = null}: SelectionOptions = {}): Selection {
  const validPaths = Array.isArray(paths) && paths.every(validPath);
  const focusedPaths = validPaths ? partitionFocusedPaths(paths, maintenanceChanges) : null;
  const changedPaths = validPaths && !failure ? [...paths] : [];
  const unknown = changedPaths.length === 0;
  const workflowChanged = changedPaths.includes(ciWorkflow);
  const full = (reason: string): Selection => ({schema: 'actql-ci-targets/0.1', targets: [...all], reason,
    macos: event !== 'pull_request' || unknown || changedPaths.some(darwinWorkloadInput)
      || workflowChanged && darwinWorkflowChanges?.workloads !== false,
    darwinWheels: event !== 'pull_request' || unknown || changedPaths.some(darwinWheelInput)
      || workflowChanged && darwinWorkflowChanges?.wheels !== false,
    profile: 'full', event, paths: changedPaths, maintenanceChanges: null, focusedChanges: null, focusedTests: null});
  const docs = (): Selection => ({...full('Reviewed prose-only modifications: document validation, links, metadata and current-source admission; no runtime evidence'),
    profile: 'documentation', targets: ['js'], macos: false, darwinWheels: false, maintenanceChanges});
  const docsOnly = !failure && validPaths && eligibleDocumentation(paths, maintenanceChanges);
  // A main push may omit runtime work only for the same exact regular-file
  // modifications admitted on PRs. Manual/scheduled and unknown inputs stay full.
  if (mainIntegration) {
    assert(['push', 'workflow_dispatch'].includes(event), 'Invalid main integration event');
    if (event === 'push' && docsOnly) return docs();
    const result = full('Main integration requires every runtime family; deep campaigns follow their inputs');
    if (event === 'workflow_dispatch') result.macos = nativeMacos;
    return result;
  }
  if (event === 'pull_request' && draft !== null) {
    assert.equal(typeof draft, 'boolean', 'Invalid PR draft state');
    if (draft) {
      let focused = false;
      if (!failure && focusedTests && focusedPaths && eligibleFocusedChanges(focusedPaths, focusedChanges!)) {
        try { validateFocusedTests(focusedPaths, focusedChanges!, focusedTests); focused = true; } catch {}
      }
      return {...full('Draft preparation with targeted Python acceptance when applicable; full verification deferred until ready_for_review; not mergeable'),
        profile: focused ? 'draft-focused' : 'draft', targets: ['js'], macos: false, darwinWheels: false,
        maintenanceChanges: focused ? maintenanceChanges : null,
        focusedChanges: focused ? focusedChanges : null, focusedTests: focused ? focusedTests : null};
    }
  }
  if (event !== 'pull_request') {
    const result = full(failure ? `Full core verification: ${failure}` : `Full core verification selected for ${event}`);
    // Preserve the existing explicit opt-in for an on-demand working branch.
    if (event === 'workflow_dispatch') result.macos = nativeMacos;
    return result;
  }
  if (failure) return full(`Diff unavailable: ${failure}`);
  if (!Array.isArray(paths) || !paths.length || !paths.every(validPath)) return full('Empty or invalid change inventory');
  if (docsOnly) return docs();
  if (eligibleMaintenance(paths, maintenanceChanges)) return {...full('Reviewed maintenance files: lint and spec required; runtime and proof families not applicable'),
    profile: 'maintenance', targets: ['js'], macos: false, darwinWheels: false, maintenanceChanges};
  if (focusedTests && focusedPaths && eligibleFocusedChanges(focusedPaths, focusedChanges!)) {
    try { validateFocusedTests(focusedPaths, focusedChanges!, focusedTests); }
    catch { return full('Invalid focused test family inventory'); }
    return {...full('Reviewed fixed-request tests: execute changed files and owning JS family; unrelated runtime/proof families not applicable'),
      profile: 'focused-tests', targets: ['js'], macos: false, darwinWheels: false, maintenanceChanges, focusedChanges, focusedTests};
  }
  // No changed file leaves the reviewed tooling roots, so no product family
  // can observe the change. Any other path keeps the complete selection.
  if (toolingOnly(paths)) return {...full('Proof tooling only: admission, lint, specification and proof jobs required; product families not applicable'),
    profile: 'tooling', targets: ['js'], macos: false, darwinWheels: false};
  // The existing macOS workload and wheel selectors still decide those jobs;
  // a change that selects either keeps the complete selection.
  if (!paths.some(coreTargetInput)) {
    const result = full('No Core target input directory changed: PR core uses JS; full targets run on main integration');
    if (!result.macos && !result.darwinWheels) return {...result, targets: ['js']};
  }
  if (targetSensitiveDiff) return full('Target-specific syntax or runtime boundary changed');
  if (moonTests && moonGraphCandidate(paths)) {
    try { validateMoonTestPlan(moonTests); }
    catch { return full('Invalid compiler-owned Moon test plan'); }
    return {...full('Compiler package reverse dependencies select test execution; whole checks and original Native profiles/product/proof owners remain required'), moonTests};
  }
  if (moonGraphFailure) return full(`Moon dependency discovery unavailable: ${moonGraphFailure}`);
  const path = paths.find(path => sensitive.test(path) || !reviewedPortableFiles.has(path));
  if (path) {
    const owners = nonMoonRequirements(paths).map(owner => owner.name);
    return full(`Target-sensitive or unclassified input: ${path}${owners.length ? `; retained owners: ${owners.join(', ')}` : ''}`);
  }
  return {...full(''), targets: ['js'], macos: false, darwinWheels: false,
    reason: 'Reviewed portable paths: PR core uses JS; full targets run on main integration; optional macOS can be requested manually'};
}
function eligibleMaintenance(paths: readonly string[], changes: ChangeInventory | null | undefined) {
  return eligibleModifications(paths, changes, maintenance);
}
function eligibleDocumentation(paths: readonly string[], changes: ChangeInventory | null | undefined) {
  return eligibleModifications(paths, changes, documentation);
}
function eligibleModifications(paths: readonly string[], changes: ChangeInventory | null | undefined, inventory: ReadonlySet<string>) {
  return paths.length > 0 && paths.every(path => inventory.has(path))
    && new Set(paths).size === paths.length && Array.isArray(changes) && changes.length === paths.length
    && changes.every((entry, index) => entry && Object.keys(entry).sort().join(',') === 'after,before,path'
      && entry.path === paths[index] && [entry.before, entry.after].every(identity => identity
        && Object.keys(identity).sort().join(',') === 'mode,object'
        && identity.mode === '100644' && sha.test(identity.object) && identity.object !== '0'.repeat(40))
      && entry.before.object !== entry.after.object);
}
// Existing reviewed profiles compose by union: lint/spec plus the owning
// focused family. Every path and original Git identity must be accounted for;
// an unknown path or structural maintenance edit still falls back to full.
function partitionFocusedPaths(paths: readonly string[], maintenanceChanges: ChangeInventory | null) {
  const focused = paths.filter(path => focusedPattern.test(path));
  const lightweight = paths.filter(path => maintenance.has(path));
  if (!focused.length || focused.length + lightweight.length !== paths.length ||
      (lightweight.length ? !eligibleMaintenance(lightweight, maintenanceChanges) : maintenanceChanges !== null)) return null;
  return focused;
}

export function validateSelection(value: unknown): Selection {
  const selection = value as Selection;
  assert.deepEqual(Object.keys(selection ?? {}).sort(), ['schema', 'targets', 'macos', 'darwinWheels', 'reason',
    'profile', 'event', 'paths', 'maintenanceChanges', 'focusedChanges', 'focusedTests',
    ...(Object.hasOwn(selection ?? {}, 'moonTests') ? ['moonTests'] : [])].sort(), 'Invalid selection fields');
  assert.equal(selection?.schema, 'actql-ci-targets/0.1');
  assert.deepEqual(selection.targets, selection.targets?.length === 1 ? ['js'] : all);
  assert.equal(typeof selection.macos, 'boolean');
  assert.equal(typeof selection.darwinWheels, 'boolean');
  assert(typeof selection.reason === 'string' && selection.reason.trim());
  assert(['full', 'documentation', 'maintenance', 'tooling', 'focused-tests', 'draft', 'draft-focused'].includes(selection.profile), 'Invalid selection profile');
  assert(typeof selection.event === 'string' && selection.event.length, 'Missing selection event');
  assert(Array.isArray(selection.paths) && selection.paths.every(validPath), 'Invalid selection paths');
  if (Object.hasOwn(selection, 'moonTests')) {
    assert.equal(selection.profile, 'full'); assert.equal(selection.event, 'pull_request');
    assert.deepEqual(selection.targets, all);
    assert(moonGraphCandidate(selection.paths)); validateMoonTestPlan(selection.moonTests!);
  }
  if (selection.profile === 'documentation') assert(['pull_request', 'push'].includes(selection.event), 'Documentation requires a PR or main push');
  else if (selection.profile !== 'full') assert.equal(selection.event, 'pull_request', 'Narrow selection requires a PR event');
  const focused = ['focused-tests', 'draft-focused'].includes(selection.profile);
  if (['documentation', 'maintenance'].includes(selection.profile)) {
    assert((selection.profile === 'documentation' ? eligibleDocumentation : eligibleMaintenance)(selection.paths, selection.maintenanceChanges), 'Invalid reviewed modification inventory');
    assert.deepEqual(selection.targets, ['js']);
    assert.equal(selection.macos, false);
  } else if (!focused) assert.equal(selection.maintenanceChanges, null, 'Unexpected maintenance inventory');
  if (selection.profile === 'tooling') {
    assert(toolingOnly(selection.paths), 'Tooling profile requires changes confined to the tooling roots');
    assert.deepEqual(selection.targets, ['js']);
  }
  if (selection.profile.startsWith('draft')) {
    assert.equal(selection.event, 'pull_request', 'Draft profile requires a PR event');
    assert.deepEqual(selection.targets, ['js']);
    assert.equal(selection.macos, false);
  }
  if (focused) {
    const focusedPaths = partitionFocusedPaths(selection.paths, selection.maintenanceChanges);
    assert(focusedPaths, 'Invalid focused/maintenance path inventory');
    validateFocusedTests(focusedPaths, selection.focusedChanges!, selection.focusedTests!);
    assert.deepEqual(selection.targets, ['js']);
    assert.equal(selection.macos, false);
  } else {
    assert.equal(selection.focusedChanges, null, 'Unexpected focused change inventory');
    assert.equal(selection.focusedTests, null, 'Unexpected focused family');
  }
  if (selection.profile !== 'full' || selection.targets.length === 1) {
    assert.equal(selection.darwinWheels, false);
    assert.equal(selection.macos, false);
  } else {
    const nonPR = selection.event !== 'pull_request';
    if (nonPR || !selection.paths.length || selection.paths.some(darwinWheelInput)) {
      assert.equal(selection.darwinWheels, true);
    }
    if (!nonPR && (!selection.paths.length || selection.paths.some(darwinWorkloadInput))) {
      assert.equal(selection.macos, true);
    }
  }
  if (selection.event !== 'pull_request' && selection.profile === 'full') {
    assert.deepEqual(selection.targets, all, 'Non-PR targets must remain full');
    if (selection.event !== 'workflow_dispatch') assert.equal(selection.macos, true);
  }
  return selection;
}
type GateContext = {event?: string; sourceRevision?: string; draft?: boolean | null; pythonPackageVersion?: string};

function verifySelectedJobs(plan: CiPlan, needs: GateResults, {event, sourceRevision, pythonPackageVersion}: GateContext) {
  assert.deepEqual(Object.keys(plan ?? {}).sort(), ['selection', 'sourceRevision'], 'Invalid plan envelope');
  assert(sha.test(sourceRevision!) && plan.sourceRevision === sourceRevision, 'Selection belongs to another checkout');
  const selection = validateSelection(plan.selection);
  assert.equal(selection.event, event, 'Selection belongs to another event');
  assert.deepEqual(Object.keys(needs ?? {}).sort(), [...gateJobs].sort(), 'Incomplete gate dependency inventory');
  const lines = [];
  for (const name of gateJobs) {
    const required = gateJobRequired(selection, name);
    const expected = required ? 'success' : 'skipped';
    assert.equal(needs[name]?.result, expected, `${name}: expected ${expected}`);
    if (name === 'python-wheels' && required) {
      const preparationOnly = pythonWheelPreparationOnly(selection, pythonPackageVersion);
      const selected = pythonWheelMatrix(selection, pythonPackageVersion).include;
      assert.equal(needs[name]!.outputs?.['linux-prepared'] ?? '', preparationOnly ? sourceRevision : '',
        `${name} (linux-x64 preparation): missing, foreign or unexpected preparation result`);
      for (const row of wheelPlatforms) {
        const requiredRevision: string | undefined = !preparationOnly && selected.includes(row) ? sourceRevision : '';
        assert.equal(needs[name]!.outputs?.[row.platform] ?? '', requiredRevision,
          `${name} (${row.platform}): missing, foreign or unexpected acceptance result`);
      }
    }
    lines.push(`${required ? 'PASS' : 'NOT APPLICABLE'} ${name}: ${required ? 'required job completed' : selection.reason}`);
  }
  return {selection, lines};
}

export function verifyGate(plan: CiPlan, needs: GateResults, context: GateContext) {
  const {selection, lines} = verifySelectedJobs(plan, needs, context);
  assert(context.draft !== true && !selection.profile.startsWith('draft'),
    'Draft preparation is not merge verification: awaiting ready_for_review to execute normal required coverage');
  return lines;
}

function verifyDraftPreparation(plan: CiPlan, needs: GateResults, context: GateContext) {
  const {selection, lines} = verifySelectedJobs(plan, needs, context);
  assert(context.event === 'pull_request' && context.draft === true && selection.profile.startsWith('draft'),
    'Draft preparation requires the current Draft PR selection');
  return ['Draft preparation passed. Required merge verification runs when the PR is marked Ready.', ...lines];
}

export function readChanges(payload: GitHubEvent | null, git: GitRead = args => execFileSync('git', args,
  {encoding: 'utf8', maxBuffer: 32 * 1024 * 1024}), {baseRevision = null}: {baseRevision?: string | null} = {}) {
  const base = baseRevision ?? payload?.pull_request?.base?.sha;
  assert.match(base ?? '', /^[0-9a-f]{40}$/u, 'Missing PR base SHA');
  const head = git(['rev-parse', 'HEAD']).trim();
  assert.match(head, /^[0-9a-f]{40}$/u, 'Missing tested checkout SHA');
  // No rename detection: both deleted old and added new paths stay visible.
  // Local Git has no REST changed-files cap. The checkout is the PR merge tree.
  const output = git(['diff', '--no-renames', '--name-only', '-z', base!, head, '--']);
  assert(output === '' || output.endsWith('\0'), 'Truncated change inventory');
  const patch = git(['diff', '--no-renames', '--unified=0', base!, head, '--']);
  const changedLines = patch.split('\n').filter(line => /^[+-](?![+-])/u.test(line)).join('\n');
  const paths = output.split('\0').filter(Boolean);
  let maintenanceChanges: ChangeInventory | null = null, focusedChanges: ChangeInventory | null = null,
    focusedTests: FocusedTestPlan | null = null, structuralChange = false;
  const focusedPaths = paths.filter(path => focusedPattern.test(path));
  const lightweightPaths = paths.filter(path => maintenance.has(path) || documentation.has(path));
  const reviewedOnly = paths.length > 0 && focusedPaths.length + lightweightPaths.length === paths.length;
  if (reviewedOnly) {
    const changes = readModificationIdentities(paths, base!, head, git);
    const focused = changes.filter(change => focusedPattern.test(change.path));
    const lightweight = changes.filter(change => maintenance.has(change.path));
    if (focusedPaths.length && eligibleFocusedChanges(focusedPaths, focused) &&
        (!lightweightPaths.length || eligibleMaintenance(lightweightPaths, lightweight))) {
      focusedTests = readFocusedTests(focusedPaths, focused, git);
      if (focusedTests) {
        focusedChanges = focused;
        maintenanceChanges = lightweightPaths.length ? lightweight : null;
      } else structuralChange = true;
    } else if (!focusedPaths.length && (eligibleDocumentation(paths, changes) || eligibleMaintenance(paths, changes))) maintenanceChanges = changes;
    else structuralChange = true;
  }
  const boundary = /\b(?:extern|supported_targets|targets|native-stub|unsafe|malloc|realloc|sizeof)\b|\b(?:free|release|retain|dispose|cleanup)\s*\(|#(?:cfg|external|borrow|owned)\b|\btarget\s*=|\b\w*(?:cid|sha256|canonical|preimage|hash)\w*\b/iu;
  // A registered filename must not hide a symlink, executable-mode change,
  // addition or deletion. Inspect Git headers as well as changed source text.
  let targetSensitiveDiff = structuralChange || /^(?:old mode|new mode|new file mode|deleted file mode) /mu.test(patch) || boundary.test(changedLines);
  // A body-only edit under an unchanged target/ownership annotation still
  // affects that target. Check both versions; new/deleted source is full.
  for (const path of paths.filter(path => path.startsWith('src/') && path.endsWith('.mbt'))) {
    try {
      targetSensitiveDiff ||= [base, head].some(revision => boundary.test(git(['show', `${revision}:${path}`])));
    } catch { targetSensitiveDiff = true; }
  }
  const darwinWorkflowChanges = paths.includes(ciWorkflow) ? readDarwinWorkflowChanges(base!, head, git) : null;
  return {paths, targetSensitiveDiff, maintenanceChanges, focusedChanges, focusedTests, head, darwinWorkflowChanges};
}

function readModificationIdentities(paths: readonly string[], base: string, head: string, git: GitRead): ChangeInventory {
  // Both events admit the same complete Git modification identities. Additions,
  // deletions, renames, aliases and mode changes cannot become prose-only.
  const raw = git(['diff', '--no-renames', '--raw', '--no-abbrev', '-z', base, head, '--']);
  assert(raw.endsWith('\0'), 'Truncated raw change inventory');
  const records = raw.slice(0, -1).split('\0');
  assert(records.length === paths.length * 2, 'Incomplete raw change inventory');
  const changes = [];
  for (let index = 0; index < records.length; index += 2) {
    const match = /^:(\d{6}) (\d{6}) ([0-9a-f]{40}) ([0-9a-f]{40}) ([A-Z][0-9]*)$/u.exec(records[index]);
    assert(match && records[index + 1] === paths[index / 2], 'Invalid raw change inventory');
    const [, beforeMode, afterMode, beforeObject, afterObject, status] = match;
    changes.push({path: records[index + 1], before: {mode: beforeMode, object: beforeObject},
      after: {mode: afterMode, object: afterObject}});
    if (!(focusedPattern.test(records[index + 1]) ? ['A', 'M'].includes(status) : status === 'M')) changes[index / 2].before.mode = 'unsupported';
    // Packed consumers execute this exact Quickstart. Prose is independent;
    // changed/removed executable blocks require their normal product owners.
    if (records[index + 1] === 'docs/development.md' && status === 'M') {
      try {
        assert.deepEqual(readmeQuickstart(git(['show', beforeObject])),
          readmeQuickstart(git(['show', afterObject])));
      } catch { changes[index / 2].before.mode = 'unsupported'; }
    }
  }
  return changes;
}
// Exactly the event's endpoints, never a previous successful run or ancestor.
// --no-renames retains both sides of renames and deletions. Failure is handled
// by the caller as an unknown diff, which requires the complete deep campaign.
export function readPushChanges(payload: GitHubEvent, testedRevision: string, git: GitRead = args => execFileSync('git', args,
  {encoding: 'utf8', maxBuffer: 32 * 1024 * 1024})) {
  assert.equal(payload.ref, 'refs/heads/main', 'Not a main push');
  assert(sha.test(testedRevision), 'Missing tested revision');
  assert.equal(payload.after, testedRevision, 'Different pushed revision');
  assert(sha.test(payload.before ?? '') && !/^0+$/u.test(payload.before!), 'Unavailable push base');
  assert.equal(git(['rev-parse', 'HEAD']).trim(), testedRevision, 'Different tested checkout');
  const output = git(['diff', '--no-renames', '--name-only', '-z', payload.before!, testedRevision, '--']);
  assert(output === '' || output.endsWith('\0'), 'Truncated push change inventory');
  const paths = output.split('\0').filter(Boolean);
  assert(paths.every(validPath), 'Malformed push change inventory');
  const maintenanceChanges = paths.length && paths.every(path => documentation.has(path))
    ? readModificationIdentities(paths, payload.before!, testedRevision, git) : null;
  return {paths, maintenanceChanges};
}
function sourcePythonPackageVersion() {
  const original = execFileSync('git', ['show', 'HEAD:package.json'], {encoding: 'utf8'});
  return releaseVersion(JSON.parse(original).version).version;
}

async function main() {
  if (process.argv[2] === 'gate') {
    const event = process.env.GITHUB_EVENT_NAME;
    const draft = pullRequestDraft(event, event === 'pull_request'
      ? JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH!, 'utf8')) : null);
    // Match the job's display name so a Draft result cannot publish the
    // required Ready/main check. Both modes validate the exact tested selection.
    const verify = draft === true ? verifyDraftPreparation : verifyGate;
    const pythonPackageVersion = sourcePythonPackageVersion();
    if (requiresPairedPythonWheels(pythonPackageVersion)) {
      assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], {encoding: 'utf8'}).trim(),
        process.env.GITHUB_SHA, 'Unexpected tested checkout for the paired Python release');
    }
    const lines = verify(readCiInput('CI_PLAN') as CiPlan, readCiInput('RESULTS') as GateResults,
      {event, sourceRevision: process.env.GITHUB_SHA, draft, pythonPackageVersion});
    console.log(lines.join('\n'));
    if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, lines.join('\n') + '\n');
    return;
  }
  assert(!process.argv[2] || ['moon-graph-candidate', 'documentation-candidate'].includes(process.argv[2]), 'Usage: ci-targets.mjs [gate|moon-graph-candidate|documentation-candidate]');
  const draft = pullRequestDraft(process.env.GITHUB_EVENT_NAME,
    process.env.GITHUB_EVENT_NAME === 'pull_request'
      ? JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH!, 'utf8')) : null);
  let changes: ReviewedChanges = {paths: []}, failure: string | null = null;
  if (process.env.GITHUB_EVENT_NAME === 'pull_request') {
    try { changes = readChanges(JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH!, 'utf8'))); }
    catch (error) { failure = (error as Error).message; }
  }
  if (process.env.GITHUB_EVENT_NAME === 'push') {
    const payload = JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH!, 'utf8'));
    assert.equal(payload.ref, 'refs/heads/main', 'Not a main push');
    assert.equal(payload.after, process.env.GITHUB_SHA, 'Different pushed revision');
    try { changes = readPushChanges(payload, process.env.GITHUB_SHA!); }
    catch (error) { failure = (error as Error).message; changes = {paths: []}; }
  }
  if (process.argv[2] === 'documentation-candidate') {
    const required = !failure && ['pull_request', 'push'].includes(process.env.GITHUB_EVENT_NAME!) && draft !== true &&
      eligibleDocumentation(changes.paths, changes.maintenanceChanges);
    appendFileSync(process.env.GITHUB_OUTPUT!, `required=${required}\n`);
    return;
  }
  const candidate = process.env.GITHUB_EVENT_NAME === 'pull_request' && draft === false && !failure &&
    !changes.targetSensitiveDiff && moonGraphCandidate(changes.paths);
  if (process.argv[2] === 'moon-graph-candidate') {
    appendFileSync(process.env.GITHUB_OUTPUT!, `required=${candidate}\n`);
    return;
  }
  let moonTests: MoonTestPlan | null = null, moonGraphFailure: string | null = null;
  if (candidate) {
    try {
      const payload = JSON.parse(readFileSync(process.env.GITHUB_EVENT_PATH!, 'utf8'));
      moonTests = readMoonTestPlan(changes.paths, payload.pull_request.base.sha);
    } catch (error) { moonGraphFailure = (error as Error).message; }
  }
  const selected = validateSelection(selectTargets(changes.paths, {event: process.env.GITHUB_EVENT_NAME, draft,
    mainIntegration: process.env.GITHUB_EVENT_NAME === 'push' ||
      process.env.GITHUB_EVENT_NAME === 'workflow_dispatch' && process.env.GITHUB_REF === 'refs/heads/main',
    nativeMacos: process.env.NATIVE_MACOS === 'true', failure, targetSensitiveDiff: changes.targetSensitiveDiff,
    maintenanceChanges: changes.maintenanceChanges,
    focusedChanges: changes.focusedChanges, focusedTests: changes.focusedTests, moonTests, moonGraphFailure,
    darwinWorkflowChanges: changes.darwinWorkflowChanges}));
  const sourceRevision = execFileSync('git', ['rev-parse', 'HEAD'], {encoding: 'utf8'}).trim();
  assert(sha.test(sourceRevision) && sourceRevision === process.env.GITHUB_SHA, 'Unexpected tested checkout');
  const plan = {sourceRevision, selection: selected};
  const pythonPackageVersion = sourcePythonPackageVersion();
  const wheelMatrix = pythonWheelMatrix(selected, pythonPackageVersion);
  const preparationOnly = pythonWheelPreparationOnly(selected, pythonPackageVersion);
  const pairedWheelRelease = requiresPairedPythonWheels(pythonPackageVersion) && !preparationOnly
    && wheelMatrix.include.length === wheelPlatforms.length;
  appendFileSync(process.env.GITHUB_OUTPUT!, `targets=${JSON.stringify(selected.targets)}\nmacos=${selected.macos}\nprofile=${selected.profile}\nmoon_test_selection=${Boolean(selected.moonTests)}\ndeep_proofs=${deepProofRequired(selected)}\npython_wheels=${wheelMatrix.include.length > 0}\npython_wheel_matrix=${JSON.stringify(wheelMatrix)}\npython_runtime_only=${preparationOnly}\npython_wheel_pair=${pairedWheelRelease}\nplan=${JSON.stringify(plan)}\n`);
  console.log(JSON.stringify(selected, null, 2));
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY,
    `Job profile: ${selected.profile}\n\nCore targets when selected: ${selected.targets.join(', ')}\n\nNative macOS workloads: ${selected.macos ? 'required' : 'not applicable for this run'}\n\n${preparationOnly ? "Python runtime preparation" : "Python wheel acceptance"}: ${wheelMatrix.include.map(row => row.platform).join(", ") || "not selected"}\n\n${selected.reason}\n\nDeep proof campaigns: ${deepProofRequired(selected) ? "required" : "not applicable to changed inputs"}.\n\nUnselected families produce no execution evidence. Selected proof campaigns retain all three targets.\n`);
}
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) await main();
