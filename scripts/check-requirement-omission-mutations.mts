// Focused faults reuse the existing strict named-assertion verifier and guard.
// Import errors, exceptions, timeouts and unselected tests are infrastructure failures.
import {spawnSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {mutationAcceptance} from './check-disclosure-mutations.mjs';

const path = 'packages/sdk/index.mjs';
const unit = 'packages/sdk/check-output-formats.test.mjs';
const target = (name: string, id: string, operator = 'strictEqual') => ({name, assertions: [{id, operator}]});
const mutations = [
  {name: 'SDK presentation hides Host omissions', path, file: unit,
    from: '...(report.omissions === undefined ? {} : {omissions: {...report.omissions}})', to: '...{}',
    targets: [target('Host Requirement omissions remain distinct from renderer omissions and verification', 'omissions-presentation', 'deepStrictEqual')]},
  {name: 'verified report admits truncated requirements', path: 'packages/client-wire/client-host.generated.js', file: unit, occurrences: 2,
    from: '"omissions"\n                                        ]', to: '"unavailable_omissions_permission"\n                                        ]',
    targets: [target('Host Requirement omissions remain distinct from renderer omissions and verification', 'omissions-no-verification')]},
];
const args = process.argv.slice(2);
if (args.length && (args.length !== 2 || args[0] !== '--match' || !args[1])) {
  throw new Error('Usage: check-requirement-omission-mutations.mjs [--match name-substring]');
}
const selected = mutations.filter(item => !args.length || item.name.includes(args[1]));
if (!selected.length) throw new Error('No Requirement omission mutations selected');
const run = (item: typeof mutations[number]) => {
  const escape = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&');
  const result = spawnSync(process.execPath,
    ['scripts/local-checks.mjs', 'test', 'node', '--timeout-seconds', '120', '--',
      '--test-name-pattern', `^(?:${item.targets.map(value => escape(value.name)).join('|')})$`, item.file],
    {encoding: 'utf8', timeout: 130000, maxBuffer: 16 * 1024 * 1024});
  return mutationAcceptance(result, item.targets, item.file);
};
const results = [];
for (const item of selected) {
  const original = readFileSync(item.path, 'utf8');
  if (original.split(item.from).length !== (item.occurrences ?? 1) + 1) throw new Error(`Mutation anchor not unique: ${item.name}`);
  if (!run(item)) throw new Error(`Baseline failed: ${item.name}`);
  let rejected;
  try {
    writeFileSync(item.path, original.replaceAll(item.from, item.to));
    rejected = !run(item);
  } finally {
    writeFileSync(item.path, original);
  }
  const restoredAccepted = run(item);
  results.push({name: item.name, rejected, restoredAccepted, targets: item.targets});
  if (!rejected || !restoredAccepted) throw new Error(`Undetected or unrestored mutation: ${item.name}`);
}
console.log(JSON.stringify({mutations: results}, null, 2));
