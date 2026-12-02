import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {readFile, writeFile, copyFile, symlink, unlink, readlink, mkdir, mkdtemp, readdir, rm, glob, lstat} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {join, dirname} from 'node:path';
import {pathToFileURL} from 'node:url';
import {parse} from 'yaml';
import {parse as parseJavaScript} from 'acorn';
import {packedRecordApprovalInvocation} from './record-approval-ci-input.mjs';
import {gateJobs, gateJobRequired, selectTargets, verifyGate} from './ci-targets.mjs';
import {mockWorkflowMetrics as installedMockWorkflowMetrics} from './health-monitor-adapters.mjs';
import {packedReadmeCases, packedCompositionCases} from './test-packed-readme-workflows.mjs';
import {packedEffectControlCases, assertMockEffectControlOutcome} from './packed-mock-effect-controls.mjs';
import {nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
import {packedModelControlPhases} from './packed-model-controls.mjs';
import {twoModelDealReviewFiles, twoModelWholeDealReviewFiles, twoModelJoinedWholeDealReviewFiles, twoModelJoinedInputsDealReviewFiles} from './fixtures/deal-review-two-models.mjs';
import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';
import {createCommandEvidence, checkCommandEvidenceUpload} from './packed-query-evidence.mjs';
import {nativeCoreScopedChildEnvironment} from './native-core-test-selection.mjs';
import {projectFileStoreRows101, projectFileStoreMembers17,
  projectFileStoreInventoryAcceptance} from './fixtures/project-file-store-inventory-cases.mjs';
import {packedDependencyBoundaryCases, packedDependencyBoundaryPhases} from './packed-project-dependency-boundary.mjs';
import {packedProjectFileStoreInventoryCases,
  runPackedProjectFileStoreInventory} from './packed-project-file-store-inventory.mjs';
import {readWholeResults, checkJoinedSourceRows, readJoinedWholeResults, assertRecordWorkflowWork} from '../adapters/host-node/fixtures/work-observation.fixture.mjs';

import type {TestContext} from 'node:test';

type WorkflowStep = {name?: string; id?: string; uses?: string; run: string; if: string;
  with: Record<string, string>; env?: Record<string, string>; 'continue-on-error'?: boolean};
type Workflow = {jobs: Record<string, {steps: WorkflowStep[]; needs: string[]; env?: Record<string, string>;
  if: string; strategy: {'fail-fast'?: boolean; matrix: {node: string[]}}}>};
type ReportMetric = Parameters<NonNullable<Parameters<typeof installedMockWorkflowMetrics>[0]['onMetric']>>[0];
type FixturePhase = 'capture' | 'approve' | 'saved' | 'large-row-capture' | 'large-row-saved';
type Budget = {requested: string | number; remaining: string | number; policy?: string; requestedIsLowerBound?: boolean};
type BudgetDiagnostic = {kind: string; code?: string; phase?: string; task?: number; step?: number; dimension?: string; workLimit?: number; controlWorkLimit?: number; budget?: Budget};
type CatalogData = {connections: Record<string, {data: readonly unknown[]}>};
type MockConfig = {mock: {answers: Record<string, string>}};
type FixtureRow = {id: unknown; name: unknown; account_id?: unknown};
type MockRows = {salesforce: {Account: {rows: FixtureRow[]}; Opportunity: {rows: FixtureRow[]}};
  snowflake: {usage_30d: {rows: FixtureRow[]}}; drive: {files: {rows: FixtureRow[]}}};
type JoinedAnswer = {confirmed?: boolean; changed?: boolean; level?: string};
type ProgramFixture = {stages: {id: string; from?: unknown; inputs: Record<string, {connector?: string}>;
  steps: {infer?: {input: Record<string, unknown>; contract: string}; join?: {with: string; select: Record<string, string>}}[];
  results: Record<string, {fields: string[]}>}[]; results: Record<string, unknown>};

type CommandOptions = {cwd: string; env?: NodeJS.ProcessEnv; timeout?: number; name: string; limits?: unknown};
type Command = (executable: string, args: readonly string[], options: CommandOptions) => unknown;
type Timing = {wallNs: number; cpuUserUs: number; cpuSystemUs: number; startedAt: string;
  endedAt: string; complete: boolean; scope: string};
type ObservationFile = {phase?: string; pid?: number; submits?: number; completed?: boolean; firstClose?: {state?: string; returned?: boolean};
  complete?: boolean; pending?: unknown; [property: string]: unknown};
type RunPhase = {phase: string; status?: string; completed?: boolean; exitCode?: number;
  actual?: ObservationFile; partialObservation?: ObservationFile; partialObservationUnavailable?: unknown;
  progressObservation?: ObservationFile; progressObservationUnavailable?: unknown; firstClose?: unknown;
  largeRowUnexecutedReason?: string; unexecutedReason?: string};
type ReportCase = RunPhase & {case?: string; template?: string; variant?: string; mode?: string};
type RowControls = {collection: ReportCase[]; projectFiles: ReportCase[]; cases: ReportCase[];
  account: ReportCase; acquiredSerialization: {complete: boolean}; controls: ReportCase[];
  dependencyBoundaries: {complete: boolean; cases: ReportCase[]}; complete: boolean};
type RunnerPreparation = {consumer: string; manifest?: unknown; manifestPath?: string};
type RunnerSharedInput = {prepared: RunnerPreparation; root: string; repository: string; command: Command; cleanup: unknown[]};
type RunnerReportInput = RunnerSharedInput & {report: RowControls};
type RunnerRecordInput = RunnerSharedInput & {records: ReportCase[]; failures: unknown[]};
type RunCollectionPhase = (input: {collection: string; command: Command; record: RunPhase; capturePid?: number | null}) => Promise<unknown>;
type InjectedRunnerPorts = Record<string, unknown> & {
  runAcquiredSerializationConsumer?(input: RunnerReportInput): unknown;
  runPackedAccountControls?(input: RunnerReportInput): unknown;
  runPackedProjectFileStoreInventory?(input: RunnerReportInput): unknown;
  runPackedDependencyBoundaries?(input: RunnerReportInput): unknown;
  runPackedModelControls?(input: RunnerRecordInput): unknown;
  runMockEffectControls?(input: RunnerRecordInput): unknown;
  runCollectionConsumer?(input: RunnerReportInput): unknown;
  runProjectFileJoinConsumer?(input: RunnerReportInput): unknown;
  runReadmeCases?(input: RunnerReportInput & {cases?: ReportCase[]}): unknown;
  runControl?(input: RunnerSharedInput & {record: ReportCase}): unknown;
  prepareHealthPackages?(options: {normalLifecycle?: boolean}): unknown;
  verifyNodeBenchmarkPackages?(manifest: unknown, manifestPath: string, actual: unknown): unknown;
  mockWorkflowMetrics?(input: {prepared: RunnerPreparation; template: string; variant: string; onMetric(metric: {samples: {completed: boolean; verified: boolean}[]}): unknown}): unknown;
  command?: Command; execute?: Command; isAbsolute?(value: string): boolean;
};
type Save = (path: string, value: unknown) => unknown;
type Span = (name: string, action: () => unknown) => unknown;
type CollectionOpen = {stateDir: string; installation: {
  requestMemory: {retainedBytes: number; executionBytes: number};
  authorization: {observe(event: string, value: unknown): void}; [key: string]: unknown}};
type CollectionPorts = Record<string, unknown> & {
  open?: (options: CollectionOpen) => unknown;
  save?: Save; span?: Span; getSubmissionOutcome?(value: unknown): unknown;
  getSubmissionInput?(value: unknown): unknown; getSubmissionAttempt?(value: unknown): unknown;
};
type CollectionTiming = {pid: number; complete: boolean; firstClose: string; phases: Timing[];
  firstFailedStep?: string; diagnosticErrors?: unknown[]};
type FixtureOutput = {ref?: unknown; resultName?: string; complete?: boolean; disposition?: string; rows?: number | object[]; submits?: number; expectedRefusal?: string};
type CollectionReport = {
  cases?: FixtureOutput[]; submits?: number; phase?: string; firstClose?: string; pid?: number;
  firstFailedStep?: string; complete?: boolean; originalProgramsRemovedAfterFirstClose?: number;
  diagnosticErrors?: unknown[]; budgetRefusal?: {verified?: boolean}; budgetDisposition?: string;
  budgetRunTerminal?: unknown; budgetControlFailure?: unknown; workRunTerminal?: unknown;
  workDiagnosticAvailable?: boolean; previousSavedCreated?: boolean; workRefusal?: unknown;
  resourceRecovery?: FixtureOutput; previousSaved?: {initialRows?: unknown; rereadRows?: unknown; rows?: object[]; submits?: number; complete?: boolean};
  publicBudgetReread?: unknown; [property: string]: unknown;
};
type CollectionProgram = (count: number) => string;
type CollectionRun = (ports: CollectionPorts) => Promise<unknown>;
type EffectOutcome = Omit<Parameters<typeof assertMockEffectControlOutcome>[0], 'workObservation'> & {
  workObservation: Omit<Parameters<typeof assertRecordWorkflowWork>[0], 'totals'>;
  mode: EffectMode; pid: number; status: string; originalRun: boolean; targetUnchanged: boolean;
  firstClose: {attempted: boolean; returned: boolean}; aliveScopedFD: {before: number; after: number};
  runStatus?: string; refusal?: Record<string, string | boolean>;
  counts?: Record<string, number>; fault?: Record<string, string | boolean>;
  state?: {status: string; resultAvailable: boolean; physicalStop: string};
  primaryCode?: string; cleanupCode?: string; reportCode?: string;
  modelUnits?: number; modelOccurrences?: number; observationComplete?: boolean;
};
type ReadmeMetricSample = NonNullable<ReportMetric['samples']>[number] & {stateId: string; phases: (RunPhase & {error: FixtureError; summary?: ObservationFile})[]};
type EffectMode = typeof packedEffectControlCases[number];
type PublishedRows = { [name: string]: readonly unknown[] };
type ProgramAst = ReturnType<typeof parseJavaScript>;
type BudgetRecord = BudgetDiagnostic & {verified?: boolean; publicBudget?: {message?: string; phase?: string;
  dimension?: string; setting?: string; quantities?: unknown; policy?: string}};
type BudgetOutput = CollectionReport & {workRefusal: BudgetRecord; acceptedMemoryRefusal?: BudgetRecord; cleanup: {code: string}[];
  memoryRefusal: {phase: string; dimension: string; [field: string]: unknown}; previousSaved: NonNullable<CollectionReport['previousSaved']>;
  resourceRecovery: FixtureOutput; sourceFreeMaxWork: number; submits: number;
  aliveScopedFD: {before: number; after: number}};
type CaptureProgress = {phases: CollectionTiming['phases']; firstClose: string; complete: boolean; pid: number; diagnosticErrors?: unknown[]};
type FileRecord = {path: string; body: unknown};
type LocalRunRef = {run: string};
type MetricOptions = Omit<Parameters<typeof installedMockWorkflowMetrics>[0], 'command'> & {command: Command};
const mockWorkflowMetrics = installedMockWorkflowMetrics as (options: MetricOptions) => ReturnType<typeof installedMockWorkflowMetrics>;
type ObservationWrite = {path: string; value: ReadmeObservation};
type ReadmeObservation = CollectionReport & {phases: (Timing & {name: string})[]; primary: {name: string; code: string}};
type RunReport = RowControls & {compositions: ReportCase[]; failures: unknown[]; cleanup: unknown[]};
type CommandRecord = {command?: string; executable?: string; args: readonly string[]; options: CommandOptions};
type CollectionCheck = {ref?: unknown; columns?: unknown; rows?: number; wireBytes?: number;
  maxRowWireBytes?: number; disposition?: string; id?: string; complete?: boolean};
type FixtureError = Error & {code?: string; cleanupPending?: boolean};

const workflow: Workflow = parse(await readFile(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
const name = 'client-readme-packed', job = workflow.jobs[name];
const repository = new URL('../', import.meta.url).pathname;
// Explicit command-port outcomes only; actual installed counters are produced
// by the fixture's configured Host observation, never by this test oracle.
const explicitWork = (phase: string, variant = 'readme') => ({complete: true,
  sourceAcquisitionStarts: phase === 'capture' ? 2 : 0,
  modelCallStarts: phase === 'capture' ? variant === 'readme' ? 2 : 4 : 0,
  effectReplacementReturns: phase === 'approve' ? 2 : 0});
const explicitDependencySuccess = async ({report}: {report: {cases: ReportCase[]; complete: boolean}}) => {
  report.cases.push(...packedDependencyBoundaryCases.flatMap(selected =>
    packedDependencyBoundaryPhases.map(phase => ({case: selected.case, phase, status: 'passed', completed: true}))));
  report.complete = true;
};
const explicitStep = (phase: string, step: string) => ({phase, step, status: 'passed', timing: {
  startedAt: '2026-01-01T00:00:00.000Z', endedAt: '2026-01-01T00:00:00.001Z',
  wallNs: 1000000, cpuUserUs: 0, cpuSystemUs: 0, scope: 'Explicit test port, not a runtime measurement'}});

test('required packed dependency boundaries keep cold approval, locked physical setup and timeout diagnostics', async () => {
  assert.deepEqual(packedDependencyBoundaryCases.map(value => value.case), ['count', 'width']);
  assert.deepEqual(packedDependencyBoundaryPhases, ['capture', 'approve', 'saved']);
  assert.deepEqual(job.strategy.matrix.node, ['22.22.0', '24']);
  const setup = job.steps.find(step => step.name === 'Select the existing locked Table fixture interpreter')!;
  assert.equal(setup.uses, 'actions/setup-python@ece7cb06caefa5fff74198d8649806c4678c61a1');
  assert.equal(setup.with['python-version'], '3.12');
  const dependencies = job.steps.find(step => step.name === 'Prepare locked physical dependencies for cold Effect restoration')!;
  assert.match(dependencies.run, /pip install --require-hashes -r adapters\/connectors\/local\/iceberg\/requirements\.lock/u);
  const functional = job.steps.find(step => step.run === 'node scripts/test-packed-readme-workflows.mjs "$RUNNER_TEMP/client-readme-packed"')!;
  assert.equal(functional.env!.ACTQL_TABLE_PYTHON, '${{ runner.temp }}/readme-table-python/bin/python');
  assert.equal(functional.env!.PYTHONDONTWRITEBYTECODE, '1');
  const upload = job.steps.find(step => step.name === 'Preserve actual functional outcomes and failures')!;
  assert.equal(upload.if, 'always()');
  for (const suffix of ['*.observation.json', '*.pending.json', '*.source-progress.json']) {
    assert(upload.with.path.split('\n').includes('${{ runner.temp }}/client-readme-packed/dependency-boundary/*/' + suffix));
  }
  const source = await readFile(new URL('./test-packed-readme-workflows.mjs', import.meta.url), 'utf8');
  assert.match(source, /await runPackedDependencyBoundaries\(\{\s*prepared,/u);
});

test('README artifact retains bounded observations without signing originals or application state', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-readme-upload-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const upload = job.steps.find(step => step.name === 'Preserve actual functional outcomes and failures')!;
  assert.equal(upload.if, 'always()');
  const prefix = '${{ runner.temp }}/client-readme-packed/';
  const patterns = upload.with.path.trim().split('\n').map(path => {
    assert(path.startsWith(prefix)); return path.slice(prefix.length);
  });
  const expected = [];
  const privateFiles = [];
  for (const selected of packedProjectFileStoreInventoryCases) {
    const directory = `project-store-inventory/${selected.case}`;
    for (const phase of ['capture', 'approve', 'saved']) {
      for (const suffix of ['pending', 'observation']) {
        expected.push(`${directory}/${selected.case}-${phase}.${suffix}.json`);
      }
    }
    privateFiles.push(...['original.json', 'approval.json', 'state/ledger.sqlite',
      'state/service-private.pem', 'source-data/input.pending.json',
      'destination-data/output.observation.json'].map(path => `${directory}/${path}`));
  }
  for (const selected of packedDependencyBoundaryCases) {
    const directory = `dependency-boundary/${selected.case}`;
    for (const suffix of ['pending', 'observation', 'source-progress'])
      expected.push(`${directory}/capture.${suffix}.json`);
    privateFiles.push(...['original.json', 'approval.json', 'state/ledger.sqlite', 'operator-private.fixture']
      .map(path => `${directory}/${path}`));
  }
  // These are path-selection fixtures, not runtime outcomes or credentials.
  // The real fixture writes only its bounded report to these diagnostic names.
  for (const path of [...expected, ...privateFiles]) {
    await mkdir(dirname(join(root, path)), {recursive: true});
    await writeFile(join(root, path), '{}\n');
  }
  const selected = [];
  for await (const path of glob(patterns, {cwd: root})) selected.push(path);
  assert.deepEqual(selected.sort(), expected.sort(),
    'Keep bounded observations and both sides of FIRST-close without uploading signing originals, keys or Store state');
});

test('README call bounds come from authored joined rows and declared per-row Tasks rather than prior observations', () => {
  for (const template of ['churn-risk-mock', 'deal-review-mock']) {
    const files = projectTemplateFiles(template), data: MockRows = JSON.parse(files['mock/data.json']);
    const config: MockConfig = JSON.parse(files['actql.config.json']), catalog: CatalogData = JSON.parse(files['mock/catalog.json']);
    assert.equal(Object.values(catalog.connections).reduce((sum, connection) => sum + connection.data.length, 0), 2);
    const left = template === 'churn-risk-mock' ? data.salesforce.Account.rows : data.salesforce.Opportunity.rows;
    const right = template === 'churn-risk-mock' ? data.snowflake.usage_30d.rows : data.drive.files.rows;
    assert.equal(left.length, 2); assert.equal(right.length, 2);
    const joined = left.flatMap(row => right.filter(other => template === 'churn-risk-mock'
      ? row.id === other.account_id : row.name === other.name));
    assert.equal(joined.length, 2);
    const tasks = JSON.parse(files['model-tasks.json']).tasks;
    assert.equal(Object.keys(tasks).length, 1);
    const answers: Record<string, JoinedAnswer> = parse(files[Object.values(config.mock.answers)[0].replace(/^\.\//u, '')]).answers.by_key;
    assert.deepEqual(Object.keys(answers).sort(), left.map(row => row.id).sort());
    for (const value of Object.values(answers)) assert(template === 'churn-risk-mock' ? value.level === 'high' : value.changed === true);
  }
  for (const make of [twoModelDealReviewFiles, twoModelWholeDealReviewFiles]) {
    const files = make(), program: ProgramFixture = JSON.parse(files['deal-review.program.json']);
    assert.equal(Object.keys(JSON.parse(files['model-tasks.json']).tasks).length, 2);
    assert.equal(program.stages.flatMap(stage => stage.steps).filter(step => step.infer).length, 2);
    const answers: Record<string, JoinedAnswer> = parse(files['mock/deal-review-confirm.v1.answers.yaml']).answers.by_key;
    assert.equal(Object.keys(answers).length, 2);
    assert(Object.values(answers).every(value => value.confirmed === true));
  }
});

test('additional minimal joined input fixture preserves the broader Content case and both real column bindings', () => {
  const broader = twoModelJoinedWholeDealReviewFiles();
  const minimal = twoModelJoinedInputsDealReviewFiles();
  const original: ProgramFixture = JSON.parse(broader['deal-review.program.json']);
  const program: ProgramFixture = JSON.parse(minimal['deal-review.program.json']);
  assert.deepEqual(program.stages[0], original.stages[0]);
  assert.deepEqual(Object.keys(program.stages[0].inputs).sort(), ['files', 'opportunities']);
  assert.deepEqual(program.stages[0].results.rows.fields,
    ['id', 'name', 'StageName', 'NextStep', 'resource', 'version']);
  assert.equal(Object.keys(program.stages[0].results).length, 1);
  const review = program.stages[1];
  assert.deepEqual(review.inputs, {joined: {result: {stage: 'source_opportunities', result: 'rows'}}});
  const infer = review.steps.find(step => step.infer !== undefined)!.infer!;
  assert.deepEqual(infer.input, {StageName: {field: 'StageName'}, NextStep: {field: 'NextStep'},
    fileVersion: {field: 'version'}});
  const task = parse(minimal['model-tasks/deal-review-joined-inputs.v1.yaml']);
  assert.equal(task.task, infer.contract);
  assert.deepEqual(Object.keys(task.input).sort(), ['NextStep', 'StageName', 'fileVersion']);
  assert.equal(parse(minimal['mock/deal-review-joined-inputs.v1.answers.yaml']).task, infer.contract);
  assert.deepEqual(program.stages.slice(2), original.stages.slice(2));
  assert.deepEqual(program.results, original.results);
  assert.equal(original.stages[1].inputs.contents.connector, 'drive');
  assert(original.stages[1].steps.some(step => step.join?.with === 'contents'));
  // This is authored-source correspondence, not an observed Model request.
});

test('distinct Whole producer fixture retains both Model Units and all public Result readers', async () => {
  const files = twoModelWholeDealReviewFiles(), program: ProgramFixture = JSON.parse(files['deal-review.program.json']);
  assert.deepEqual(program.stages.map(stage => stage.id), ['source_opportunities', 'review', 'confirm', 'apply']);
  assert.deepEqual(program.stages[1].inputs.opportunities,
    {result: {stage: 'source_opportunities', result: 'rows'}});
  assert.deepEqual(program.stages[0].inputs,
    {opportunities: {connector: 'salesforce', resource: 'Opportunity'}});
  assert.equal(program.stages.flatMap(stage => stage.steps).filter(step => step.infer !== undefined).length, 2);
  assert.deepEqual(program.stages[3].inputs.confirmed, {result: {stage: 'confirm', result: 'rows'}});
  assert.deepEqual(program.results?.updates, {from: {stage: 'apply', result: 'rows'}});
  assert.deepEqual(Object.keys(program.results), ['answer', 'main', 'updates']);
  const sourceRows = [
    {id: '006Acme', name: 'Acme Corp - Renewal', StageName: 'Proposal', NextStep: null},
    {id: '006Globex', name: 'Globex - Expansion', StageName: 'Negotiation', NextStep: 'Legal review'},
  ];
  const updates = sourceRows.map(({name, ...row}) => ({...row, review: {outcome: 'ok', value: {}},
    confirmation: {outcome: 'ok', value: {confirmed: true}}}));
  const reviewed = updates.map(({confirmation, ...row}) => row);
  const roots = {answer: sourceRows, main: reviewed}, calls: string[] = [];
  const execution = {result(name: string) {calls.push(name); return {all: async () => (roots as PublishedRows)[name] as Awaited<ReturnType<ReturnType<Parameters<typeof readWholeResults>[0]['result']>['all']>>};}};
  assert.deepEqual(await readWholeResults(execution as unknown as Parameters<typeof readWholeResults>[0], updates), roots);
  assert.deepEqual(calls, ['answer', 'main']);
  roots.main = [];
  await assert.rejects(readWholeResults(execution as unknown as Parameters<typeof readWholeResults>[0], updates), {code: 'ERR_ASSERTION'});
});

test('existing collector keeps the distinct Whole fixture and original cold inputs separate', async t => {
  const {root, consumer} = await scratch(t), phases: string[] = [];
  const metric = await mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, template: 'deal-review-mock', variant: 'two-models-whole', onMetric() {},
    async command(executable: string, args: readonly string[], options: CommandOptions) {
      const phase = args[1]; phases.push(phase);
      assert.equal(args.at(-1), 'two-models-whole');
      const input = join(options.cwd, 'deal-review.program.json');
      if (phase !== 'capture') await assert.rejects(readFile(input), {code: 'ENOENT'});
      else assert.equal(JSON.parse(await readFile(input, 'utf8')).stages[0].id, 'source_opportunities');
      const count = {capture: 10, approve: 11, recover: 7}[phase as 'capture' | 'approve' | 'recover'];
      return {pid: 20000 + phases.length, code: 0, signal: null, wallNs: 100,
        stdout: [...Array.from({length: count}, (_, index) => explicitStep(phase, `explicit-${index}`)),
          {phase, status: 'passed', firstFailedStep: null, firstClose: {attempted: true, returned: true},
            workObservation: explicitWork(phase, 'two-models-whole')}]
          .map(value => JSON.stringify(value)).join('\n')};
    }});
  assert.deepEqual(phases, ['capture', 'approve', 'recover']);
  assert.equal(metric.variant, 'two-models-whole');
  assert.equal(metric.samples[0].verified, true);
});

test('record fixture bounds use authored Whole binary and three-Source occurrences on the original Run only', () => {
  const check = assertRecordWorkflowWork;
  for (const [variant, starts] of [['whole-input', 1], ['binary-source', 2], ['three-source', 3]] as const) {
    for (const phase of ['capture', 'approve', 'recover'] as const) {
      const writes = phase === 'approve' ? 1 : 0;
      const work = {complete: true, sourceAcquisitionStarts: phase === 'capture' ? starts : 0,
        modelCallStarts: 0, effectReplacementReturns: writes,
        totals: {sourceAcquisitionStarts: starts + 1, modelCallStarts: 0, effectReplacementReturns: writes}};
      check(work, {phase, variant});
      for (const changed of [
        {...work, complete: false}, {...work, modelCallStarts: 1},
        {...work, totals: {...work.totals, modelCallStarts: 1}},
        {...work, sourceAcquisitionStarts: work.sourceAcquisitionStarts + 1},
        {...work, effectReplacementReturns: writes + 1},
      ]) assert.throws(() => check(changed, {phase, variant}));
      if (phase === 'capture') assert.throws(() => check({...work, sourceAcquisitionStarts: starts - 1}, {phase, variant}));
      assert.throws(() => check(work, {phase, variant: 'inferred-from-observation' as NonNullable<Parameters<typeof assertRecordWorkflowWork>[1]>['variant']}));
    }
  }
});

test('workflow DATA oracles execute before an installed runtime is available', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-workflow-data-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const helper = join(directory, 'oracles.mjs');
  await copyFile(new URL('../adapters/host-node/fixtures/work-observation.fixture.mjs', import.meta.url), helper);
  const env = {...process.env}; delete env.NODE_OPTIONS; delete env.NODE_PATH;
  const output = execFileSync(process.execPath, ['--input-type=module', '-e', `
    const {assertRecordWorkflowWork} = await import(${JSON.stringify(new URL('file://' + helper).href)});
    assertRecordWorkflowWork({complete: true, sourceAcquisitionStarts: 3,
      modelCallStarts: 0, effectReplacementReturns: 0,
      totals: {modelCallStarts: 0, effectReplacementReturns: 0}},
      {phase: 'capture', variant: 'three-source'});
    console.log('data-only');
  `], {cwd: directory, env, encoding: 'utf8', timeout: 5000});
  assert.equal(output.trim(), 'data-only');
});

test('record ordinary runner binds the exact selected fixture variant before the existing installed child', () => {
  const application = '/own-fresh-consumer', env = {HARNESS_ONLY: 'true'};
  for (const [mockVariant, authoredCasePath] of [['whole-input'], ['three-source'], ['binary-source'], [''],
    ['', '/own-fresh-consumer/authored-mock-case.json']]) {
    const {files, options} = packedRecordApprovalInvocation({application, approvalConnector: 'hubspot',
      mockConnector: 'hubspot', mockVariant, authoredCasePath, env});
    assert.deepEqual(files, ['scripts/fixtures/packed-record-approval-mock.mjs']);
    assert.equal(options.cwd, application);
    assert.equal(options.expectedTests, 1);
    assert.deepEqual(options.env, {...env, ACTQL_RECORD_APPROVAL_MOCK_CONNECTOR: 'hubspot',
      ACTQL_RECORD_APPROVAL_MOCK_VARIANT: mockVariant,
      ...(mockVariant ? {ACTQL_RECORD_APPROVAL_REMOVE_PROGRAMS: '1'} : {}),
      ...(authoredCasePath === undefined ? {} : {ACTQL_RECORD_APPROVAL_MOCK_CASE: authoredCasePath})});
  }
});

test('record ordinary runner binds the staged HTTP case and preserves the independent Result scope', () => {
  const application = '/own-fresh-consumer', authoredCasePath = `${application}/authored-case.json`;
  const env = {ACTQL_RECORD_APPROVAL_HTTP_CASE: '/author/case.json',
    ACTQL_RECORD_APPROVAL_RESULT_NAMES: '["main","authored_updates"]'};
  const {files, options} = packedRecordApprovalInvocation({application, approvalConnector: 'kintone',
    authoredCasePath, reject: true, env});
  assert.deepEqual(files, ['scripts/fixtures/packed-kintone-approval.mjs']);
  assert.equal(options.expectedTests, 1);
  assert.deepEqual(options.env, {...env, ACTQL_RECORD_APPROVAL_HTTP_CASE: authoredCasePath,
    ACTQL_RECORD_APPROVAL_DECISION: 'rejected'});
  assert.equal(env.ACTQL_RECORD_APPROVAL_HTTP_CASE, '/author/case.json');
});

test('Whole three-Source and binary JOIN evidence preserves failed commands and requires original nonzero qualification', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-approval-evidence-'));
  t.after(() => rm(root, {recursive: true}));
  await mkdir(join(root, 'scripts'));
  const child = `
    const assert=require('node:assert/strict');
    assert.equal(process.argv[2],'--ci-evidence-child');
    assert.equal(process.argv[3],process.env.EVIDENCE_SELECTION);
    console.log('Bearer fixture-only-secret');
    const mode=process.env.EVIDENCE_MODE;
    if(mode==='exit'){console.error('OriginalFixtureFailure');process.exit(7);}
    if(mode==='signal'){process.kill(process.pid,'SIGTERM');}
    if(mode==='missing')process.exit(0);
    const receipt={fixtureVariant:mode==='variant'?'foreign':process.env.EVIDENCE_VARIANT,
      productSource:process.env.EVIDENCE_SOURCE,freshNormalInstall:true,expectedTests:1,observedExitCode:0,
      manifestSha256:'b'.repeat(64),actualCounts:{tests:1,passed:1,failed:0,cancelled:0,skipped:0,todo:0}};
    if(mode==='zero')receipt.actualCounts={tests:0,passed:0,failed:0,cancelled:0,skipped:0,todo:0};
    console.log('PACKED_HUBSPOT_PUBLIC '+JSON.stringify(receipt));
  `;
  await writeFile(join(root, 'scripts/test-packed-hubspot-source.mjs'), child.replace(
    "const assert=require('node:assert/strict');", "import assert from 'node:assert/strict';"));
  const git = (args: string[]) => execFileSync('git', args, {cwd: root, encoding: 'utf8', timeout: 5000});
  git(['init', '--quiet']); git(['add', 'scripts']);
  git(['-c', 'core.hooksPath=/dev/null', '-c', 'user.name=Evidence fixture',
    '-c', 'user.email=evidence@example.invalid', '-c', 'commit.gpgsign=false',
    'commit', '--quiet', '-m', 'test: retain explicit evidence command']);
  const sourceSha = git(['rev-parse', 'HEAD']).trim();
  const source = await readFile(new URL('./test-packed-hubspot-source.mjs', import.meta.url), 'utf8');
  const declaration = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .map(value => value.type === 'ExportNamedDeclaration' ? value.declaration : value)
    .find(value => value?.type === 'FunctionDeclaration' && value.id.name === 'collectPackedApprovalEvidence');
  assert(declaration);
  const collect = Function('assert', 'createCommandEvidence', 'join', 'process',
    `return (${source.slice(declaration.start, declaration.end)});`)(assert, createCommandEvidence, join, process);
  for (const [selection, variant] of [['--mock-hubspot-whole-approval', 'whole-input'],
    ['--mock-hubspot-three-source-approval', 'three-source'],
    ['--mock-hubspot-binary-source-approval', 'binary-source']]) {
    for (const mode of ['pass', 'exit', 'signal', 'missing', 'variant', 'zero']) {
      const output = join(root, `${variant}-${mode}.output`);
      const invoke = () => collect({repository: root, selection, env: {...process.env,
        GITHUB_OUTPUT: output, EVIDENCE_SELECTION: selection, EVIDENCE_VARIANT: variant,
        EVIDENCE_MODE: mode, EVIDENCE_SOURCE: sourceSha, EVIDENCE_TEST_SECRET: 'fixture-only-secret'}});
      if (mode === 'pass') assert(invoke().startsWith('/'));
      else assert.throws(invoke);
      const record = await readFile(output, 'utf8');
      const directory = /^evidence-directory=(.+)$/mu.exec(record)?.[1]; assert(directory);
      const selected = checkCommandEvidenceUpload(directory);
      const summary = JSON.parse(await readFile(join(directory, 'summary.json'), 'utf8'));
      assert.equal(summary.status, mode === 'pass' ? 'passed' : 'failed');
      assert.equal(summary.complete, mode === 'pass');
      assert.equal(summary.qualification.qualified, mode === 'pass');
      assert.equal(summary.qualification.fixtureVariant, variant);
      assert.equal(summary.commands.length, 1);
      if (mode === 'exit') assert.equal(summary.commands[0].status, 7);
      if (mode === 'signal') assert.equal(summary.commands[0].signal, 'SIGTERM');
      const raw = await readFile(join(directory, '001.stdout.log'), 'utf8');
      assert(!raw.includes('fixture-only-secret')); assert(raw.includes('[REDACTED]'));
      assert(selected.includes('001.result.json')); assert(selected.includes('001.stderr.log'));
      assert(!selected.some(path => /qualification\.json|state|\.sqlite|keys|node_modules/u.test(path)));
    }
  }
});

test('Whole three-Source and binary JOIN CI always collects only the invocation bounded diagnostic directory', () => {
  const steps = workflow.jobs['client-packed'].steps;
  for (const [id, selection] of [
    ['packed-hubspot-whole', '--mock-hubspot-whole-approval'],
    ['packed-hubspot-three-source', '--mock-hubspot-three-source-approval'],
    ['packed-hubspot-binary-source', '--mock-hubspot-binary-source-approval'],
  ]) {
    const consumer = steps.find(step => step.id === id); assert(consumer)!;
    assert.equal(consumer!.run, `node scripts/test-packed-hubspot-source.mjs --ci ${selection}`);
    assert.equal(consumer!.if, "${{ matrix.group == 'connectors' && !cancelled() && steps.client-inputs.outcome == 'success' }}");
    assert.equal(Object.values(workflow.jobs).flatMap(job => job.steps ?? [])
      .filter(step => step.run?.includes(selection)).length, 1, 'Each original consumer runs once');
    const upload = steps.find(step => step.with?.directory === `\${{ steps.${id}.outputs.evidence-directory }}`)!;
    assert(upload); assert(steps.indexOf(upload) > steps.indexOf(consumer!));
    assert.equal(upload.if, `matrix.group == 'connectors' && always() && steps.${id}.outputs.evidence-directory != ''`);
    assert.equal(upload.uses, './.github/actions/upload-packed-query-evidence');
    assert.equal(upload['continue-on-error'], undefined);
    assert.equal(consumer!['continue-on-error'], undefined);
    assert(!Object.hasOwn(upload.with, 'path'), 'Never upload the private application/state scratch');
  }
  assert(workflow.jobs.client.needs.includes('client-packed'), 'Original consumers remain required');
});
test('required README job reuses the exact single producer on Node 22 and 24 with failure retention', () => {
  assert(job); assert.deepEqual(job.needs, ['select-targets', 'client-packages']);
  assert.equal(job.strategy['fail-fast'], false);
  assert.deepEqual(job.strategy.matrix.node, ['22.22.0', '24']);
  const runtime = job.steps.find(step => step.uses?.startsWith('actions/setup-node@'))!;
  assert.equal(runtime.with['node-version'], "${{ matrix.node == '24' && '24.21.0' || matrix.node }}");
  const input = job.steps.find(step => step.uses === './.github/actions/download-client-packages')!;
  assert.equal(input.id, 'client-inputs');
  assert.equal(input.with['artifact-id'], '${{ needs.client-packages.outputs.artifact-id }}');
  assert(job.steps.some(step => step.run === 'node scripts/test-packed-readme-workflows.mjs "$RUNNER_TEMP/client-readme-packed"'));
  const union = job.steps.find(step => step.id === 'packed-union-budget')!;
  assert.equal(union.run, 'node scripts/test-packed-public-query.mjs --union-budget-only');
  assert.equal(union.if, "${{ !cancelled() && steps.client-inputs.outcome == 'success' }}");
  assert.equal(union['continue-on-error'], undefined);
  const unionUpload = job.steps.find(step => step.with?.directory === '${{ steps.packed-union-budget.outputs.evidence-directory }}')!;
  assert.equal(unionUpload.uses, './.github/actions/upload-packed-query-evidence');
  assert.equal(unionUpload.if, "always() && steps.packed-union-budget.outputs.evidence-directory != ''");
  assert.equal(unionUpload['continue-on-error'], undefined);
  assert(!Object.hasOwn(unionUpload.with, 'path'), 'Only the bounded command diagnostics may be uploaded');
  assert(!job.steps.some(step => /npm pack|build:runtime|moon (?:build|test)/u.test(step.run ?? '')));
  assert(job.steps.every(step => !Object.hasOwn(step.env ?? {}, 'CI_PLAN')));
  const output = job.steps.find(step => step.uses?.startsWith('actions/upload-artifact@'))!;
  assert.equal(output.if, 'always()'); assert.equal(output.with['if-no-files-found'], 'error');
  assert(output.with.path.includes('raw/*')); assert(output.with.path.includes('*.observation.json'));
  assert(output.with.path.includes('mock-project-*/*.pending.json'));
  assert(output.with.path.includes('collection/*.pending.json'));
  assert(output.with.path.includes('collection/*.progress.json'));
  assert(output.with.path.includes('collection/*ref-before-wait*.json'));
  assert(output.with.path.includes('mock-effect-control-*/*.observation.json'));
  assert(output.with.path.includes('mock-effect-control-*/*.before-close.json'));
  assert.deepEqual(workflow.jobs.check.needs, gateJobs);
  const basic = workflow.jobs.lint.steps.map(step => step.run ?? '').join('\n');
  assert(basic.includes('adapters/host-node/client-result-collection-policy.test.mjs'));
  assert(basic.includes('scripts/packed-readme-ci.test.mjs'));
  assert(basic.includes('scripts/native-cli-default-numeric.test.mjs'));
});

test('required README gate selects actual SDK Host Core schema and packaging PR inputs and rejects skipped failure', () => {
  const sha = 'a'.repeat(40);
  for (const path of ['packages/sdk/internal/result-read.mjs', 'adapters/host-node/embedded-local.mjs',
    'src/client_local_host/resource_policy.mbt', 'spec/contracts/actql-client-host.json',
    'scripts/packed-client-packages.mjs', 'scripts/packed-mock-effect-controls.mjs',
    'scripts/fixtures/mock-project-effect-cancel-public.mjs']) {
    const selection = selectTargets([path], {draft: false, event: 'pull_request'});
    assert.equal(gateJobRequired(selection, name), true, path);
    const results = Object.fromEntries(gateJobs.map(key => [key,
      {result: gateJobRequired(selection, key) ? 'success' : 'skipped'} as {result: string; outputs?: Record<string, string>}]));
    results['python-wheels'].outputs = {'linux-x64': sha};
    const envelope = {sourceRevision: sha, selection};
    const context = {event: 'pull_request', sourceRevision: sha, draft: false};
    verifyGate(envelope, results, context);
    for (const result of ['failure', 'cancelled', 'skipped', undefined]) {
      assert.throws(() => verifyGate(envelope, {...results, [name]: {result}}, context), /client-readme-packed/u);
    }
  }
  assert.equal(gateJobRequired({profile: 'maintenance', event: 'pull_request'} as Parameters<typeof gateJobRequired>[0], name), false);
  assert.equal(gateJobRequired({profile: 'draft', event: 'pull_request'} as Parameters<typeof gateJobRequired>[0], name), false);
});

async function scratch(t: TestContext) {
  // Authored callback-only fixture: no Host, Run, database or key is created.
  const root = await mkdtemp(join(tmpdir(), 'actql-readme-ci-unit-'));
  const consumer = join(root, 'consumer'); await mkdir(join(consumer, 'node_modules'), {recursive: true});
  t.after(() => rm(root, {recursive: true, force: true}));
  return {root, consumer};
}
test('required README cases use three distinct project paths and original independent phase counts', async t => {
  assert.deepEqual(packedReadmeCases, [
    {template: 'churn-risk-mock', variant: 'readme'},
    {template: 'deal-review-mock', variant: 'readme'},
    {template: 'deal-review-mock', variant: 'two-models'},
  ]);
  const {root, consumer} = await scratch(t), commands: CommandRecord[] = [];
  for (const selected of packedReadmeCases) {
    let originalInputs!: string[];
    const metric = await mockWorkflowMetrics({prepared: {consumer}, root, repository,
      counts: {coldSamples: 1}, ...selected, onMetric() {},
      async command(executable: string, args: readonly string[], options: CommandOptions) {
        commands.push({executable, args, options});
        assert.deepEqual(await readFile(join(options.cwd, 'work-observation.fixture.mjs')),
          await readFile(new URL('../adapters/host-node/fixtures/work-observation.fixture.mjs', import.meta.url)));
        const phase = args[1], expected = {capture: 10, approve: 11, recover: 7}[phase as 'capture' | 'approve' | 'recover'];
        if (phase === 'capture') {
          originalInputs = [selected.variant === 'two-models' ? 'deal-review.program.json'
            : selected.template === 'deal-review-mock' ? 'deal-review.aql' : 'churn-risk.aql',
          ...(await readdir(join(options.cwd, 'mock'))).filter(name => name.endsWith('.answers.yaml')).map(name => `mock/${name}`)];
        }
        for (const input of originalInputs) {
          if (phase !== 'capture') await assert.rejects(readFile(join(options.cwd, input)), {code: 'ENOENT'});
          else assert((await readFile(join(options.cwd, input))).length > 0);
        }
        // Recovery keeps the original configuration and physical target input.
        assert((await readFile(join(options.cwd, 'actql.config.json'))).length > 0);
        assert((await readFile(join(options.cwd, 'mock/data.json'))).length > 0);
        return {pid: 10000 + commands.length, code: 0, signal: null, wallNs: 100,
          stdout: [...Array.from({length: expected}, (_, n) => explicitStep(phase, `explicit-${n}`)),
            {phase, status: 'passed', firstFailedStep: null,
              workObservation: explicitWork(phase, selected.variant),
              firstClose: {attempted: true, returned: true}}].map(value => JSON.stringify(value)).join('\n')};
      }});
    assert.equal(metric.samples.length, 1); assert.equal(metric.samples[0].verified, true);
    assert.equal((metric.samples[0] as unknown as ReadmeMetricSample).phases.length, 3);
    const project = join(root, `mock-project-${selected.template}-${selected.variant}-0`);
    assert(!(await readdir(project)).includes('node_modules'));
    for (const phase of ['capture', 'approve', 'recover'] as const) {
      const actual = JSON.parse(await readFile(join(project, `${phase}.observation.json`), 'utf8')) as {completed: boolean; exitCode: number; operations: ReturnType<typeof explicitStep>[]; inputRemoval: {completed: boolean; paths: string[]}; originalInputsAbsentBeforeApproval?: boolean; originalInputsAbsentBeforeSaved?: boolean; originalInputsAbsentAfterSaved?: boolean; [property: string]: unknown};
      assert.equal(actual.completed, true); assert.equal(actual.exitCode, 0);
      assert.equal(actual.operations.length, {capture: 10, approve: 11, recover: 7}[phase as 'capture' | 'approve' | 'recover']);
      assert(actual.operations.every(value => value.timing.wallNs === 1000000));
      if (phase === 'capture') {
        assert.equal(actual.inputRemoval.completed, true);
        assert.deepEqual([...actual.inputRemoval.paths].sort(), [...originalInputs].sort());
      }
      if (phase === 'approve') assert.equal(actual.originalInputsAbsentBeforeApproval, true);
      if (phase === 'recover') {
        assert.equal(actual.originalInputsAbsentBeforeSaved, true);
        assert.equal(actual.originalInputsAbsentAfterSaved, true);
      }
    }
  }
  assert.equal(commands.length, 9); assert.equal(new Set(commands.map(value => value.options.cwd)).size, 3);
  assert.equal(new Set(commands.map(value => value.options.name)).size, 9);
});

test('required README preserves inputs and never starts Saved after an unreturned FIRST close', async t => {
  const {root, consumer} = await scratch(t), phases: string[] = [];
  await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, onMetric() {},
    async command(_executable, args) {
      const phase = args[1]; phases.push(phase);
      return {pid: 10000 + phases.length, code: 0, signal: null, wallNs: 100,
        stdout: [...Array.from({length: phase === 'capture' ? 10 : 11}, (_, n) =>
          explicitStep(phase, `explicit-${n}`)),
        {phase, status: 'passed', firstFailedStep: null,
          firstClose: {attempted: true, returned: phase !== 'capture'}}].map(value => JSON.stringify(value)).join('\n')};
    }}), {code: 'ERR_ASSERTION'});
  assert.deepEqual(phases, ['capture']);
  const project = join(root, 'mock-project-churn-risk-mock-readme-0');
  for (const input of ['churn-risk.aql', 'mock/churn-risk.v1.answers.yaml']) assert((await readFile(join(project, input))).length > 0);
  const record = JSON.parse(await readFile(join(project, 'capture.observation.json'), 'utf8'));
  assert.equal(record.completed, false); assert.equal(record.exitCode, 0);
  assert.equal(record.inputRemoval, undefined);
});

test('required README never deletes replaced authored inputs or enters dependent Saved', async t => {
  const {root, consumer} = await scratch(t), phases: string[] = [];
  await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, onMetric() {},
    async command(_executable: string, args: readonly string[], options: CommandOptions) {
      const phase = args[1]; phases.push(phase);
      if (phase === 'capture') await writeFile(join(options.cwd, 'mock/churn-risk.v1.answers.yaml'), 'changed input');
      return {pid: 10000 + phases.length, code: 0, signal: null, wallNs: 100,
        stdout: [...Array.from({length: phase === 'capture' ? 10 : 11}, (_, n) =>
          explicitStep(phase, `explicit-${n}`)),
        {phase, status: 'passed', firstFailedStep: null,
          workObservation: explicitWork(phase),
          firstClose: {attempted: true, returned: true}}].map(value => JSON.stringify(value)).join('\n')};
    }}), {code: 'ERR_ASSERTION'});
  assert.deepEqual(phases, ['capture']);
  const project = join(root, 'mock-project-churn-risk-mock-readme-0');
  assert.equal(await readFile(join(project, 'mock/churn-risk.v1.answers.yaml'), 'utf8'), 'changed input');
  assert((await readFile(join(project, 'churn-risk.aql'))).length > 0);
  const record = JSON.parse(await readFile(join(project, 'capture.observation.json'), 'utf8'));
  assert.equal(record.completed, false); assert.deepEqual(record.inputRemoval, {completed: false, paths: []});
});

test('README aggregate refuses missing lost or amplified actual work observation', async t => {
  for (const mode of ['missing', 'lost', 'source-restarted', 'model-restarted', 'write-repeated', 'untimed']) {
    const {root, consumer} = await scratch(t), phases: string[] = [];
    await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
      counts: {coldSamples: 1}, onMetric() {},
      async command(_executable, args) {
        const phase = args[1]; phases.push(phase);
        let work: ReturnType<typeof explicitWork> | undefined = explicitWork(phase);
        if (phase === 'capture' && mode === 'missing') work = undefined;
        if (phase === 'capture' && mode === 'lost') work!.complete = false;
        if (phase === 'approve' && mode === 'source-restarted') work!.sourceAcquisitionStarts = 1;
        if (phase === 'approve' && mode === 'model-restarted') work!.modelCallStarts = 1;
        if (phase === 'approve' && mode === 'write-repeated') work!.effectReplacementReturns = 3;
        const expected = phase === 'capture' ? 10 : 11;
        const operations = Array.from({length: expected}, (_, n) => explicitStep(phase, `explicit-${n}`));
        if (phase === 'capture' && mode === 'untimed') delete (operations[0] as { timing?: unknown }).timing;
        return {pid: 123, code: 0, signal: null, wallNs: 10,
          stdout: [...operations,
            {phase, status: 'passed', firstFailedStep: null, workObservation: work,
              firstClose: {attempted: true, returned: true}}].map(value => JSON.stringify(value)).join('\n')};
      }}), {code: 'ERR_ASSERTION'});
    assert.deepEqual(phases, ['missing', 'lost', 'untimed'].includes(mode) ? ['capture'] : ['capture', 'approve']);
  }
});

test('required README aggregate refuses the old capture count before dependent phases', async t => {
  const {root, consumer} = await scratch(t), phases: string[] = [];
  await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, onMetric() {},
    async command(_executable, args) {
      const phase = args[1]; phases.push(phase);
      return {pid: 10000, code: 0, signal: null, wallNs: 100,
        stdout: [...Array.from({length: 9}, (_, n) => explicitStep(phase, `old-${n}`)),
          {phase, status: 'passed', firstFailedStep: null}].map(value => JSON.stringify(value)).join('\n')};
    }}), {code: 'ERR_ASSERTION'});
  assert.deepEqual(phases, ['capture']);
  const record = JSON.parse(await readFile(join(root,
    'mock-project-churn-risk-mock-readme-0/capture.observation.json'), 'utf8'));
  assert.equal(record.completed, false); assert.equal(record.exitCode, 0);
  assert.equal(record.expectedAssertions, 10);
});

test('failed README command retains original exit primary and first-close failure before assertions', async t => {
  const {root, consumer} = await scratch(t);
  const primary = Object.assign(new Error('Original workflow refusal'), {commandResult: {
    pid: 10000, code: 1, signal: null, wallNs: 100,
    stdout: JSON.stringify({phase: 'capture', status: 'failed', firstFailedStep: 'wait',
      code: 'OriginalRefusal', cleanupCode: 'ClientCleanupPending',
      firstClose: {attempted: true, returned: false},
      runObservation: {available: true, status: 'failed', terminalCode: 'OriginalRunRefusal'}})}});
  const observed: ReportMetric[] = [];
  await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, onMetric: value => observed.push(value), command: async () => {throw primary;}}),
  error => error === primary);
  const actual = JSON.parse(await readFile(join(root,
    'mock-project-churn-risk-mock-readme-0/capture.observation.json'), 'utf8'));
  assert.equal(actual.completed, false); assert.equal(actual.exitCode, 1);
  assert.equal(actual.summary.code, 'OriginalRefusal'); assert.equal(actual.summary.cleanupCode, 'ClientCleanupPending');
  assert.deepEqual(actual.summary.firstClose, {attempted: true, returned: false});
  assert.deepEqual(actual.summary.runObservation,
    {available: true, status: 'failed', terminalCode: 'OriginalRunRefusal'});
  assert.equal(observed[0].samples![0].verified, false);
  assert.equal((observed[0].samples![0] as unknown as ReadmeMetricSample).phases.length, 1);
});

function publicBudgetFixture(data: BudgetDiagnostic, policy = data.kind === 'resource' ? 536870912 : data.workLimit ?? data.controlWorkLimit) {
  const memory = data.kind === 'resource', dimension = memory ? data.dimension : data.kind;
  const setting = memory ? `installation.requestMemory.${dimension === 'retained_bytes' ? 'retainedBytes' : 'executionBytes'}` : 'installation.sourceFreeMaxWork';
  const budget = data.budget;
  const message = `Budget exceeded: phase=local_managed_advance; dimension=${dimension}; requested_delta=${budget ? (memory ? '' : '>=') + budget.requested : 'unavailable'}; remaining=${budget?.remaining ?? 'unavailable'}; policy=${policy}; unit=${memory ? 'logical_bytes' : 'work_units'}; setting=${setting}. ` +
    (memory ? 'Logical quota, not process RSS.' : 'Runtime work, not Program parsing/checking. A lower bound does not give the complete UTF8 demand.');
  return {terminal: {status: 'failed', result_available: false, revision: 4,
    control: {physical_stop: 'confirmed'}, terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message}},
    publicBudget: {message, phase: 'local_managed_advance', dimension, setting, quantities: budget ?? 'unavailable', policy: String(policy)}};
}
const publicBudgetRereadFixture = {sameHost: true, originalFailedRun: true, sameMessage: true, sameRevision: true, newSubmissions: 0};

async function collectionBudgetPorts() {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const load = (name: string): ReturnType<Function['apply']> => {
    const node = tree.body.find(value => value.type === 'FunctionDeclaration' && (value.id as {name: string}).name === name);
    assert(node);
    return Function('assert', 'originalPublicBudget', `return (${source.slice(node.start, node.end)});`)(assert,
      name === 'originalPublicBudget' ? undefined : load('originalPublicBudget'));
  };
  const body = tree.body.find(value => value.type === 'TryStatement')!.block;
  // Execute the actual fixture with explicit public/diagnostic ports, not a
  // substitute Core, Ledger, installed acceptance, or successful budget run.
  return {project: load('originalBudgetRefusal'), program: load('collectionProgram') as CollectionProgram, budgetProgram: load('oversizedRowProgram') as () => string, largeProgram: load('largeRowProgram'),
    memoryProgram: load('memoryRecoveryProgram'), workProject: load('originalControlWorkRefusal'),
    memoryProject: load('originalAcceptedMemoryRefusal'), publicProject: load('originalPublicBudget'), exact: load('exactRows'),
    recovery: load('sameHostSmallResult'), createPrevious: load('createPreviousSavedResult'), readPrevious: load('readPreviousSavedResult'),
    run: Function('originalBudgetReread', `return ports => (async () => {
      const {assert,report,span,open,phase,stateDir,capacityObservations,
        originalBudgetRefusal,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
        collectionProgram,oversizedRowProgram,largeRowProgram,memoryRecoveryProgram,originalControlWorkRefusal,originalAcceptedMemoryRefusal,exactRows,
        sameHostSmallResult,createPreviousSavedResult,readPreviousSavedResult,workObservations,save}=ports;
      let client; ${source.slice(body.start, body.end)}; return client;
    })();`)(load('originalBudgetReread')) as CollectionRun};
}

test('collection boundary fixtures keep all required rows and the original larger SQL statements', async () => {
  const {program} = await collectionBudgetPorts();
  // Independently authored SQL preimages: the two small boundaries use four
  // decimal digits. The 10001 and 100000 preimages are the unchanged originals.
  const vectors: [count: number, joins: number, expected: string][] = [
    [9999, 3, '8b3ac12a23adcd04de6e233b7af641877c850828a2cd7ad63542aadbf1b8d732'],
    [10000, 3, 'd69db9da997b604154532e813d456d7fdb451d9c437a34a47e48c8fb8fccfc1c'],
    [10001, 4, 'e08621d979f5d66165dde28775aa1223a2e87fec1c149434bc2dfe01b43da368'],
    [100000, 4, 'c52de9923d4708bd3b27efe171fcbbc5d44566a8c23a1d42d1644647dc0804b0'],
  ];
  for (const [count, joins, expected] of vectors) {
    const sql = program(count);
    assert.equal(createHash('sha256').update(sql).digest('hex'), expected);
    assert.equal([...sql.matchAll(/ CROSS JOIN /gu)].length, joins);
    assert(sql.endsWith(` < ${count}`));
    assert(sql.includes('SELECT 0 AS n FROM'));
  }
});

test('normal budget evidence requires the original pre-send snapshot and exact exceeded Core quantities', async () => {
  const {project} = await collectionBudgetPorts();
  const memory = {retainedBytes: 32768, executionBytes: 32768};
  const outcome = {};
  const fact = {phase: 'request_snapshot', dimension: 'retention', requiredRetentionBytes: '131072',
    requiredExecutionBytes: '65536', availableRetentionBytes: '32768', availableExecutionBytes: '32768'};
  assert.equal(project([fact], outcome, memory).verified, true);
  assert.equal(project([{...fact, dimension: 'retention', requiredRetentionBytes: '9223372036854775807'}],
    outcome, memory).requiredRetentionBytes, '9223372036854775807');
  for (const [observed, publicOutcome] of [
    [[], outcome], [[fact, fact], outcome], [[fact], undefined],
    [[fact], {outcome: {kind: 'not_accepted'}}],
    [[fact], {input: {original: true}}],
    [[fact], {attempt: {kind: 'refused'}}],
    [[{...fact, token: 'not-a-diagnostic-field'}], outcome],
    [[{...fact, phase: 'initialization'}], outcome],
    [[{...fact, phase: 'source_free_plan'}], outcome],
    [[{...fact, requiredRetentionBytes: '32768'}], outcome],
    [[{...fact, dimension: 'execution'}], outcome],
    [[{...fact, availableExecutionBytes: '32769'}], outcome],
    ...['-1', '+1', '01', '9223372036854775808', 703186240].map(value =>
      [[{...fact, requiredExecutionBytes: value}], outcome]),
  ]) assert.throws(() => project(observed, publicOutcome, memory));
});

test('normal budget fixture submits once and keeps unrelated public failure as primary', async () => {
  const {project, budgetProgram, run} = await collectionBudgetPorts();
  for (const mode of ['exact', 'no-diagnostic', 'unrelated', 'unexpected-run']) {
    const report: CollectionReport = {cases: [], submits: 0}, observations: ObservationFile[] = [], saved: {path: string; value: unknown}[] = [];
    const primary = Object.assign(new Error('Actual public refusal'), {code: 'MoonBitHostFailure',
      capacity: {phase: 'request_snapshot'}}); // A lookalike error field is insufficient.
    let submissions = 0;
    const execute = () => run({assert, report, phase: 'budget', stateDir: '/fresh-own-budget',
      capacityObservations: observations, originalBudgetRefusal: project, oversizedRowProgram: budgetProgram,
      span: async (_name: string, action: () => unknown) => action(), save: async (path, value) => saved.push({path, value}),
      async open(options: CollectionOpen) {
        assert.equal(options.stateDir, '/fresh-own-budget');
        assert.deepEqual(options.installation.requestMemory, {retainedBytes: 32768, executionBytes: 32768});
        assert.deepEqual(Object.keys(options.installation.authorization), ['observe']);
        return {async startSource(text: string, selection: {format: string}) {
          submissions++; assert.equal(text, budgetProgram()); assert.deepEqual(selection, {format: 'sql'});
          if (mode === 'unexpected-run') return {ref: {original: true}};
          if (mode !== 'no-diagnostic') options.installation!.authorization.observe('preparation_capacity_refused',
            {phase: 'request_snapshot', dimension: 'retention', requiredRetentionBytes: '131072',
              requiredExecutionBytes: '65536', availableRetentionBytes: '32768', availableExecutionBytes: '32768'});
          throw primary;
        }};
      },
      getSubmissionOutcome(value: unknown) {
        if (mode === 'unexpected-run') return {kind: 'ready'};
        assert.equal(value, primary); return mode === 'unrelated' ? {kind: 'not_accepted'} : undefined;
      }, getSubmissionInput: () => undefined, getSubmissionAttempt: () => undefined});
    if (mode === 'exact') {await execute(); assert.equal(report.budgetRefusal!.verified, true);}
    else if (mode === 'unexpected-run') {
      await assert.rejects(execute, {code: 'ERR_ASSERTION'});
      assert.deepEqual(saved.at(-1), {path: 'budget-unexpected-ref-before-close.json', value: {original: true}});
      assert.equal(report.budgetDisposition, 'run_returned'); assert.equal(report.budgetRunTerminal, 'unobserved');
    } else {
      await assert.rejects(execute, error => error === primary);
      assert.equal(report.budgetRefusal, undefined); assert(report.budgetControlFailure);
    }
    assert.equal(submissions, 1); assert.equal(report.submits, 1);
    assert.deepEqual(saved[0], {path: 'budget-input-before-submit.json', value: {format: 'sql', document: budgetProgram()}});
  }
});

test('normal budget parent refuses missing evidence pending close or wrong selected memory', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  for (const mode of ['exact', 'missing', 'outcome', 'memory', 'close', 'fd']) {
    const actual = {phase: 'budget', pid: 12001, sourceFreeMaxWork: 30000000,
      requestMemory: {retainedBytes: 32768, executionBytes: 32768}, submits: 1,
      complete: true, firstClose: 'returned', aliveScopedFD: {before: 0, after: 0},
      cases: [{inputUtf8Bytes: 40017, expectedRefusal: 'request_snapshot', complete: true}],
      budgetDisposition: 'pre_send_capture', budgetInputPublished: false,
      budgetInput: {utf8Bytes: 40017, utf16Units: 40017, arrayElements: 20000, original: 'budget-input-before-submit.json'},
      budgetRefusal: {verified: true, phase: 'request_snapshot', outcome: 'pre_send_capture', classification: 'resource_limit',
        dimension: 'retention', requiredRetentionBytes: '131072', requiredExecutionBytes: '65536',
        availableRetentionBytes: '32768', availableExecutionBytes: '32768'}};
    if (mode === 'missing') delete (actual as { budgetRefusal?: unknown }).budgetRefusal;
    if (mode === 'outcome') actual.budgetRefusal.outcome = 'unknown';
    if (mode === 'memory') actual.requestMemory.executionBytes = 1073741824;
    if (mode === 'close') actual.firstClose = 'pending';
    if (mode === 'fd') actual.aliveScopedFD.after = 1;
    const record: RunPhase = {phase: 'budget', completed: false};
    const execute = () => run({collection: root, record, async command() {
      return {pid: 12001, code: 0, stdout: JSON.stringify(actual)};
    }});
    if (mode === 'exact') {await execute(); assert.equal(record.completed, true);}
    else {await assert.rejects(execute); assert.equal(record.completed, false);}
  }
});

test('packed collection persists Program-removal failure after FIRST close and never removes in Saved', async () => {
  // Execute the actual fixture finalizer with explicit filesystem/close ports.
  // This verifies failure recording, not installed Host or Run behavior.
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const finalizer = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'})
    .body.find(value => value.type === 'TryStatement')!.finalizer;
  const runFinalizer = Function('client', 'span', 'report', 'cleanup', 'failed', 'phase', 'programs',
    'unlink', 'save', 'observeRecordApprovalDescriptors', 'setTimeout', 'stateDir', 'assert', 'progress',
    `return (async () => ${source.slice(finalizer!.start, finalizer!.end)})();`);
  for (const phase of ['budget', 'capture', 'saved', 'large-row-capture', 'large-row-saved']) {
    const events: string[] = [], cleanup: unknown[] = [], report: CollectionReport = {firstClose: 'unobserved'}, observations: ObservationWrite[] = [];
    const failure = Object.assign(new Error('Original Program removal failed'), {code: 'EACCES'});
    await runFinalizer({async close() {events.push('FIRST-close');}},
      async (_name: string, action: () => unknown) => action(), report, cleanup, false, phase, ['first.sql', 'second.sql'],
      async (path: string) => {events.push(path); if (path === 'second.sql') throw failure;},
      async (path: string, value: ReadmeObservation) => observations.push({path, value: structuredClone(value)}),
      async () => ({openPaths: []}), async () => {}, '/authored-test-state', assert, async () => {});
    assert.equal(observations.length, 3);
    assert.equal(observations[0].path, `${phase}.pending.json`);
    assert.equal(observations[0].value.firstClose, 'pending');
    const final = observations.at(-1)!;
    assert.equal(final.path, `${phase}.observation.json`);
    assert.equal(final.value.firstClose, 'returned');
    assert.deepEqual(final.value.aliveScopedFD, {before: 0, after: 0});
    if (phase === 'capture' || phase === 'large-row-capture') {
      assert.deepEqual(events, ['FIRST-close', 'first.sql', 'second.sql']);
      assert.equal(cleanup[0], failure); assert.equal(report.originalProgramsRemovedAfterFirstClose, 1);
      assert.equal(final.value.complete, false);
      assert.deepEqual(final.value.cleanup, [{name: 'Error', code: 'EACCES'}]);
    } else {
      assert.deepEqual(events, ['FIRST-close']); assert.deepEqual(cleanup, []);
      assert.equal(final.value.complete, true);
    }
  }
});

test('collection saves its original primary before pending close and diagnostic failure never masks it', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const finalizer = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'})
    .body.find(value => value.type === 'TryStatement')!.finalizer;
  const invoke = Function('client', 'span', 'report', 'cleanup', 'failed', 'phase', 'programs',
    'unlink', 'save', 'observeRecordApprovalDescriptors', 'setTimeout', 'stateDir', 'assert', 'primary', 'console', 'progress',
    `return (async () => {${source.slice(finalizer!.start + 1, finalizer!.end - 1)}
      ${source.slice(finalizer!.end)}})();`);
  for (const phase of ['capture', 'large-row-capture']) for (const writeFails of [false, true]) {
    const primary = Object.assign(new Error('OriginalWaitRefusal'), {code: 'OriginalWaitRefusal'});
    const report: CollectionReport = {phase, pid: 123, firstFailedStep: 'wait-100000',
      primary: {name: primary.name, code: primary.code}, submits: 4};
    const events: string[] = [], stored: ObservationWrite[] = [];
    let release!: () => void, entered!: () => void;
    const closing = new Promise<void>(resolve => {release = resolve;});
    const started = new Promise<void>(resolve => {entered = resolve;});
    const result = invoke({async close() {events.push('close'); entered(); await closing;}},
      async (_name: string, action: () => unknown) => action(), report, [], true, phase, [],
      async () => assert.fail('Failed capture cannot remove input'),
      async (path: string, value: ReadmeObservation) => {
        events.push('save'); stored.push({path, value: structuredClone(value)});
        if (writeFails) throw Object.assign(new Error('DiagnosticWriteRefused'), {code: 'EACCES'});
      }, async () => ({openPaths: []}), async () => {}, '/authored-state', assert, primary, {log() {}}, async () => {});
    // Install rejection handling before releasing the controlled close.
    const rejected = assert.rejects(result, error => error === primary);
    await started;
    assert.deepEqual(events, ['save', 'close']);
    assert.equal(stored[0].value.firstClose, 'pending');
    assert.deepEqual(stored[0].value.primary, {name: primary.name, code: primary.code});
    assert.equal(stored[0].value.complete, false);
    release(); await rejected;
    assert.equal(report.firstClose, 'returned');
    assert.equal(report.diagnosticErrors!.length, writeFails ? 3 : 0);
    assert.equal(report.complete, false);
  }
});

test('budget failure keeps delivered quantities and completed phase bounds before pending FIRST close', async () => {
  // Execute the original child body with explicit public/filesystem ports.
  // This checks evidence custody, not real Core admission or installed cleanup.
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const first = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(value => value.type !== 'ImportDeclaration');
  const invoke = Function('ports', `return (async () => {
    const {assert,readFile,writeFile,unlink,join,setTimeout,open,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
      observeRecordApprovalDescriptors,process,console}=ports;
    ${source.slice(first!.start)}
  })();`);
  const fact = {phase: 'source_free_plan', dimension: 'execution', requiredRetentionBytes: '203770432',
    requiredExecutionBytes: '703186240', availableRetentionBytes: '536870912', availableExecutionBytes: '536870912'};
  for (const mode of ['unrelated-public-failure', 'unexpected-run']) {
    const stored: ObservationWrite[] = [], events: string[] = [];
    const primary = Object.assign(new Error('Actual unrelated public failure'), {code: 'ClientHostFailure'});
    let release!: () => void, entered!: () => void, submissions = 0;
    const closing = new Promise<void>(resolve => {release = resolve;});
    const started = new Promise<void>(resolve => {entered = resolve;});
    const result = invoke({assert,join,
      process: {argv: ['node', 'fixture', 'budget', '/fresh-own/handoff.json'],
        pid: 123, cwd: () => '/fresh-own', hrtime: process.hrtime, cpuUsage: process.cpuUsage},
      console: {log() {}}, readFile: () => assert.fail('No Saved or input read'),
      unlink: () => assert.fail('No failed input removal'), setTimeout: async () => {},
      observeRecordApprovalDescriptors: async () => ({openPaths: []}),
      async writeFile(path: string, bytes: string | Buffer) {events.push(`save:${path}`); stored.push({path, value: JSON.parse(bytes as string)});},
      getSubmissionOutcome(value: unknown) {
        if (mode !== 'unexpected-run') assert.strictEqual(value, primary);
        return undefined;
      }, getSubmissionInput: () => undefined, getSubmissionAttempt: () => undefined,
      async open(options: CollectionOpen) {
        return {async startSource() {
          submissions++;
          if (mode === 'unexpected-run') return {ref: {original: true}};
          options.installation!.authorization.observe('preparation_capacity_refused', fact);
          throw primary;
        }, async close() {events.push('FIRST-close'); entered(); await closing;}};
      }});
    const rejected = assert.rejects(result, error => mode === 'unexpected-run'
      ? (error as FixtureError).code === 'ERR_ASSERTION' : error === primary);
    await started;
    const pending = stored.find(value => value.path === 'budget.pending.json')!.value;
    assert.equal(pending.firstClose, 'pending'); assert.equal(pending.complete, false);
    assert.equal(pending.submits, 1); assert.equal(submissions, 1);
    assert.deepEqual(pending.capacityObservations, mode === 'unexpected-run' ? [] : [fact]);
    assert.deepEqual(pending.phases.map((value: {name: string}) => value.name), ['open', 'submit-budget-refusal']);
    assert(pending.phases.every(value => value.wallNs > 0 && value.endedAt !== undefined));
    assert.equal(pending.budgetRefusal, undefined, 'Delivered quantities alone never certify a refusal');
    assert.equal(pending.primary.code, mode === 'unexpected-run' ? 'ERR_ASSERTION' : primary.code);
    assert(events.indexOf('save:budget.pending.json') < events.indexOf('FIRST-close'));
    if (mode === 'unexpected-run') assert.deepEqual(stored.find(value => value.path === 'budget-unexpected-ref-before-close.json'),
      {path: 'budget-unexpected-ref-before-close.json', value: {original: true}});
    release(); await rejected;
    const final = stored.at(-1)!.value;
    assert.equal(final.firstClose, 'returned'); assert.equal(final.complete, false);
    assert.deepEqual(final.capacityObservations, pending.capacityObservations);
  }
});

test('collection full stream drains all 100k original rows and refuses truncation or changed rows', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const declaration = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'})
    .body.find(value => value.type === 'FunctionDeclaration' && value.id.name === 'drainOriginalRows');
  assert(declaration);
  const drain = Function('assert', `return (${source.slice(declaration.start, declaration.end)});`)(assert);
  for (const [count, changed] of [[100000, false], [99999, false], [100000, true]] as const) {
    let delivered = 0, closed = 0, opened = 0;
    const result = {rows() {opened++;return (async function* () {
      try {
        for (let n = 0; n < count; n++) {delivered++;yield {n: changed && n === 59999 ? 1 : 0};}
      } finally {closed++;}
    })();}};
    if (count === 100000 && !changed) {
      assert.deepEqual(await drain(result, 100000), {rows: 100000, complete: true});
      assert.equal(delivered, 100000);
    } else await assert.rejects(drain(result, 100000), {code: 'ERR_ASSERTION'});
    assert.equal(opened, 1); assert.equal(closed, 1);
  }
});

test('collection operation intervals retain actual monotonic and own-child CPU bounds on success and failure', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const declarations = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .filter(value => value.type === 'VariableDeclaration').flatMap(value => value.declarations);
  const load = (name: string, ports: Record<string, unknown>) => {
    const declaration = declarations.find(value => (value.id as {name: string}).name === name); assert(declaration);
    return Function(...Object.keys(ports), `return (${source.slice(declaration.init!.start, declaration.init!.end)});`)
      (...Object.values(ports));
  };
  const report: CollectionTiming = {pid: process.pid, complete: false, firstClose: 'unobserved', phases: []}, records: {path: string; value: CollectionTiming & {event: string; step: unknown}}[] = [];
  const progress = load('progress', {report, process, started: process.hrtime.bigint(), phase: 'capture',
    async save(path: string, value: CollectionTiming & {event: string; step: unknown}) {records.push({path, value: structuredClone(value)});}});
  const span = load('span', {report, process, progress});
  const primary = new Error('OriginalPublicOperationFailed');
  let called = 0;
  assert.equal(await span('original-all', async () => {called++; return 100000;}), 100000);
  await assert.rejects(span('original-Saved', async () => {called++; throw primary;}), error => error === primary);
  assert.equal(called, 2); assert.equal(report.firstFailedStep, 'original-Saved');
  assert.equal(report.phases.length, 2);
  assert.deepEqual(records.map(({path, value}) => [path, value.event, value.step]), [
    ['capture.progress.json', 'start', 'original-all'], ['capture.progress.json', 'end', 'original-all'],
    ['capture.progress.json', 'start', 'original-Saved'], ['capture.progress.json', 'end', 'original-Saved'],
  ]);
  assert.equal(records[0].value.phases[0].endedAt, undefined);
  assert.equal(records[1].value.phases[0].complete, true);
  assert.equal(records[2].value.phases[1].endedAt, undefined);
  assert.equal(records[3].value.phases[1].complete, false);
  assert(records.every(({value}) => value.complete === false && value.firstClose === 'unobserved'));
  assert.equal(report.diagnosticErrors, undefined);
  for (const timing of report.phases) {
    assert(timing.wallNs > 0 && Number.isSafeInteger(timing.wallNs));
    assert(Number.isSafeInteger(timing.cpuUserUs) && timing.cpuUserUs >= 0);
    assert(Number.isSafeInteger(timing.cpuSystemUs) && timing.cpuSystemUs >= 0);
    assert(Date.parse(timing.endedAt) >= Date.parse(timing.startedAt));
    assert(timing.scope.includes('inclusive') && timing.scope.includes('overhead'));
  }
});

async function runnerFunctions(relative = './test-packed-readme-workflows.mjs') {
  const url = new URL(relative, import.meta.url);
  const source = await readFile(url, 'utf8');
  const declarations = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .map(value => value.type === 'ExportNamedDeclaration' ? value.declaration : value)
    .filter(value => value?.type === 'FunctionDeclaration');
  return (name: string, ports: InjectedRunnerPorts) => {
    if (name === 'runPackedReadmeWorkflows') {
      const runAcquiredSerializationConsumer: NonNullable<InjectedRunnerPorts['runAcquiredSerializationConsumer']> = async ({report}) => {
        report.acquiredSerialization.complete = true;
      };
      ports = {runAcquiredSerializationConsumer, ...ports};
    }
    const node = declarations.find(value => (value.id as {name: string}).name === name);
    assert(node, `Missing actual runner ${name}`);
    // Retain the original module coordinate when compiling its actual function
    // with explicit test ports; Function itself has no import.meta binding.
    const body = source.slice(node.start, node.end).replaceAll('import.meta.url',
      JSON.stringify(url.href));
    return Function(...Object.keys(ports), `return (${body});`)(...Object.values(ports));
  };
}

test('collection aggregate requires completed full stream independently of successful all collection', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const actual = {phase: 'capture', pid: 123, complete: true, firstClose: 'returned',
    aliveScopedFD: {before: 0, after: 0}, submits: 6, sourceFreeMaxWork: 30000000,
    requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824},
    cases: [9999, 10000, 10001, 100000].map(count => ({count})),
    fullStream: {rows: 100000, complete: true},
    controls: {tighterRows: true, collectionBytes: true, wireBytes: true, rowWireBytes: true,
      rowBytes: true, originalChargeBeforeValidation: true, boundedBatches: true,
      batchBytes: true, earlyBreak: true, readerCancellation: true},
    oversizedRow: {rows: 1, arrayElements: 20000, maxRowRetainedValueBytes: 1048576, expectedRefusal: 'ResultRowRetainedLimit', complete: true},
    largeRow: {ref: {run: 'same-large'}, resultName: 'large', rows: 1, fields: 17, textUnitsPerField: 64000, wireBytes: 1088144, aboveLegacyRowWireBytes: 1048576,
      explicitRefusal: 'ResultRowWireLimit', sameRunRecovery: true, complete: true},
    originalProgramsRemovedAfterFirstClose: 6};
  for (const fullStream of [actual.fullStream, undefined, {rows: 99999, complete: true}]) {
    const record: RunPhase = {phase: 'capture'};
    const promise = run({collection: root, record, async command() {
      return {pid: 123, code: 0, wallNs: 10, stdout: JSON.stringify({...actual, fullStream})};
    }});
    if (fullStream === actual.fullStream) {
      await promise; assert.equal(record.status, 'passed'); assert.equal(record.completed, true);
    } else {
      await assert.rejects(promise, {code: 'ERR_ASSERTION'});
      assert.equal(record.status, 'failed'); assert.notEqual(record.completed, true);
    }
  }
});

test('collection timeout retains only its actual child pending primary and never infers close return', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const failure = Object.assign(new Error('Whole child timeout'), {commandResult:
    {pid: 123, code: null, signal: 'SIGTERM', wallNs: 10, stdout: ''}});
  const original = {phase: 'capture', pid: 123, primary: {code: 'OriginalWaitRefusal'},
    firstClose: 'pending', complete: false};
  for (const partial of [original, {...original, pid: 456}, {...original, phase: 'saved'}]) {
    await writeFile(join(root, 'capture.pending.json'), JSON.stringify(partial));
    const record: RunPhase = {phase: 'capture'};
    await assert.rejects(run({collection: root, record, command: async () => {throw failure;}}),
      error => error === failure);
    assert.equal(record.status, 'failed'); assert.equal(record.completed, undefined);
    if (partial === original) {
      assert.deepEqual(record.partialObservation, original);
      assert.equal(record.partialObservation!.firstClose, 'pending');
    } else {
      assert.equal(record.partialObservation, undefined); assert(record.partialObservationUnavailable);
    }
  }
});

test('collection timeout retains bounded same-child last progress separately from its final outcome', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const original = {phase: 'capture', pid: 123, event: 'start', step: 'submit-oversized-row',
    elapsedNs: 118000000000, complete: false, firstClose: 'unobserved',
    currentRunResult: {kind: 'source', purpose: 'oversized-row'},
    phases: [{name: 'all-100000', complete: true}, {name: 'submit-oversized-row'}]};
  for (const mode of ['exact', 'foreign-pid', 'foreign-phase', 'unknown-child', 'invalid-event',
    'invalid-elapsed', 'long-history', 'too-large', 'completed-progress']) {
    const progress = structuredClone(original);
    if (mode === 'foreign-pid') progress.pid++;
    if (mode === 'foreign-phase') progress.phase = 'saved';
    if (mode === 'invalid-event') progress.event = 'invented';
    if (mode === 'invalid-elapsed') progress.elapsedNs = -1;
    if (mode === 'long-history') progress.phases = new Array(65).fill({name: 'step'});
    if (mode === 'too-large') progress.step = 'x'.repeat(131073);
    if (mode === 'completed-progress') Object.assign(progress, {event: 'complete', step: null,
      complete: true, firstClose: 'returned'});
    await writeFile(join(root, 'capture.progress.json'), JSON.stringify(progress));
    const failure = Object.assign(new Error('Whole child timeout'), {commandResult:
      {pid: mode === 'unknown-child' ? null : 123, code: null, signal: 'SIGTERM', stdout: ''}});
    const record: RunPhase = {phase: 'capture'}; let commands = 0;
    await assert.rejects(run({collection: root, record, async command(_exe: string, _args: readonly string[], options: CommandOptions) {
      commands++; assert.equal(options.timeout, 120000); throw failure;
    }}), error => error === failure);
    assert.equal(commands, 1); assert.equal(record.status, 'failed'); assert.notEqual(record.completed, true);
    assert.equal(record.partialObservation, undefined);
    assert(record.partialObservationUnavailable);
    if (mode === 'exact' || mode === 'completed-progress') {
      assert.deepEqual(record.progressObservation, progress);
      assert.equal(record.firstClose, undefined, 'Progress is not a final close acknowledgement');
    } else {
      assert.equal(record.progressObservation, undefined); assert(record.progressObservationUnavailable);
    }
  }
});

test('README timeout retains the same child primary while close is still unconfirmed', async t => {
  for (const pid of [123, 456]) {
    const {root, consumer} = await scratch(t);
    const failure = Object.assign(new Error('Whole child timeout'), {commandResult:
      {pid: 123, code: null, signal: 'SIGTERM', wallNs: 10, stdout: ''}});
    let metric;
    await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
      counts: {coldSamples: 1}, onMetric: value => {metric = value;},
      async command(_command: string, _args: readonly string[], options: CommandOptions) {
        assert.equal(options.timeout, 30000);
        await writeFile(join(options.cwd, 'capture.pending.json'), JSON.stringify({phase: 'capture', pid,
          code: 'OriginalWaitRefusal', firstFailedStep: 'wait for original Checkpoint',
          firstClose: {attempted: true, returned: false, state: 'pending'}}));
        throw failure;
      }}), error => error === failure);
    const record: RunPhase = (metric!.samples[0] as unknown as ReadmeMetricSample).phases[0];
    assert.equal(record.completed, false);
    if (pid === 123) {
      assert.equal(record.partialObservation!.code, 'OriginalWaitRefusal');
      assert.equal(record.partialObservation!.firstClose!.returned, false);
      assert.equal(record.partialObservation!.firstClose!.state, 'pending');
    } else {
      assert.equal(record.partialObservation, undefined); assert(record.partialObservationUnavailable);
    }
  }
});

test('independent normal consumers continue after collection and variant failure and retain all original errors', async t => {
  // Exercise the actual orchestration with explicit package and command ports;
  // these synthetic outcomes do not qualify product or installed execution.
  const {root, consumer} = await scratch(t), output = join(root, 'out'), calls: {template: string; variant: string}[] = [];
  const load = await runnerFunctions();
  const collectionFailure = new Error('Original collection failure'), variantFailure = new Error('Original churn failure');
  const cleanupFailure = new Error('Original alias cleanup failure');
  const verifyNodeBenchmarkPackages = async () => {};
  const runReadmeCases = load('runReadmeCases', {verifyNodeBenchmarkPackages, assert, writeFile, join,
    nodeBenchmarkFailure, async mockWorkflowMetrics({template, variant, onMetric}) {
      calls.push({template, variant});
      const failed = template === 'churn-risk-mock' && variant === 'readme';
      await onMetric({samples: [{completed: !failed, verified: !failed}]});
      if (failed) throw variantFailure;
    }});
  const before = {clean: true, revision: 'a'.repeat(40)};
  const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
    process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/authored-normal-input'}, version: 'explicit-test',
      platform: 'explicit-test', arch: 'explicit-test'}, fileURLToPath: () => repository,
    URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40), mkdir, join, writeFile,
    packedReadmeCases, packedCompositionCases, packedEffectControlCases,
    runPackedAccountControls: async ({report}) => {report.account.completed = true; report.account.status = 'passed';},
    runPackedDependencyBoundaries: explicitDependencySuccess,
    runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
    runMockEffectControls: async ({records}) => records.forEach(record => {record.completed = true; record.status = 'passed';}),
    nodeBenchmarkFailure, execute: async () => assert.fail('No product command'),
    prepareHealthPackages: async () => ({consumer, manifest: {}, manifestPath: '/authored-manifest'}),
    runCollectionConsumer: async ({report, cleanup}) => {
      report.collection.find(value => value.phase === 'capture')!.status = 'failed';
      cleanup.push(cleanupFailure); throw collectionFailure;
    }, runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => {row.completed = true; row.status = 'passed';}),
    runReadmeCases, verifyNodeBenchmarkPackages});
  await assert.rejects(run(output), error => {
    assert(error instanceof AggregateError); assert.equal(error.cause, collectionFailure);
    assert.deepEqual(error.errors, [collectionFailure, variantFailure, cleanupFailure]); return true;
  });
  assert.deepEqual(calls, [...packedReadmeCases, ...packedCompositionCases]);
  const report: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
  assert.equal(report.complete, false);
  assert.deepEqual(report.cases.map(value => value.status), ['failed', 'passed', 'passed']);
  assert.deepEqual(report.compositions.map(value => value.status), packedCompositionCases.map(() => 'passed'));
  const saved = report.collection.find(value => value.phase === 'saved')!;
  assert.equal(saved.status, 'unexecuted');
  assert.match(saved.unexecutedReason!, /completed original 100000 Result/u);
  assert.equal(report.failures.length, 2); assert.equal(report.cleanup.length, 1);
});

test('each required Model composition is distinct from README three and cannot pass failed or unexecuted', async t => {
  assert.equal(packedReadmeCases.length, 3);
  assert.deepEqual(packedCompositionCases, [
    {template: 'deal-review-mock', variant: 'two-models-whole'},
    {template: 'deal-review-mock', variant: 'two-models-joined-inputs'},
    {template: 'deal-review-mock', variant: 'two-models-joined-whole'},
    {template: 'churn-risk-mock', variant: 'terminal-infer'},
    {template: 'churn-risk-mock', variant: 'terminal-content'},
  ]);
  assert(packedCompositionCases.every(selected => !packedReadmeCases.some(value => (value.variant as string) === selected.variant)));
  const scenarios: {mode: string; selected?: string}[] = [{mode: 'passed'}, ...packedCompositionCases.flatMap(({variant}) =>
    ['failed', 'unexecuted'].map(mode => ({mode, selected: variant})))];
  for (const {mode, selected} of scenarios) {
    const {root, consumer} = await scratch(t), output = join(root, 'out'), load = await runnerFunctions(), calls: unknown[] = [];
    const failure = new Error('OriginalMixedCompositionFailed'), prepared = {consumer, manifest: {}, manifestPath: '/exact-original'};
    const verifyNodeBenchmarkPackages = async (manifest: unknown, manifestPath: string, actual: unknown) => {
      assert.strictEqual(manifest, prepared.manifest); assert.equal(manifestPath, prepared.manifestPath);
      assert.equal(actual, consumer);
    };
    const runCases = load('runReadmeCases', {verifyNodeBenchmarkPackages, assert, writeFile, join,
      nodeBenchmarkFailure, async mockWorkflowMetrics({template, variant, onMetric, prepared: actual}) {
        assert.strictEqual(actual, prepared); calls.push({template, variant});
        const failed = mode === 'failed' && variant === selected;
        await onMetric({samples: [{completed: !failed, verified: !failed}]});
        if (failed) throw failure;
      }});
    const before = {clean: true, revision: 'a'.repeat(40)};
    const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
      process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/authored-original'}, version: 'explicit-test',
        platform: 'explicit-test', arch: 'explicit-test'}, fileURLToPath: () => repository,
      URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40), mkdir, join, writeFile,
      packedReadmeCases, packedCompositionCases, packedEffectControlCases,
      runPackedAccountControls: async ({report}) => {report.account.completed = true; report.account.status = 'passed';},
    runPackedDependencyBoundaries: explicitDependencySuccess,
    runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
      runMockEffectControls: async ({records}) => records.forEach(record => {record.completed = true; record.status = 'passed';}),
      nodeBenchmarkFailure,
      execute: async () => assert.fail('No product command'), prepareHealthPackages: async () => prepared,
      runCollectionConsumer: async ({report}) => report.collection.forEach(row => {row.completed = true; row.status = 'passed';}),
      runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => {row.completed = true; row.status = 'passed';}),
      runReadmeCases: async options => {
        await runCases({...options, cases: (options.cases ?? options.report.cases).filter(value =>
          mode !== 'unexecuted' || value.variant !== selected)});
      }, verifyNodeBenchmarkPackages});
    if (mode === 'passed') assert.equal((await run(output)).complete, true);
    else await assert.rejects(run(output), error => mode === 'failed' ? error === failure : (error as FixtureError).code === 'ERR_ASSERTION');
    assert.deepEqual(calls, [...packedReadmeCases, ...packedCompositionCases].filter(value =>
      mode !== 'unexecuted' || value.variant !== selected));
    const report: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
    assert.equal(report.complete, mode === 'passed');
    for (const composition of report.compositions) {
      assert.equal(composition.status, composition.variant === selected ? mode : 'passed');
      assert.equal(composition.completed, composition.status === 'passed');
    }
    assert(report.cases.every(value => value.completed));
  }
});

test('required normal install enables lifecycle explicitly and preserves original install failure', async t => {
  const {root} = await scratch(t);
  const source = await readFile(new URL('./health-monitor-adapters.mjs', import.meta.url), 'utf8');
  const node = (parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(value => value.type === 'ExportNamedDeclaration' &&
      (value.declaration as {id?: {name?: string}} | undefined)?.id?.name === 'prepareHealthPackages') as
      {declaration: {start: number; end: number}}).declaration;
  const names = ['client-wire', 'sdk', 'run-host-core', 'local-node', 'node'];
  const manifest = {sourceSha: 'a'.repeat(40), packages: names.map(name =>
    ({name: '@actql/' + name, file: name + '.tgz'}))};
  const retained = join(root, 'original-manifest.json');
  await writeFile(retained, JSON.stringify(manifest));
  let verified = 0;
  // Exercise actual argument/routing code with an explicit verifier port.
  // No package bytes, npm execution or installation acceptance is fabricated.
  const prepare = Function('assert', 'mkdir', 'join', 'lstat', 'readFile', 'writeFile', 'CLIENT_PACKAGES',
    'resolve', 'dirname', 'verifyNodeBenchmarkPackages', `return (${source.slice(node.start, node.end)});`)(
    assert, mkdir, join, async () => ({isDirectory: () => false}), readFile, writeFile, names,
    (value: unknown) => value, dirname, async () => {verified++;});
  for (const mode of [undefined, false, true, 'install-failed']) {
    const directory = join(root, 'install-' + String(mode)); await mkdir(directory);
    const primary = new Error('Original lifecycle failure'), calls: unknown[] = [], before = verified;
    const execute = () => prepare({repository, root: directory, source: {sha: manifest.sourceSha, dirty: false},
      retained, ...(mode === undefined ? {} : {normalLifecycle: mode === 'install-failed' ? true : mode}),
      async command(command: string, args: readonly string[], options: CommandOptions) {
        calls.push({command, args, options});
        if (mode === 'install-failed') throw primary;
      }});
    if (mode === 'install-failed') {
      await assert.rejects(execute, error => error === primary);
      assert.equal(verified, before, 'Never qualify a failed lifecycle install');
    } else {await execute(); assert.equal(verified, before + 1);}
    assert.equal(calls.length, 1); assert.equal((calls[0] as CommandRecord).command, 'npm');
    assert.deepEqual((calls[0] as CommandRecord).args.slice(0, 3), ['install', '--offline',
      mode === true || mode === 'install-failed' ? '--ignore-scripts=false' : '--ignore-scripts']);
    assert.equal((calls[0] as CommandRecord).args.filter((arg: string) => arg.startsWith('--ignore-scripts')).length, 1);
    assert.equal((calls[0] as CommandRecord).options.name, 'install-node');
  }
});

test('failed shared package preparation records every dependent as unexecuted and runs no consumer', async t => {
  const {root} = await scratch(t), output = join(root, 'out'), load = await runnerFunctions();
  const failure = new Error('Original normal package mismatch'), before = {clean: true, revision: 'a'.repeat(40)};
  const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
    process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/authored-normal-input'}, version: 'explicit-test',
      platform: 'explicit-test', arch: 'explicit-test'}, fileURLToPath: () => repository, URL,
    checkoutState: () => before, execFileSync: () => 'b'.repeat(40), mkdir, join, writeFile,
    packedReadmeCases, packedCompositionCases, packedEffectControlCases,
    runPackedAccountControls: async ({report}) => {report.account.completed = true; report.account.status = 'passed';},
    runPackedDependencyBoundaries: explicitDependencySuccess,
    runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
    runMockEffectControls: async ({records}) => records.forEach(record => {record.completed = true; record.status = 'passed';}),
    nodeBenchmarkFailure, execute: async () => assert.fail('No product command'),
    prepareHealthPackages: async options => {assert.equal(options.normalLifecycle, true); throw failure;},
    runCollectionConsumer: async () => assert.fail('No collection with failed shared input'),
    runProjectFileJoinConsumer: async () => assert.fail('No Project JOIN with failed shared input'),
    runReadmeCases: async () => assert.fail('No README with failed shared input'),
    verifyNodeBenchmarkPackages: async () => assert.fail('No successful prepared input')});
  await assert.rejects(run(output), error => error === failure);
  const report: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
  assert.deepEqual(report.collection.map(value => value.phase), ['budget', 'memory-recovery', 'work-recovery', 'accepted-memory-recovery', 'capture', 'saved', 'large-row-capture', 'large-row-saved']);
  assert.equal(report.complete, false);
  assert([report.account, ...report.collection, ...report.projectFiles, ...report.cases, ...report.compositions, ...report.controls].every(value =>
    value.status === 'unexecuted' && value.completed === false && value.unexecutedReason));
  assert.equal(report.failures.length, 1);
});

test('failed collection capture never runs its dependent Saved and returns its exact software alias', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions(), commands: string[] = [];
  const failure = Object.assign(new Error('Original capture failure'), {commandResult:
    {pid: 123, code: 1, signal: null, wallNs: 10, stdout: ''}});
  const report: {collection: RunPhase[]} = {collection: ['capture', 'saved'].map(phase =>
    ({phase, completed: false, status: 'unexecuted'}))}, cleanup: unknown[] = [];
  const runCollectionPhase = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const completedCollectionCapture = load('completedCollectionCapture', {readFile, join, assert});
  const run = load('runCollectionConsumer', {join, dirname, mkdir, copyFile, writeFile,
    symlink, unlink, readlink, assert, process, nodeBenchmarkFailure, runCollectionPhase, completedCollectionCapture});
  await assert.rejects(run({prepared: {consumer}, root, repository, report, cleanup,
    async command(_executable: string, _args: readonly string[], options: CommandOptions) {commands.push(options.name); throw failure;}}),
  error => error === failure);
  assert.deepEqual(commands, ['collection-capture']); assert.deepEqual(cleanup, []);
  assert.equal(report.collection[0].status, 'failed'); assert.equal(report.collection[0].exitCode, 1);
  assert.equal(report.collection[1].status, 'unexecuted');
  assert(!(await readdir(join(root, 'collection'))).includes('node_modules'));
});

test('required Native counter stays case-scoped and nonzero through the original dispatcher', async () => {
  const source = await readFile(new URL('./test-native-core.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const file = 'src/cmd/native_client/local_project_mock_physical_scoped_wbtest.mbt';
  type Node = {type: string; start: number; end: number; name?: string; value?: Node | string; async?: boolean;
    callee: Node; arguments: Node[]; params: Node[]; imported?: Node; local: Node;
    body: Node & Node[]; properties: Node[]; argument: Node; declarations: Node[];
    id: Node; init: Node; test: Node; consequent: Node; left: Node; right: Node; elements: Node[];
    object: Node; property: Node; key: Node; expression: Node; source: Node; specifiers: Node[]};
  const matches: {node: Node; parents: Node[]; environment: Node}[] = [], nodes: Node[] = [];
  function visit(node: Node, parents: Node[]) {
    if (node === null || typeof node !== 'object') return;
    nodes.push(node);
    if (node.type === 'CallExpression' && node.callee.name === 'spawn') {
      const environment = node.arguments[2]?.properties?.find(value => value.key?.name === 'env')?.value as Node | undefined;
      if (environment?.type === 'CallExpression' &&
        environment.callee.name === 'nativeCoreScopedChildEnvironment') {
        matches.push({node, parents, environment});
      }
    }
    for (const value of Object.values(node!)) {
      if (Array.isArray(value)) value.forEach(child => visit(child, [...parents, node]));
      else if (value && typeof value === 'object') visit(value as Node, [...parents, node]);
    }
  }
  visit(tree as unknown as Node, []); assert.equal(matches.length, 1);
  const {node, parents, environment} = matches[0];
  assert.equal(parents.at(-1)!.type, 'VariableDeclarator');
  assert.equal(parents.at(-1)!.id.name, 'child');
  const profile = parents.find(value => value.type === 'VariableDeclarator' && value.id.name === 'runScopedProfile');
  assert.equal(profile!.init.async, true);
  const result = parents.find(value => value.type === 'VariableDeclarator' && value.id.name === 'result');
  assert.equal(result!.init.type, 'AwaitExpression');
  assert.equal(result!.init.argument.type, 'NewExpression');
  assert.equal(result!.init.argument.callee.name, 'Promise');
  const executor = result!.init.argument.arguments[0];
  const close = nodes.find(value => value.type === 'CallExpression' && value.start >= executor.start &&
    value.end <= executor.end && value.callee.type === 'MemberExpression' &&
    value.callee.object.name === 'child' && value.callee.property.name === 'once' && value.arguments[0].value === 'close');
  assert(close);
  assert.deepEqual(close.arguments[1].params.map(value => value.name), ['status', 'signal']);
  const resolved = close.arguments[1].body;
  assert.equal(resolved.callee.name, 'resolve');
  assert.deepEqual(resolved.arguments[0].properties.map(value => value.key.name), ['status', 'signal', 'error']);
  const loop = [...parents].reverse().find(value => value.type === 'ForOfStatement');
  const resultIndex = loop!.body.body.findIndex(value => value.type === 'VariableDeclaration' &&
    value.declarations.some(declaration => declaration === result));
  const guard = loop!.body.body[resultIndex + 1];
  assert.equal(guard.type, 'IfStatement');
  assert.equal(source.slice(guard.test.start, guard.test.end), 'result.error || result.status !== 0');
  assert.equal(guard.consequent.type, 'ReturnStatement');
  assert.equal(guard.consequent.argument.name, 'result');
  assert.equal(loop!.right.callee.name, 'nativeCoreScopedSavedPolicyPhases');
  assert.equal(loop!.right.arguments[0].name, 'test');
  assert.equal(resultIndex + 2, loop!.body.body.length);
  const cases = parents.findLast(value => value.type === 'ForOfStatement' && value !== loop);
  assert.equal(cases!.right.callee.object.name, 'tests');
  assert.equal(cases!.right.callee.property.name, 'entries');
  const phaseIndex = cases!.body.body.indexOf(loop!);
  assert(phaseIndex >= 0);
  const increment = cases!.body.body[phaseIndex + 1].expression;
  assert.equal(increment.type, 'UpdateExpression'); assert.equal(increment.argument.name, 'passedCases');
  const calls = nodes.filter(value => value.type === 'CallExpression');
  assert(calls.some(value => source.slice(value.start, value.end) === 'Promise.allSettled(profiles.map(runScopedProfile))'));
  assert(calls.some(value => source.slice(value.start, value.end) === 'checkChild(outcome.value)'));
  assert((tree as unknown as Node).body.some(value => value.type === 'ImportDeclaration' &&
    value.source.value === './native-core-test-selection.mjs' && value.specifiers.some(specifier =>
      specifier.imported?.name === 'nativeCoreScopedChildEnvironment' &&
      specifier.local.name === 'nativeCoreScopedChildEnvironment')));
  assert.equal(environment.arguments.length, 2);
  assert.equal(environment.arguments[0].type, 'Identifier');
  assert.equal(environment.arguments[0].name, 'test');
  const childEnvironment = (test: Parameters<typeof nativeCoreScopedChildEnvironment>[0]) => nativeCoreScopedChildEnvironment(test, {
    fixtureEnvironment: {}, profileEnvironment: {},
    physical: {}, content: {}, fileReceiptCheckpoint: {},
  });
  const selectedTest = {source: file, index: 31,
    name: 'Native Mock Account opens its original consuming Journal Read before Model dispatch'};
  assert.equal(childEnvironment(selectedTest).ACTQL_NATIVE_TIMINGS, '1');
  for (const test of [{source: file, index: selectedTest.index},
    {...selectedTest, name: 'An unrelated scoped Native case'},
    {...selectedTest, source: 'src/platform_native/client_host/another.mbt'}]) {
    assert.equal(childEnvironment(test).ACTQL_NATIVE_TIMINGS, undefined);
  }
  const command = source.slice(node.start, node.end);
  assert(command.includes("runFocusedTests('moon'"));
  assert(command.includes('expectedTests: 1'));
  const originalArgs = ['--target', 'native', '--release', file, '--index', String(selectedTest.index),
    '--target-dir', '/original/target'];
  const inline = node.arguments[1].elements[2];
  const childCode = runInNewContext(source.slice(inline.start, inline.end), {
    JSON, scopedArgs: originalArgs, timeout: 1234, scopedScratch: {path: '/original/evidence'},
  });
  const prefix = "import {runFocusedTests} from './scripts/test-execution.mjs'; ";
  assert(childCode.startsWith(prefix));
  const execution: {exitCode?: number} = {};
  runInNewContext(childCode.slice(prefix.length), {process: execution, runFocusedTests(kind: string, args: string[], options: {cwd?: string; env?: NodeJS.ProcessEnv; expectedTests?: number; timeout?: number; evidenceScratch?: string}) {
    assert.equal(kind, 'moon'); assert.deepEqual(Array.from(args), originalArgs);
    assert.equal(options.expectedTests, 1); assert.equal(options.timeout, 1234);
    assert.equal(options.evidenceScratch, '/original/evidence');
    return 7;
  }});
  assert.equal(execution.exitCode, 7, 'The exact inline counter cannot turn a failed original case into success');
  assert(gateJobs.includes('native')); assert(workflow.jobs.check.needs.includes('native'));
  assert.equal(workflow.jobs.native.env?.ACTQL_NATIVE_TIMINGS, undefined);
  for (const name of ['native-workloads', 'native-http', 'native-macos-workloads', 'native-http-macos'])
    assert(workflow.jobs[name].steps.every(step => step.env?.ACTQL_NATIVE_TIMINGS === undefined));
});


test('completed original collection Saved is independent of a later capture case failure', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions(), commands: string[] = [];
  const original = {ref: {nonce: 'authored-reference'}, resultName: 'actual-sole-result', count: 100000};
  const capture = {phase: 'capture', pid: 123, complete: false, firstClose: 'returned',
    aliveScopedFD: {before: 0, after: 0}, cleanup: [], cases: [{...original, complete: true}]};
  const failure = Object.assign(new Error('Later oversized case refused'), {commandResult:
    {pid: 123, code: 1, signal: null, wallNs: 10, stdout: ''}});
  const report: {collection: RunPhase[]} = {collection: ['capture', 'saved'].map(phase =>
    ({phase, completed: false, status: 'unexecuted'}))}, cleanup: unknown[] = [];
  const runCollectionPhase = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const completedCollectionCapture = load('completedCollectionCapture', {readFile, join, assert});
  const run = load('runCollectionConsumer', {join, dirname, mkdir, copyFile, writeFile,
    symlink, unlink, readlink, assert, process, nodeBenchmarkFailure, runCollectionPhase, completedCollectionCapture});
  await assert.rejects(run({prepared: {consumer}, root, repository, report, cleanup,
    async command(_executable: string, args: readonly string[], options: CommandOptions) {
      assert.equal(options.timeout, 120000); commands.push(args[1]);
      if (args[1] === 'capture') {
        await writeFile(join(options.cwd, 'capture.observation.json'), JSON.stringify(capture));
        await writeFile(join(options.cwd, 'original.json'), JSON.stringify(original));
        throw failure;
      }
      assert.equal(args[1], 'saved');
      return {pid: 456, code: 0, signal: null, wallNs: 10, stdout: JSON.stringify({phase: 'saved',
        pid: 456, complete: true, firstClose: 'returned', aliveScopedFD: {before: 0, after: 0},
        submits: 0, sourceFreeMaxWork: 30000000,
        requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824},
        cases: [{count: 100000, complete: true}],
        largeRow: {complete: false, unexecutedReason: 'Requires completed original large-row handoff'}})};
    }}), error => error === failure);
  assert.deepEqual(commands, ['capture', 'saved']);
  assert.equal(report.collection[0].status, 'failed'); assert.equal(report.collection[0].completed, false);
  assert.equal(report.collection[1].status, 'passed'); assert.equal(report.collection[1].completed, true);
  assert.deepEqual(cleanup, []);
  assert(!(await readdir(join(root, 'collection'))).includes('node_modules'));
  const collection = join(root, 'collection');
  assert(await completedCollectionCapture(collection, 123));
  for (const changed of [{...capture, firstClose: 'threw'}, {...capture, cleanup: [{code: 'pending'}]},
    {...capture, aliveScopedFD: {before: 1, after: 1}}, {...capture, cases: []}]) {
    await writeFile(join(collection, 'capture.observation.json'), JSON.stringify(changed));
    assert.equal(await completedCollectionCapture(collection, 123), false);
  }
  await writeFile(join(collection, 'capture.observation.json'), JSON.stringify(capture));
  await writeFile(join(collection, 'original.json'), JSON.stringify({...original, ref: {nonce: 'foreign'}}));
  assert.equal(await completedCollectionCapture(collection, 123), false);
});


function assertSmallLintProfiles(step: WorkflowStep) {
  const condition = (step.if ?? 'true').replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, key) => `needs[${JSON.stringify(key)}]`);
  assert(!/\b(?:always|failure|cancelled)\s*\(/u.test(condition), 'Keep the implicit success prerequisite');
  assert.equal(step['continue-on-error'], undefined);
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
    assert.equal(runInNewContext(condition, {needs: {'select-targets': {outputs: {profile}}}}, {timeout: 100}),
      profile !== 'documentation', profile);
}

test('small policy and oracle units run during Draft while normal required gates remain intact', () => {
  const steps = workflow.jobs.lint.steps;
  for (const name of ['Test collection budget and required packed README selection',
    'Test ordinary operation performance policy oracles', 'Test plain-init Native numeric result and refusal oracles']) {
    const step = steps.find(value => value.name === name); assert(step); assertSmallLintProfiles(step)!;
  }
  const collection = steps.find(value => value.name === 'Test collection budget and required packed README selection')!;
  for (const file of ['local-result-read-policy', 'client-result-collection-policy', 'request-memory-policy'])
    assert(collection.run.includes(`adapters/host-node/${file}.test.mjs`));
  assert.equal(collection.run.split(/\s+/u).filter(file =>
    file === 'adapters/local-node/managed-advance-diagnostic.test.mjs').length, 1);
  const policy = steps.find(value => value.name === 'Test ordinary operation performance policy oracles')!;
  const rest = steps.find(value => value.name === 'Test ordinary operation performance assessment')!;
  assert(rest.if.includes('draft'));
  const recipes = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).scripts;
  const scheduled = [policy, rest].flatMap(step => {
    const alias = /^npm run ([\w:-]+)$/u.exec(step.run.trim());
    const command = alias ? recipes[alias[1]] : step.run;
    assert.equal(typeof command, 'string', 'Scheduled recipe must exist');
    return command.trim().split(/\s+/u);
  });
  for (const file of ['scripts/operation-performance.test.mjs', 'scripts/benchmark-node-operations.test.mjs',
    'scripts/operation-performance-policy.test.mjs', 'scripts/operation-performance-native-control.test.mjs',
    'scripts/benchmark-node-process-operations.test.mjs', 'scripts/benchmark-node-sqlite.test.mjs',
    'scripts/benchmark-node-boundaries.test.mjs', 'scripts/node-operation-fs-trace.test.mjs',
    'scripts/operation-performance-priority-transition.test.mjs', 'scripts/operation-performance-transition-ci.test.mjs',
    'scripts/native-approval-performance.test.mjs']) {
    const occurrences = scheduled.filter(value => value === file);
    assert.equal(occurrences.length, 1, file);
  }
  assert(gateJobs.includes('client-readme-packed')); assert.deepEqual(workflow.jobs.check.needs, gateJobs);
});

test('small original Model failure and preclose units run once in Draft lint without a runtime supplier', () => {
  const files = ['adapters/host-node/infer-model-effect-control.test.mjs',
    'adapters/host-node/acquired-effect-unknown-primary.test.mjs',
    'adapters/host-node/mock-project-effect-public.test.mjs',
    'adapters/host-common/observation.test.mjs',
    'adapters/host-node/logical-task-observation.test.mjs',
    'adapters/host-common/sqlite-transaction.test.mjs',
    'scripts/owner-fault-mutations.test.mjs'];
  const step = workflow.jobs.lint.steps.find(value => value.name === 'Test original Model failure and workflow observation')!;
  assert(step, 'The actual small original failure cases must have a CI caller');
  assertSmallLintProfiles(step);
  assert(!workflow.jobs.lint.if.includes('draft'));
  assert.equal(step.run, `node --test ${files.join(' ')}`);
  const commands = Object.values(workflow.jobs).flatMap(value => value.steps ?? [])
    .flatMap(value => (value.run ?? '').split(/\s+/u));
  for (const file of files) assert.equal(commands.filter(value => value === file).length, 1, file);
  assert(!/moon |npm (?:pack|run)|build-runtime/u.test(step.run));
  assert(gateJobs.includes('client-readme-packed'));
  assert.deepEqual(workflow.jobs.check.needs, gateJobs);
});

// Command-port evidence below checks driver selection and refusal of incomplete
// outcomes. It does not stand in for installed constructors or normal controls.
const explicitEffectControl = (mode: typeof packedEffectControlCases[number], pid = 7000): EffectOutcome => ({mode, pid, status: 'passed', originalRun: true,
  targetUnchanged: true, firstClose: {attempted: true, returned: true}, aliveScopedFD: {before: 0, after: 0},
  workObservation: {complete: true, sourceAcquisitionStarts: 0, modelCallStarts: 0, effectReplacementReturns: 0},
  ...(mode === 'approve-deny' ? {runStatus: 'waiting_checkpoint',
    refusal: {code: 'ExecutionAuthorizationDenied', action: 'deny', operation: 'sign'}}
    : mode === 'publication-io-failure' ? {
      counts: {sourceStarts: 2, modelStarts: 4, modelResponses: 4, modelSuccesses: 4, effectWrites: 0},
      modelUnits: 2, modelOccurrences: 4, state: {status: 'failed', resultAvailable: false, physicalStop: 'confirmed'},
      fault: {armed: true, restored: true, failed: false, probeCode: 'EACCES'}, observationComplete: true,
      observationStatus: {closed: true, cleanupPending: false, repeated: 31, dropped: 0, budgetUnavailable: 0,
        queueOverflow: 0, deliveryFailed: 0, limited: 0, queued: 0, active: 0, activeSegments: 0, loss: {}}}
    : mode === 'paused-cancel' ? {cancellationKind: 'accepted', runStatus: 'cancelled', physicalStop: 'confirmed', resultAvailable: false}
      : {currentChanged: true, staleApprovalRefused: true, runStatus: 'failed',
        refusal: {available: true, code: 'EffectTargetVersionMismatch',
          kind: 'target_version_mismatch', phase: 'effect_apply_preflight'}})});

test('normal Effect controls require original current refusals, zero actual writes and FIRST close', () => {
  assert.deepEqual(packedEffectControlCases, ['approve-deny', 'paused-cancel', 'changed-current', 'publication-io-failure']);
  for (const mode of packedEffectControlCases.filter(mode => mode !== 'publication-io-failure')) {
    assertMockEffectControlOutcome(explicitEffectControl(mode) as Parameters<typeof assertMockEffectControlOutcome>[0], mode, 7000);
    for (const mutate of [value => value.workObservation!.complete = false,
      value => value.workObservation!.effectReplacementReturns++, value => value.workObservation!.modelCallStarts++,
      value => value.workObservation!.sourceAcquisitionStarts++, value => value.targetUnchanged = false,
      value => value.firstClose.returned = false, value => value.aliveScopedFD.after++,
      value => value.originalRun = false, value => value.status = 'unknown', value => value.pid++] as ((value: EffectOutcome) => unknown)[]) {
      const value = explicitEffectControl(mode); mutate(value);
      assert.throws(() => assertMockEffectControlOutcome(value as Parameters<typeof assertMockEffectControlOutcome>[0], mode, 7000));
    }
  }
  const changed = explicitEffectControl('changed-current'); changed.refusal!.code = 'ACTQL_E_UNPUBLISHED_RUN';
  assert.throws(() => assertMockEffectControlOutcome(changed as Parameters<typeof assertMockEffectControlOutcome>[0], changed.mode, changed.pid));
  const deny = explicitEffectControl('approve-deny'); deny.refusal!.operation = 'write';
  assert.throws(() => assertMockEffectControlOutcome(deny as Parameters<typeof assertMockEffectControlOutcome>[0], deny.mode, deny.pid));
});

test('publication I/O control requires real refusal after all Model responses and separate FIRST close', () => {
  const mode = 'publication-io-failure';
  assertMockEffectControlOutcome(explicitEffectControl(mode) as Parameters<typeof assertMockEffectControlOutcome>[0], mode, 7000);
  for (const mutate of [
    value => value.counts!.sourceStarts--, value => value.counts!.modelStarts--,
    value => value.counts!.modelResponses--, value => value.counts!.modelSuccesses--,
    value => value.counts!.effectWrites++, value => (value.modelUnits!)--, value => (value.modelOccurrences!)--,
    value => value.fault!.armed = false, value => value.fault!.restored = false,
    value => value.fault!.failed = true, value => value.fault!.probeCode = 'ENOENT',
    value => value.state!.status = 'needs_reconciliation', value => value.state!.resultAvailable = true,
    value => value.state!.physicalStop = 'unknown', value => value.primaryCode = 'ClientHostFailure',
    value => value.cleanupCode = 'ClientCleanupPending', value => value.reportCode = 'EIO',
    value => value.observationComplete = false, value => value.observationStatus!.closed = false,
    value => value.observationStatus!.cleanupPending = true, value => value.observationStatus!.repeated = -1,
    value => value.observationStatus!.loss = {delivery_failed: 1},
    value => value.firstClose.returned = false, value => value.aliveScopedFD.after++,
    value => value.originalRun = false, value => value.targetUnchanged = false,
    value => value.status = 'failed', value => value.pid++,
    ...(['dropped', 'budgetUnavailable', 'queueOverflow', 'deliveryFailed', 'limited',
      'queued', 'active', 'activeSegments'] as const).map(name => (value: EffectOutcome) => ((value.observationStatus as unknown as Record<string, number>)[name])++),
  ] as ((value: EffectOutcome) => unknown)[]) {
    const value = explicitEffectControl(mode); mutate(value);
    assert.throws(() => assertMockEffectControlOutcome(value as Parameters<typeof assertMockEffectControlOutcome>[0], mode, 7000));
  }
});

test('publication I/O fixture restores the SAME directory before FIRST close and preserves its original primary', async () => {
  const source = await readFile(new URL('./fixtures/mock-project-publication-io-failure.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const dependency = tree.body.find(node => node.type !== 'ImportDeclaration')!;
  assert.equal(dependency.type, 'VariableDeclaration');
  const [observation] = (dependency as Extract<typeof dependency, {type: 'VariableDeclaration'}>).declarations;
  assert.deepEqual((observation.id as {properties: {key: {name: string}}[]}).properties.map(property => property.key.name), ['workflowObservationComplete']);
  assert.equal((observation.init as {argument: {type: string}}).argument.type, 'ImportExpression');
  const body = source.slice(dependency.end);
  const load = await runnerFunctions('../adapters/host-node/fixtures/work-observation.fixture.mjs');
  const complete = load('workflowObservationComplete', {});
  for (const scenario of ['passed', 'wait-refusal-and-close-pending', 'probe-not-EACCES']) {
    const saved = new Map<string, EffectOutcome>(), events: string[] = [], rows: EffectOutcome[] = [];
    let deliver: ((value: unknown) => void) | undefined, mode = 0o700, closes = 0, fdChecks = 0;
    const primary = Object.assign(new Error('Original wait failure'), {code: 'OriginalWaitFailure'});
    const terminal = {run_id: 'explicit-original', status: 'failed', result_available: false,
      control: {physical_stop: 'confirmed'}, terminal_error: {code: 'OriginalPublicationFailure'}};
    const ports = {assert, resolve: (...parts: string[]) => '/explicit/' + parts.join('/'),
      process: {argv: ['node', 'fixture', '/explicit/receipt'], pid: 7000, getuid: () => 501} as {argv: string[]; pid: number; getuid(): number; exitCode?: number},
      console: {log: (text: string) => rows.push(JSON.parse(text))},
      mkdir: async () => {}, readFile: async (name: string) => name === 'deal-review.program.json' ? 'explicit-program' : 'unchanged-target',
      lstat: async () => ({dev: 1n, ino: 2n, size: 16n, mtimeNs: 3n}),
      writeFile: async (path: string, bytes: string | Buffer, options: {flag: string}) => {
        assert.equal(options.flag, 'wx'); assert(!saved.has(path)); saved.set(path, JSON.parse(bytes as string));
        if (path.endsWith('.before-close.json')) events.push('primary-before-close');
      },
      lstatSync: () => ({dev: 1, ino: 9, uid: 501, mode, isDirectory: () => true, isSymbolicLink: () => false}),
      realpathSync: (path: string) => path,
      chmodSync(_path: string, selected: number) {mode = selected; events.push(selected === 0o700 ? 'restore-same-directory' : 'arm');},
      openSync(_path: string, flag: string, permissions: number) {
        assert.equal(mode, 0o500); assert.equal(flag, 'wx'); assert.equal(permissions, 0o600);
        events.push('probe'); throw Object.assign(new Error('Explicit I/O refusal'),
          {code: scenario === 'probe-not-EACCES' ? 'ENOENT' : 'EACCES'});
      },
      closeSync: () => assert.fail('A refused probe has no descriptor'),
      unlinkSync: () => assert.fail('A refused probe has no file'),
      createHostObservationConnection(options: {deliver(value: unknown): void}) {
        deliver = options.deliver;
        return {status: () => ({closed: closes === 1, cleanupPending: scenario === 'wait-refusal-and-close-pending',
          repeated: 31, dropped: 0, budgetUnavailable: 0, queueOverflow: 0, deliveryFailed: 0,
          limited: 0, queued: 0, active: 0, activeSegments: 0, loss: {}})};
      },
      workflowObservationComplete: complete,
      observeRecordApprovalDescriptors: async () => {fdChecks++; return {openPaths: []};},
      connect: async () => ({
        async startSource(program: string, options: {format: string;stopBefore?: string}) {
          assert.equal(program, 'explicit-program'); assert.deepEqual(options, {format: 'json', stopBefore: 'commit'});
          return {ref: {original: 'explicit-only'},
            async wait() {
              assert(saved.has('/explicit/receipt.started.json'), 'Original reference precedes first wait');
              for (let i = 0; i < 2; i++) deliver!({operation: 'source', event: 'attempt_started'});
              for (let i = 0; i < 4; i++) {
                deliver!({operation: 'infer', event: 'attempt_started'});
                deliver!({operation: 'infer', event: 'attempt_observed', attributes: {'actql.outcome': 'succeeded',
                  'actql.task.ordinal': Math.floor(i / 2), 'actql.model.slot.ordinal': i % 2, 'actql.attempt.ordinal': 0}});
              }
              if (scenario === 'wait-refusal-and-close-pending') throw primary;
              return terminal;
            },
            async status() {return terminal;},
          };
        },
        async close() {
          closes++; events.push('first-close'); assert.equal(mode, 0o700);
          if (scenario === 'wait-refusal-and-close-pending') {
            throw Object.assign(new Error('Original close pending'), {code: 'ClientCleanupPending'});
          }
        },
      }),
    };
    await Function(...Object.keys(ports), `return (async () => {${body}})();`)(...Object.values(ports));
    assert.equal(closes, 1); assert.equal(fdChecks, 2); assert.equal(rows.length, 1);
    assert.deepEqual(events, ['arm', 'probe', 'restore-same-directory', 'primary-before-close', 'first-close']);
    const actual = rows[0], beforeClose = saved.get('/explicit/receipt.before-close.json');
    assert.equal(beforeClose!.pid, 7000); assert.deepEqual(beforeClose!.firstClose, {attempted: false, returned: false});
    assert.equal(actual.fault!.restored, true); assert.equal(actual.targetUnchanged, true);
    if (scenario === 'passed') {
      assertMockEffectControlOutcome(actual as Parameters<typeof assertMockEffectControlOutcome>[0], 'publication-io-failure', 7000);
      assert.equal(ports.process.exitCode, undefined);
    } else {
      assert.equal(actual.status, 'failed'); assert.equal(ports.process.exitCode, 1);
      assert.throws(() => assertMockEffectControlOutcome(actual as Parameters<typeof assertMockEffectControlOutcome>[0], 'publication-io-failure', 7000));
      if (scenario === 'wait-refusal-and-close-pending') {
        assert.equal(beforeClose!.primaryCode, primary.code); assert.equal(actual.primaryCode, primary.code);
        assert.equal(actual.cleanupCode, 'ClientCleanupPending'); assert.equal(actual.firstClose.returned, false);
      } else {
        assert.equal(actual.fault!.probeCode, 'ENOENT'); assert.equal(actual.fault!.failed, true);
      }
    }
  }
});

test('normal Effect driver selects each fresh two-Model capture and public control exactly once', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions('./packed-mock-effect-controls.mjs');
  const prepared = {consumer, manifest: {}, manifestPath: '/exact-unchanged-normal-input'}, calls: unknown[] = [];
  const workflowSource = await readFile(join(repository, 'adapters/host-node/fixtures/mock-project-effect-public.mjs'), 'utf8');
  const run = load('runControl', {assert, mkdir, writeFile, readFile, copyFile, symlink, readlink, unlink, join, dirname,
    twoModelDealReviewFiles, packedEffectControlCases, assertMockEffectControlOutcome, process, nodeBenchmarkFailure,
    verifyNodeBenchmarkPackages: async (...args) => assert.deepEqual(args, [prepared.manifest, prepared.manifestPath, consumer])});
  for (const mode of packedEffectControlCases) {
    const record: {mode: typeof mode; phases: RunPhase[]} = {mode, phases: []};
    await run({prepared, root, repository, record, async command(_exe: string, args: readonly string[], options: CommandOptions) {
      assert.equal(options.timeout, 30000);
      assert.equal(await readlink(join(options.cwd, 'node_modules')), join(consumer, 'node_modules'));
      const capture = args[1] === 'capture', publication = mode === 'publication-io-failure';
      calls.push([mode, publication ? 'publication-failure' : capture ? 'capture' : 'control']);
      assert.equal((await readFile(join(options.cwd, 'capture-original.mjs'), 'utf8')), workflowSource);
      assert.equal(await readFile(join(options.cwd, 'mock-project-effect-protocol.fixture.mjs'), 'utf8'),
        await readFile(join(repository, 'adapters/host-node/fixtures/mock-project-effect-protocol.fixture.mjs'), 'utf8'));
      if (capture) {
        assert.deepEqual(args.slice(1), ['capture', join(options.cwd, 'handoff.json'), 'deal-review-mock', 'two-models', 'original-run-control']);
        assert.equal(JSON.parse(await readFile(join(options.cwd, 'model-tasks.json'), 'utf8')).tasks['model-task:deal-review-confirm.v1'],
          './model-tasks/deal-review-confirm.v1.yaml');
      } else if (publication) {
        assert.deepEqual(args, [join(options.cwd, 'publication-failure.mjs'), join(options.cwd, 'handoff.json')]);
        assert.equal(await readFile(args[0], 'utf8'),
          await readFile(join(repository, 'scripts/fixtures/mock-project-publication-io-failure.mjs'), 'utf8'));
      } else assert.deepEqual(args.slice(1), [join(options.cwd, 'handoff.json'), mode]);
      const rows = capture ? [...Array.from({length: 10}, (_, i) => explicitStep('capture', String(i))),
        {phase: 'capture', status: 'passed', firstFailedStep: null, firstClose: {attempted: true, returned: true},
          workObservation: explicitWork('capture', 'two-models')},
        {phase: 'capture', event: 'after-original-module', originalImportFailed: false, pid: 7000, aliveScopedFD: {after: 0}}]
        : [explicitEffectControl(mode)];
      return {pid: 7000, code: 0, signal: null, stdout: rows.map(value => JSON.stringify(value)).join('\n')};
    }});
    assert(record.phases.every(phase => phase.completed));
    await assert.rejects(readlink(join(root, `mock-effect-control-${mode}`, 'node_modules')), {code: 'ENOENT'});
  }
  assert.deepEqual(calls, packedEffectControlCases.flatMap(mode => mode === 'publication-io-failure'
    ? [[mode, 'publication-failure']] : [[mode, 'capture'], [mode, 'control']]));
});

test('normal Effect driver retains failed capture and does not dispatch its public action', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions('./packed-mock-effect-controls.mjs');
  const failure = new Error('Original captured Run failed'), record = {mode: 'paused-cancel', phases: [] as RunPhase[]};
  const run = load('runControl', {assert, mkdir, writeFile, readFile, copyFile, symlink, readlink, unlink, join, dirname,
    twoModelDealReviewFiles, packedEffectControlCases, assertMockEffectControlOutcome, process, nodeBenchmarkFailure,
    verifyNodeBenchmarkPackages: async () => {}});
  let calls = 0;
  await assert.rejects(run({prepared: {consumer}, root, repository, record, async command(_exe: string, args: string[]) {
    calls++; assert.equal(args[1], 'capture'); throw failure;
  }}), error => error === failure);
  assert.equal(calls, 1); assert.equal(record.phases.length, 1); assert.equal(record.phases[0].completed, false);
  await assert.rejects(readlink(join(root, 'mock-effect-control-paused-cancel', 'node_modules')), {code: 'ENOENT'});
});

test('required normal controls preserve original errors and cannot pass an unexecuted control', async t => {
  const load = await runnerFunctions('./packed-mock-effect-controls.mjs'), failure = new Error('Original denial unknown');
  const records = packedEffectControlCases.map(mode => ({mode, completed: false, status: 'unexecuted'})), failures: unknown[] = [];
  const run = load('runMockEffectControls', {assert, packedEffectControlCases, nodeBenchmarkFailure,
    runControl: async ({record}) => {if (record.mode === 'approve-deny') throw failure;}});
  await run({records, failures});
  assert.deepEqual(failures, [failure]); assert.deepEqual(records.map(value => value.status), ['failed', 'passed', 'passed', 'passed']);
  assert.equal(records[0].completed, false);
  const {root, consumer} = await scratch(t), output = join(root, 'out'), runner = await runnerFunctions();
  const before = {clean: true, revision: 'a'.repeat(40)};
  const execute = runner('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
    process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/normal-original'}, version: 'explicit-test'},
    fileURLToPath: () => repository, URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40),
    mkdir, join, writeFile, packedReadmeCases, packedCompositionCases, packedEffectControlCases, nodeBenchmarkFailure,
    execute: async () => assert.fail('No product command'), prepareHealthPackages: async () => ({consumer}),
    runCollectionConsumer: async ({report}) => report.collection.forEach(row => row.completed = true),
    runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => row.completed = true),
    runReadmeCases: async ({report, cases = report.cases}) => cases.forEach(row => row.completed = true),
    runPackedAccountControls: async ({report}) => {report.account.completed = true; report.account.status = 'passed';},
    runPackedDependencyBoundaries: explicitDependencySuccess,
    runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
    runMockEffectControls: async ({records}) => records.filter(row => row.mode !== 'publication-io-failure')
      .forEach(row => {row.completed = true; row.status = 'passed';}), verifyNodeBenchmarkPackages: async () => {}});
  await assert.rejects(execute(output), {code: 'ERR_ASSERTION'});
  const report: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
  assert.equal(report.complete, false);
  assert(report.controls.filter(row => row.mode !== 'publication-io-failure').every(row => row.completed));
  assert.deepEqual(report.controls.filter(row => !row.completed).map(row => [row.mode, row.status]),
    [['publication-io-failure', 'unexecuted']]);
});

test('normal Effect control timeout retains only the same child primary and never calls close an ACK', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions('./packed-mock-effect-controls.mjs');
  const final = {...explicitEffectControl('paused-cancel'), status: 'failed', primaryCode: 'OriginalCurrentRefusal',
    firstClose: {attempted: true, returned: false}};
  const failure = Object.assign(new Error('Original control timeout'),
    {commandResult: {pid: 7000, code: 1, stdout: JSON.stringify(final)}});
  for (const partialPid of [7000, 7001]) {
    const parent = join(root, String(partialPid)); await mkdir(parent);
    const record: {mode: string; phases: RunPhase[]} = {mode: 'paused-cancel', phases: []};
    const run = load('runControl', {assert, mkdir, writeFile, readFile, copyFile, symlink, readlink, unlink, join, dirname,
      twoModelDealReviewFiles, packedEffectControlCases, assertMockEffectControlOutcome, process, nodeBenchmarkFailure,
      verifyNodeBenchmarkPackages: async () => {}});
    await assert.rejects(run({prepared: {consumer}, root: parent, repository, record,
      async command(_exe: string, args: readonly string[], options: CommandOptions) {
        if (args[1] !== 'capture') {
          await writeFile(join(options.cwd, 'handoff.json.cancel.before-close.json'), JSON.stringify({
            phase: 'cancel', pid: partialPid, failed: true, primaryCode: 'OriginalCurrentRefusal',
            firstClose: {attempted: false, returned: false}}));
          throw failure;
        }
        return {pid: 6000, code: 0, stdout: [...Array.from({length: 10}, (_, i) => explicitStep('capture', String(i))),
          {phase: 'capture', status: 'passed', firstFailedStep: null, firstClose: {attempted: true, returned: true},
            workObservation: explicitWork('capture', 'two-models')},
          {phase: 'capture', event: 'after-original-module', originalImportFailed: false, pid: 6000, aliveScopedFD: {after: 0}}]
          .map(value => JSON.stringify(value)).join('\n')};
      }}), error => error === failure);
    const result = record.phases[1]; assert.equal(result.completed, false);
    assert.equal(result.actual!.primaryCode, 'OriginalCurrentRefusal');
    assert.equal(result.actual!.firstClose!.returned, false);
    assert.equal(result.exitCode, 1);
    if (partialPid === 7000) {
      assert.equal(result.partialObservation!.primaryCode, 'OriginalCurrentRefusal');
      assert.deepEqual(result.partialObservation!.firstClose, {attempted: false, returned: false});
    } else assert.equal(result.partialObservation, undefined);
  }
});

test('publication I/O driver retains same-child failure and timeout without inferring FIRST close', async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions('./packed-mock-effect-controls.mjs');
  const run = load('runControl', {assert, mkdir, writeFile, readFile, copyFile, symlink, readlink, unlink, join, dirname,
    twoModelDealReviewFiles, packedEffectControlCases, assertMockEffectControlOutcome, process, nodeBenchmarkFailure,
    verifyNodeBenchmarkPackages: async () => {}});
  for (const [code, partialPid] of [[1, 7000], [124, 7000], [124, 7001]]) {
    const parent = join(root, `${code}-${partialPid}`); await mkdir(parent);
    const final = {...explicitEffectControl('publication-io-failure'), status: 'failed', primaryCode: 'OriginalStoreRefusal',
      firstClose: {attempted: true, returned: false}};
    const failure = Object.assign(new Error('Original publication failure'),
      {commandResult: {pid: 7000, code, signal: code === 124 ? 'SIGTERM' : null, stdout: JSON.stringify(final)}});
    const record: {mode: string; phases: RunPhase[]} = {mode: 'publication-io-failure', phases: []};
    let calls = 0;
    await assert.rejects(run({prepared: {consumer}, root: parent, repository, record,
      async command(_exe: string, args: readonly string[], options: CommandOptions) {
        calls++; assert.equal(options.timeout, 30000);
        assert.deepEqual(args, [join(options.cwd, 'publication-failure.mjs'), join(options.cwd, 'handoff.json')]);
        await writeFile(join(options.cwd, 'handoff.json.before-close.json'), JSON.stringify({
          phase: 'publication-io-failure', pid: partialPid, failed: true, primaryCode: 'OriginalStoreRefusal',
          firstClose: {attempted: false, returned: false}}));
        throw failure;
      }}), error => error === failure);
    assert.equal(calls, 1); assert.equal(record.phases.length, 1);
    const result = record.phases[0]; assert.equal(result.completed, false); assert.equal(result.exitCode, code);
    assert.equal(result.actual!.primaryCode, 'OriginalStoreRefusal'); assert.equal(result.actual!.firstClose!.returned, false);
    if (partialPid === 7000) {
      assert.equal(result.partialObservation!.primaryCode, 'OriginalStoreRefusal');
      assert.deepEqual(result.partialObservation!.firstClose, {attempted: false, returned: false});
    } else assert.equal(result.partialObservation, undefined);
    await assert.rejects(readlink(join(parent, 'mock-effect-control-publication-io-failure', 'node_modules')), {code: 'ENOENT'});
  }
});

test('normal resource work evidence refuses generic unpublished memory row and foreign-run causes', async () => {
  const {workProject} = await collectionBudgetPorts(), ref = {original: 'same-run'};
  const terminal = {status: 'failed', result_available: false};
  const data: BudgetRecord = {code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'control_work', task: 3, controlWorkLimit: 100000};
  const publicFixture = publicBudgetFixture(data);
  Object.assign(terminal, publicFixture.terminal);
  const event = {ref, code: 'CapturedRunExecutionFailed', primaryCode: 'MoonBitHostFailure', primaryDiagnostic: data};
  assert.deepEqual(workProject([event], ref, terminal, 100000), {...data, publicBudget: publicFixture.publicBudget, verified: true});
  for (const events of [[], [event, event], [{...event, ref: {original: 'foreign'}}],
    [{...event, primaryCode: 'ClientHostFailure'}], [{...event, primaryDiagnostic: undefined}],
    ...['execution', 'retention', 'row', 'workspace'].map(kind => [{...event, primaryDiagnostic: {...data, kind}}]),
    [{...event, primaryDiagnostic: {...data, unit: 0}}], [{...event, primaryDiagnostic: {...data, task: -1}}]]) {
    assert.throws(() => workProject(events, ref, terminal, 100000));
  }
  assert.throws(() => workProject([event], ref, {...terminal, status: 'succeeded'}, 100000));
  assert.throws(() => workProject([event], ref, {...terminal, result_available: true}, 100000));
  assert.throws(() => workProject([event], ref, terminal, 99999));
});

test('normal resource fixture reuses the SAME finite-policy Host for a later independently fitting Result', async () => {
  const {project, program, memoryProgram, workProject, recovery, createPrevious, readPrevious, run} = await collectionBudgetPorts();
  for (const phase of ['memory-recovery', 'work-recovery']) {
    const report: CollectionReport = {phase, cases: [], submits: 0}, observations: ObservationFile[] = [], work: unknown[] = [], events: string[] = [];
    const primary = new Error('Original snapshot refusal'), failedRef = {original: 'work-run'};
    let opens = 0, starts = 0, selected!: CollectionOpen['installation'];
    const failedState = publicBudgetFixture({code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'control_work', task: 3, controlWorkLimit: 100000}).terminal;
    const client = {async startSource(document: string, options: {format: string}) {
      assert.strictEqual(this, client); starts++;
      assert.deepEqual(options, {format: 'sql'});
      if (starts === 1) {
        assert.equal(document, 'SELECT 41 AS n'); events.push('previous-Saved');
        return {ref: {original: 'previous-Saved'}, async wait() {return {status: 'succeeded', next_action: {results: ['prior']}};},
          result(name: string) {assert.equal(name, 'prior'); return {async all() {return [{n: 41}];}};}};
      }
      if (starts === 2) {
        if (phase === 'memory-recovery') {
          assert.equal(document, memoryProgram());
          selected.authorization.observe('preparation_capacity_refused', {phase: 'request_snapshot', dimension: 'retention',
            requiredRetentionBytes: '536870912', requiredExecutionBytes: '536870912',
            availableRetentionBytes: '268435456', availableExecutionBytes: '268435456'});
          throw primary;
        }
        assert.equal(document, program(100000));
        return {ref: failedRef, async wait() {
          selected.authorization.observe('dispatch_failed', {ref: failedRef, code: 'CapturedRunExecutionFailed',
            primaryCode: 'MoonBitHostFailure', primaryDiagnostic: {code: 'MoonBitHostFailure',
              phase: 'local_managed_advance', kind: 'control_work', task: 3, controlWorkLimit: 100000}});
          events.push('refused'); return failedState;
        }, async status() {return failedState;}};
      }
      assert.equal(starts, 3); assert.equal(document, 'SELECT 7 AS n'); events.push('later-small');
      return {ref: {original: 'new-small'}, async wait() {return {status: 'succeeded', next_action: {results: ['answer']}};},
        result(name: string) {assert.equal(name, 'answer'); return {async all() {return [{n: 7}];}};}};
    }, async attach(ref: unknown) {
      if (ref === failedRef) return {async status() {return failedState;}};
      assert.equal(starts, 3); assert.deepEqual(ref, {original: 'previous-Saved'}); events.push('attach-prior');
      let read = false;
      return {result(name: string) {assert.equal(name, 'prior'); return {async all() {read = true;return [{n: 41}];}};},
        async status() {assert.equal(read, true);return {status: 'succeeded'};}};
    }};
    const original = await run({assert, report, phase, stateDir: '/fresh-resource',
      capacityObservations: observations, workObservations: work,
      originalBudgetRefusal: project, originalControlWorkRefusal: workProject,
      collectionProgram: program, memoryRecoveryProgram: memoryProgram, sameHostSmallResult: recovery,
      createPreviousSavedResult: createPrevious, readPreviousSavedResult: readPrevious,
      span: async (_name: string, action: () => unknown) => action(), save: async () => {},
      async open(options: CollectionOpen) {opens++; selected = options.installation;
        assert.equal(selected.sourceFreeMaxWork, phase === 'work-recovery' ? 100000 : 30000000);
        const bytes = phase === 'memory-recovery' ? 268435456 : 1073741824;
        assert.deepEqual(selected.requestMemory, {retainedBytes: bytes, executionBytes: bytes}); return client;},
      getSubmissionOutcome: () => undefined, getSubmissionInput: () => undefined, getSubmissionAttempt: () => undefined});
    assert.strictEqual(original, client); assert.equal(opens, 1); assert.equal(starts, 3); assert.equal(report.submits, 3);
    assert.deepEqual(report.resourceRecovery, {complete: true, rows: [{n: 7}], submits: 1});
    assert.equal(report.previousSavedCreated, true);
    assert.deepEqual(report.previousSaved, {complete: true, rows: [{n: 41}], submits: 0});
    assert.deepEqual(events, phase === 'work-recovery' ? ['previous-Saved', 'refused', 'later-small', 'attach-prior'] : ['previous-Saved', 'later-small', 'attach-prior']);
  }
});

test('normal resource small recovery refuses missing wrong or failed Result without reopening the Host', async () => {
  const {recovery} = await collectionBudgetPorts();
  for (const mode of ['failed', 'missing', 'wrong-rows']) {
    let starts = 0; const report: CollectionReport = {phase: 'work-recovery', submits: 1};
    const client = {async startSource() {starts++;return {ref: {},
      async wait() {return {status: mode === 'failed' ? 'failed' : 'succeeded',
        next_action: {results: mode === 'missing' ? [] : ['answer']}};},
      result() {return {async all() {return [{n: 8}];}};}};}};
    await assert.rejects(recovery(client, report, async (_name: string, action: () => unknown) => action(), async () => {}));
    assert.equal(starts, 1); assert.equal(report.submits, 2); assert.equal(report.resourceRecovery, undefined);
  }
});

test('normal resource parent rejects missing recovery wrong policies misclassification and unclosed ownership', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  for (const phase of ['memory-recovery', 'work-recovery']) for (const mode of [
    'exact', 'wrong-owner-limit', 'missing-recovery', 'wrong-rows', 'missing-prior', 'changed-prior', 'wrong-policy', 'wrong-kind', 'extra-submit', 'pending-close', 'open-fd', 'cleanup',
    ...(phase === 'work-recovery' ? ['missing-public', 'wrong-public-phase', 'wrong-public-dimension',
      'wrong-public-policy', 'wrong-public-setting', 'wrong-public-message', 'wrong-public-quantities', 'missing-public-reread'] : [])]) {
    const bytes = phase === 'memory-recovery' ? 268435456 : 1073741824;
    const actual: BudgetOutput = {phase, pid: 12345, complete: true, firstClose: 'returned', cleanup: [],
      aliveScopedFD: {before: 0, after: 0}, submits: 3,
      previousSavedCreated: true, previousSaved: {complete: true, rows: [{n: 41}], submits: 0},
      sourceFreeMaxWork: phase === 'work-recovery' ? 100000 : 30000000,
      requestMemory: {retainedBytes: bytes, executionBytes: bytes},
      resourceRecovery: {complete: true, rows: [{n: 7}], submits: 1},
      cases: [{expectedRefusal: phase === 'memory-recovery' ? 'request_snapshot' : 'control_work', complete: true}],
      memoryRefusal: {verified: true, phase: 'request_snapshot', classification: 'resource_limit', outcome: 'pre_send_capture',
        dimension: 'retention', requiredRetentionBytes: '536870912', requiredExecutionBytes: '536870912',
        availableRetentionBytes: '268435456', availableExecutionBytes: '268435456'},
      workRefusal: {code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'control_work', task: 3, controlWorkLimit: 100000, verified: true}};
    if (phase === 'work-recovery') {
      actual.workRefusal.publicBudget = publicBudgetFixture(actual.workRefusal).publicBudget;
      actual.publicBudgetReread = {...publicBudgetRereadFixture};
    }
    if (mode === 'missing-public') delete actual.workRefusal.publicBudget;
    if (mode === 'wrong-public-phase') actual.workRefusal.publicBudget!.phase = 'source_free_plan';
    if (mode === 'wrong-public-dimension') actual.workRefusal.publicBudget!.dimension = 'execution_bytes';
    if (mode === 'wrong-public-policy') actual.workRefusal.publicBudget!.policy = '30000000';
    if (mode === 'wrong-public-setting') actual.workRefusal.publicBudget!.setting = 'installation.requestMemory.executionBytes';
    if (mode === 'wrong-public-message') actual.workRefusal.publicBudget!.message = 'generic failure';
    if (mode === 'wrong-public-quantities') actual.workRefusal.publicBudget!.quantities = {requested: '100001', remaining: '100000'};
    if (mode === 'missing-public-reread') delete actual.publicBudgetReread;
    if (mode === 'wrong-owner-limit') {(actual.workRefusal.controlWorkLimit!)--; actual.memoryRefusal.dimension = 'control_work';}
    if (mode === 'missing-recovery') delete (actual as { resourceRecovery?: unknown }).resourceRecovery;
    if (mode === 'wrong-rows') actual.resourceRecovery.rows = [{n: 8}];
    if (mode === 'missing-prior') delete (actual as { previousSaved?: unknown }).previousSaved;
    if (mode === 'changed-prior') actual.previousSaved.rows = [{n: 7}];
    if (mode === 'wrong-policy') actual.sourceFreeMaxWork++;
    if (mode === 'wrong-kind') {actual.workRefusal.kind = 'execution'; actual.memoryRefusal.phase = 'source_free_plan';}
    if (mode === 'extra-submit') actual.submits++;
    if (mode === 'pending-close') actual.firstClose = 'pending';
    if (mode === 'open-fd') actual.aliveScopedFD.after = 1;
    if (mode === 'cleanup') actual.cleanup = [{code: 'Pending'}];
    const record = {phase, completed: false};
    const promise = run({collection: root, record, async command() {return {pid: 12345, code: 0, stdout: JSON.stringify(actual)};}});
    if (mode === 'exact') {await promise; assert.equal(record.completed, true);}
    else {await assert.rejects(promise); assert.equal(record.completed, false);}
  }
});


test('collection progress persists START and original ref before a blocked wait without claiming completion', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const first = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(value => value.type !== 'ImportDeclaration');
  const invoke = Function('ports', `return (async () => {
    const {assert,readFile,writeFile,unlink,join,setTimeout,open,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
      observeRecordApprovalDescriptors,process,console}=ports;
    ${source.slice(first!.start)}
  })();`);
  const entered = Promise.withResolvers<void>(), waiting = Promise.withResolvers<void>();
  const stored = new Map(), events: string[] = [], ref = {original: 'same-waiting-run'};
  const primary = new Error('Original wait failure'); let closes = 0, submits = 0;
  const running = invoke({assert,join,
    process: {argv: ['node', 'fixture', 'capture', '/fresh-progress/handoff.json'],
      pid: 12000, cwd: () => '/fresh-progress', hrtime: process.hrtime, cpuUsage: process.cpuUsage},
    console: {log() {}}, setTimeout: async () => {},
    getSubmissionOutcome: () => undefined, getSubmissionInput: () => undefined, getSubmissionAttempt: () => undefined,
    observeRecordApprovalDescriptors: async () => ({openPaths: []}),
    unlink: () => assert.fail('No failed Program may be removed'),
    async readFile(path: string) {return stored.get(path);},
    async writeFile(path: string, wire: string) {stored.set(path, wire); events.push(path);},
    async open() {return {async startSource() {submits++;return {ref, async wait() {
      entered.resolve(); return waiting.promise;
    }};}, async close() {closes++;}};}});
  const rejected = assert.rejects(running, error => error === primary);
  await entered.promise;
  const progress = JSON.parse(stored.get('capture.progress.json'));
  assert.equal(progress.event, 'start'); assert.equal(progress.step, 'wait-9999');
  assert.equal(progress.complete, false); assert.equal(progress.firstClose, 'unobserved');
  assert.equal(progress.pid, 12000); assert(progress.elapsedNs >= 0);
  assert.equal(progress.submits, 1); assert.equal(progress.sourceFreeMaxWork, 30000000);
  assert.deepEqual(progress.requestMemory, {retainedBytes: 1073741824, executionBytes: 1073741824});
  assert.deepEqual(progress.currentRunResult, {kind: 'run', ref, count: 9999, complete: false});
  assert(progress.phases.length <= 64);
  assert.equal(progress.phases.at(-1).endedAt, undefined);
  assert.deepEqual(JSON.parse(stored.get('ref-before-wait-9999.json')), ref);
  assert(events.indexOf('ref-before-wait-9999.json') < events.lastIndexOf('capture.progress.json'));
  assert.equal(closes, 0); assert.equal(submits, 1);
  waiting.reject(primary); await rejected;
  const final = JSON.parse(stored.get('capture.progress.json'));
  assert.equal(final.complete, false); assert.equal(final.firstClose, 'returned'); assert.equal(closes, 1);
});

test('collection progress bounds history and preserves original diagnostic failure without an ACK', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const tree = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const declaration = tree.body.flatMap(node => node.type === 'VariableDeclaration' ? node.declarations : [])
    .find(node => (node.id as {name: string}).name === 'progress')!;
  const load = (ports: Record<string, unknown> & {save?: Save}) => Function(...Object.keys(ports), `return (${source.slice(declaration.init!.start, declaration.init!.end)});`)
    (...Object.values(ports));
  const report: CaptureProgress = {pid: 1, complete: false, firstClose: 'pending', phases: new Array(100).fill({name: 'own-phase'})};
  let record: CaptureProgress;
  await load({report,phase:'capture',process,started:process.hrtime.bigint(),
    save:async (_path, value) => {record = value as CaptureProgress;}})('start', {name: 'FIRST-close'});
  assert.equal(record!.phases.length, 64); assert.equal(record!.complete, false); assert.equal(record!.firstClose, 'pending');
  const refusal = new Error('progress writer refusal');
  const failed = load({report,phase:'capture',process,started:process.hrtime.bigint(), save:async () => {throw refusal;}});
  for (let n = 0; n < 10; n++) await failed('start', {name: 'FIRST-close'});
  assert.equal(report.diagnosticErrors!.length, 4); assert.equal(report.firstClose, 'pending');
});

test('collection CI always retains bounded progress and original pre-wait references without raising timeout', () => {
  const upload = job.steps.find(step => step.name === 'Preserve actual functional outcomes and failures')!;
  assert.equal(upload.if, 'always()');
  assert(upload.with.path.includes('/collection/*.progress.json'));
  assert(upload.with.path.includes('/collection/*ref-before-wait*.json'));
});


test('normal resource unavailable work diagnostic retains original failure and refuses recovery without TypeError', async () => {
  const {workProject,run,createPrevious} = await collectionBudgetPorts();
  const ref={original:'same-failed-work'},terminal={status:'failed',result_available:false};
  const event={ref,code:'CapturedRunExecutionFailed',primaryCode:'MoonBitHostFailure'};
  for(const diagnostic of [undefined,null])assert.throws(()=>workProject([{...event,primaryDiagnostic:diagnostic}],ref,terminal,100000),
    error=>(error as FixtureError).code==='ERR_ASSERTION' && /OriginalControlWorkDiagnosticUnavailable/u.test((error as FixtureError).message));
  const report: CollectionReport={phase:'work-recovery',cases:[],submits:0},work: unknown[]=[];
  let installation: CollectionOpen['installation'] | undefined,starts=0;
  const client={async startSource(){
    starts++;
    if(starts===1)return {ref:{original:'prior'},async wait(){return {status:'succeeded',next_action:{results:['prior']}};},
      result(){return {async all(){return [{n:41}];}};}};
    assert.equal(starts,2,'No later query is allowed without the original typed cause');
    return {ref,async wait(){installation!.authorization.observe('dispatch_failed',event);return terminal;}};
  }};
  await assert.rejects(run({assert,report,phase:'work-recovery',stateDir:'/fresh-diagnostic',
    capacityObservations:[],workObservations:work,originalControlWorkRefusal:workProject,
    collectionProgram:()=> 'same-original-program',createPreviousSavedResult:createPrevious,
    span:async(_name: string,action: () => unknown)=>action(),save:async()=>{},async open(options){installation=options.installation;return client;}}),
    error=>(error as FixtureError).code==='ERR_ASSERTION' && /OriginalControlWorkDiagnosticUnavailable/u.test((error as FixtureError).message));
  assert.deepEqual(report.workRunTerminal,terminal);
  assert.equal(report.workDiagnosticAvailable,false);
  assert.equal(report.previousSavedCreated,true);assert.equal(report.submits,2);assert.equal(starts,2);
  assert.strictEqual(work[0],event);assert.equal(report.workRefusal,undefined);assert.equal(report.resourceRecovery,undefined);
});


test('normal resource original value capture work evidence remains distinct from control and generic CaptureLimit', async () => {
  const {workProject}=await collectionBudgetPorts(),ref={original:'same-run'};
  const terminal={status:'failed',result_available:false};
  const data: BudgetRecord={code:'MoonBitHostFailure',phase:'local_managed_advance',kind:'value_capture_work',task:41,step:41,workLimit:100000};
  data.budget = {requested: '8', remaining: '7', policy: '100000', requestedIsLowerBound: true};
  const publicFixture = publicBudgetFixture(data);
  Object.assign(terminal, publicFixture.terminal);
  const event={ref,code:'CapturedRunExecutionFailed',primaryCode:'MoonBitHostFailure',primaryDiagnostic:data};
  assert.deepEqual(workProject([event],ref,terminal,100000),{...data, publicBudget: publicFixture.publicBudget, verified: true});
  for(const changed of [{...data,kind:'capture'},{...data,kind:'CaptureLimit'},{...data,workLimit:99999},
    {...data,step:-1},{...data,controlWorkLimit:100000},{...data,unit:0}])assert.throws(()=>workProject([{...event,primaryDiagnostic:changed}],ref,terminal,100000));
});


test('normal resource parent preserves exact value capture work evidence through same Host recovery and prior Saved', async t => {
  const {root}=await scratch(t),load=await runnerFunctions();
  const run=load('runCollectionPhase',{readFile,join,assert,process,nodeBenchmarkFailure});
  for(const mode of ['exact','wrong-limit','missing-step','generic-capture','foreign-control']){
    const data: BudgetRecord={code:'MoonBitHostFailure',phase:'local_managed_advance',kind:'value_capture_work',task:41,step:41,workLimit:100000,verified:true};
    data.budget = {requested: '8', remaining: '7', policy: '100000', requestedIsLowerBound: true};
    data.publicBudget = publicBudgetFixture(data).publicBudget;
    if(mode==='wrong-limit')(data.workLimit!)--;
    if(mode==='missing-step')delete (data as { step?: unknown }).step;
    if(mode==='generic-capture')data.kind='capture';
    if(mode==='foreign-control')data.controlWorkLimit=100000;
    const actual={phase:'work-recovery',pid:12345,complete:true,firstClose:'returned',cleanup:[],
      aliveScopedFD:{before:0,after:0},submits:3,previousSavedCreated:true,
      previousSaved:{complete:true,rows:[{n:41}],submits:0},sourceFreeMaxWork:100000,
      requestMemory:{retainedBytes:1073741824,executionBytes:1073741824},
      resourceRecovery:{complete:true,rows:[{n:7}],submits:1},
      publicBudgetReread: publicBudgetRereadFixture, cases:[{expectedRefusal:'value_capture_work',complete:true}],workRefusal:data};
    const record={phase:'work-recovery',completed:false};
    const promise=run({collection:root,record,async command(){return {pid:12345,code:0,stdout:JSON.stringify(actual)};}});
    if(mode==='exact'){await promise;assert.equal(record.completed,true);}
    else{await assert.rejects(promise);assert.equal(record.completed,false);}
  }
});

test('capture FD wrapper observes after rejection and rethrows the same original primary without a second close', async () => {
  const source = await readFile(new URL('./fixtures/mock-project-effect-control-capture.mjs', import.meta.url), 'utf8');
  const body = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(node => node.type === 'FunctionDeclaration' && node.id.name === 'observeOriginalCapture');
  const observe = Function('assert', 'process', `return (${source.slice(body!.start, body!.end)});`)(assert, {pid: 123});
  for (const primary of [new Error('Original failure'), undefined]) {
    for (const diagnosticFails of [false, true]) {
      const calls: unknown[] = [], records: unknown[] = [], diagnostic = new Error('Descriptor observer failed');
      await assert.rejects(observe(async () => {calls.push('original module settled'); throw primary;},
        async () => {calls.push('observe after original'); if (diagnosticFails) throw diagnostic; return {openPaths: []};},
        (value: unknown) => {calls.push('report'); records.push(value);}), error => error === primary);
      assert.deepEqual(calls, diagnosticFails ? ['original module settled', 'observe after original']
        : ['original module settled', 'observe after original', 'report']);
      if (!diagnosticFails) assert.deepEqual(records, [{phase: 'capture', event: 'after-original-module', pid: 123,
        originalImportFailed: true, aliveScopedFD: {after: 0}}]);
    }
  }
  const diagnostic = new Error('Descriptor failure after successful original');
  await assert.rejects(observe(async () => {}, async () => {throw diagnostic;}, () => {}), error => error === diagnostic);
});

test('accepted Compute memory oracle requires same original typed dimension and confirmed stop', async () => {
  const {memoryProject} = await collectionBudgetPorts();
  const ref = {original: 'accepted-compute'};
  const terminal = {status: 'failed', result_available: false, control: {physical_stop: 'confirmed'}};
  const data: BudgetRecord = {code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'resource', task: 44, dimension: 'retained_bytes'};
  data.budget = {requested: '8', remaining: '7', policy: '536870912', requestedIsLowerBound: false};
  const publicFixture = publicBudgetFixture(data);
  Object.assign(terminal, publicFixture.terminal);
  const event = {ref, code: 'CapturedRunExecutionFailed', primaryCode: 'MoonBitHostFailure', primaryDiagnostic: data};
  assert.deepEqual(memoryProject([event], ref, terminal, {retainedBytes: 536870912, executionBytes: 536870912}), {...data, publicBudget: publicFixture.publicBudget, verified: true});
  for (const changed of [undefined, {...data, dimension: 'memory'}, {...data, task: -1},
    {...data, phase: 'request_snapshot'}, {...data, kind: 'control_work'}, {...data, unit: 0}]) {
    assert.throws(() => memoryProject([{...event, primaryDiagnostic: changed}], ref, terminal, {retainedBytes: 536870912, executionBytes: 536870912}));
  }
  assert.throws(() => memoryProject([{...event, ref: {original: 'foreign'}}], ref, terminal, {retainedBytes: 536870912, executionBytes: 536870912}));
  assert.throws(() => memoryProject([event, event], ref, terminal, {retainedBytes: 536870912, executionBytes: 536870912}));
  assert.throws(() => memoryProject([event], ref, {...terminal, status: 'needs_reconciliation'}));
  assert.throws(() => memoryProject([event], ref, {...terminal, control: {physical_stop: 'unknown'}}));
});

test('accepted Compute fixed512 fixture checks refusal recovery and every legitimately successful row', async () => {
  const {run, program, recovery, createPrevious, readPrevious, memoryProject, exact} = await collectionBudgetPorts();
  for (const mode of ['refused', 'succeeded', 'wrong-row', 'unknown', 'generic']) {
    const report: CollectionReport = {phase: 'accepted-memory-recovery', cases: [], submits: 0}, work: unknown[] = [], saved = new Map();
    let starts = 0, opens = 0, attached = 0, selected!: CollectionOpen['installation'];
    const ref = {original: 'accepted-compute'}, previousRef = {original: 'previous-Saved'};
    const memoryData: BudgetDiagnostic = {code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'resource', task: 44, dimension: 'retained_bytes', budget: {requested: '8', remaining: '7', policy: '536870912', requestedIsLowerBound: false}};
    const failedState = publicBudgetFixture(memoryData).terminal;
    const result = (n: number) => ({ref: n === 41 ? previousRef : {original: 'small'},
      async wait() {return {status: 'succeeded', next_action: {results: ['answer']}};},
      result() {return {async all() {return [{n}];}};}});
    const client = {async startSource(document: string) {
      starts++;
      if (starts === 1) {assert.equal(document, 'SELECT 41 AS n'); return result(41);}
      if (starts === 3) {assert.equal(document, 'SELECT 7 AS n'); return result(7);}
      assert.equal(starts, 2); assert.equal(document, program(100000));
      return {ref, async wait() {
        assert.deepEqual(saved.get('accepted-memory-ref-before-wait.json'), ref);
        if (mode === 'succeeded' || mode === 'wrong-row') return {status: 'succeeded', result_available: true,
          control: {physical_stop: 'confirmed'}, next_action: {results: ['answer']}};
        selected.authorization.observe('dispatch_failed', {ref, code: 'CapturedRunExecutionFailed', primaryCode: 'MoonBitHostFailure',
          ...(mode === 'generic' ? {} : {primaryDiagnostic: memoryData})});
        return {...failedState, status: mode === 'unknown' ? 'needs_reconciliation' : 'failed',
          control: {...failedState.control, physical_stop: mode === 'unknown' ? 'unknown' : 'confirmed'}};
      }, async status() {return failedState;}, result() {return {async all() {
        const rows = Array.from({length: 100000}, () => ({n: 0}));
        if (mode === 'wrong-row') rows[99999].n = 1;
        return rows;
      }};}};
    }, async attach(original: unknown) {
      attached++; if (original === ref) return {async status() {return failedState;}};
      assert.deepEqual(original, previousRef);
      return {result() {return {async all() {return [{n: 41}];}};}, async status() {return {status: 'succeeded'};}};
    }};
    const checking = run({assert, report, phase: report.phase, stateDir: '/fresh-accepted-memory',
      capacityObservations: [], workObservations: work, originalAcceptedMemoryRefusal: memoryProject,
      collectionProgram: program, exactRows: exact, sameHostSmallResult: recovery,
      createPreviousSavedResult: createPrevious, readPreviousSavedResult: readPrevious,
      span: async (_name: string, action: () => unknown) => action(), save: async (name, value) => saved.set(name, value),
      async open(options: CollectionOpen) {opens++; selected = options.installation;
        assert.equal(selected.sourceFreeMaxWork, 30000000);
        assert.deepEqual(selected.requestMemory, {retainedBytes: 536870912, executionBytes: 536870912}); return client;}});
    if (mode === 'refused' || mode === 'succeeded') {
      assert.equal(await checking, client);
      assert.equal(starts, 3); assert.equal(attached, mode === 'refused' ? 2 : 1); assert.equal(report.submits, 3);
      assert.deepEqual(report.resourceRecovery, {complete: true, rows: [{n: 7}], submits: 1});
      assert.deepEqual(report.previousSaved, {complete: true, rows: [{n: 41}], submits: 0});
      assert.equal(report.cases![0].disposition, mode === 'refused' ? 'resource_refused' : 'succeeded');
      if (mode === 'succeeded') assert.equal(report.cases![0].rows, 100000);
    } else {
      await assert.rejects(checking); assert.equal(starts, 2); assert.equal(attached, 0);
      assert.equal(report.resourceRecovery, undefined);
    }
    assert.equal(opens, 1);
  }
});

test('accepted Compute child saves original ref and progress before a blocked wait and closes once', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const first = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body.find(value => value.type !== 'ImportDeclaration');
  const invoke = Function('ports', `return (async () => {
    const {assert,readFile,writeFile,unlink,join,setTimeout,open,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
      observeRecordApprovalDescriptors,process,console}=ports;
    ${source.slice(first!.start)}
  })();`);
  const entered = Promise.withResolvers<void>(), waiting = Promise.withResolvers(), stored = new Map();
  const ref = {original: 'accepted-before-wait'}, primary = new Error('Original wait failure');
  let starts = 0, closes = 0;
  const running = invoke({assert, join,
    process: {argv: ['node', 'fixture', 'accepted-memory-recovery', '/fresh/handoff.json'], pid: 12000,
      cwd: () => '/fresh', hrtime: process.hrtime, cpuUsage: process.cpuUsage},
    console: {log() {}}, setTimeout: async () => {}, unlink: () => assert.fail('No prior state removal'),
    getSubmissionOutcome: () => undefined, getSubmissionInput: () => undefined, getSubmissionAttempt: () => undefined,
    observeRecordApprovalDescriptors: async () => ({openPaths: []}),
    async readFile(path: string) {return stored.get(path);}, async writeFile(path: string, wire: string) {stored.set(path, wire);},
    async open() {return {async startSource() {
      starts++;
      if (starts === 1) return {ref: {original: 'seed'}, async wait() {return {status: 'succeeded', next_action: {results: ['prior']}};},
        result() {return {async all() {return [{n: 41}];}};}};
      return {ref, async wait() {entered.resolve(); return waiting.promise;}};
    }, async close() {closes++;}};}});
  const rejected = assert.rejects(running, error => error === primary);
  await entered.promise;
  const progress = JSON.parse(stored.get('accepted-memory-recovery.progress.json'));
  assert.equal(progress.event, 'start'); assert.equal(progress.step, 'wait-accepted-memory');
  assert.equal(progress.complete, false); assert.equal(progress.firstClose, 'unobserved');
  assert.deepEqual(progress.currentRunResult.ref, ref);
  assert.deepEqual(JSON.parse(stored.get('accepted-memory-ref-before-wait.json')), ref);
  assert.equal(starts, 2); assert.equal(closes, 0);
  waiting.reject(primary); await rejected;
  const final = JSON.parse(stored.get('accepted-memory-recovery.observation.json'));
  assert.equal(final.complete, false); assert.equal(final.firstClose, 'returned');
  assert.equal(final.firstCloseCalls, 1); assert.equal(closes, 1);
});

test('required accepted Compute parent rejects generic Unknown incomplete recovery and close evidence', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  for (const mode of ['exact', 'success', 'generic', 'unknown', 'stop-unknown', 'wrong-dimension', 'foreign-ref',
    'missing-recovery', 'missing-Saved', 'wrong-memory', 'wrong-work', 'missing-ref', 'two-closes', 'pending-close', 'open-fd', 'short-success', 'missing-public', 'wrong-setting', 'missing-reread']) {
    const ref = {original: 'accepted'}, data = {code: 'MoonBitHostFailure', phase: 'local_managed_advance', kind: 'resource', task: 44, dimension: 'retained_bytes', budget: {requested: '8', remaining: '7', policy: '536870912', requestedIsLowerBound: false}};
    const publicFixture = publicBudgetFixture(data);
    const actual = {phase: 'accepted-memory-recovery', pid: 12345, complete: true, firstClose: 'returned', firstCloseCalls: 1,
      cleanup: [], aliveScopedFD: {before: 0, after: 0}, submits: 3, sourceFreeMaxWork: 30000000,
      requestMemory: {retainedBytes: 536870912, executionBytes: 536870912},
      previousSavedCreated: true, previousSaved: {complete: true, rows: [{n: 41}], submits: 0},
      resourceRecovery: {complete: true, rows: [{n: 7}], submits: 1}, originalRefRecordedBeforeWait: true,
      acceptedComputeRef: ref, acceptedComputeTerminal: {status: 'failed', result_available: false, physical_stop: 'confirmed'},
      capacityObservations: [], workObservations: [{ref, code: 'CapturedRunExecutionFailed', primaryCode: 'MoonBitHostFailure', primaryDiagnostic: data}],
      publicBudgetReread: publicBudgetRereadFixture, acceptedMemoryRefusal: {...data, publicBudget: publicFixture.publicBudget, verified: true}, cases: [{count: 100000, disposition: 'resource_refused', complete: true}]};
    if (mode === 'generic') delete (actual as { acceptedMemoryRefusal?: unknown }).acceptedMemoryRefusal;
    if (mode === 'missing-public') delete (actual.acceptedMemoryRefusal as { publicBudget?: unknown }).publicBudget;
    if (mode === 'wrong-setting') actual.acceptedMemoryRefusal.publicBudget.setting = 'installation.sourceFreeMaxWork';
    if (mode === 'missing-reread') delete (actual as { publicBudgetReread?: unknown }).publicBudgetReread;
    if (mode === 'unknown') actual.acceptedComputeTerminal.status = 'needs_reconciliation';
    if (mode === 'stop-unknown') actual.acceptedComputeTerminal.physical_stop = 'unknown';
    if (mode === 'wrong-dimension') actual.acceptedMemoryRefusal.dimension = 'memory';
    if (mode === 'foreign-ref') actual.workObservations[0].ref = {original: 'foreign'};
    if (mode === 'missing-recovery') delete (actual as { resourceRecovery?: unknown }).resourceRecovery;
    if (mode === 'missing-Saved') delete (actual as { previousSaved?: unknown }).previousSaved;
    if (mode === 'wrong-memory') actual.requestMemory.retainedBytes *= 2;
    if (mode === 'wrong-work') actual.sourceFreeMaxWork++;
    if (mode === 'missing-ref') actual.originalRefRecordedBeforeWait = false;
    if (mode === 'two-closes') actual.firstCloseCalls = 2;
    if (mode === 'pending-close') actual.firstClose = 'pending';
    if (mode === 'open-fd') actual.aliveScopedFD.after = 1;
    if (mode === 'success' || mode === 'short-success') {
      actual.acceptedComputeTerminal = {status: 'succeeded', result_available: true, physical_stop: 'confirmed'};
      actual.workObservations = []; delete (actual as { acceptedMemoryRefusal?: unknown }).acceptedMemoryRefusal;
      (actual as {cases: (typeof actual.cases[number] & {rows?: number})[]}).cases = [{count: 100000, disposition: 'succeeded', rows: mode === 'success' ? 100000 : 99999, complete: true}];
    }
    const record: RunPhase = {phase: actual.phase, completed: false};
    const promise = run({collection: root, record, async command(_executable: string, args: readonly string[], options: CommandOptions) {
      assert.equal(args[1], 'accepted-memory-recovery'); assert.equal(options.timeout, 120000);
      return {pid: 12345, code: 0, stdout: JSON.stringify(actual)};
    }});
    if (mode === 'exact' || mode === 'success') {await promise; assert.equal(record.completed, true);}
    else {await assert.rejects(promise); assert.equal(record.completed, false);}
  }
});

// Independent literal physical rows, not product output or a product CID helper.
// Relation rows use canonical field order; fixture-file-source binds that row CID
// with the unchanged declared revision (docs/guides/mock-models.md).
function independentJoinedFixtureVersions() {
  const vectors = [
    {rowWire: "{\"content_utf8\":\"Acme renewal meeting: move the deal to Negotiation. Send revised pricing by Friday.\\n\",\"id\":\"file-acme-notes\",\"media_type\":\"text/plain\",\"name\":\"Acme Corp - Renewal\",\"version\":\"mock-revision-acme-1\"}",
      rowVersion: "sha256:91697fa09f0c0a712c03520fb44e54d4053723db0124c561aafa4846103d9a9a",
      versionWire: "{\"declared_version\":\"mock-revision-acme-1\",\"row_version_cid\":\"sha256:91697fa09f0c0a712c03520fb44e54d4053723db0124c561aafa4846103d9a9a\"}",
      declared: "mock-revision-acme-1", version: "sha256:3fdf0d901072bf1f3660dc0dfdbf5f6161cec18c459fdac7fed8b4c47d0fdd4e"},
    {rowWire: "{\"content_utf8\":\"Globex expansion meeting: the deal is Closed Lost for this year. Revisit next fiscal year.\\n\",\"id\":\"file-globex-notes\",\"media_type\":\"text/plain\",\"name\":\"Globex - Expansion\",\"version\":\"mock-revision-globex-1\"}",
      rowVersion: "sha256:80dbf4f97480f4475705cf7568a5dde292506b2eff2fbb11efcdcad70e20c084",
      versionWire: "{\"declared_version\":\"mock-revision-globex-1\",\"row_version_cid\":\"sha256:80dbf4f97480f4475705cf7568a5dde292506b2eff2fbb11efcdcad70e20c084\"}",
      declared: "mock-revision-globex-1", version: "sha256:ee260c4ffcd3129c8950438225a62d46fa6078f63464ba4aed6f0d034f7ebdb2"},
  ];
  const cid = (wire: string) => 'sha256:' + createHash('sha256').update(wire, 'utf8').digest('hex');
  return vectors.map(vector => {
    assert.equal(cid(vector.rowWire), vector.rowVersion);
    assert.equal(JSON.stringify({declared_version: vector.declared, row_version_cid: vector.rowVersion}), vector.versionWire);
    assert.equal(cid(vector.versionWire), vector.version);
    return vector.version;
  });
}

test('joined Whole composition has one genuine six-field Result and preserves both Source inputs for Model binding', async () => {
  const files = twoModelJoinedWholeDealReviewFiles();
  const program: ProgramFixture = JSON.parse(files['deal-review.program.json']);
  const [source, model] = program.stages;
  assert.deepEqual(Object.keys(source.inputs), ['opportunities', 'files']);
  assert.equal(source.steps.length, 1);
  assert.equal(source.steps[0].join!.with, 'files');
  assert.deepEqual(Object.keys(source.results), ['rows']);
  assert.deepEqual(source.results.rows.fields, ['id', 'name', 'StageName', 'NextStep', 'resource', 'version']);
  assert.deepEqual(model.inputs.joined, {result: {stage: source.id, result: 'rows'}});
  assert.equal(model.from, 'joined');
  assert.equal(model.steps[0].join!.with, 'contents');
  assert.equal(model.steps[0].join!.select.StageName, 'left.StageName');
  assert.equal(model.steps[0].join!.select.notes, 'right.content');
  const infer = model.steps.find(step => step.infer)!.infer;
  assert.deepEqual(infer!.input.StageName, {field: 'StageName'});
  assert.deepEqual(infer!.input.notes, {field: 'notes'});
  assert.deepEqual(program.results.answer, {from: {stage: source.id, result: 'rows'}});
  assert.deepEqual(Object.keys(program.results), ['answer', 'main', 'updates']);
  const check = checkJoinedSourceRows;
  const resource = (identity: string) => ({$actql_ref: 'resource', version: 'actql-resource-ref/0.1',
    provider_namespace: 'drive', resource_kind: 'file', provider_identity_cid: 'sha256:' + 'a'.repeat(64),
    authority_scope_cid: 'sha256:' + 'b'.repeat(64), boundary_cid: 'sha256:' + 'a'.repeat(64),
    identity_cid: 'sha256:' + createHash('sha256').update(JSON.stringify({collection: 'files', identity,
      scope: 'sha256:' + 'a'.repeat(64)})).digest('hex')});
  const versions = independentJoinedFixtureVersions();
  const rows = [
    {id: '006Acme', name: 'Acme Corp - Renewal', StageName: 'Proposal', NextStep: null,
      resource: resource('file-acme-notes'), version: versions[0]},
    {id: '006Globex', name: 'Globex - Expansion', StageName: 'Negotiation', NextStep: 'Legal review',
      resource: resource('file-globex-notes'), version: versions[1]},
  ];
  check(rows);
  for (const change of [row => ({...row, version: 'wrong'}), row => ({...row, version: 'mock-revision-acme-1'}), row => ({...row, StageName: 'wrong'}),
    row => ({...row, resource: rows[1].resource}), row => ({...row, resource: 'synthetic'})] as ((row: typeof rows[number]) => unknown)[]) {
    assert.throws(() => check([change(rows[0]), rows[1]] as Parameters<typeof check>[0]));
  }
  assert.throws(() => check(rows.slice(0, 1)));
  assert.throws(() => check([rows[0], rows[0]]));
  assert.throws(() => check([{...rows[0], extra: 'undeclared'}, rows[1]]));
  const updates = rows.map(({id, StageName, NextStep}) => ({id, StageName, NextStep,
    review: {outcome: 'ok', value: {}}, confirmation: {outcome: 'ok', value: {confirmed: true}}}));
  const reviewed = updates.map(({confirmation, ...row}) => row);
  const roots = {answer: rows, main: reviewed}, calls: string[] = [];
  const execution = {result(name: string) {calls.push(name); return {all: async () => (roots as PublishedRows)[name] as Awaited<ReturnType<ReturnType<Parameters<typeof readWholeResults>[0]['result']>['all']>>};}};
  assert.deepEqual(await readJoinedWholeResults(execution as unknown as Parameters<typeof readJoinedWholeResults>[0], updates), roots);
  assert.deepEqual(calls, ['answer', 'main']);
  roots.answer = [{...rows[0], version: 'wrong'}, rows[1]];
  await assert.rejects(readJoinedWholeResults(execution as unknown as Parameters<typeof readJoinedWholeResults>[0], updates), {code: 'ERR_ASSERTION'});
  roots.answer = rows; roots.main = reviewed.slice(0, 1);
  await assert.rejects(readJoinedWholeResults(execution as unknown as Parameters<typeof readJoinedWholeResults>[0], updates), {code: 'ERR_ASSERTION'});
});

for (const variant of ['two-models-joined-inputs', 'two-models-joined-whole']) {
  test(`existing normal collector routes ${variant} through capture approval and cold original`, async t => {
    const {root, consumer} = await scratch(t), phases: string[] = [];
    const files = variant === 'two-models-joined-inputs' ? twoModelJoinedInputsDealReviewFiles()
      : twoModelJoinedWholeDealReviewFiles();
    const metric = await mockWorkflowMetrics({prepared: {consumer}, root, repository,
      counts: {coldSamples: 1}, template: 'deal-review-mock', variant, onMetric() {},
      async command(executable: string, args: readonly string[], options: CommandOptions) {
        const phase = args[1]; phases.push(phase);
        assert.equal(executable, process.execPath);
        assert.equal(args.at(-1), variant);
        assert.equal(options.timeout, 30_000, 'Keep the original whole-child bound');
        const input = join(options.cwd, 'deal-review.program.json');
        const answers = Object.values((JSON.parse(files['actql.config.json']) as MockConfig).mock.answers)
          .map(path => path.replace(/^\.\//u, ''));
        if (phase === 'capture') {
          for (const [path, bytes] of Object.entries(files)) assert.equal(await readFile(join(options.cwd, path), 'utf8'), bytes);
        } else {
          for (const path of ['deal-review.program.json', ...answers]) {
            await assert.rejects(readFile(join(options.cwd, path)), {code: 'ENOENT'});
          }
        }
        return {pid: 21000 + phases.length, code: 0, signal: null, wallNs: 100,
          stdout: [...Array.from({length: {capture: 10, approve: 11, recover: 7}[phase as 'capture' | 'approve' | 'recover']},
            (_, index) => explicitStep(phase, `explicit-${index}`)),
            {phase, status: 'passed', firstFailedStep: null, firstClose: {attempted: true, returned: true},
              ...(phase === 'capture' ? {modelInputObservation:
                {complete: true, modelCalls: 4, joinedInputs: 2, confirmationInputs: 2}} : {}),
              workObservation: explicitWork(phase, variant)}].map(value => JSON.stringify(value)).join('\n')};
      }});
    assert.deepEqual(phases, ['capture', 'approve', 'recover']);
    assert.equal(metric.variant, variant);
    assert.equal(metric.samples[0].verified, true);
    for (const record of (metric.samples[0] as unknown as ReadmeMetricSample).phases) {
      assert.equal(record.completed, true);
      assert.equal(record.summary!.firstClose!.returned, true);
      assert.deepEqual(record.summary!.workObservation, explicitWork(record.phase, variant));
    }
  });

  test(`${variant} refuses reexecuted Source or Model and an unreturned first close`, async t => {
    for (const phase of ['approve', 'recover']) for (const failure of ['source', 'model', 'close']) {
      const {root, consumer} = await scratch(t), phases: string[] = [];
      await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
        counts: {coldSamples: 1}, template: 'deal-review-mock', variant, onMetric() {},
        async command(_executable, args) {
          const current = args[1]; phases.push(current);
          const work = explicitWork(current, variant);
          if (current === phase && failure !== 'close') {
            work[failure === 'source' ? 'sourceAcquisitionStarts' : 'modelCallStarts'] = 1;
          }
          return {pid: 22000 + phases.length, code: 0, signal: null, wallNs: 100,
            stdout: [...Array.from({length: {capture: 10, approve: 11, recover: 7}[current as 'capture' | 'approve' | 'recover']},
              (_, index) => explicitStep(current, `explicit-${index}`)),
              {phase: current, status: 'passed', firstFailedStep: null, workObservation: work,
                ...(current === 'capture' ? {modelInputObservation:
                  {complete: true, modelCalls: 4, joinedInputs: 2, confirmationInputs: 2}} : {}),
                firstClose: {attempted: true, returned: current !== phase || failure !== 'close'}}]
              .map(value => JSON.stringify(value)).join('\n')};
        }}), {code: 'ERR_ASSERTION'});
      assert.deepEqual(phases, phase === 'approve' ? ['capture', 'approve'] : ['capture', 'approve', 'recover']);
      const record = JSON.parse(await readFile(join(root,
        `mock-project-deal-review-mock-${variant}-0/${phase}.observation.json`), 'utf8'));
      assert.equal(record.completed, false);
      assert.equal(record.exitCode, 0, 'A zero child exit does not override the actual failed oracle');
    }
  });
}

// Independently authored Content DATA from the public literal notes and closed
// local-capture preimages. This is not an issuer, Store read or permission.
function independentJoinedNotesReference(notes: string, subject: {authorityScopeCid: string; runDefinitionCid: string}, overrides = {}, issuerOverrides = {}) {
  const canonical = (value: unknown): string => {
    if (value === null || typeof value !== 'object') return JSON.stringify(value);
    return '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}';
  };
  const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
  const contentCid = 'sha256:' + createHash('sha256').update(notes, 'utf8').digest('hex');
  const storeAuthorityCid = 'sha256:' + 'b'.repeat(64), expiresAt = '2099-01-01T00:00:00.000Z';
  const issuerBody = {version: 'actql-content-issuer-evidence/0.1', issuer_kind: 'connector_capture',
    issuer_contract_cid: cid({version: 'actql-installed-local-policy/0.1', name: 'content-issuer',
      storeAuthorityCid, authorityScopeCid: subject.authorityScopeCid}),
    content_store_cid: storeAuthorityCid, workspace_scope_cid: subject.authorityScopeCid,
    content_cid: contentCid, effective_data_policy_cid: 'sha256:' + 'c'.repeat(64),
    capture_authority_cid: 'sha256:' + createHash('sha256').update('original-capture:' + notes).digest('hex'),
    reported_media_type: 'text/plain', ...issuerOverrides};
  const body = {$actql_ref: 'content', version: 'actql-content-ref/0.1', media_type: 'text/plain', metadata: {
    content_store_id: 'local', content_cid: contentCid, media_type: 'text/plain', storage_scope: 'workspace',
    retention_class: 'local-content', capture_authority: 'read_content', data_classification: 'internal',
    effective_data_policy_cid: issuerBody.effective_data_policy_cid, expires_at: expiresAt,
    availability_evidence_cid: cid({version: 'actql-installed-local-policy/0.1', name: 'content-availability',
      storeAuthorityCid, runDefinitionCid: subject.runDefinitionCid, expiresAt}),
    size_bytes: Buffer.byteLength(notes), truncated: false,
    issuer_evidence: {...issuerBody, evidence_cid: cid(issuerBody)}, ...overrides}};
  return {...body, content_ref_cid: cid(body)};
}

test('joined input oracle consumes bounded original typed input and refuses swapped columns slots and subjects', async () => {
  const source = await readFile(new URL('../adapters/host-node/fixtures/mock-project-effect-public.mjs', import.meta.url), 'utf8');
  const node = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(value => (value as {id?: {name: string}}).id?.name === 'joinedModelInputEvidence');
  const make = Function('assert', 'C', 'Buffer', 'createHash', `return (${source.slice(node!.start, node!.end)});`)(
    assert, /^sha256:[0-9a-f]{64}$/u, Buffer, createHash);
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const subject = {runDefinitionCid: cid('1'), authorityScopeCid: cid('2')};
  const versions = independentJoinedFixtureVersions();
  const expected = [
    {key: '006Acme', StageName: 'Proposal', NextStep: null, fileVersion: versions[0],
      notes: 'Acme renewal meeting: move the deal to Negotiation. Send revised pricing by Friday.\n',
      confirmation: {changed: true, stage: 'Negotiation', next_step: 'Send revised pricing by Friday'}},
    {key: '006Globex', StageName: 'Negotiation', NextStep: 'Legal review', fileVersion: versions[1],
      notes: 'Globex expansion meeting: the deal is Closed Lost for this year. Revisit next fiscal year.\n',
      confirmation: {changed: true, stage: 'Closed Lost', next_step: 'Revisit next fiscal year'}},
  ];
  // Explicit Evidence delivery ports exercise the actual fixture consumer.
  // They are not an installed Model execution or normal package acceptance.
  const deliveries = (variant: string) => ['review', 'confirm'].flatMap((role, group) => expected.map((row, index) => {
    const original = {modelCallSlotCid: cid(String(3 + group * 2 + index)),
      semanticRequestCid: cid('7'), modelTaskCid: cid(group ? '9' : '8')};
    return {kind: 'typed-input', subject, target: 'assessment', attemptCid: cid('a'), original,
      wires: {typedInput: JSON.stringify({model_task_contract_cid: original.modelTaskCid,
        model_call_slot_cid: original.modelCallSlotCid, semantic_request_cid: original.semanticRequestCid,
        key: [row.key], inputs: role === 'confirm' ? row.confirmation : {
          StageName: row.StageName, NextStep: row.NextStep,
          ...(variant === 'two-models-joined-inputs' ? {fileVersion: row.fileVersion} : {notes: independentJoinedNotesReference(row.notes, subject)}),
        }})}};
  }));
  for (const variant of ['two-models-joined-inputs', 'two-models-joined-whole']) {
    const values = deliveries(variant), positive = make(variant);
    const authorized = {kind: 'typed-input', subject, target: 'assessment', purpose: 'capture',
      destination: 'local:packed-joined-model-inputs', policy: {wire: '{"unknown_provenance":true}'}};
    assert.equal(positive.configuration.authorize(authorized), true);
    assert.equal(positive.configuration.authorize({...authorized, destination: 'foreign'}), false);
    assert.equal(positive.configuration.authorize({...authorized, policy: {wire: '{"unknown_provenance":false}'}}), false);
    for (const value of values) assert.deepEqual(await positive.configuration.sink.capture(value), {status: 'complete'});
    for (const group of [values.slice(0, 2), values.slice(2)]) {
      await positive.configuration.sink.record({subject, target: 'assessment', manifest: {
        kind: 'typed-input', status: 'complete', subject, modelTaskCid: group[0].original.modelTaskCid,
        items: group.map(value => ({status: 'complete', modelCallSlotCid: value.original.modelCallSlotCid,
          attemptCid: value.attemptCid})),
      }});
    }
    assert.deepEqual(positive.verify(subject), {complete: true, modelCalls: 4, joinedInputs: 2, confirmationInputs: 2});
    assert.throws(() => positive.verify({...subject, runDefinitionCid: cid('f')}));
    assert.throws(() => make(variant).verify(subject), 'A missing optional delivery is not success');
    for (const mode of ['left-column', 'right-column', 'key', 'slot', ...(variant === 'two-models-joined-inputs' ? ['raw-revision'] : [])]) {
      const oracle = make(variant), value = structuredClone(values[0]);
      const input = JSON.parse(value.wires.typedInput);
      if (mode === 'left-column') input.inputs.StageName = 'foreign';
      if (mode === 'right-column') input.inputs[variant === 'two-models-joined-inputs' ? 'fileVersion' : 'notes'] = 'foreign';
      if (mode === 'raw-revision') input.inputs.fileVersion = 'mock-revision-acme-1';
      if (mode === 'key') input.key = ['foreign'];
      if (mode === 'slot') input.model_call_slot_cid = cid('f');
      value.wires.typedInput = JSON.stringify(input);
      let primary: unknown;
      await assert.rejects(oracle.configuration.sink.capture(value), error => {primary = error; return (error as FixtureError).code === 'ERR_ASSERTION';});
      assert.throws(() => oracle.verify(subject), error => error === primary);
    }
    const duplicate = make(variant);
    await duplicate.configuration.sink.capture(values[0]);
    await assert.rejects(duplicate.configuration.sink.capture(values[0]), {code: 'ERR_ASSERTION'});
    await assert.rejects(make(variant).configuration.sink.record({subject, target: 'assessment',
      manifest: {status: 'incomplete'}}), {code: 'ERR_ASSERTION'});
  }
});

test('joined composition cannot replace actual typed input comparison by successful work counts', async t => {
  for (const variant of ['two-models-joined-inputs', 'two-models-joined-whole']) {
    for (const observation of [undefined, {complete: false, modelCalls: 4, joinedInputs: 2, confirmationInputs: 2},
      {complete: true, modelCalls: 4, joinedInputs: 1, confirmationInputs: 3}]) {
      const {root, consumer} = await scratch(t), phases: string[] = [];
      await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
        counts: {coldSamples: 1}, template: 'deal-review-mock', variant, onMetric() {},
        async command(_executable, args) {
          phases.push(args[1]);
          return {pid: 23001, code: 0, signal: null, wallNs: 100,
            stdout: [...Array.from({length: 10}, (_, index) => explicitStep('capture', `explicit-${index}`)),
              {phase: 'capture', status: 'passed', firstFailedStep: null,
                firstClose: {attempted: true, returned: true}, workObservation: explicitWork('capture', variant),
                ...(observation === undefined ? {} : {modelInputObservation: observation})}]
              .map(value => JSON.stringify(value)).join('\n')};
        }}), {code: 'ERR_ASSERTION'});
      assert.deepEqual(phases, ['capture']);
    }
  }
});


test('joined Whole typed input keeps Content references bound to literal bytes and closed metadata', async () => {
  const source = await readFile(new URL('../adapters/host-node/fixtures/mock-project-effect-public.mjs', import.meta.url), 'utf8');
  const node = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body
    .find(value => (value as {id?: {name: string}}).id?.name === 'joinedModelInputEvidence');
  const make = Function('assert', 'C', 'Buffer', 'createHash', `return (${source.slice(node!.start, node!.end)});`)(
    assert, /^sha256:[0-9a-f]{64}$/u, Buffer, createHash);
  const files = twoModelJoinedWholeDealReviewFiles();
  const model = parse(files['model-tasks/deal-review.v1.yaml']);
  assert.deepEqual(model.input.notes, {type: 'content_ref', nullable: false});
  const program: ProgramFixture = JSON.parse(files['deal-review.program.json']);
  assert.equal(program.stages[1].steps[0].join!.select.notes, 'right.content');
  assert.deepEqual(program.stages[1].steps.find(step => step.infer)!.infer!.input.notes, {field: 'notes'});
  const cid = (digit: string) => 'sha256:' + digit.repeat(64);
  const subject = {runDefinitionCid: cid('1'), authorityScopeCid: cid('2')};
  const notes = 'Acme renewal meeting: move the deal to Negotiation. Send revised pricing by Friday.\n';
  const reference = independentJoinedNotesReference(notes, subject);
  assert.equal(reference.metadata.size_bytes, 84);
  assert.equal(reference.metadata.content_cid, 'sha256:e610e873efbdbf84be4f12255b0b77ff8cd84f4f0c56373c8892f8153bc284e5');
  const delivery = (value: unknown) => ({kind: 'typed-input', subject, target: 'assessment', attemptCid: cid('a'),
    original: {modelCallSlotCid: cid('3'), semanticRequestCid: cid('7'), modelTaskCid: cid('8')},
    wires: {typedInput: JSON.stringify({model_task_contract_cid: cid('8'), model_call_slot_cid: cid('3'),
      semantic_request_cid: cid('7'), key: ['006Acme'], inputs: {StageName: 'Proposal', NextStep: null, notes: value}})}});
  assert.deepEqual(await make('two-models-joined-whole').configuration.sink.capture(delivery(reference)), {status: 'complete'});
  const negatives = [notes, independentJoinedNotesReference(notes + ' ', subject),
    independentJoinedNotesReference(notes, {...subject, authorityScopeCid: cid('f')}),
    independentJoinedNotesReference(notes, {...subject, runDefinitionCid: cid('f')})];
  for (const mutate of [value => {value.content_ref_cid = cid('f');},
    value => {value.metadata.issuer_evidence.evidence_cid = cid('f');},
    value => {value.metadata.media_type = 'application/json';},
    value => {value.metadata.size_bytes++;}, value => {value.metadata.truncated = true;},
    value => {value.metadata.data_classification = 'unknown';},
    value => {value.metadata.retention_class = 'foreign';},
    value => {value.metadata.extra = true;}, value => {value.extra = true;}] as ((value: ReturnType<typeof independentJoinedNotesReference> &
    {extra?: boolean; metadata: ReturnType<typeof independentJoinedNotesReference>['metadata'] & {extra?: boolean}}) => void)[]) {
    const value = structuredClone(reference); mutate(value); negatives.push(value);
  }
  negatives.push(independentJoinedNotesReference(notes, subject, {truncated: true}),
    independentJoinedNotesReference(notes, subject, {size_bytes: 85}),
    independentJoinedNotesReference(notes, subject, {availability_evidence_cid: cid('f')}),
    independentJoinedNotesReference(notes, subject, {}, {issuer_contract_cid: cid('f')}),
    independentJoinedNotesReference(notes, subject, {effective_data_policy_cid: cid('f')}),
    independentJoinedNotesReference(notes, subject, {storage_scope: 'local'}),
    independentJoinedNotesReference(notes, subject, {expires_at: '2000-01-01T00:00:00.000Z'}));
  for (const value of negatives) {
    await assert.rejects(make('two-models-joined-whole').configuration.sink.capture(delivery(value)), {code: 'ERR_ASSERTION'});
  }
});


test('normal Project file JOIN outcome requires both independent file values first close and original Saved scope', async () => {
  const load = await runnerFunctions(), check = load('assertProjectFileJoinOutcome', {assert});
  const original = {case: 'project-local-files-same-unit-join', phase: 'capture', complete: true,
    rows: [{left_path: 'left.txt', left_bytes: 3, right_path: 'right.txt', right_bytes: 7}],
    submits: 1, firstClose: 'returned', firstCloseCalls: 1, aliveScopedFD: {before: 0, after: 0},
    cleanup: [], originalFilesAbsent: true, ref: {runDefinitionCid: 'original'}, resultName: 'main'};
  check(original, 'capture'); check({...original, phase: 'saved', submits: 0}, 'saved');
  for (const changed of [
    {...original, rows: [{...original.rows[0], right_bytes: 3}]},
    {...original, rows: [{...original.rows[0], left_bytes: 7}]},
    {...original, rows: []}, {...original, firstClose: 'pending'},
    {...original, firstCloseCalls: 2}, {...original, aliveScopedFD: {before: 0, after: 1}},
    {...original, originalFilesAbsent: false}, {...original, complete: false},
    {...original, cleanup: [{code: 'OriginalPending'}]}, {...original, phase: 'saved'},
  ]) assert.throws(() => check(changed, 'capture'));
  assert.throws(() => check({...original, phase: 'saved'}, 'saved'), 'Saved must not submit');
});

test('normal Project file JOIN driver uses one verified install and refuses failed capture or foreign Saved before accepting', async t => {
  const load = await runnerFunctions(), check = load('assertProjectFileJoinOutcome', {assert});
  for (const mode of ['passed', 'capture-failed', 'foreign-saved']) {
    const {root, consumer} = await scratch(t), commands: string[] = [], cleanup: unknown[] = [];
    const report = {projectFiles: ['capture', 'saved'].map(phase => ({phase, completed: false, status: 'unexecuted'}))};
    const originalRef = {runDefinitionCid: 'same-original'}, first = new Error('OriginalProjectCaptureFailed');
    const run = load('runProjectFileJoinConsumer', {assert, mkdir, writeFile, readFile, copyFile, symlink, readlink,
      unlink, join, dirname, process, nodeBenchmarkFailure, assertProjectFileJoinOutcome: check,
      verifyNodeBenchmarkPackages: async (_manifest, _path, installation) => assert.equal(installation, consumer)});
    const execute = run({prepared: {consumer}, root, repository, report, cleanup,
      async command(executable: string, args: readonly string[], options: CommandOptions) {
        assert.equal(executable, process.execPath); assert.equal(options.timeout, 30000);
        assert.equal(options.cwd, join(root, 'collection/project-files'));
        assert.equal(options.env!.HOME, join(options.cwd, 'home'));
        assert.equal(options.env!.ACTQL_PACKED_CLIENT_PACKAGES, undefined);
        const phase = args[1]; commands.push(phase);
        if (mode === 'capture-failed' && phase === 'capture') throw first;
        await writeFile(args[2], JSON.stringify({complete: true, ref: originalRef, resultName: 'main'}));
        const actual = {case: 'project-local-files-same-unit-join', phase, complete: true,
          rows: [{left_path: 'left.txt', left_bytes: 3, right_path: 'right.txt', right_bytes: 7}],
          submits: phase === 'capture' ? 1 : 0, firstClose: 'returned', firstCloseCalls: 1,
          aliveScopedFD: {before: 0, after: 0}, cleanup: [], originalFilesAbsent: true,
          ref: mode === 'foreign-saved' && phase === 'saved' ? {runDefinitionCid: 'foreign'} : originalRef,
          resultName: 'main', pid: phase === 'capture' ? 123 : 456};
        return {pid: actual.pid, code: 0, signal: null, stdout: JSON.stringify(actual)};
      }});
    if (mode === 'passed') {await execute; assert(report.projectFiles.every(row => row.completed));}
    else await assert.rejects(execute, error => mode === 'capture-failed' ? error === first : (error as FixtureError).code === 'ERR_ASSERTION');
    assert.deepEqual(commands, mode === 'capture-failed' ? ['capture'] : ['capture', 'saved']);
    assert.deepEqual(cleanup, []);
    await assert.rejects(readlink(join(root, 'collection/project-files/node_modules')), {code: 'ENOENT'});
    if (mode === 'capture-failed') assert.equal(report.projectFiles[1].status, 'unexecuted');
    if (mode === 'foreign-saved') assert.equal(report.projectFiles[1].status, 'failed');
  }
});

test('normal Project file JOIN fixture stays on public SDK and actual project declarations without a custom Source profile', async () => {
  const source = await readFile(new URL('./fixtures/packed-project-file-join.mjs', import.meta.url), 'utf8');
  const ast = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const imports = ast.body.filter(node => node.type === 'ImportDeclaration').map(node => node.source.value as string);
  assert(imports.includes('@actql/node')); assert(!imports.some(name => name!.includes('_build') || name!.includes('host-node')));
  assert.match(source, /LIST_FILES\(left_source\)/u); assert.match(source, /JOIN LIST_FILES\(right_source\)/u);
  assert.match(source, /left_source:\s*\{\s*connector: 'local', root: '\.\/left-data'/u);
  assert.match(source, /right_source:\s*\{\s*connector: 'local', root: '\.\/right-data'/u);
  type Node = {type: string; key?: {name: string}; callee?: {type: string; object: {name: string}; property: {name: string}}};
  const pending: Node[] = [ast], calls: string[] = [];
  while (pending.length) {
    const node = pending.pop();
    if (node!.type === 'Property' && ['sourceProfile', 'runtime', 'sourceProfilePaths'].includes(node!.key?.name!)) {
      assert.fail('No custom runtime/Source route in ordinary Project fixture');
    }
    if (node!.type === 'CallExpression' && node!.callee?.type === 'MemberExpression' && node!.callee.object.name === 'client') {
      calls.push(node!.callee.property.name);
    }
    for (const value of Object.values(node!)) {
      if (Array.isArray(value)) pending.push(...value.filter(child => child?.type));
      else if ((value as Node | undefined)?.type) pending.push(value as Node);
    }
  }
  assert.equal(calls.filter(name => name === 'startSource').length, 1);
  assert.equal(calls.filter(name => name === 'attach').length, 1);
  assert.equal(calls.filter(name => name === 'close').length, 1);
});

test('normal Project file JOIN cannot pass with an unexecuted capture or Saved', async t => {
  const load = await runnerFunctions();
  for (const missing of ['capture', 'saved']) {
    const {root, consumer} = await scratch(t), output = join(root, 'out');
    const before = {clean: true, revision: 'a'.repeat(40)};
    const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
      process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/normal-original'}, version: 'explicit-test'},
      fileURLToPath: () => repository, URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40),
      mkdir, join, writeFile, packedReadmeCases, packedCompositionCases, packedEffectControlCases, nodeBenchmarkFailure,
      execute: async () => assert.fail('No product command'), prepareHealthPackages: async () => ({consumer}),
      runCollectionConsumer: async ({report}) => report.collection.forEach(row => row.completed = true),
      runProjectFileJoinConsumer: async ({report}) => report.projectFiles.filter(row => row.phase !== missing)
        .forEach(row => {row.completed = true; row.status = 'passed';}),
      runReadmeCases: async ({report, cases = report.cases}) => cases.forEach(row => row.completed = true),
      runPackedAccountControls: async ({report}) => {report.account.completed = true; report.account.status = 'passed';},
    runPackedDependencyBoundaries: explicitDependencySuccess,
    runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
      runMockEffectControls: async ({records}) => records.forEach(row => row.completed = true),
      verifyNodeBenchmarkPackages: async () => {}});
    await assert.rejects(run(output), {code: 'ERR_ASSERTION'});
    const report: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
    assert.equal(report.complete, false);
    assert.equal(report.projectFiles.find(row => row.phase === missing)!.status, 'unexecuted');
  }
});


test('normal large-row acceptance keeps a small authored input and independently complete projected fields', async () => {
  const {largeProgram} = await collectionBudgetPorts();
  const source = largeProgram();
  assert(Buffer.byteLength(source) < 65536);
  assert(source.includes("'" + 'x'.repeat(64000) + "' AS t"));
  for (let field = 0; field < 17; field++) assert(source.includes(`t AS f${field}`));
  assert.equal(Buffer.byteLength(JSON.stringify(Object.fromEntries(
    Array.from({length: 17}, (_, n) => [`f${n}`, 'x'.repeat(64000)])))), 1088144);
});

test('required collection Saved consumes the original large-row handoff and checks every field before status', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const first = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body.find(node => node.type !== 'ImportDeclaration');
  const invoke = Function('ports', `return (async () => {
    const {assert,readFile,writeFile,unlink,join,setTimeout,open,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
      observeRecordApprovalDescriptors,process,console}=ports;
    ${source.slice(first!.start)}
  })();`);
  const expected = Object.fromEntries(Array.from({length: 17}, (_, index) => ['f'+index, 'x'.repeat(64000)]));
  assert.equal(Buffer.byteLength(JSON.stringify(expected)), 1088144);
  for (const mode of ['exact', 'last-field-short', 'missing-field', 'foreign-ref']) {
    const events: string[] = [], stored = new Map(); let output, closes = 0;
    const original = {ref: {run: 'same-small'}, resultName: 'small', count: 100000,
      largeRow: {ref: {run: mode === 'foreign-ref' ? 'foreign' : 'same-large'}, resultName: 'large',
        rows: 1, fields: 17, textUnitsPerField: 64000, wireBytes: 1088144}};
    const running = invoke({assert, join,
      process: {argv: ['node','fixture','saved','/fresh/original.json'], pid: 456,
        cwd: () => '/fresh', hrtime: process.hrtime, cpuUsage: process.cpuUsage},
      console: {log(wire: string) {output = JSON.parse(wire);}}, setTimeout: async () => {},
      async readFile(path: string) {assert.equal(path, '/fresh/original.json'); return JSON.stringify(original);},
      async writeFile(path: string, wire: string) {stored.set(path, wire);},
      unlink: () => assert.fail('Saved must not acquire or remove a Program'),
      getSubmissionOutcome: () => assert.fail('No Saved submission outcome'),
      getSubmissionInput: () => assert.fail('No Saved submit input'),
      getSubmissionAttempt: () => assert.fail('No Saved submit attempt'),
      observeRecordApprovalDescriptors: async () => ({openPaths: []}),
      async open() {return {
        startSource() {assert.fail('Saved must not submit');},
        async attach(ref: LocalRunRef) {
          assert(['same-small','same-large'].includes(ref.run), 'Only original references may be attached');
          events.push('attach:'+ref.run);
          return {result(name: string) {
            assert.equal(name, ref.run === 'same-large' ? 'large' : 'small');
            return {async all() {
              events.push('all:'+ref.run);
              if (ref.run === 'same-small') return Array.from({length: 100000}, () => ({n: 0}));
              const row = {...expected};
              if (mode === 'last-field-short') row.f16 = row.f16.slice(1);
              if (mode === 'missing-field') delete row.f8;
              return [row];
            }};
          }, async status() {events.push('status:'+ref.run); return {status: 'succeeded'};}};
        }, async close() {closes++;},
      };},
    });
    if (mode === 'exact') {
      await running;
      assert.deepEqual(events, ['attach:same-small','all:same-small','status:same-small',
        'attach:same-large','all:same-large','status:same-large']);
      assert.deepEqual(output!.largeRow, {...original.largeRow, complete: true});
      assert.equal(output!.submits, 0); assert.equal(output!.firstCloseCalls, 1);
      assert.equal(output!.complete, true);
    } else {await assert.rejects(running); assert.equal(output!.complete, false);}
    assert.equal(closes, 1);
  }
});

test('required collection parent rejects missing or foreign large Saved evidence while preserving independent small Saved', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const large = {ref: {run: 'same-large'}, resultName: 'large', rows: 1, fields: 17,
    textUnitsPerField: 64000, wireBytes: 1088144};
  for (const mode of ['exact', 'missing-report', 'foreign-ref', 'short-wire', 'missing-handoff',
    'foreign-capture', 'partial-capture']) {
    const original = {ref: {run: 'same-small'}, resultName: 'small', count: 100000, largeRow: large};
    const captured = {phase: 'capture', pid: 123, complete: true, firstClose: 'returned',
      aliveScopedFD: {before: 0, after: 0}, cleanup: [],
      cases: [{ref: original.ref, resultName: original.resultName, count: 100000, complete: true}],
      largeRow: {...large, complete: true}};
    const actual = {phase: 'saved', pid: 456, complete: true, firstClose: 'returned',
      aliveScopedFD: {before: 0, after: 0}, submits: 0, sourceFreeMaxWork: 30000000,
      requestMemory: {retainedBytes: 1073741824, executionBytes: 1073741824},
      cases: [{count: 100000, complete: true}], largeRow: {...large, complete: true}};
    if (mode === 'missing-report') delete (actual as { largeRow?: unknown }).largeRow;
    if (mode === 'foreign-ref') actual.largeRow.ref = {run: 'foreign'};
    if (mode === 'short-wire') actual.largeRow.wireBytes--;
    if (mode === 'missing-handoff') delete (original as { largeRow?: unknown }).largeRow;
    if (mode === 'foreign-capture') captured.largeRow.ref = {run: 'foreign'};
    if (mode === 'partial-capture') {
      delete (original as { largeRow?: unknown }).largeRow; delete (captured as { largeRow?: unknown }).largeRow; captured.complete = false;
      (actual as {largeRow: {complete: boolean; unexecutedReason?: string}}).largeRow = {complete: false, unexecutedReason: 'Requires completed original large-row handoff'};
    }
    await writeFile(join(root, 'original.json'), JSON.stringify(original));
    await writeFile(join(root, 'capture.observation.json'), JSON.stringify(captured));
    const record: RunPhase = {phase: 'saved'};
    const checking = run({collection: root, capturePid: 123, record, async command() {
      return {pid: 456, code: 0, wallNs: 10, stdout: JSON.stringify(actual)};
    }});
    if (mode === 'exact' || mode === 'partial-capture') {
      await checking; assert.equal(record.status, 'passed');
      if (mode === 'partial-capture') assert.equal(record.largeRowUnexecutedReason,
        'Requires completed original large-row handoff');
    } else {await assert.rejects(checking); assert.equal(record.status, 'failed');}
  }
});


test('16MiB regression SQL and complete tuple oracles retain263 fields and272 small rows', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const declarations = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body;
  const load = (name: string) => {
    const node = declarations.find(value => value.type === 'FunctionDeclaration' && (value.id as {name: string}).name === name);
    return Function('assert', 'Buffer', `return (${source.slice(node!.start, node!.end)});`)(assert, Buffer);
  };
  const program = load('largeRow16Program'), exact = load('exactLargeRow16Rows');
  const text = 'x'.repeat(64000);
  const one = [Object.fromEntries(Array.from({length: 263}, (_, index) => ['f'+index, text]))];
  const many = Array.from({length: 17}, (_, a) => Array.from({length: 16}, (_, b) => ({a,b,t:text}))).flat();
  const first = program('one-row'), second = program('many-rows');
  assert.equal(first.split(text).length, 2); assert.equal(second.split(text).length, 2);
  assert.equal((first.match(/t AS f[0-9]+/gu) ?? []).length, 263);
  assert.equal((second.match(/SELECT [0-9]+ AS n/gu) ?? []).length, 33);
  assert(second.endsWith('SELECT a.n AS a, b.n AS b, t AS t FROM x CROSS JOIN a CROSS JOIN b'));
  assert.deepEqual(exact(one, 'one-row'), {rows: 1, wireBytes: 16834521, maxRowWireBytes: 16834521});
  assert.deepEqual(exact(many, 'many-rows'), {rows: 272, wireBytes: 17413654, maxRowWireBytes: 64022});
  assert.throws(() => exact([{...one[0], f262: text.slice(1)}], 'one-row'));
  assert.throws(() => exact([...many.slice(0, -1), {...many.at(-1), t: text.slice(1)}], 'many-rows'));
  assert.throws(() => exact(many.slice(1), 'many-rows'));
});

test('16MiB fixture captures once per SQL, refuses a smaller reader, closes then cold reads SAME Saved without SQL', async () => {
  const source = await readFile(new URL('./fixtures/packed-result-collection.mjs', import.meta.url), 'utf8');
  const first = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'}).body.find(node => node.type !== 'ImportDeclaration');
  const invoke = Function('ports', `return (async () => {
    const {assert,readFile,writeFile,unlink,join,setTimeout,open,getSubmissionOutcome,getSubmissionInput,getSubmissionAttempt,
      observeRecordApprovalDescriptors,process,console}=ports;
    ${source.slice(first!.start)}
  })();`);
  const text = 'x'.repeat(64000), files = new Map(), observations: ObservationFile[] = [], events: string[] = [], policies: CollectionOpen[] = [];
  const expected: Record<string, object[]> = {
    'one-row': [Object.fromEntries(Array.from({length: 263}, (_, n) => ['f'+n, text]))],
    'many-rows': Array.from({length: 17}, (_, a) => Array.from({length: 16}, (_, b) => ({a,b,t:text}))).flat(),
  };
  let selectedPhase!: string, submissions = 0, failedTerminal: object;
  const run = (id: string) => ({ref: {run: id}, async wait() {
    events.push('wait:'+id);
    assert(files.has('large-row16-ref-before-wait-'+id+'.json'));
    const progress = JSON.parse(files.get(selectedPhase+'.progress.json'));
    assert.equal(progress.event, 'start'); assert.equal(progress.step, 'wait-large-row16-'+id);
    return failedTerminal ?? {status: 'succeeded', result_available: true, control: {physical_stop: 'confirmed'}, next_action: {results: ['answer']}};
  }, result(name: string) {assert.equal(name, 'answer'); return {async all(options?: {maxRows?: number;maxWireBytes?: number;maxRetainedValueBytes?: number}) {
    if (options) {assert.deepEqual(options, {maxRowWireBytes: 16777216});
      events.push('refusal:'+id); throw Object.assign(new Error('Explicit smaller reader'), {code: 'ResultRowWireLimit'});}
    events.push('all:'+id); return expected[id];
  }};}, async status() {events.push('status:'+id); return {status: 'succeeded'};}});
  const execute = async (phase: FixturePhase, pid: number) => {
    selectedPhase = phase;
    await invoke({assert, join, process: {argv: ['node','fixture',phase,'/fresh/large-row-original.json'], pid,
      cwd: () => '/fresh', hrtime: process.hrtime, cpuUsage: process.cpuUsage},
      console: {log(wire: string) {observations.push(JSON.parse(wire));}}, setTimeout: async () => {},
      async readFile(path: string) {if (!files.has(path)) throw Object.assign(new Error('Absent'), {code: 'ENOENT'}); return files.get(path);},
      async writeFile(path: string, wire: string, options?: {flag?: string}) {if (options?.flag === 'wx') assert(!files.has(path)); files.set(path, wire);},
      async unlink(path: string) {events.push('unlink:'+path); assert(files.delete(path));},
      getSubmissionOutcome: () => assert.fail('No refusal submission'), getSubmissionInput: () => assert.fail('No refusal input'),
      getSubmissionAttempt: () => assert.fail('No refusal attempt'),
      observeRecordApprovalDescriptors: async () => ({openPaths: []}),
      async open(options: CollectionOpen) {policies.push(options); return {
        async startSource(sql: string, selected: {format: string}) {
          assert.equal(phase, 'large-row-capture'); assert.deepEqual(selected, {format: 'sql'}); submissions++;
          const id = sql.includes('t AS f262') ? 'one-row' : 'many-rows'; events.push('submit:'+id); return run(id);
        }, async attach(ref: LocalRunRef) {assert.equal(phase, 'large-row-saved');
          assert.deepEqual(ref, {run: ref.run}); assert(Object.hasOwn(expected, ref.run)); events.push('attach:'+ref.run); return run(ref.run);},
        async close() {
          const pending = JSON.parse(files.get(phase+'.pending.json'));
          assert.equal(pending.firstClose, 'pending'); assert.equal(pending.complete, false);
          if (failedTerminal) {assert.equal(pending.primary.code, 'ERR_ASSERTION');
            assert.equal(pending.currentRunResult.terminal.terminal_error.message, 'RunPublicationCapacityUnsupported');}
          events.push('close:'+phase);
        },
      };},
    });
  };
  await execute('large-row-capture', 123); await execute('large-row-saved', 456);
  assert.equal(submissions, 2);
  assert(policies.every(value => value.stateDir === '/fresh/large-row-state' &&
    value.installation.sourceFreeMaxWork === 100000000 &&
    value.installation.requestMemory.retainedBytes === 1073741824 && value.installation.requestMemory.executionBytes === 1073741824));
  assert.deepEqual(observations.map(value => [value.phase,value.pid,value.submits,value.complete]),
    [['large-row-capture',123,2,true],['large-row-saved',456,0,true]]);
  for (const actual of observations) {
    assert.equal(actual.firstCloseCalls, 1); assert.equal(actual.firstClose, 'returned');
    assert.deepEqual(actual.aliveScopedFD, {before: 0, after: 0}); assert.deepEqual(actual.cleanup, []);
  }
  assert.deepEqual(observations[0].largeRowTerminals, [
    {id:'one-row',status:'succeeded',resultAvailable:true,physicalStop:'confirmed'},
    {id:'many-rows',status:'succeeded',resultAvailable:true,physicalStop:'confirmed'},
  ]);
  assert.equal(observations[0].explicitRefusal, 'ResultRowWireLimit'); assert.equal(observations[0].sameRunRecovery, true);
  assert.equal(observations[0].originalProgramsRemovedAfterFirstClose, 2);
  assert.equal(observations[1].originalProgramsAbsent, true); assert.deepEqual(observations[1].cases, observations[0].cases);
  assert(events.indexOf('close:large-row-capture') < events.findIndex(value => value.startsWith('unlink:')));
  assert(events.indexOf('unlink:/fresh/collection-large-row16-many-rows.sql') < events.indexOf('attach:one-row'));
  failedTerminal = {status: 'failed', result_available: false, control: {physical_stop: 'confirmed'},
    terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'RunPublicationCapacityUnsupported'}};
  await assert.rejects(execute('large-row-capture', 789), {code: 'ERR_ASSERTION'});
  const failure = observations.at(-1), pending = JSON.parse(files.get('large-row-capture.pending.json'));
  for (const receipt of [failure, pending]) {
    assert.equal(receipt.complete, false); assert.equal(receipt.primary.code, 'ERR_ASSERTION');
    assert.deepEqual(receipt.currentRunResult.terminal, {status: 'failed', result_available: false,
      physical_stop: 'confirmed', terminal_error: {...(failedTerminal as {terminal_error?: object}).terminal_error, messageTruncated: false}});
  }
  assert.equal(failure!.firstCloseCalls, 1); assert.equal(failure!.firstClose, 'returned');
  assert(files.has('/fresh/collection-large-row16-one-row.sql'), 'Failed original input is retained');
});

test('16MiB collection capture requires both original successful stopped terminals', async t => {
  const {root} = await scratch(t), load = await runnerFunctions();
  const run = load('runCollectionPhase', {readFile, join, assert, process, nodeBenchmarkFailure}) as RunCollectionPhase;
  const cases = [{id:'one-row',ref:{run:'one'},resultName:'answer',rows:1,wireBytes:16834521,maxRowWireBytes:16834521,complete:true},
    {id:'many-rows',ref:{run:'many'},resultName:'answer',rows:272,wireBytes:17413654,maxRowWireBytes:64022,complete:true}];
  const terminals = cases.map(({id}) => ({id, status:'succeeded', resultAvailable:true, physicalStop:'confirmed'}));
  await writeFile(join(root, 'large-row-original.json'), JSON.stringify({cases}));
  for (const mode of ['exact','missing','one-only','unknown-stop','failed','no-result','foreign-case','duplicate']) {
    const actual = {phase:'large-row-capture',pid:123,sourceFreeMaxWork:100000000,
      requestMemory:{retainedBytes:1073741824,executionBytes:1073741824},submits:2,
      firstClose:'returned',firstCloseCalls:1,aliveScopedFD:{before:0,after:0},cleanup:[],complete:true,cases,
      explicitRefusal:'ResultRowWireLimit',sameRunRecovery:true,originalProgramsRemovedAfterFirstClose:2,
      largeRowTerminals:structuredClone(terminals)};
    if (mode === 'missing') delete (actual as { largeRowTerminals?: unknown }).largeRowTerminals;
    if (mode === 'one-only') actual.largeRowTerminals.pop();
    if (mode === 'unknown-stop') actual.largeRowTerminals[1].physicalStop = 'unknown';
    if (mode === 'failed') actual.largeRowTerminals[0].status = 'failed';
    if (mode === 'no-result') actual.largeRowTerminals[0].resultAvailable = false;
    if (mode === 'foreign-case') actual.largeRowTerminals[0].id = 'foreign';
    if (mode === 'duplicate') actual.largeRowTerminals[1] = actual.largeRowTerminals[0];
    const record: RunPhase = {phase:'large-row-capture'};
    const checking = run({collection:root,record,async command() {
      return {pid:123,code:0,signal:null,wallNs:10,stdout:JSON.stringify(actual)};
    }});
    if (mode === 'exact') {await checking;assert.equal(record.status,'passed');}
    else {await assert.rejects(checking);assert.equal(record.status,'failed');}
  }
});

test('16MiB collection routing uses SAME staged artifact and separate Saved PID within the existing timeout', {
  skip: 'Known limit: the large-row phases are skipped until the shared operation layer derives journal codec extents'}, async t => {
  const {root, consumer} = await scratch(t), load = await runnerFunctions(), phases: string[] = [], cleanup: unknown[] = [];
  const runCollectionPhase = load('runCollectionPhase', {readFile,join,assert,process,nodeBenchmarkFailure}) as RunCollectionPhase;
  const completedCollectionCapture = load('completedCollectionCapture', {readFile,join,assert});
  const completedLargeRowCapture = load('completedLargeRowCapture', {readFile,join,assert});
  const invoke = load('runCollectionConsumer', {join,dirname,mkdir,copyFile,writeFile,symlink,unlink,readlink,assert,process,
    runCollectionPhase,completedCollectionCapture,completedLargeRowCapture});
  const cases = [{id:'one-row',ref:{run:'one'},resultName:'answer',rows:1,wireBytes:16834521,maxRowWireBytes:16834521,complete:true},
    {id:'many-rows',ref:{run:'many'},resultName:'answer',rows:272,wireBytes:17413654,maxRowWireBytes:64022,complete:true}];
  const report: {collection: RunPhase[]} = {collection: ['large-row-capture','large-row-saved'].map(phase => ({phase,completed:false,status:'unexecuted'}))};
  await invoke({prepared:{consumer},root,repository,report,cleanup,async command(executable: string,args: string[],options: CommandOptions) {
    assert.equal(executable,process.execPath); assert.equal(options.timeout,120000);
    assert.equal(await readlink(join(options.cwd,'node_modules')),join(consumer,'node_modules'));
    assert.deepEqual(await readFile(args[0]),await readFile(join(repository,'scripts/fixtures/packed-result-collection.mjs')));
    const phase = args[1]; phases.push(phase); assert.equal(args[2],join(options.cwd,'large-row-original.json'));
    const actual = {phase,pid:phase==='large-row-capture'?123:456,sourceFreeMaxWork:100000000,
      requestMemory:{retainedBytes:1073741824,executionBytes:1073741824},submits:phase==='large-row-capture'?2:0,
      firstClose:'returned',firstCloseCalls:1,aliveScopedFD:{before:0,after:0},cleanup:[],complete:true,cases,
      ...(phase==='large-row-capture'?{largeRowTerminals:[
        {id:'one-row',status:'succeeded',resultAvailable:true,physicalStop:'confirmed'},
        {id:'many-rows',status:'succeeded',resultAvailable:true,physicalStop:'confirmed'}],explicitRefusal:'ResultRowWireLimit',sameRunRecovery:true,originalProgramsRemovedAfterFirstClose:2}
        :{originalProgramsAbsent:true})};
    await writeFile(args[2],JSON.stringify({cases}));
    await writeFile(join(options.cwd,phase+'.observation.json'),JSON.stringify(actual));
    return {pid:actual.pid,code:0,signal:null,wallNs:10,stdout:JSON.stringify(actual)};
  }});
  assert.deepEqual(phases,['large-row-capture','large-row-saved']); assert(report.collection.every(row=>row.completed));
  assert.deepEqual(cleanup,[]); await assert.rejects(readlink(join(root,'collection/node_modules')),{code:'ENOENT'});
  // The existing required Node22/24 route still invokes this same collection runner.
  assert.deepEqual(job.strategy.matrix.node.map(version => Number(version.split('.')[0])),[22,24]);
  assert(job.steps.some(step=>step.run?.includes('node scripts/test-packed-readme-workflows.mjs')));
});


test('required Account and Source serialization consumers use the same artifact and must complete', async t => {
  const scenarios = ['account', 'acquiredSerialization'].flatMap(consumer =>
    ['passed', 'failed', 'unexecuted'].map(mode => ({required: consumer, mode})));
  for (const {required, mode} of scenarios) {
    const {root,consumer} = await scratch(t), output = join(root,'out'), load = await runnerFunctions();
    const before = {clean:true,revision:'a'.repeat(40)}, prepared = {consumer,manifest:{},manifestPath:'/same-normal'};
    const primary = new Error('OriginalRequiredConsumerFailure');
    const calls: unknown[] = [];
    const checkOptions = (options: RunnerSharedInput) => {
      assert.strictEqual(options.prepared, prepared);
      assert.equal(options.repository, repository);
      assert.equal(options.root, output);
      assert.equal(typeof options.command, 'function');
    };
    const run = load('runPackedReadmeWorkflows', {assert,isAbsolute:value=>value.startsWith('/'),
      process:{env:{ACTQL_PACKED_CLIENT_PACKAGES:'/same-normal'},version:'explicit-test'},
      fileURLToPath:()=>repository,URL,checkoutState:()=>before,execFileSync:()=>'b'.repeat(40),mkdir,join,writeFile,
      packedReadmeCases,packedCompositionCases,packedEffectControlCases,nodeBenchmarkFailure,
      execute:async()=>assert.fail('No product command'),prepareHealthPackages:async()=>prepared,
      runPackedDependencyBoundaries: explicitDependencySuccess,
      runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
    packedModelControlPhases, runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
      async runPackedAccountControls(options) {
        calls.push('account'); checkOptions(options); assert(Array.isArray(options.cleanup));
        if (required === 'account' && mode === 'failed') {options.report.account.status = 'failed'; throw primary;}
        if (required !== 'account' || mode === 'passed') {
          options.report.account.completed = true; options.report.account.status = 'passed';
        }
      },
      async runAcquiredSerializationConsumer(options) {
        calls.push('acquiredSerialization'); checkOptions(options);
        if (required === 'acquiredSerialization' && mode === 'failed') throw primary;
        if (required !== 'acquiredSerialization' || mode === 'passed') options.report.acquiredSerialization.complete = true;
      },
      runCollectionConsumer:async({report})=>report.collection.forEach(row=>row.completed=true),
      runProjectFileJoinConsumer:async({report})=>report.projectFiles.forEach(row=>row.completed=true),
      runReadmeCases:async({report,cases=report.cases})=>cases.forEach(row=>row.completed=true),
      runMockEffectControls:async({records})=>records.forEach(row=>row.completed=true),verifyNodeBenchmarkPackages:async()=>{}});
    if(mode==='passed') assert.equal((await run(output)).complete,true);
    else await assert.rejects(run(output),error=>mode==='failed'?error===primary:(error as FixtureError).code==='ERR_ASSERTION');
    assert.deepEqual(calls, ['account', 'acquiredSerialization']);
    const report: RunReport=JSON.parse(await readFile(join(output,'summary.json'),'utf8'));
    assert.equal(report.complete, mode === 'passed');
    assert.equal(report.account.status, required !== 'account' || mode === 'passed' ? 'passed' : mode);
    assert.equal(report.acquiredSerialization.complete, required !== 'acquiredSerialization' || mode === 'passed');
  }
});


test('required Model controls use the same artifact and every phase must complete successfully', async t => {
  for (const mode of ['passed', 'failed', 'unexecuted', 'partial', 'wrong-status']) {
    const {root, consumer} = await scratch(t), output = join(root, 'out'), load = await runnerFunctions();
    const before = {clean: true, revision: 'a'.repeat(40)}, prepared = {consumer, manifest: {}, manifestPath: '/same-normal'};
    const primary = new Error('OriginalModelControlFailure'); let calls = 0;
    const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
      process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/same-normal'}, version: 'explicit-test'},
      fileURLToPath: () => repository, URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40),
      mkdir, join, writeFile, packedReadmeCases, packedCompositionCases, packedEffectControlCases,
      packedModelControlPhases, nodeBenchmarkFailure, execute: async () => assert.fail('No product command'),
      prepareHealthPackages: async () => prepared,
      runPackedAccountControls: async ({report}) => {report.account.completed = true;},
      runPackedDependencyBoundaries: explicitDependencySuccess,
      runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
      async runPackedModelControls(options) {
        calls++; assert.strictEqual(options.prepared, prepared); assert.equal(options.repository, repository);
        assert.equal(options.root, output); assert.equal(typeof options.command, 'function');
        assert.deepEqual(options.records.map(row => row.phase), packedModelControlPhases);
        if (mode === 'failed') {options.failures.push(primary); return;}
        if (mode === 'unexecuted') return;
        options.records.forEach((row, index) => {
          row.completed = mode !== 'partial' || index !== 3;
          row.status = mode === 'wrong-status' ? 'failed' : 'passed';
        });
      },
      runCollectionConsumer: async ({report}) => report.collection.forEach(row => {row.completed = true;}),
      runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => {row.completed = true;}),
      runReadmeCases: async ({report, cases = report.cases}) => cases.forEach(row => {row.completed = true;}),
      runMockEffectControls: async ({records}) => records.forEach(row => {row.completed = true;}),
      verifyNodeBenchmarkPackages: async () => {}});
    if (mode === 'passed') assert.equal((await run(output)).complete, true);
    else await assert.rejects(run(output), error => mode === 'failed' ? error === primary : (error as FixtureError).code === 'ERR_ASSERTION');
    assert.equal(calls, 1);
    assert.equal(JSON.parse(await readFile(join(output, 'summary.json'), 'utf8')).complete, mode === 'passed');
  }
});


test('required packed File boundaries reject missing, failed or duplicate phases on the same artifact', async t => {
  for (const mode of ['passed', 'failed', 'unexecuted', 'partial', 'duplicate', 'missing-approve']) {
    const {root, consumer} = await scratch(t), output = join(root, 'out'), load = await runnerFunctions();
    const before = {clean: true, revision: 'a'.repeat(40)}, prepared = {consumer, manifest: {}, manifestPath: '/same-normal'};
    const primary = new Error('OriginalFileControlFailure'); let calls = 0;
    const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
      process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/same-normal'}, version: 'explicit-test'},
      fileURLToPath: () => repository, URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40),
      mkdir, join, writeFile, packedReadmeCases, packedCompositionCases, packedEffectControlCases,
      packedModelControlPhases, nodeBenchmarkFailure, execute: async () => assert.fail('No product command'),
      prepareHealthPackages: async () => prepared,
      runPackedAccountControls: async ({report}) => {report.account.completed = true;},
      runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
      runPackedDependencyBoundaries: explicitDependencySuccess,
      async runPackedProjectFileStoreInventory(options) {
        calls++; assert.strictEqual(options.prepared, prepared); assert.equal(options.repository, repository);
        assert.equal(options.root, join(output, 'project-store-inventory')); assert.equal(typeof options.command, 'function');
        assert(Array.isArray(options.cleanup));
        if (mode === 'failed') throw primary;
        if (mode === 'unexecuted') return;
        options.report.cases.push(...Array.from({length: mode === 'partial' ? 5 : 6}, (_, index) => ({
          case: mode === 'duplicate' || index < 3 ? 'rows101' : 'members17',
          phase: mode === 'missing-approve' && index % 3 === 1 ? 'capture' : ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));
      },
      runCollectionConsumer: async ({report}) => report.collection.forEach(row => {row.completed = true;}),
      runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => {row.completed = true;}),
      runReadmeCases: async ({report, cases = report.cases}) => cases.forEach(row => {row.completed = true;}),
      runMockEffectControls: async ({records}) => records.forEach(row => {row.completed = true;}),
      verifyNodeBenchmarkPackages: async () => {}});
    if (mode === 'passed') assert.equal((await run(output)).complete, true);
    else await assert.rejects(run(output), error => mode === 'failed' ? error === primary : (error as FixtureError).code === 'ERR_ASSERTION');
    assert.equal(calls, 1);
    assert.equal(JSON.parse(await readFile(join(output, 'summary.json'), 'utf8')).complete, mode === 'passed');
  }
});


test('required dependency restoration cannot pass an unexecuted consumer and retains its original failure', async t => {
  for (const mode of ['passed', 'failed', 'unexecuted']) {
    const {root, consumer} = await scratch(t), output = join(root, 'out'), load = await runnerFunctions();
    const before = {clean: true, revision: 'a'.repeat(40)}, prepared = {consumer, manifest: {}, manifestPath: '/same-normal'};
    const primary = new Error('OriginalDependencyFailure'); let calls = 0;
    const run = load('runPackedReadmeWorkflows', {assert, isAbsolute: value => value.startsWith('/'),
      process: {env: {ACTQL_PACKED_CLIENT_PACKAGES: '/same-normal'}, version: 'explicit-test'},
      fileURLToPath: () => repository, URL, checkoutState: () => before, execFileSync: () => 'b'.repeat(40),
      mkdir, join, writeFile, packedReadmeCases, packedCompositionCases, packedEffectControlCases,
      packedModelControlPhases, nodeBenchmarkFailure, execute: async () => assert.fail('No product command'),
      prepareHealthPackages: async () => prepared,
      runPackedAccountControls: async ({report}) => {report.account.completed = true;},
      runPackedModelControls: async ({records}) => records.forEach(row => {row.completed = true; row.status = 'passed';}),
      runPackedProjectFileStoreInventory: async ({report}) => {report.cases.push(...Array.from({length: 6}, (_, index) => ({
        case: index < 3 ? 'rows101' : 'members17', phase: ['capture', 'approve', 'saved'][index % 3], completed: true, status: 'passed'})));},
      async runPackedDependencyBoundaries(options) {
        calls++; assert.strictEqual(options.prepared, prepared); assert.equal(options.repository, repository);
        assert.equal(options.root, join(output, 'dependency-boundary')); assert.equal(typeof options.command, 'function');
        if (mode === 'failed') throw primary;
        if (mode === 'passed') await explicitDependencySuccess(options);
      },
      runCollectionConsumer: async ({report}) => report.collection.forEach(row => {row.completed = true;}),
      runProjectFileJoinConsumer: async ({report}) => report.projectFiles.forEach(row => {row.completed = true;}),
      runReadmeCases: async ({report, cases = report.cases}) => cases.forEach(row => {row.completed = true;}),
      runMockEffectControls: async ({records}) => records.forEach(row => {row.completed = true;}),
      verifyNodeBenchmarkPackages: async () => {}});
    if (mode === 'passed') assert.equal((await run(output)).complete, true);
    else await assert.rejects(run(output), error => mode === 'failed' ? error === primary : (error as FixtureError).code === 'ERR_ASSERTION');
    assert.equal(calls, 1);
    const summary: RunReport = JSON.parse(await readFile(join(output, 'summary.json'), 'utf8'));
    assert.equal(summary.complete, mode === 'passed');
    assert(summary.cases.every(row => row.completed), 'Independent README consumers still execute after this refusal');
  }
});

test('File inventory capture keeps finite functional headroom inside the original bounded child', async t => {
  const timeout = projectFileStoreInventoryAcceptance.captureTimeoutMs;
  assert(Number.isSafeInteger(timeout) && timeout > 0);
  const {root} = await scratch(t), consumer = join(root, 'consumer');
  await mkdir(join(consumer, 'node_modules'), {recursive: true});
  const primary = new Error('Explicit command-port refusal');
  const report: Parameters<typeof runPackedProjectFileStoreInventory>[0]['report'] = {cases: []}, cleanup: unknown[] = [];
  let commands = 0;
  await assert.rejects(runPackedProjectFileStoreInventory({prepared: {consumer} as Parameters<typeof runPackedProjectFileStoreInventory>[0]['prepared'],
    root: join(root, 'file-inventory'), repository, report, cleanup,
    verifyPreparedPackages: async () => {},
    command: async (_executable, args, options) => {
      commands++;
      assert.equal(args[1], 'capture');
      assert(Number.isSafeInteger(options.timeout) && options.timeout > timeout,
        'The child leaves finite time for open, original functional wait and first close');
      const copied = await import(pathToFileURL(join(options.cwd,
        'scripts/fixtures/project-file-store-inventory-cases.mjs')) as unknown as string) as typeof import('./fixtures/project-file-store-inventory-cases.mjs');
      assert.deepEqual(copied.projectFileStoreInventoryAcceptance, projectFileStoreInventoryAcceptance);
      throw primary;
    }}), error => error === primary);
  assert.equal(commands, 1);
  assert.equal(report.cases![0].completed, false);
  assert.equal(report.cases![0].status, 'failed');
  assert.deepEqual(cleanup, []);
});

test('File inventory phase oracle requires three cold processes and no completed work replay', async () => {
  const {assertPackedProjectFileStorePhase: check} = await import('./packed-project-file-store-inventory.mjs');
  const selected = {case: 'rows101', writes: 101, definitions: 1, rows: 101,
    sourceAcquisitions: 1, sourceAttempts: 101};
  const phase = 'approve', ref = {runDefinitionCid: 'same-original'};
  const sourceAcquisitionEvidence = {receipts: 1, attempts: 101,
    capturedRunCid: 'sha256:' + 'a'.repeat(64), snapshotCid: 'sha256:' + 'b'.repeat(64)};
  const before = {case: selected.case, phase: 'capture', pid: 101, ref, runId: 'run',
    checkpointId: 'checkpoint', checkpointCid: 'sealed-checkpoint', sourceAttempts: 101,
    sourceAcquisitionEvidence};
  const actual = {case: selected.case, phase, pid: 202, ref, runId: 'run',
    checkpointId: 'checkpoint', checkpointCid: 'sealed-checkpoint', complete: true,
    submits: 0, approvals: 1, successfulStores: 101, memberPreviews: 1, newEffectCommits: 101,
    modelAttempts: 0, workObservation: {complete: true, modelCallStarts: 0,
      sourceAcquisitionStarts: 0, totals: {modelCallStarts: 0, sourceAcquisitionStarts: 0}},
    sourceStarts: 0, sourceAttempts: 101, newSourceAttempts: 0, sourceAcquisitionEvidence,
    rows: Array.from({length: 101}, (_, key) => ({key})), targets: Array.from({length: 101}, (_, key) => ({key})),
    requestMemory: {retainedBytes: 536870912, executionBytes: 536870912},
    firstClose: 'returned', firstCloseCalls: 1, aliveScopedFD: {before: 0, after: 0}, cleanup: [],
    originalInputsAndProgramAbsent: true, zeroWritesBeforeApproval: true};
  const original = {captureComplete: true, approveComplete: true, capturePid: 101, approvePid: 202,
    ref, checkpointId: 'checkpoint', runId: 'run', checkpoint: {checkpointCid: 'sealed-checkpoint'},
    rows: actual.rows, targets: actual.targets, ledger: {receipts: Array(101).fill({})}};
  const run = (row = actual, prior = [before]) => check({selected, phase, actual: row,
    pid: row.pid, original, previous: prior} as unknown as Parameters<typeof check>[0]);
  run();
  const mutations: ((row: typeof actual & {ref: object}) => unknown)[] = [row => row.pid = 101, row => row.submits++, row => row.approvals = 0,
    row => row.newEffectCommits++, row => row.sourceStarts = 1,
    row => row.workObservation.sourceAcquisitionStarts = 1,
    row => row.workObservation.complete = false, row => row.workObservation.modelCallStarts++,
    row => row.workObservation.totals.sourceAcquisitionStarts++,
    row => row.modelAttempts++, row => row.newSourceAttempts++, row => row.sourceAttempts--,
    row => row.sourceAcquisitionEvidence.attempts--,
    row => row.sourceAcquisitionEvidence.snapshotCid = 'sha256:' + 'c'.repeat(64),
    row => row.firstCloseCalls++,
    row => row.firstClose = 'pending', row => row.aliveScopedFD.after++, row => (row as {ref: object}).ref = {},
    row => row.checkpointCid = 'foreign', row => row.rows.pop(), row => row.targets.pop(),
    row => row.originalInputsAndProgramAbsent = false];
  for (const mutate of mutations) {
    const row = structuredClone(actual); mutate(row); assert.throws(() => run(row));
  }
  assert.throws(() => run(actual, []), 'Missing capture cannot become successful approval');
  const saved = {...structuredClone(actual), phase: 'saved', pid: 303, approvals: 0,
    newEffectCommits: 0};
  const savedCheck = (row = saved, prior = [before, actual]) => check({selected, phase: 'saved',
    actual: row, pid: row.pid, original, previous: prior} as unknown as Parameters<typeof check>[0]);
  savedCheck();
  assert.throws(() => savedCheck({...saved, pid: 202}));
  assert.throws(() => savedCheck(saved, [before]));
  assert.throws(() => savedCheck({...saved, targets: saved.targets.toReversed()}));
});

test('File inventory uses independent per-key bytes across shuffled inputs and member definitions', async t => {
  const authored = projectFileStoreRows101() as Omit<ReturnType<typeof projectFileStoreRows101>, 'inputs' | 'expectedFiles'> & {inputs: {path: string}[]; expectedFiles: {path: string; body: string}[]};
  assert.equal(authored.inputs.length, 101);
  assert.notDeepEqual(authored.inputs.map(row => row.path), authored.expectedFiles.map(row => row.path));
  assert.equal(new Set(authored.expectedFiles.map(row => row.body)).size, 101);
  const members = projectFileStoreMembers17() as Omit<ReturnType<typeof projectFileStoreMembers17>, 'expectedFiles'> & {expectedFiles: {path: string; body: string}[]}, program = JSON.parse(members.source);
  const destinations = (Object.values(program.stages[0].effects) as {command: {input: {path: {literal: string}}}}[]).map(value => value.command.input.path.literal);
  assert.notDeepEqual(destinations, members.expectedFiles.map(row => row.path));
  assert.deepEqual(destinations.toSorted(), members.expectedFiles.map(row => row.path).toSorted());
  const load = await runnerFunctions('./fixtures/packed-project-file-store-inventory.mjs');
  const digest = (bytes: string | Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
  const checkRows = load('assertProjectFileStoreRows', {assert, Buffer, digest});
  const rows = authored.expectedFiles.toReversed().map(file => ({path: file.path,
    size_bytes: Buffer.byteLength(file.body), content: {metadata: {content_cid: digest(Buffer.from(file.body))}}}));
  checkRows(rows, authored, 'rows101');
  const swapped = structuredClone(rows); [swapped[0].content, swapped[1].content] = [swapped[1].content, swapped[0].content];
  assert.throws(() => checkRows(swapped, authored, 'rows101'));
  const duplicate = structuredClone(rows); duplicate[0] = duplicate[1];
  assert.throws(() => checkRows(duplicate, authored, 'rows101'));
  const {root} = await scratch(t), destination = join(root, 'destination'); await mkdir(destination);
  const expected = authored.expectedFiles.slice(0, 2);
  for (const file of expected) await writeFile(join(destination, file.path), file.body);
  const checkTargets = load('assertProjectFileStoreTargets', {assert, Buffer, readdir, readFile, join, digest,
    generation: async (path: string) => ({testPath: path})});
  assert.equal((await checkTargets(expected, destination)).length, 2);
  await writeFile(join(destination, expected[0].path), expected[1].body);
  await assert.rejects(checkTargets(expected, destination));
});

// Explicit command-port receipts only. These cases qualify fixture selection
// and failure retention, never a normal Host, physical write or Saved result.
test('plural Mock collector selects the existing three-phase shared-file fixture without a Model', async t => {
  const {root, consumer} = await scratch(t), phases: string[] = [];
  const metric = await mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, template: 'churn-risk-mock', variant: 'multiple-targets', onMetric() {},
    async command(executable: string, args: readonly string[], options: CommandOptions) {
      const phase = args[1];phases.push(phase);
      assert.deepEqual(args.slice(3), ['churn-risk-mock', 'multiple-targets']);
      assert.equal(options.timeout, 30_000);
      const project = options.cwd, program = join(project, 'multiple-targets.program.json');
      assert.equal(await readFile(join(project, 'mock-multiple-targets.fixture.mjs'), 'utf8'),
        await readFile(join(repository, 'adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs'), 'utf8'));
      if (phase === 'capture') {
        const input = JSON.parse(await readFile(program, 'utf8'));
        assert.equal(input.stages.length, 1);assert.equal(Object.keys(input.stages[0].effects).length, 2);
        assert.deepEqual(JSON.parse(await readFile(join(project, 'model-tasks.json'), 'utf8')).tasks, {});
        assert.equal(JSON.parse(await readFile(join(project, 'actql.config.json'), 'utf8')).mock.data, './mock/data.json');
      } else await assert.rejects(readFile(program), {code: 'ENOENT'});
      const count = {capture: 10, approve: 11, recover: 7}[phase as 'capture' | 'approve' | 'recover'];
      return {pid: 31000 + phases.length, code: 0, signal: null, wallNs: 100,
        stdout: [...Array.from({length: count}, (_, index) => explicitStep(phase, `explicit-plural-${index}`)),
          {phase, status: 'passed', firstFailedStep: null, firstClose: {attempted: true, returned: true},
            workObservation: {complete: true, sourceAcquisitionStarts: phase === 'capture' ? 2 : 0,
              modelCallStarts: 0, effectReplacementReturns: phase === 'approve' ? 2 : 0}}]
          .map(value => JSON.stringify(value)).join('\n')};
    }});
  assert.deepEqual(phases, ['capture', 'approve', 'recover']);
  assert.equal(metric.variant, 'multiple-targets');assert.equal(metric.samples.length, 1);
  assert.equal(metric.samples[0].verified, true);
  await assert.rejects(lstat(join((metric.samples[0] as unknown as ReadmeMetricSample).stateId, 'node_modules')), {code: 'ENOENT'});
});

test('plural Mock collector keeps the first original failed child and never starts approval or recovery', async t => {
  const {root, consumer} = await scratch(t), calls: unknown[] = [], observations: ObservationFile[] = [];
  const original = Object.assign(new Error('original plural child timeout'), {code: 'ETIMEDOUT'});
  await assert.rejects(mockWorkflowMetrics({prepared: {consumer}, root, repository,
    counts: {coldSamples: 1}, template: 'churn-risk-mock', variant: 'multiple-targets',
    onMetric(metric) {observations.push(metric);}, async command(executable: string, args: readonly string[], options: CommandOptions) {
      calls.push(args[1]);assert.equal(options.timeout, 30_000);
      assert.deepEqual(args.slice(3), ['churn-risk-mock', 'multiple-targets']);
      throw original;
    }}), cause => cause === original);
  assert.deepEqual(calls, ['capture']);assert.equal(observations.length, 1);
  const sample = (observations[0] as ReportMetric).samples![0] as unknown as ReadmeMetricSample;
  assert.equal(sample.completed, false);assert.equal(sample.verified, false);
  assert.equal(sample.phases.length, 1);assert.equal(sample.phases[0].phase, 'capture');
  assert.equal(sample.phases[0].error.code, 'ETIMEDOUT');
  await assert.rejects(lstat(join(sample.stateId, 'node_modules')), {code: 'ENOENT'});
});
