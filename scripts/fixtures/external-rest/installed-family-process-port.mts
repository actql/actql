import assert from 'node:assert/strict';

type ProcessInput = {script: string; args: string[]; cwd: string; env: NodeJS.ProcessEnv; output: string};
type ProcessReport = {pid: number; processClosed: true};

// The conformance inventory binds the retained shared fixture to its original bytes.
const recorded: {runInstalledFamilyProcess?: unknown} = await import(
  new URL('./fixture-source/adapters/host-node/fixtures/installed-family-process.fixture.mjs', import.meta.url).href);
assert(typeof recorded.runInstalledFamilyProcess === 'function');
export const runInstalledFamilyProcess = recorded.runInstalledFamilyProcess as (input: ProcessInput) => Promise<ProcessReport>;
