// Independent public acceptance for one bounded acquisition choice. Source and
// packed tests use this helper unchanged; no planner or execution replacement
// is injected. Estimates belong to the installed Host profile, not the Program.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, realpath} from 'node:fs/promises';
import {basename, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {canonical, observeTwoSourceProvider,
  readCommittedRunSourceEvidence, readTwoSourceJournal} from './two-source-public-query.mjs';
import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';

import type {ServerOptions} from 'node:https';
import type {ClientError, DynamicRow, Execution, HostCapacityPolicy, RunReference} from '@actql/node';
import type {connect as connectClient} from '@actql/node';
import type {AdoptedDuckDbSources} from './native-duckdb-query-adoption.mjs';

type Mode = 'local' | 'https';
type CandidateName = 'nativeQuery' | 'broadQuery';
type EstimateQuantities = {transferBytes: number; retainedBytes: number; moneyUnits: null};
type Source = {database: string; schema: string; table: string; sourceRef: string};
type PlannerCase = {
  name: string; nativeMilliseconds?: number | null; broadMilliseconds?: number | null;
  expectedCandidate?: CandidateName;
  deferred?: boolean; filter?: string; priority?: boolean;
  noEstimates?: boolean; foreignNativeEstimate?: boolean; denyRead?: boolean;
};
type PlanningInput = {source: Source; requirementCid: string};
type Estimate = {
  inputConditions: PlanningInput; unit: 'milliseconds'; basis: string;
  estimates: {workSlots: number[]; milliseconds: number | null | undefined}[];
  quantities: EstimateQuantities;
};
type LatencyEstimates = Partial<Record<CandidateName, Estimate>>;
type Planning =
  | {policy: 'estimatedLatency'; candidates: LatencyEstimates}
  | {policy: 'priority'; priority: CandidateName[]};
type SourceEnvironment = NonNullable<AdoptedDuckDbSources['checkedEnvironment']> & {
  host_policy_profile: {capacity: HostCapacityPolicy};
};
type DuckDB = Parameters<typeof observeTwoSourceProvider>[0];
type ProviderSnapshot = ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>;
type PlanningFactory = (item: PlannerCase, input: PlanningInput) => Planning;
type Installation = Awaited<ReturnType<typeof installPlannerSelectionFixture>>;
type PreparationRefusal = {kind: 'preparation_failed'; submissionRef: unknown; problem: {code: string}};
type ResultColumns = Awaited<ReturnType<ReturnType<Execution['result']>['describe']>>['columns'];
type PlannerObservation = {mode: Mode; name: string} & (
  | {refusalCode: string | undefined; provider: {sourceIo: number; sourceReads: number; sourceProviderOpens: string[]}}
  | {ref: RunReference; sourceEvidence: ReturnType<typeof readCommittedRunSourceEvidence>;
    sourceReadCommands: ProviderSnapshot['sourceReadCommands']; rows: DynamicRow[]; columns: ResultColumns}
);

const broadEvidence = 'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3';
const cidPattern = /^sha256:[0-9a-f]{64}$/u;

// Authored independently of the source provider, selected owner and Result.
export const plannerSelectionRows = [
  {id: 3, amount: 30}, {id: 1, amount: null},
  {id: 2, amount: 20}, {id: 3, amount: 30},
];
const expectedRows = [{id: 2}, {id: 3}, {id: 3}];
const expectedColumns = [{name: 'id', contract: {type: 'number', nullable: false}}];
// Independently reconstructed from the complete authored identity preimages,
// then checked against the pure owner; never derived from an executed Result.
export const plannerSelectionRequirementCids = Object.freeze({
  normal: 'sha256:70d3bd7f810ae290979aefc7bd7e44e4e9648827ff343a3899ef63d87b3f9145',
  unsupportedPredicate: 'sha256:f506ab502cd42305c8c3c856f2dea2f6cd21c4f5351df0829ad05c57e28d4c04',
});
const requirementCidFor = (item: PlannerCase) => item.filter === undefined
  ? plannerSelectionRequirementCids.normal : plannerSelectionRequirementCids.unsupportedPredicate;
const quantitiesFor = (name: CandidateName): EstimateQuantities => name === 'nativeQuery'
  ? {transferBytes: 137, retainedBytes: 103, moneyUnits: null}
  : {transferBytes: 421, retainedBytes: 303, moneyUnits: null};
const workSlotsFor = (name: CandidateName) => Array.from({length: name === 'nativeQuery' ? 7 : 8}, (_, index) => index);
const durationFor = (item: PlannerCase, name: CandidateName) => name === 'nativeQuery' ? item.nativeMilliseconds : item.broadMilliseconds;
const basisFor = (name: CandidateName) => `Independent finite ${name} fixture estimate, not a measurement`;


export function plannerSelectionProgram(filter = 'amount >= 20') {
  return canonical({version: 'actql/0.1', id: 'fixture.planner-selection', stages: [
    {id: 'acquire', inputs: {remote: {connector: 'crm/main', resource: 'r'}},
      steps: [{filter, as: 'filtered'}, {select: ['id'], as: 'captured'}],
      results: {rows: {from: 'captured', fields: ['id']}}},
    {id: 'ordered_result', inputs: {rows: {result: {stage: 'acquire', result: 'rows'}}},
      steps: [{sort: [{id: 'asc'}], as: 'ordered'}],
      results: {rows: {from: 'ordered', fields: ['id']}}},
  ], results: {selected: {from: {stage: 'ordered_result', result: 'rows'}}}});
}

export const plannerSelectionCases: PlannerCase[] = [
  {name: 'native-cheaper', nativeMilliseconds: 10, broadMilliseconds: 20,
    expectedCandidate: 'nativeQuery'},
  {name: 'broad-cheaper', nativeMilliseconds: 30, broadMilliseconds: 20,
    expectedCandidate: 'broadQuery'},
  {name: 'equal-cost', nativeMilliseconds: 20, broadMilliseconds: 20,
    expectedCandidate: 'nativeQuery'},
  {name: 'unknown-native', nativeMilliseconds: null, broadMilliseconds: 20,
    deferred: true},
  {name: 'unsupported-native-predicate', nativeMilliseconds: 1, broadMilliseconds: 20,
    filter: 'id + 1 > 2', expectedCandidate: 'broadQuery'},
  {name: 'explicit-native-priority', priority: true,
    expectedCandidate: 'nativeQuery'},
  {name: 'only-eligible-no-estimates', filter: 'id + 1 > 2', noEstimates: true,
    expectedCandidate: 'broadQuery'},
  {name: 'missing-estimates', noEstimates: true, deferred: true},
  {name: 'foreign-native-estimate', nativeMilliseconds: 1, broadMilliseconds: 20,
    foreignNativeEstimate: true, deferred: true},
  {name: 'authorization-denied', nativeMilliseconds: 10, broadMilliseconds: 20,
    denyRead: true},
];

// Only explicit, independently authored fixture evidence enters these profiles.
// This factory asserts no production default or measured latency claim.
export function plannerSelectionPlanningFor(item: PlannerCase, {source, requirementCid}: PlanningInput): Planning {
  assert.equal(requirementCid, requirementCidFor(item));
  if (item.priority) return {policy: 'priority', priority: ['nativeQuery', 'broadQuery']};
  if (item.noEstimates) return {policy: 'estimatedLatency', candidates: {}};
  const candidates: LatencyEstimates = {};
  for (const name of ['nativeQuery', 'broadQuery'] as const) {
    candidates[name] = {
      inputConditions: {requirementCid, source: {...source}},
      unit: 'milliseconds', basis: basisFor(name),
      estimates: [{workSlots: workSlotsFor(name), milliseconds: durationFor(item, name)}],
      quantities: quantitiesFor(name),
    };
  }
  if (item.foreignNativeEstimate) {
    candidates.nativeQuery!.inputConditions.requirementCid = plannerSelectionRequirementCids.unsupportedPredicate;
    candidates.nativeQuery!.inputConditions.source.database = source.database + '.unrelated';
  }
  return {policy: 'estimatedLatency', candidates};
}

export async function installPlannerSelectionFixture({root, duckdb, environment,
  acquisitionPlanningFor}: {root: string; duckdb: DuckDB; environment: SourceEnvironment;
    acquisitionPlanningFor: PlanningFactory}) {
  assert.equal(typeof acquisitionPlanningFor, 'function');
  await mkdir(root, {recursive: true});
  const database = resolve(root, 'records.duckdb');
  const instance = await duckdb.DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    for (const {id, amount} of plannerSelectionRows) {
      await connection.run('INSERT INTO records VALUES (?, ?)', [id, amount]);
    }
  } finally {connection.closeSync(); instance.closeSync();}
  assert.ok(environment.connector_capabilities[0].capability_contract_cids.includes(broadEvidence));
  const source = {database, schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v'};
  const planning = Object.fromEntries(plannerSelectionCases.map(item => [item.name,
    acquisitionPlanningFor(item, {source, requirementCid: requirementCidFor(item)})]));
  const nativeCheaper = structuredClone(planning['native-cheaper']) as Extract<Planning, {policy: 'estimatedLatency'}>;
  nativeCheaper.candidates.nativeQuery!.estimates[0].milliseconds = 30;
  assert.deepEqual(nativeCheaper, planning['broad-cheaper'],
    'changing only one Native estimate is sufficient to reverse the choice');
  return {source, environment, acquisitionPlanningFor};
}

async function adoptPlannerCase(directory: string, mode: Mode, item: PlannerCase, installation: Installation) {
  const {source, environment, acquisitionPlanningFor} = installation;
  const database = resolve(directory, basename(source.database));
  const selected = {...source, database};
  const acquisitionPlanning = acquisitionPlanningFor(item, {source: selected, requirementCid: requirementCidFor(item)});
  const request: AdoptedDuckDbSources = {directory, sources: [{...source, acquisitionPlanning}],
    capacity: environment.host_policy_profile.capacity, checkedEnvironment: environment,
    resultNames: ['selected'], configuredHttps: mode === 'https',
    sourceRead: item.denyRead ? 'deny' : 'allow'};
  const adopter = process.env.ACTQL_TEST_QUERY_DUCKDB_ADOPTER ??
    fileURLToPath(new URL('./native-duckdb-query-adoption.mjs', import.meta.url));
  execFileSync(process.execPath, [adopter, JSON.stringify(request)], {timeout: 30_000});
  return realpath(database);
}

function assertSourceCommands(before: ProviderSnapshot, after: ProviderSnapshot, database: string, item: PlannerCase) {
  const commands = after.sourceReadCommands.slice(before.sourceReadCommands.length);
  assert.equal(after.sourceReadSessions - before.sourceReadSessions, 1);
  const native = item.expectedCandidate === 'nativeQuery';
  assert.equal(commands.length, 1, 'each selected path reads source rows once');
  assert.ok(commands.every(command => command.database === database));
  if (native) {
    assert.equal(commands[0].sql,
      'SELECT "id" AS "id" FROM "main"."records" WHERE CAST("amount" AS DOUBLE) >= ?');
    assert.doesNotMatch(commands[0].sql!, /ORDER\s+BY/iu, 'ordering is the downstream Local task');
  } else {
    assert.match(commands[0].sql!, /^SELECT\s+"amount",\s*"id"\s+FROM\s+"main"\."records"\s*$/iu);
  }
  const opens = after.sourceProviderOpens.slice(before.sourceProviderOpens.length);
  assert.ok(opens.length > 0);
  assert.ok(opens.every(path => path === database));
  return commands;
}

export async function exercisePlannerSelectionPublicQuery({connect, root,
  installation, duckdb, tls, acceptedRuns = directory => readTwoSourceJournal(directory).length
}: {connect: typeof connectClient; root: string; installation: Installation; duckdb: DuckDB;
  tls: ServerOptions; acceptedRuns?: (directory: string) => number}): Promise<PlannerObservation[]> {
  const observations: PlannerObservation[] = [];
  const program = plannerSelectionProgram();
  for (const mode of ['local', 'https'] as const) for (const item of plannerSelectionCases) {
    const directory = resolve(root, `${mode}-${item.name}-state`);
    const database = await adoptPlannerCase(directory, mode, item, installation);
    const provider = observeTwoSourceProvider(duckdb, {source: database});
    const transport = mode === 'local' ? {mode} as const : {mode: 'remote', tls} as const;
    let starts = 0;
    try {
      await withPackedAdoptedHost({...transport, directory, realization: 'duckdb-acquired',
        observe: name => {if (name === 'physical_start_reserved') starts++;}}, async options => {
        const client = await connect(options);
        const before = provider.snapshot();
        const text = item.filter === undefined ? program : plannerSelectionProgram(item.filter);
        try {
          const submissionRef = client.newSubmission({nonce: `planner-${mode}-${item.name}`});
          if (item.denyRead || item.deferred) {
            let refusalOutcome: PreparationRefusal | undefined;
            await assert.rejects(client.startSource(text, {format: 'json', submissionRef}), error => {
              assert.equal((error as ClientError).code, 'SubmissionPreparationFailed');
              refusalOutcome = (error as {outcome: PreparationRefusal}).outcome;
              assert.equal(refusalOutcome.kind, 'preparation_failed');
              assert.deepEqual(refusalOutcome.submissionRef, submissionRef);
              assert.equal(refusalOutcome.problem.code, item.denyRead ? 'ACTQL_E_ACCOUNT_DENIED' : 'ClientProgramRejected');
              return true;
            });
            assert.ok(refusalOutcome);
            assert.deepEqual(provider.snapshot(), before, 'refusal performs zero provider opens and zero SQL');
            assert.deepEqual(await client.lookupSubmission(submissionRef), refusalOutcome,
              'the same original submission retains its preparation refusal');
            assert.equal(acceptedRuns(directory), 0);
            assert.equal(starts, 0);
            observations.push({mode, name: item.name, refusalCode: refusalOutcome.problem.code,
              provider: {sourceIo: 0, sourceReads: 0, sourceProviderOpens: []}});
            return;
          }
          const execution = await client.startSource(text, {format: 'json', submissionRef});
          const state = await execution.wait({signal: AbortSignal.timeout(30_000)});
          assert.equal(state.status, 'succeeded', JSON.stringify({mode, name: item.name, state}));
          const result = execution.result('selected');
          const rows = await result.all();
          const columns = (await result.describe()).columns;
          assert.deepEqual(rows, expectedRows, 'exact order and duplicate multiplicity');
          assert.deepEqual(columns, expectedColumns, 'exact retained column order and contracts');
          const reader = result.rows();
          assert.deepEqual(await Array.fromAsync(reader), expectedRows);
          assert.equal(reader.state(), 'complete');
          const sourceEvidence = readCommittedRunSourceEvidence(directory, execution.ref.runDefinitionCid, [database]);
          assert.deepEqual(sourceEvidence.map(evidence => evidence.source_ref), [installation.source.sourceRef]);
          for (const evidence of sourceEvidence) {
            assert.match(evidence.source_contract_cid, cidPattern);
            assert.match(evidence.snapshot_ref, cidPattern);
            assert.match(evidence.input_logical_cid, cidPattern);
            assert.match(evidence.schema_evidence_cid, cidPattern);
            assert.equal(evidence.completeness, 'complete');
          }
          const after = provider.snapshot();
          const commands = assertSourceCommands(before, after, database, item);
          const attached = await client.attach(execution.ref);
          assert.deepEqual(await attached.result('selected').all(), expectedRows);
          const resent = await client.startSource(text, {format: 'json', submissionRef});
          assert.deepEqual(resent.ref, execution.ref);
          const lookup = await client.lookupSubmission(submissionRef);
          assert.equal(lookup.kind, 'ready');
          assert.deepEqual(lookup.submissionRef, submissionRef);
          assert.deepEqual(lookup.admission.ref, execution.ref);
          assert.deepEqual(provider.snapshot(), after, 'retained reads and duplicate submission do not reacquire');
          assert.equal(acceptedRuns(directory), 1);
          assert.equal(starts, 1);
          observations.push({mode, name: item.name, ref: execution.ref,
            sourceEvidence, sourceReadCommands: commands, rows, columns});
          console.log(`Public planner selection passed: ${mode}/${item.name}`);
        } finally {await client.close();}
      });
    } finally {provider.restore();}
  }
  for (const mode of ['local', 'https'] as const) {
    const comparison = observations.flatMap(item => item.mode === mode && 'sourceEvidence' in item &&
      ['native-cheaper', 'broad-cheaper', 'equal-cost'].includes(item.name) ? item.sourceEvidence : []);
    assert.equal(comparison.length, 3);
    assert.equal(new Set(comparison.map(item => item.source_contract_cid)).size, 1);
    assert.equal(new Set(comparison.map(item => item.input_logical_cid)).size, 1,
      'native and broad acquisition retain the same logical input');
    assert.equal(new Set(comparison.map(item => item.schema_evidence_cid)).size, 1);
  }
  assert.equal(observations.length, plannerSelectionCases.length * 2);
  return observations;
}
