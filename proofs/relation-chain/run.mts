import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import {spawnProofCommand} from '../bounded-session/native-command.mjs';
import { performance } from 'node:perf_hooks';
import { modelExecution, modelObservationUnits, retirementModelExecution, retirementBindings, retirementFixture, executedRetirementCoverage, artifacts, bindings, stopBindings, pauseBindings, pauseFixture, executedPauseCoverage, stopFixture, checkBindings, executedCoverage, executedStopCoverage, graph, snapshot, targets, validate } from './evidence.mjs';

type Execution = Parameters<typeof validate>[1]['runs'][string] & {milliseconds: number};

const root = fileURLToPath(new URL('../../', import.meta.url));
const selected = process.argv[2] ?? 'all';
if (selected !== 'all' && !targets.includes(selected)) throw new Error('Use all, js, wasm or native');
const pin = JSON.parse(readFileSync(join(root, 'toolchain.json'), 'utf8'));
const home = process.env.MOON_HOME ?? join(root, '.toolchains', `moonbit-${pin.version}`);
const moon = join(home, 'bin/moon');
const env = { ...process.env, MOON_HOME: home, PATH: `${home}/bin:${process.env.PATH}` };
const requested = [...bindings(), ...stopBindings(), ...pauseBindings(), ...retirementBindings()];
checkBindings(root, requested);
const source = snapshot(root);
const directory = join(root, '.artifacts/relation-chain');
mkdirSync(directory, { recursive: true });
const revision = spawnSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).stdout.trim();
const worktreeDirty = spawnSync('git', ['status', '--porcelain'], { cwd: root, encoding: 'utf8' }).stdout.trim().length > 0;
const compiler = spawnSync(join(home, 'bin/moonc'), ['-v'], { env, encoding: 'utf8' });
if (compiler.status !== 0 || compiler.stdout.trim() !== pin.moonc) throw new Error('Wrong MoonBit toolchain');

function run(id: string, command: string, args: readonly string[], target = 'model',
  packagePath: string | null = null, expectedModel = modelExecution): Execution {
  const start = performance.now();
  const result = spawnProofCommand(command, args, target, { cwd: root, env, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
  const milliseconds = Math.round(performance.now() - start);
  const output = `${result.stdout ?? ''}${result.stderr ?? ''}`;
  writeFileSync(join(directory, `${id}.log`), output);
  const count = packagePath ? Number(output.match(/Total tests: (\d+), passed: (\d+), failed: 0/)?.[2] ?? 0) : modelObservationUnits(output, result.status, expectedModel);
  if (result.error || result.status !== 0 || (packagePath && count === 0)) {
    process.stderr.write(output);
    throw result.error ?? new Error(`${id} failed or executed no tests`);
  }
  console.log(`${id}: passed${count ? ` ${count} tests` : ''} (${milliseconds} ms)`);
  return {
    command: [command === moon ? 'moon' : command, ...args], target, exit: result.status,
    passed: true, count, milliseconds, sourceDigest: source.digest,
    artifacts: packagePath ? artifacts(root, target, packagePath) : {},
  };
}

const lean = run('lean', modelExecution.command[0], modelExecution.command.slice(1), modelExecution.target);
const retirementLean = run('retirement-lean', retirementModelExecution.command[0], retirementModelExecution.command.slice(1), retirementModelExecution.target, null, retirementModelExecution);
for (const target of selected === 'all' ? targets : [selected]) {
  const runs: Record<string, Execution> = { lean, 'retirement-lean': retirementLean };
  runs[`session-${target}`] = run(`session-${target}`, moon,
    ['test', 'src/bounded_execution', '--target', target, '--deny-warn'], target, 'bounded_execution');
  runs[`connection-${target}`] = run(`connection-${target}`, moon,
    ['test', 'src/query_integration/relation_chain_evidence_wbtest.mbt', '--target', target, '--deny-warn'], target, 'query_integration');
  // Record the fixture's reviewed scope after executing it. Never derive this
  // witness from the caller's requested binding or the resulting claim graph.
  runs[`connection-${target}`].coverage = executedCoverage();
  runs[`stop-connection-${target}`] = run(`stop-connection-${target}`, moon,
    ['test', stopFixture, '--target', target, '--deny-warn'], target, 'query_integration');
  runs[`stop-connection-${target}`].coverage = executedStopCoverage();
  runs[`pause-connection-${target}`] = run(`pause-connection-${target}`, moon,
    ['test', pauseFixture, '--target', target, '--deny-warn'], target, 'query_integration');
  runs[`pause-connection-${target}`].coverage = executedPauseCoverage();
  runs[`retirement-connection-${target}`] = run(`retirement-connection-${target}`, moon,
    ['test', retirementFixture, '--target', target, '--deny-warn'], target, 'connectors/local');
  runs[`retirement-connection-${target}`].coverage = executedRetirementCoverage();
  const report = {
    version: 'actql-relation-chain-evidence/0.1', mode: 'report-only', revision, worktreeDirty,
    source, toolchain: pin, target, runs, claims: graph(requested, target),
    trust: ['Lean kernel and permitted foundational axioms', 'MoonBit compiler/runtime',
      'reviewed source connection plus executed integration fixture',
      'finite correspondence domains; operation/kernel premises remain obligations'],
  };
  const current = snapshot(root);
  current.builtArtifacts = Object.assign({},
    artifacts(root, target, 'bounded_execution'),
    artifacts(root, target, 'query_integration'),
    artifacts(root, target, 'connectors/local'));
  const derived = validate(report.claims, report, current, target);
  writeFileSync(join(directory, `${target}.json`), `${JSON.stringify(report, null, 2)}\n`);
  console.log(`${target}: ${derived.length} conditional derived claim(s); existing resource gates remain authoritative`);
}
