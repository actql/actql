// Controlled edits to the actual Git tree test source invalidation, without
// qualifying a runtime, main origin or physical execution.
import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {parse} from 'acorn';
import {readCatalog} from './actions.mjs';
import {gitTree, actionInputs, compareInputs, pipelineInventoryBoundary, hash, type SourceTree} from './inputs.mjs';
import {runtimeEmit} from '../relation-pipeline/inventory.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const revision = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: root, encoding: 'utf8'}).trim();
const original = gitTree(root, revision), catalog = readCatalog();
const runtime = {profile: 'controlled-source-observation', unresolved: ['no physical runtime qualification in this fixture']};
const changedTree = (path: string): SourceTree => {
  assert(original.entries.has(path), 'Expected actual tracked input');
  return {entries: original.entries,
    read: input => input === path ? Buffer.concat([original.read(input), Buffer.from('\n// independently changed input\n')]) : original.read(input)};
};
const inputs = (action: Parameters<typeof actionInputs>[0]['action'], tree: SourceTree = original) => actionInputs({tree, revision, action, runtime});

test('the real 30-action source catalog preserves every key for an unrelated Node Host edit', () => {
  assert.equal(catalog.actions.length, 30);
  const candidate = changedTree('adapters/host-node/client-http.mts');
  for (const action of catalog.actions) {
    const before = inputs(action), after = inputs(action, candidate);
    assert.equal(after.key, before.key, action.id);
    assert.equal(compareInputs(before, after).equal, true, action.id);
    assert.equal(compareInputs(before, after).eligible, false, 'Equal sources do not qualify an unverified runtime');
  }
});

test('the actual Session catalog does not observe separate pipeline oracle edits', () => {
  const candidate = changedTree('proofs/relation-pipeline/execution-original.mts');
  for (const action of catalog.actions) {
    const before = inputs(action), after = inputs(action, candidate);
    assert.equal(after.key, before.key, action.id);
    assert.equal(compareInputs(before, after).equal, true, action.id);
    assert.equal(compareInputs(before, after).eligible, false, 'Input equality cannot erase the unqualified runtime');
  }
});

test('a real Session implementation edit invalidates connected actions while model evidence stays independent', () => {
  const candidate = changedTree('src/bounded_execution/session.mbt');
  for (const id of ['model', 'events-model']) {
    const action = catalog.actions.find(value => value.id === id);
    assert.ok(action, id);
    assert.equal(inputs(action, candidate).key, inputs(action).key, id);
  }
  for (const id of ['session-js', 'session-wasm', 'session-native', 'mutations-js']) {
    const action = catalog.actions.find(value => value.id === id);
    assert.ok(action, id);
    assert.notEqual(inputs(action, candidate).key, inputs(action).key, id);
  }
});

test('a real Events theorem edit invalidates all Bridge obligations without invalidating the shared Session mechanism', () => {
  const candidate = changedTree('proofs/events-bridge/Composition.lean');
  for (const id of ['events-model', 'events-connection-js', 'events-connection-wasm', 'events-connection-native']) {
    const action = catalog.actions.find(value => value.id === id);
    assert.ok(action, id);
    assert.notEqual(inputs(action, candidate).key, inputs(action).key, id);
  }
  for (const id of ['model', 'session-js', 'mutations-js']) {
    const action = catalog.actions.find(value => value.id === id);
    assert.ok(action, id);
    assert.equal(inputs(action, candidate).key, inputs(action).key, id);
  }
});

test('reviewed current inventory and runner extension preserve eager Session isolation', () => {
  const path = pipelineInventoryBoundary.path;
  const old = execFileSync('git', ['--no-replace-objects', 'show', `38f7801241a0a5ce32a2861a8603960016a29769^:${path}`], {cwd: root}).toString();
  const {authoredPath, authoredDigest} = pipelineInventoryBoundary;
  const current = runtimeEmit(original, authoredPath, path).bytes.toString();
  const introduced = execFileSync('git', ['--no-replace-objects', 'show',
    `6e1955f4a2d9598e0292f603a1d928b8d631b108:${path}`], {cwd: root}).toString();
  assert.equal(hash(old), '9a7c1ffef354d2ba1cd60b70f7bbac7c68b49aac378a60cb5a0f66cb4b937e43');
  assert.equal(hash(original.read(authoredPath)), authoredDigest);
  assert(!original.entries.has(path), 'The generated runtime must not be tracked as an author');
  // Retain the earlier exact import-isolation comparison independently. The
  // current source adds only lazy current-HEAD validation; it does not restore
  // a per-commit declaration ledger or eagerly read historical proof inputs.
  const prefix = (text: string) => text.slice(0, text.indexOf('export function checkBaseline('));
  assert.deepEqual(prefix(introduced)
    .replace("import { spawnSync } from 'node:child_process';\n", '')
    .replace("import assert from 'node:assert/strict';\n", '')
    .replace("import {checkProofRunnerExtension} from './proof-runner-extension.mjs';\n", ''), prefix(old));
  // Keep the earlier reviewed body bound for historical inputs.
  const reviewed = execFileSync('git', ['--no-replace-objects', 'show',
    `d6f427871e58fc1770dedfee4237dba5d7ca329d:${path}`], {cwd: root});
  assert.equal(hash(reviewed), pipelineInventoryBoundary.legacyDigest, 'Changed historical inventory binding');
  const baseline = (text: string) => text.slice(text.indexOf('export function checkBaseline('));
  const ast = (text: string) => parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const executable = (text: string) => JSON.stringify(ast(text),
    (key, value) => ['start', 'end', 'raw', 'shorthand'].includes(key) ? undefined : value);
  function replaceOnce(source: string, before: string, after: string) {
    assert.equal(source.split(before).length, 2, 'Missing reviewed checker preimage');
    return source.replace(before, after);
  }
  // The original checker acquired typed runner verification. Keep all other
  // statements equal to the independently pinned historical checker.
  let previousBaseline = baseline(introduced);
  previousBaseline = replaceOnce(previousBaseline, "read('proofs/relation-pipeline/baseline.json')",
    "read('proofs/relation-pipeline/baseline.json').toString()");
  previousBaseline = replaceOnce(previousBaseline,
    "const currentExpected = path === checker && baseline.runnerExtension\n" +
    "      ? baseline.runnerExtension.files[checker] : expected;\n" +
    '    assert.equal(hash(read(path)), currentExpected, `Changed reviewed model extension: ${path}`);',
    "if (path !== checker || !baseline.runnerExtension) {" +
    'assert.equal(hash(read(path)), expected, `Changed reviewed model extension: ${path}`); }');
  previousBaseline = replaceOnce(previousBaseline,
    'checkProofRunnerExtension(root, baseline.runnerExtension, read)',
    'checkProofRunnerExtension(root, baseline.runnerExtension, read, proofRunnerVerification(read))');
  assert.equal(executable(baseline(current)), executable(previousBaseline), 'Changed separately invoked model checker');
  const [{path: helperPath, authoredPath: helperOriginal, authoredDigest: helperDigest, digest: historicalDigest}] =
    pipelineInventoryBoundary.dependencies;
  assert.equal(hash(original.read(helperOriginal)), helperDigest);
  assert(!original.entries.has(helperPath), 'The generated helper must not be tracked as an author');
  const historicalHelper = execFileSync('git', ['--no-replace-objects', 'show',
    `d59370025d07aba9f0f364855e9d97c095d0b23e:${helperPath}`], {cwd: root});
  assert.equal(hash(historicalHelper), historicalDigest);
  const helper = runtimeEmit(original, helperOriginal, helperPath).bytes.toString();
  const compilerInput = ast(helper).body.find(node =>
    node.type === 'FunctionDeclaration' && node.id?.name === 'historicalProofRunnerCompilerInput');
  assert.ok(compilerInput, 'Missing reviewed compiler input conversion');
  const runner = helper.slice(0, compilerInput.start) + helper.slice(compilerInput.end);
  let previousRunner = replaceOnce(historicalHelper.toString(),
    'checkProofRunnerExtension(root, extension, read)',
    'checkProofRunnerExtension(root, extension, read, verifyCurrent)');
  previousRunner = replaceOnce(previousRunner,
    "assert.equal(hash(read(path)), hash(current), 'Changed reviewed runner extension');",
    'verifyCurrent(path, historicalProofRunnerCompilerInput(path, current));');
  assert.equal(executable(runner), executable(previousRunner), 'Changed runner extension behavior');
  assert.equal(readFileSync(new URL(`../../${helperPath}`, import.meta.url)).toString(), helper);
  assert.equal(readFileSync(new URL(`../../${path}`, import.meta.url)).toString(), current,
    'The executed module must match the actual Git input');
  // Execute the actual module with filesystem/child-process effects refused.
  // Preload both exact modules so Node's filesystem loader is not mistaken
  // for an eager effect. Only the reviewed relative import is substituted.
  const execute = (source: string, helperSource = helper) => {
    const helperUrl = `data:text/javascript;base64,${Buffer.from(helperSource).toString('base64')}`;
    assert.equal(source.split("'./proof-runner-extension.mjs'").length, 2);
    const loaded = source.replace("'./proof-runner-extension.mjs'", JSON.stringify(helperUrl));
    const url = `data:text/javascript;base64,${Buffer.from(loaded).toString('base64')}`;
    const input = `import fs from 'node:fs'; import child from 'node:child_process';
    import {syncBuiltinESMExports} from 'node:module';
    const refuse=()=>{throw new Error('Eager inventory effect');};
    for(const name of ['readFileSync','readdirSync','writeFileSync','statSync','lstatSync'])fs[name]=refuse;
    for(const name of ['spawnSync','execSync','execFileSync','spawn','exec','execFile','fork'])child[name]=refuse;
    syncBuiltinESMExports();
    await import(${JSON.stringify(url)}); console.log('PASS import without scientific I/O');`;
    return execFileSync(process.execPath, ['--input-type=module', '-e', input],
      {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe']}).trim();
  };
  assert.equal(execute(current),
    'PASS import without scientific I/O');
  assert.throws(() => execute(`${current}\nreadFileSync('unlisted-scientific-input');\n`),
    error => error instanceof Error && 'status' in error && error.status !== 0 &&
      'stderr' in error && typeof error.stderr === 'string' && /Eager inventory effect/u.test(error.stderr),
    'The preload must still refuse an independently introduced eager read');
  assert.throws(() => execute(current, `${helper}\nspawnSync('unlisted-scientific-command');\n`),
    error => error instanceof Error && 'status' in error && error.status !== 0 &&
      'stderr' in error && typeof error.stderr === 'string' && /Eager inventory effect/u.test(error.stderr),
    'The transitive preload must refuse an independently introduced eager process');
});
