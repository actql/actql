import type {Execution} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
import {forgetObservedPublication, observedPublication} from './installed-journal-observer.fixture.mjs';

async function readNamed(run: Execution, names: readonly string[], requireRead = false) {
  const status = await run.status();
  const results = [];
  for (const name of names) {
    const result = run.result(name);
    const rows = await result.all();
    const description = await result.describe();
    const publication = observedPublication(run.ref, name, requireRead);
    results.push({name, rows, artifactCid: description.resultArtifactCid, publication});
  }
  return {ref: run.ref, status, results};
}

export async function reopenNamedResults({originals, aql, names}: {
  originals: WorkerdHostInstallation['originals'];
  aql: string;
  names: readonly string[];
}) {
  const starts: unknown[] = [];
  const open = installWorkersHost(testInstallation(originals, (event, details) => {
    if (event === 'physical_start_reserved') starts.push((details as {ref: Execution['ref']}).ref);
  }));
  const {initial, startsAfterPlan, providerIo} = await session(await open(options), async client => {
    const plan = (await client.explain(aql, {kind: 'aql'})).plan;
    const startsAfterPlan = starts.length;
    const run = await client.run(aql, {format: 'aql', requestId: 'named-results'});
    await run.wait({signal: AbortSignal.timeout(15000)});
    return {initial: await readNamed(run, names), startsAfterPlan, providerIo: plan.provider_io};
  });
  const discardedOriginalObservation = forgetObservedPublication(initial.ref) &&
    names.every(name => observedPublication(initial.ref, name) === undefined);
  const {cold, denied} = await session(await open(options), async client => {
    const changed = {...initial.ref, runDefinitionCid: 'sha256:' + 'c'.repeat(64)};
    const denied = await refusal(() => client.attach(changed));
    const cold = await readNamed(await client.attach(initial.ref), names, true);
    return {cold, denied};
  });
  return {initial, discardedOriginalObservation, cold, denied, starts, startsAfterPlan, providerIo};
}
