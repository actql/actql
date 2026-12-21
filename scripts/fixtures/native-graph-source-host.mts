// The configuration used by the packed Native Graph acceptance Host.
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import type {InstalledRemoteHostOptions, HostCapacityPolicy} from '@actql/local-node/http-host';
import {hostResultStorePolicy} from '../../adapters/host-node/host-result-service-recipe.cjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {nativeFixtureContractCid} from './native-finite-run-policy.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';
import {calendarSourceArtifact, calendarSourceArtifactLimits, calendarSourceSelection} from './calendar-source-input.mjs';
import {graphCombinedCancellationStateName, graphCombinedSnapshotStateName, graphKeyedStateName, graphPresenceAggregationProfiles, graphPresenceStateName, graphProjectionStateName,
  graphRelationSubgraphCases, graphRelationSubgraphStateName, graphRowSelectionProfiles,
  graphPublicHostCases, graphRemainingProfiles, graphRemainingStateName, graphRowSelectionStateName,
  graphSelectorDeriveStateName, graphTraversalStateName, isGraphRemainingProfile,
  type GraphRemainingProfile} from './graph-host-cases.mjs';

import {graphReachSourceSuccesses} from './graph-reach-source-input.mjs';
import {graphShortestSourceSuccesses} from './graph-shortest-source-input.mjs';
import {graphMeanSourceOracles, graphMeanSourcePartition} from './graph-mean-source-input.mjs';
import {graphGraftSourceSuccesses} from './graph-graft-source-input.mjs';

export type NativeGraphHostOptions = InstalledRemoteHostOptions;
export async function adoptNativeGraphResultFixture(
  installation: string, stateDirectory: string, resultName: string,
) {
  await openNativeGraphSourceHost({sourceOnly: true, installation, stateDirectory,
    cases: [{results: {[resultName]: {}}}], observeDispatch() {}}, async () => {});
}

export async function adoptNativeGraphCancellationFixture(installation: string, stateDirectory: string) {
  await openNativeGraphSourceHost({sourceOnly: true, cancelRun: true, installation, stateDirectory,
    cases: [{results: {answer: {}, nodes: {}, edges: {}}}], observeDispatch() {}}, async () => {});
}

export async function adoptNativeRemainingGraphFixture(installation: string, stateDirectory: string,
  profile: GraphRemainingProfile, partition?: string) {
  const answer = {results: {answer: {}}};
  const cases = profile === 'graph-reach' ? graphReachSourceSuccesses
    : profile === 'graph-shortest' ? graphShortestSourceSuccesses
    : profile === 'graph-mean' ? [...graphMeanSourcePartition(partition), graphMeanSourceOracles[0]]
    : profile === 'graph-graft' ? [answer, graphGraftSourceSuccesses[0]] : [answer];
  await openNativeGraphSourceHost({sourceOnly: true, standardResultStore: true,
    cancelRun: profile === 'graph-graft' || profile === 'graph-reach' ||
      profile === 'graph-shortest' || (profile === 'graph-mean' && partition === 'asymmetric'),
    installation, stateDirectory, cases, observeDispatch() {}}, async () => {});
}

export async function adoptNativePackedRemainingGraphFixtures(installation: string,
  selected: readonly GraphRemainingProfile[] = graphRemainingProfiles) {
  for (const testCase of graphPublicHostCases) {
    const {mode, profile} = testCase;
    if (!isGraphRemainingProfile(profile) || !selected.includes(profile)) continue;
    const partition = 'partition' in testCase && typeof testCase.partition === 'string' ? testCase.partition : undefined;
    await adoptNativeRemainingGraphFixture(installation,
      join(installation, graphRemainingStateName(profile, mode, partition)), profile, partition);
  }
}

export async function adoptNativePackedGraphFixtures(installation: string) {
  for (const mode of ['local', 'remote']) {
    await adoptNativeGraphResultFixture(installation, join(installation, graphKeyedStateName(mode)), 'answer');
    await adoptNativeGraphResultFixture(installation, join(installation, graphCombinedSnapshotStateName(mode)), 'answer');
    await adoptNativeGraphCancellationFixture(installation, join(installation, graphCombinedCancellationStateName(mode)));
    await adoptNativeGraphResultFixture(installation, join(installation, graphProjectionStateName(mode)), 'answer');
    await adoptNativeGraphResultFixture(installation, join(installation, graphSelectorDeriveStateName(mode)), 'answer');
    for (const profile of graphRowSelectionProfiles) {
      await adoptNativeGraphResultFixture(installation, join(installation, graphRowSelectionStateName(profile, mode)), 'answer');
    }
    for (const index of graphRelationSubgraphCases.keys()) {
      await adoptNativeGraphResultFixture(installation,
        join(installation, graphRelationSubgraphStateName(mode, index)), 'answer');
    }
    for (const profile of ['presence-filter', 'presence-selection', ...graphPresenceAggregationProfiles]) {
      for (const empty of [false, true]) {
        await adoptNativeGraphResultFixture(installation,
          join(installation, graphPresenceStateName(profile, mode, empty)), 'answer');
      }
    }
  }
  await adoptNativePackedRemainingGraphFixtures(installation);
  const {cases}: {cases: readonly unknown[]} =
    JSON.parse(await readFile(join(installation, 'fixtures/graph-traverse-nodes.expected.json'), 'utf8'));
  for (const index of cases.keys()) for (const mode of ['local', 'remote']) {
    await adoptNativeGraphResultFixture(installation,
      join(installation, graphTraversalStateName(mode, index)), 'answer');
  }
}

type SourceHostInput = {
  sourceOnly: boolean;
  cancelRun?: boolean;
  standardResultStore?: boolean;
  calendar?: boolean;
  installation: string;
  stateDirectory?: string;
  cases: readonly {results: object}[];
  observeDispatch: NonNullable<NativeGraphHostOptions['authorization']['observe']>;
};
type FixtureInputs = {
  readProfile?: (path: string, encoding: 'utf8') => Promise<string>;
  adopt?: typeof adoptGraphOperator;
};

async function adoptGraphOperator(installation: string, directory: string,
  capacity: HostCapacityPolicy | undefined, resultNames: readonly string[], account: Uint8Array,
  standardResultStore: boolean, calendar = false) {
  const runtime = await realpath(join(installation, 'node_modules/@actql/local-node/_build/local-runtime'));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact, directory});
  const configPath = join(source, 'config.json'), readPath = join(source, 'read-installation.json');
  if (standardResultStore) {
    // The packed Graph cohorts share a Store across Runs. Keep the original
    // Node Result service's Store capacity in the adopted fixture.
    const runPath = join(source, 'run-installation.json');
    const run = JSON.parse(await readFile(runPath, 'utf8'));
    run.native.run.store_capacity_bytes = hostResultStorePolicy.capacityBytes;
    run.native.run.store_objects = hostResultStorePolicy.maxObjects;
    await writeFile(runPath, canonicalText(run));
  }
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  const read = JSON.parse(await readFile(readPath, 'utf8'));
  config.native.local.submission_ttl_ms = 86400000;
  config.native.local.journal_record_limit = 1024;
  read.native.result_read.result_names = resultNames;
  const path = join(source, 'environment.json');
  const environment = JSON.parse(await readFile(path, 'utf8'));
  delete environment.evidence_bundle_cid;
  if (calendar) {
    const table = 'calendar-table.json';
    config.native.check_environment.calendar_table = table;
    config.native.local.installation_files.push('host.json');
    environment.host_policy_profile.calendar = calendarSourceSelection;
    await Promise.all([
      writeFile(join(source, table), calendarSourceArtifact.slice(0, -1), {flag: 'wx'}),
      writeFile(join(source, 'host.json'), canonicalText({version: 'actql-host/0.1',
        calendar: {...calendarSourceArtifactLimits, max_selection_work: 10000}}), {flag: 'wx'}),
    ]);
  }
  // Preserve the preceding SGA Host's finite Graph defaults in the adopted
  // test original. An explicit profile still owns every supplied ceiling.
  environment.host_policy_profile.capacity = {
    max_graph_construction_edges: 1000,
    max_graph_construction_input_rows: 1000,
    max_graph_construction_nodes: 1000,
    ...(capacity ?? environment.host_policy_profile.capacity),
  };
  const evidence = nativeFixtureContractCid(environment);
  await writeFile(path, canonicalText({...environment, evidence_bundle_cid: evidence}));
  config.native.check_environment.evidence_bundle_cid = evidence;
  await Promise.all([
    writeFile(configPath, canonicalText(config)),
    writeFile(readPath, canonicalText(read)),
    writeFile(join(source, 'account.json'), account),
  ]);
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source});
}

export async function openNativeGraphSourceHost<Host>({
  sourceOnly, cancelRun = false, standardResultStore = false, calendar = false, installation,
  stateDirectory = join(installation, 'sga-native-state'), cases, observeDispatch,
}: SourceHostInput, openHost: (options: NativeGraphHostOptions) => Promise<Host>, {
  readProfile = readFile, adopt = adoptGraphOperator,
}: FixtureInputs = {}) {
  let capacity: HostCapacityPolicy | undefined;
  if (!sourceOnly) {
    const profile = JSON.parse(await readProfile(join(installation, 'source-profile.json'), 'utf8'));
    capacity = JSON.parse(profile.checkEnvironmentWire).host_policy_profile.capacity;
  }
  // The JSON control and the authored Graph corpus both use Values producers.
  // The full campaign uses the standard fixture capacity.
  const principal = 'operator', connection = 'cli';
  const realization = 'source-free-values';
  const names = [...new Set(cases.flatMap(item => Object.keys(item.results)))].sort();
  const grant = (entry_id: string, resources: string[], operations: string[]) => ({entry_id,
    outcome: 'allow', principal: {any_of: [principal]}, connection: {any_of: [connection]},
    resource: {any_of: resources.sort()}, operation: {any_of: operations.sort()}, exclusions: []});
  const account = Buffer.from(canonicalText({version: 'actql-execution-account-config/0.1', account_id: 'operator',
    entries: [
      ...(cancelRun ? [grant('cancel-original', ['run'], ['cancel'])] : []),
      grant('publish', ['run'], ['publish', 'submit']),
      grant('read-original', ['run', ...names.map(name => 'result/' + name)], ['read']),
      grant('request-original', [realization], ['write'])]}));
  await adopt(installation, stateDirectory, capacity, names, account, standardResultStore, calendar);
  return openHost({directory: stateDirectory,
    authorization: {principal, connection, realization,
      currentAccount: subject => subject === principal ? account : undefined,
      observe: observeDispatch},
    authenticate: header => header === 'Bearer fixture-token' ? principal : undefined,
  });
}

// The packed fixture's adopter runs in the checkout. Its Client still loads
// the installed packages in the external consumer, using the same Journal.
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [directory, profilePath, resultNames, ...options] = process.argv.slice(2);
  const cases = [{results: Object.fromEntries((JSON.parse(resultNames) as string[]).map(name => [name, {}]))}];
  await openNativeGraphSourceHost({sourceOnly: profilePath === '--source-only', installation: process.cwd(),
    stateDirectory: directory, cases, observeDispatch() {},
    cancelRun: options.includes('--allow-run-cancellation'), standardResultStore: options.includes('--standard-result-store'),
    calendar: options.includes('--calendar')},
  async () => {}, {readProfile: () => readFile(profilePath, 'utf8')});
}
