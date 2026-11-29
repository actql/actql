import assert from 'node:assert/strict';
import {readFileSync, type PathOrFileDescriptor} from 'node:fs';
import {encode} from '../bounded-session/action-inputs.mjs';

export const catalogPath = 'proofs/ci-evidence/bounded-session-actions.json';
// Historical origin of the initial 26 actions, used by provenance tests only.
export const initialRegistrationRevision = 'c35c28021531c8445c95a45ffcfcc1760d02e819';
// Independently integrated main inventory: all 30 published obligations,
// including the four Events Bridge actions. Never derive this from receipts
// or a candidate's edited recipe/catalog pair. Retirement is not implemented.
export const protectedRegistrationRevision = 'b98a50ff763d1367e344fdfa8aea380ec8749132';
export const version = 'actql-verification-action-catalog/0.1';
export type Action = {
  id: string;
  kind: 'formal-model' | 'tested-refinement';
  target: 'model' | 'js' | 'wasm' | 'native';
  command: string[];
  package: string | null;
  minimumUnits: number;
  profile: string;
  premises: string[];
  dependencies: string[];
};
type Catalog = {version: typeof version; family: 'bounded-session'; actions: Action[]};
const fields = ['id', 'kind', 'target', 'command', 'package', 'minimumUnits', 'profile', 'premises', 'dependencies'];
function exact(value: unknown, keys: readonly string[]): asserts value is Record<string, unknown> {
  assert.deepEqual(Object.keys(value ?? {}).sort(), [...keys].sort(), 'Unknown/missing catalog field');
}
const name = (value: unknown): value is string => typeof value === 'string' && /^[a-z][a-z0-9-]*$/u.test(value);

function checkStrings(value: unknown): asserts value is string[] {
  assert(Array.isArray(value) && value.every((entry: unknown) => typeof entry === 'string' && entry.length > 0));
}

export function validateCatalog(catalog: unknown): Catalog {
  exact(catalog, ['version', 'family', 'actions']);
  assert.equal(catalog.version, version);
  assert.equal(catalog.family, 'bounded-session');
  assert(Array.isArray(catalog.actions) && catalog.actions.length > 0);
  const byId = new Map<string, readonly string[]>();
  for (const action of catalog.actions) {
    exact(action, fields);
    assert(name(action.id) && !byId.has(action.id), 'Invalid/duplicate action');
    assert(action.kind === 'formal-model' || action.kind === 'tested-refinement');
    assert(action.target === 'model' || action.target === 'js' || action.target === 'wasm' || action.target === 'native');
    assert.equal(action.kind === 'formal-model', action.target === 'model');
    assert(typeof action.minimumUnits === 'number' && Number.isSafeInteger(action.minimumUnits) && action.minimumUnits > 0);
    assert(typeof action.profile === 'string' && action.profile.length > 0);
    checkStrings(action.premises);
    checkStrings(action.dependencies);
    checkStrings(action.command);
    assert(action.premises.length && new Set(action.dependencies).size === action.dependencies.length);
    if (action.command[0] === 'moon') {
      assert(typeof action.package === 'string' && /^src\/[a-z0-9_/]+$/u.test(action.package), 'Invalid package');
      const [executor, verb, selection, targetFlag, target, warnings, ...rest] = action.command;
      assert.equal(executor, 'moon'); assert.equal(verb, 'test');
      assert.equal(targetFlag, '--target'); assert.equal(target, action.target); assert.equal(warnings, '--deny-warn');
      assert(selection === action.package || selection.startsWith(`${action.package}/`) && /^[a-z0-9_]+\.mbt$/u.test(selection.slice(action.package.length + 1)));
      assert(rest.length === 0 || rest.length === 2 && rest[0] === '--filter' && rest[1].length > 0);
    } else {
      assert.equal(action.package, null);
      const scripts: Readonly<Record<string, string>> = {model: 'proofs/bounded-session/check.mjs',
        'events-model': 'proofs/events-bridge/check.mjs', 'mutations-js': 'proofs/bounded-session/mutations.mjs'};
      const script = scripts[action.id];
      assert(script, 'Unreviewed Node executor');
      assert.equal(encode(action.command), encode(['node', script]));
    }
    byId.set(action.id, action.dependencies);
  }
  const visited = new Set<string>(), active = new Set<string>();
  function visit(id: string) {
    const dependencies = byId.get(id);
    assert(dependencies, `Missing action dependency: ${id}`);
    assert(!active.has(id), `Cyclic action dependency: ${id}`);
    if (visited.has(id)) return;
    active.add(id);
    dependencies.forEach(visit);
    active.delete(id); visited.add(id);
  }
  byId.forEach((_, id) => visit(id));
  return catalog as Catalog;
}

export function readCatalog(path: PathOrFileDescriptor = new URL('bounded-session-actions.json', import.meta.url)) {
  return validateCatalog(JSON.parse(readFileSync(path, 'utf8')));
}

export function requiredActions(catalog: unknown = readCatalog()) {
  return validateCatalog(catalog).actions.map(action => structuredClone(action));
}

// Keep the protected inventory separate from a candidate's own labels. The
// current adoption has no retirement mechanism; dropping an old obligation is
// rejected rather than interpreting its absence as not-applicable.
function compareValidatedCatalogs(protectedCatalog: Catalog, candidateCatalog: Catalog) {
  const current = new Map(candidateCatalog.actions.map(action => [action.id, action]));
  for (const action of protectedCatalog.actions) assert(current.has(action.id), `Removed required action: ${action.id}`);
  return {
    unchanged: encode(protectedCatalog) === encode(candidateCatalog),
    required: candidateCatalog.actions.map(action => action.id),
    changed: candidateCatalog.actions.filter(action => {
      const original = protectedCatalog.actions.find(entry => entry.id === action.id);
      return !original || encode(original) !== encode(action);
    }).map(action => action.id),
  };
}

export function compareCatalogs(protectedInput: unknown, candidateInput: unknown) {
  return compareValidatedCatalogs(validateCatalog(protectedInput), validateCatalog(candidateInput));
}

// Additive local obligations are permitted. Published requirements cannot be
// deleted or weakened merely by editing the candidate's registration labels.
export function preserveProtectedActions(protectedInput: unknown, candidateInput: unknown) {
  const protectedCatalog = validateCatalog(protectedInput);
  const candidateCatalog = validateCatalog(candidateInput);
  const comparison = compareValidatedCatalogs(protectedCatalog, candidateCatalog);
  for (const original of protectedCatalog.actions) {
    assert.equal(encode(candidateCatalog.actions.find(action => action.id === original.id)), encode(original),
      'Changed protected registration requires a reviewed policy update');
  }
  return comparison;
}
