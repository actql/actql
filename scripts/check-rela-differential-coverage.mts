import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import {fileURLToPath} from 'node:url';
import {registeredDuckdbRelAOperations} from './rela-physical-capabilities.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const manifestPath = process.env.ACTQL_RELA_DIFFERENTIAL_MANIFEST
  ? path.resolve(process.env.ACTQL_RELA_DIFFERENTIAL_MANIFEST)
  : path.join(root, 'docs/reviews/2026-09-23-rela-differential-coverage.json');
const normativePath = path.join(
  root,
  'docs/reviews/2026-09-18-local-compute-coverage.json',
);

type Evidence = {path?: string; fixture?: string; role?: string};
type Operation = {operation: string; support: string; reason?: string; scope?: string;
  observations?: string[]; evidence?: Evidence[]};
export type DifferentialManifest = {version: string; normative_inventory: string;
  operations?: Operation[]; publication_evidence?: Evidence & {observations?: string[]};
  required_observations?: string[]};
type NormativeManifest = {operations: {operation: string}[]};

const readJson = <T,>(file: string): T => JSON.parse(fs.readFileSync(file, 'utf8'));
const manifest = readJson<DifferentialManifest>(manifestPath);
const normative = readJson<NormativeManifest>(normativePath);
const errors: string[] = [];
const fail = (message: string) => errors.push(message);
const allowedSupport = new Set(['overlap', 'no_registered_overlap']);
const source = (relative: string) => fs.readFileSync(path.join(root, relative), 'utf8');
const localCapability = source('src/connectors/local/compute.mbt')
  .split('pub fn local_managed_sequence_supported(')[1]
  ?.split('pub fn[T] execute_local_managed_fixed_compute(')[0] ?? '';
const localBodies = new Map([
  ['filter', 'Filter('], ['select', 'Select('], ['rename', 'Select('],
  ['drop', 'Select('], ['derive', 'SnapshotMap('],
  ['sort', 'StableSort('], ['take', 'Limit('], ['top_k', 'TopK('],
  ['top_k_by', 'PartitionedTopK('], ['row_window', 'WindowStep('],
  ['window_group', 'WindowStep('], ['lag', 'Lag('],
  ['watermark_rows', 'Watermark('], ['pivot', 'Pivot('],
  ['unpivot', 'Unpivot('], ['json_pick', 'JsonPick('],
  ['unnest', 'Unnest('], ['join', 'JoinStep('], ['nest', 'NestStep('],
  ['group', 'Groups('], ['distinct', 'DistinctRows'],
  ['dedupe_rows', 'DedupeRows'], ['assert_rows', 'AssertAll('],
  ['append', 'AppendStep('], ['values', 'ValuesStep('],
  ['except', 'SetStep('], ['intersect', 'SetStep('],
  ['cross_join', 'CrossJoinStep('], ['analytic', 'AnalyticRows('],
]);
const localRegisteredOperations = new Set<string>();
for (const entry of normative.operations) {
  const marker = localBodies.get(entry.operation);
  if (!marker || !localCapability.includes(marker)) {
    fail(`${entry.operation}: missing registered Local implementation branch`);
  } else {
    localRegisteredOperations.add(entry.operation);
  }
}

// Read the physical compiler's accepted bodies, not the differential manifest.
// A new DuckDB branch must therefore acquire differential evidence in CI.
const duckdbRegisteredOperations = registeredDuckdbRelAOperations({
  takeCompiler: source('src/connectors/duckdb/adapter/managed_take_query.mbt'),
  nativeQuery: source('src/connectors/duckdb/adapter/native_query.mbt'),
  fixedQuery: source('src/connectors/duckdb/adapter/fixed_query.mbt'),
}, fail);
const expectedOverlap = new Set(
  [...localRegisteredOperations].filter(
    operation => duckdbRegisteredOperations.has(operation),
  ),
);
const requiredRoles: ((role: string) => boolean)[] = [
  role => role.includes('independent_expectation'),
  role => role.includes('canonical_comparison') || role.includes('all_placements'),
];

if (manifest.version !== 'actql-rela-differential-coverage/0.1') {
  fail(`unexpected manifest version: ${manifest.version}`);
}
if (manifest.normative_inventory !==
  'docs/reviews/2026-09-18-local-compute-coverage.json') {
  fail('manifest must bind the normative RelA inventory');
}

const normativeNames = normative.operations.map(entry => entry.operation);
const entries = manifest.operations ?? [];
const names = entries.map(entry => entry.operation);
if (new Set(names).size !== names.length) fail('operation entries must be unique');
if (names.length !== normativeNames.length ||
  normativeNames.some((name, index) => names[index] !== name)) {
  fail('operation entries must exactly preserve the normative RelA order');
}

const observed = new Set<string>();
for (const entry of entries) {
  const label = entry.operation;
  if (!allowedSupport.has(entry.support)) {
    fail(`${label}: invalid support classification`);
    continue;
  }
  const expected = expectedOverlap.has(label) ? 'overlap' : 'no_registered_overlap';
  if (entry.support !== expected) {
    fail(`${label}: expected ${expected}, found ${entry.support}`);
  }
  if (entry.support === 'no_registered_overlap') {
    if (typeof entry.reason !== 'string' || entry.reason.length < 20) {
      fail(`${label}: non-overlap requires a specific reason`);
    }
    if (entry.evidence !== undefined || entry.observations !== undefined) {
      fail(`${label}: non-overlap must not claim differential evidence`);
    }
    continue;
  }
  if (typeof entry.scope !== 'string' || entry.scope.length < 20) {
    fail(`${label}: overlapping scope must be explicit`);
  }
  const observations = entry.observations ?? [];
  if (observations.length === 0 || new Set(observations).size !== observations.length) {
    fail(`${label}: observations must be nonempty and unique`);
  }
  for (const observation of observations) observed.add(observation);
  const evidence = entry.evidence ?? [];
  if (evidence.length < 2) fail(`${label}: at least two implementations are required`);
  const roles = evidence.map(item => item.role ?? '');
  for (const required of requiredRoles) {
    if (!roles.some(required)) fail(`${label}: required differential role is missing`);
  }
  for (const item of evidence) {
    const file = path.join(root, item.path ?? '');
    if (!item.path || !fs.existsSync(file)) {
      fail(`${label}: missing evidence file ${item.path}`);
      continue;
    }
    if (typeof item.fixture !== 'string' || item.fixture.length === 0 ||
      !fs.readFileSync(file, 'utf8').includes(item.fixture)) {
      fail(`${label}: missing fixture ${item.fixture} in ${item.path}`);
    }
    if (typeof item.role !== 'string' || item.role.length === 0) {
      fail(`${label}: evidence role is required`);
    }
  }
}

const publication = manifest.publication_evidence ?? {};
const publicationPath = path.join(root, publication.path ?? '');
if (!publication.path || !fs.existsSync(publicationPath) ||
  typeof publication.fixture !== 'string' ||
  !fs.readFileSync(publicationPath, 'utf8').includes(publication.fixture)) {
  fail('publication evidence must name an executed standard Host fixture');
}
for (const observation of publication.observations ?? []) observed.add(observation);

const requiredObservations = manifest.required_observations ?? [];
if (new Set(requiredObservations).size !== requiredObservations.length) {
  fail('required observations must be unique');
}
for (const observation of requiredObservations) {
  if (!observed.has(observation)) fail(`missing observation coverage: ${observation}`);
}

if (errors.length > 0) {
  for (const error of errors) console.error(error);
  process.exitCode = 1;
} else {
  console.log(
    `RelA differential coverage: ${entries.length} classified, ` +
    `${expectedOverlap.size} overlapping operations gated.`,
  );
}
