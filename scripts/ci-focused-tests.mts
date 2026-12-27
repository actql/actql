// A deliberately small reviewed test family, not a generic dependency engine.
// Package tests compile every whitebox fixture, but execute only the listed
// files. A test-only edit cannot change the fixture implementations below.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {runFocusedTests} from './test-execution.mjs';
import {readCiInput} from './ci-input.mjs';

type GitRead = (args: string[]) => string;
type FileIdentity = {mode: string; object: string};
type FocusedChange = {path: string; before: FileIdentity; after: FileIdentity};
type FocusedPlan = {family: string; package: string; files: readonly string[]};
type FocusedSelection = {profile: string; paths: readonly string[];
  focusedChanges: readonly FocusedChange[]; focusedTests: FocusedPlan};
type FocusedInput = {sourceRevision: string; selection: FocusedSelection};

export const focusedFamily = 'query-fixed-requests';
export const focusedPackage = 'src/query_integration';
export const focusedPattern = /^src\/query_integration\/fixed_(?:compute|join)_[a-z0-9_]+_wbtest\.mbt$/u;
export const stableFocusedFiles = Object.freeze([
  'src/query_integration/fixed_compute_candidates_wbtest.mbt',
  'src/query_integration/fixed_join_request_wbtest.mbt',
]);
// Re-reviewed at d24256e: source-only checked requests, mock acquisition,
// Local execution and DuckDB SQL preparation, without a database connection.
// Explicit fixture contract: changes require a review, never silently inherit
// eligibility from the filename. Shared changes retain in-memory canonical
// contract bodies, typed JSON literals and the explicit multi-target manifest;
// the fixed family still uses no provider/database/environment fixture.
// C6ff updates only seven exact dependency CIDs in the four in-memory
// registered bodies; the complete helper code and remaining body fields match.
// The 1.0.0-rc1 migration updates the reviewed fixtures' Int32 spelling,
// default parameter labels and formatting without changing their boundaries.
// DuckDB prefix coverage adds an in-memory Filter and Projection declaration
// and passes the checked Source to SQL preparation without opening a database.
// Residual tests borrow the same in-memory execution from Local and the
// registered acquisition assembly. The fixed tests retain their old inputs.
// These pins are source classification, NOT
// cached test/proof results. Unknown fixture revisions fall back to full.
export const focusedFixtureObjects = Object.freeze({
  // Query whiteboxes share the mapped connector fixture and its row limits.
  'src/mapped_effect_fixture/mapped_effect.mbt': '60621c6d41d7781e6e9d42a99bcee8be8a2613cb',
  'src/mapped_effect_fixture/moon.pkg': '5e85ede3f7d5bd176316a2de7c804186e02db8b5',
  'src/mapped_effect_fixture/pinned_engine_contracts.generated.mbt': '27e525b45fc98f161dc47263cd1dacd7ffa73355',
  'src/query_integration/duckdb_compute_attempt_wbtest.mbt': '45a1e1c9460d92ade5b31a4d6573de7b22a04a78',
  'src/query_integration/duckdb_fixed_import_wbtest.mbt': '4078103593e63a5f1f5e6c427244a4ea9ffcab2f',
  'src/query_integration/duckdb_native_query_wbtest.mbt': 'b32cbe013055b19be26c3db899181a95c0ea487e',
  'src/query_integration/engine_fixtures_wbtest.mbt': 'eb9516f862bb8f2d4625ea2ce2262e3a577714f8',
  'src/query_integration/managed_zero_input_request_wbtest.mbt': 'd34b2433e06929baa87f38d47c195b0432ab198b',
  'src/query_integration/moon.pkg': 'b20444e65e1a8616f143001bfe67aede1b2776ac',
  'src/query_integration/pinned_engine_contracts_wbtest.mbt': '27e525b45fc98f161dc47263cd1dacd7ffa73355',
  'src/query_integration/query_capture_wbtest.mbt': '4075ab85106806651f9f625575506310d1ce0586',
  'src/query_integration/query_catalog_fixture_wbtest.mbt': 'fc2bcc85671af50bef2b8d226f55d6b245854e8b',
  // The query and common process-evidence bodies describe one received result.
  'src/query_integration/query_evidence_bodies_wbtest.mbt': '2ec7e89cd3e0ab075471dc12bbc5bb5596e06870',
  'src/query_integration/query_guards_wbtest.mbt': '8ce58ea0f30621296ddd5047b8f56f21a7e53166',
  'src/query_integration/query_issuer_wbtest.mbt': '556be0502b1643899d5bfa9839c4327f9ba1cad5',
  'src/query_integration/query_material_wbtest.mbt': '06b9f70be63a31efcaf50a1c80303c155cd62a85',
  // The additional Boolean field contract is also an in-memory catalog.
  'src/query_integration/query_program_catalog_wbtest.mbt': '48a3e9a582f20eb543b5799d35e73ddf0d98aef2',
  'src/query_integration/query_program_wbtest.mbt': 'ff3dee242156c116bcbe6ed4061f0297af031ded',
  'src/query_integration/query_retention_wbtest.mbt': '928c05e1908af98b98adcdc684f6b127aa712220',
  'src/query_integration/query_sequence_wbtest.mbt': '0601a8f5ba741a2419230debc26b8ee71589e436',
  'src/query_integration/query_strategy_wbtest.mbt': 'd39877a0082a262cd989e86e81d938feb0fab731',
});
const allowedAliases = new Set(['connector', 'cost', 'duckdb', 'duckdb_compute',
  'execution', 'local_connector', 'numeric', 'pipeline', 'lower', 'mock', 'query']);
const allowedHelpers = new Set(['compute_test_limits', 'compute_test_sequence',
  'duckdb_captured_input', 'fixed_compute_attempt_limits', 'input_cursor',
  'native_compile_limits', 'prepared_sequence', 'query_capture_limits',
  'query_generated', 'query_issuer_attempt', 'query_issuer_fixture',
  'query_issuer_run', 'query_material_limits', 'registered_relation_contracts',
  'run_limits', 'strategy_for', 'typed_receiver', 'zero_input_request_owner']);
const builtins = new Set(['abort', 'assert_eq', 'assert_false', 'assert_true',
  'fail', 'physical_equal', 'for', 'if', 'let', 'match', 'while']);
const constructors = new Set(['Cost', 'Err', 'EstimatedFastest', 'Execution',
  'ForeignRequest', 'Guard', 'Import', 'Measurement', 'Number', 'Ok', 'Physical',
  'Proposed', 'Receiving', 'Ref', 'Request', 'Some', 'Step', 'Validation', 'ValueBytes']);
const zero = '0'.repeat(40);
const object = /^[0-9a-f]{40}$/u;
const gitDefault: GitRead = args => execFileSync('git', args, {encoding: 'utf8', maxBuffer: 32 * 1024 * 1024});
const fields = (value: object, names: readonly string[]) =>
  value && Object.keys(value).sort().join(',') === [...names].sort().join(',');
function identity(value: FileIdentity, absent = false) {
  return fields(value, ['mode', 'object']) && (absent
    ? value.mode === '000000' && value.object === zero
    : value.mode === '100644' && object.test(value.object) && value.object !== zero);
}
export function eligibleFocusedChanges(paths: readonly string[], changes: readonly FocusedChange[]) {
  return Array.isArray(paths) && paths.length > 0 && new Set(paths).size === paths.length
    && paths.every(path => typeof path === 'string' && focusedPattern.test(path))
    && Array.isArray(changes) && changes.length === paths.length
    && changes.every((change, index) => fields(change, ['path', 'before', 'after'])
      && change.path === paths[index] && identity(change.after)
      && (identity(change.before) || identity(change.before, true))
      && change.before.object !== change.after.object);
}
export function focusedPlan(paths: readonly string[]) {
  return {family: focusedFamily, package: focusedPackage,
    files: [...new Set([...paths, ...stableFocusedFiles])].sort()};
}
export function validateFocusedTests(paths: readonly string[], changes: readonly FocusedChange[], plan: FocusedPlan) {
  assert(eligibleFocusedChanges(paths, changes), 'Invalid focused test change inventory');
  assert.deepEqual(plan, focusedPlan(paths), 'Incomplete or unknown focused family');
  return plan;
}

// Only the simple test syntax used by this family is admitted. Strip ordinary
// strings/comments before inspecting code, so words like "native" and SQL/CID
// literals are not mistaken for backend execution. Interpolation and unfamiliar
// syntax fall back; this is not a replacement MoonBit parser or compiler.
export function focusedCode(source: string) {
  assert.equal(typeof source, 'string');
  let code = '';
  for (let i = 0; i < source.length;) {
    if (source.startsWith('//', i)) {
      const end = source.indexOf('\n', i);
      const next = end < 0 ? source.length : end;
      code += ' '.repeat(next - i); i = next;
    } else if (source[i] === '"') {
      const start = i;
      i++;
      let closed = false;
      while (i < source.length) {
        if (source[i] === '"') { i++; closed = true; break; }
        if (source[i] === '\\') {
          assert(source[i + 1] !== '{', 'Unreviewed interpolated expression');
          assert(i + 1 < source.length, 'Unterminated string escape');
          i += 2;
        } else { assert(source[i] !== '\n', 'Unreviewed multiline string'); i++; }
      }
      assert(closed, 'Unterminated string');
      code += '""' + ' '.repeat(i - start - 2);
    } else {
      assert(!source.startsWith('/*', i) && source[i] !== "'", 'Unreviewed literal or comment syntax');
      code += source[i++];
    }
  }
  return code;
}
export function focusedTestNames(source: string) {
  const code = focusedCode(source), names: string[] = [];
  for (const match of code.matchAll(/\btest\s+""/gu)) {
    const start = code.indexOf('"', match.index);
    let end = start + 1;
    while (source[end] !== '"') end += source[end] === '\\' ? 2 : 1;
    names.push(JSON.parse(source.slice(start, end + 1)));
  }
  assert.equal(new Set(names).size, names.length, 'Duplicate test names');
  return names;
}
export function checkFocusedSource(source: string, packageSymbols: readonly string[] = []) {
  const code = focusedCode(source);
  assert(!/[^\x00-\x7f]/u.test(code), 'Unreviewed identifier syntax');
  assert(!/#|::|\b(?:extern|unsafe|fn|struct|enum|trait|impl|pub|priv|type|let\s+rec)\b/u.test(code),
    'Unreviewed declaration, target annotation or FFI');
  for (const [, alias] of code.matchAll(/@(\w+)/gu))
    assert(allowedAliases.has(alias), `Unreviewed imported boundary: @${alias}`);
  for (const [, name] of code.matchAll(/(?<![.\w@])([a-z_]\w*)\s*\(/gu))
    assert(allowedHelpers.has(name) || builtins.has(name), `Unreviewed callable: ${name}`);
  for (const [, name] of code.matchAll(/(?<![.\w@])([A-Z]\w*)\s*\(/gu))
    assert(constructors.has(name), `Unreviewed constructor: ${name}`);
  // Catch uncalled function references, including passing a native fixture as
  // a callback. The census is restricted to this one owning package.
  const names = new Set(code.match(/\b[A-Za-z_]\w*\b/gu) ?? []);
  for (const name of packageSymbols)
    assert(!names.has(name) || allowedHelpers.has(name) || name === 'FixedComputeTestTransport', `Unreviewed package symbol: ${name}`);
  let rest = code.trim(), tests = 0;
  while (rest) {
    const start = /^test\s+""\s*\{/u.exec(rest);
    assert(start, 'Only named test blocks are eligible');
    let depth = 1, i = start[0].length;
    for (; i < rest.length && depth > 0; i++) {
      if (rest[i] === '{') depth++;
      if (rest[i] === '}') depth--;
    }
    assert.equal(depth, 0, 'Unbalanced test block');
    tests++;
    rest = rest.slice(i).trim();
  }
  assert(tests > 0, 'No executable test declarations');
  return tests;
}

function packageContract(git: GitRead) {
  const raw = git(['ls-tree', '-rz', 'HEAD', '--', focusedPackage, 'src/mapped_effect_fixture']);
  assert(raw.endsWith('\0'), 'Missing or truncated package tree');
  const files = new Map<string, FileIdentity>();
  for (const entry of raw.slice(0, -1).split('\0')) {
    const match = /^(\d{6}) blob ([0-9a-f]{40})\t(.+)$/u.exec(entry);
    assert(match, 'Unsupported package tree entry');
    files.set(match[3], {mode: match[1], object: match[2]});
  }
  for (const [path, expected] of Object.entries(focusedFixtureObjects))
    assert.deepEqual(files.get(path), {mode: '100644', object: expected}, `Unreviewed fixture/package contract: ${path}`);
  const symbols = new Set<string>();
  for (const [path, entry] of files) {
    if (!path.startsWith(`${focusedPackage}/`) || !path.endsWith('.mbt')) continue;
    assert.equal(entry.mode, '100644', 'Nonregular package source');
    const source = git(['show', entry.object]);
    // Definitions only. Unsupported symbol declarations in a changed file are
    // rejected separately; unchanged files remain ordinary compiler inputs.
    for (const [, name] of source.matchAll(/^\s*(?:(?:pub|priv)\s+)?(?:fn|struct|enum|type|trait)\s+([A-Za-z_]\w*)/gmu))
      symbols.add(name);
    for (const [, name] of source.matchAll(/^(?:(?:pub|priv)\s+)?(?:let|const)\s+([A-Za-z_]\w*)/gmu))
      symbols.add(name);
  }
  return {files, symbols: [...symbols]};
}
export function readFocusedTests(paths: readonly string[], changes: readonly FocusedChange[], git = gitDefault) {
  if (!eligibleFocusedChanges(paths, changes)) return null;
  try {
    const {files, symbols} = packageContract(git);
    for (const change of changes) {
      assert.deepEqual(files.get(change.path), change.after, 'Changed test identity differs from tested tree');
      if (!identity(change.before, true)) {
        const before = git(['show', change.before.object]), after = git(['show', change.after.object]);
        checkFocusedSource(before, symbols);
        const names = new Set(focusedTestNames(after));
        assert(focusedTestNames(before).every(name => names.has(name)), 'Removed or renamed test needs full coverage review');
      }
    }
    const plan = focusedPlan(paths);
    for (const path of plan.files) {
      const entry = files.get(path);
      assert(entry && entry.mode === '100644', 'Missing stable owning-family test');
      const source = git(['show', entry.object]);
      checkFocusedSource(source, symbols);
      focusedTestNames(source);
    }
    return plan;
  } catch { return null; }
}
export function runFocusedPlan(plan: FocusedPlan, {cwd = process.cwd(), run = runFocusedTests, check = execFileSync}:
  {cwd?: string; run?: typeof runFocusedTests; check?: typeof execFileSync} = {}) {
  // File-level selections each retain the nonzero guard. One passing file must
  // never hide a new/changed file with zero discovered or skipped-only tests.
  assert.equal(plan.family, focusedFamily);
  assert.equal(plan.package, focusedPackage);
  assert(Array.isArray(plan.files) && plan.files.length > 0
    && plan.files.every(path => focusedPattern.test(path)));
  // Moon checks/builds the owning package and its imported compiled fixtures.
  // There is no Node runtime package or packed fixture used by this family.
  check('moon', ['check', '--target', 'js', '--deny-warn', focusedPackage], {cwd, stdio: 'inherit'});
  for (const path of plan.files) {
    const status = run('moon', ['--target', 'js', '--deny-warn', path], {cwd});
    assert.equal(status, 0, `Focused test did not pass: ${path}`);
  }
}
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const plan = readCiInput('CI_PLAN') as FocusedInput | undefined;
  assert.equal(plan?.sourceRevision, gitDefault(['rev-parse', 'HEAD']).trim(), 'Focused plan belongs to another checkout');
  const selection = plan?.selection;
  assert(['focused-tests', 'draft-focused'].includes(selection?.profile!), 'Invalid focused execution profile');
  validateFocusedTests(selection!.paths, selection!.focusedChanges, selection!.focusedTests);
  assert.deepEqual(readFocusedTests(selection!.paths, selection!.focusedChanges), selection!.focusedTests,
    'Focused inputs or fixture contract changed');
  runFocusedPlan(selection!.focusedTests);
}
