// Differential run: execute the fixed registered corpus through the real
// MoonBit harness on each selected target and compare every observation with
// the independent TypeScript oracle.
import { fixedCorpus, coverage } from './corpus.mjs';
import { registrations } from './obligations.mjs';
import { writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { oracle } from './engine.mjs';
import { baseRegistry, registry } from './registry.mjs';
import { execute, executions, root, toolchain } from './execute.mjs';
import { hash } from './inventory.mjs';
import { validate, compareSemantics } from './evidence.mjs';
import type { ExecutionTarget } from './fixture.mjs';

const target = process.argv[2] ?? 'all';
const selected = process.argv[3] === 'base' ? baseRegistry : registry;
if (!['js', 'wasm', 'native', 'all'].includes(target)) throw new Error('Use js, wasm, native or all');
const directory = join(root, '.artifacts/relation-pipeline');
mkdirSync(directory, { recursive: true });
const cases = fixedCorpus(selected, registrations);
const obligations = coverage(cases, selected, registrations);
for (const backend of target === 'all' ? ['js', 'wasm', 'native'] as const : [target as ExecutionTarget]) {
  const start = executions.length;
  const started = performance.now();
  const results = execute(cases, selected, backend, true, process.argv[3] === 'base' ? 'base' : 'normal');
  results.forEach((result, i) => compareSemantics(cases[i], result, selected));
  const actual = executions.slice(start);
  const report = { target: backend, registry: selected.map(d => d.name), toolchain,
    caseCount: cases.length, obligations, durationMs: performance.now() - started, executions: actual };
  // Also checks the completion fields that generic execution records may omit.
  validate(report as unknown as Parameters<typeof validate>[0], selected);
  writeFileSync(join(directory, `${process.argv[3] === 'base' ? 'base-' : ''}${backend}.json`), JSON.stringify(report, null, 2) + '\n');
  const pairs = cases.filter(c => c.id.startsWith('pair:')).map(c => c.steps.map(s => s.op).join('/'));
  console.log(`${backend}: ${cases.length} checked, registered and completed cases; ${pairs.length} adjacent obligations; ${selected.length} descriptors`);
  console.log(`semantic corpus digest ${hash(JSON.stringify(cases))}; empty output ${cases.filter(c => !oracle(c, selected).rows.length).length}`);
}
