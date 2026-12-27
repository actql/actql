import type {Execution} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, session, testInstallation} from './installed-host.fixture.mjs';
import {observedPublication} from './installed-journal-observer.fixture.mjs';

async function readNamed(run: Execution, names: readonly string[]) {
  const status = await run.status();
  const results = [];
  for (const name of names) {
    const result = run.result(name);
    const rows = await result.all();
    const description = await result.describe();
    const publication = observedPublication(run.ref, name);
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
    const plan = await client.plan(aql, {kind: 'aql'});
    const startsAfterPlan = starts.length;
    const run = await client.startSource(aql, {format: 'aql', requestId: 'named-results'});
    await run.wait({signal: AbortSignal.timeout(15000)});
    return {initial: await readNamed(run, names), startsAfterPlan, providerIo: plan.provider_io};
  });
  const cold = await session(await open(options), async client =>
    readNamed(await client.attach(initial.ref), names));
  return {initial, cold, starts, startsAfterPlan, providerIo};
}
