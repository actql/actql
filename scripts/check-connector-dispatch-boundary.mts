// A source-level regression gate, complemented by dependency/API checks and
// isolated builds. This is not a sandbox or proof against deliberately obfuscated
// plugin code. Common dispatch must not encode concrete implementation IDs.
import {readFileSync, readdirSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

function literalValue(token: string) {
  return token.slice(1, -1).replace(/\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|(.))/gs,
    (_whole: string, point: string | undefined, unit: string | undefined, byte: string | undefined, escaped: string) => point || unit || byte
      ? String.fromCodePoint(parseInt((point ?? unit ?? byte)!, 16))
      : (({n: '\n', r: '\r', t: '\t', b: '\b', f: '\f', v: '\v', '0': '\0'} as Readonly<Record<string, string>>)[escaped] ?? escaped));
}

function sourceTokens(source: string) {
  const pattern = /\/\/[^\n]*|\/\*[\s\S]*?\*\/|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'|`(?:\\[\s\S]|[^`\\])*`|[A-Za-z_][A-Za-z0-9_]*|[^\s]/g;
  return [...source.matchAll(pattern)].filter(match =>
    !match[0].startsWith('//') && !match[0].startsWith('/*'));
}

// Some common files use a word that is also a connector name for something
// else: a transport mode, a Host label, an observation scope default or the
// Node `realpathSync.native` property. Each owner may carry that many string
// literals of that value; any further occurrence is reported. The allowance
// names a file and a count, never the statement text, so unrelated edits to
// those statements do not need a matching edit here.
const literalAllowances = new Map<string, Readonly<Record<string, number>>>([
  // Transport mode of an installed Source request.
  ['adapters/host-node/ordinary-source-request-custody.mjs', {local: 1}],
  // `realpathSync.native` property lookups.
  ['adapters/host-node/client-request-journal-facility.mjs', {native: 1}],
  ['adapters/host-common/sqlite-format-inspection.mjs', {native: 1}],
  // Measurement conditions name the Host they were recorded on.
  ['src/physical_strategy_host/operational_conditions.mbt', {native: 1}],
  ['src/physical_strategy_host/operational_estimates.mbt', {native: 1}],
  // Default observation scope.
  ['adapters/host-common/observation.mjs', {local: 1}],
]);

function scanConnectorDispatch(source: string, connectorNames: readonly string[], relativePath: string) {
  const registrationNames = new Set(connectorNames);
  const names = new Set([...connectorNames, 'native']);
  const variants = new Set(['Local', 'DuckDB', 'Native', ...connectorNames.map(name =>
    name.split(/[_-]/).map(part => part[0].toUpperCase() + part.slice(1)).join(''))]);
  const tokens = sourceTokens(source);
  const remaining = {...literalAllowances.get(relativePath)};
  const violations: {line: number; token: string}[] = [];
  for (let index = 0; index < tokens.length; index++) {
    const match = tokens[index];
    const token = match[0];
    const literal = /^["'`]/.test(token);
    const value = literal ? literalValue(token).toLowerCase() : undefined;
    if (value !== undefined && names.has(value) && (remaining[value] ?? 0) > 0) {
      remaining[value] -= 1;
      continue;
    }
    if ((value !== undefined && names.has(value)) ||
        (!literal && variants.has(token)) ||
        (!literal && registrationNames.has(token) && (tokens[index + 1]?.[0] === ':' || tokens[index - 1]?.[0] === '@'))) {
      violations.push({line: source.slice(0, match.index).split('\n').length, token});
    }
  }
  const unused = Object.entries(remaining).filter(([, count]) => count > 0).map(([value]) => value);
  return {violations, unused};
}

export function connectorDispatchViolations(source: string, connectorNames: readonly string[], relativePath = '') {
  return scanConnectorDispatch(source, connectorNames, relativePath).violations;
}

export const isConnectorTestFixture = (path: string) => /(?:^|\/)fixtures\//u.test(path) ||
  /(?:\.|-)fixture\.(?:mjs|mts|cts|tsx?)$/u.test(path);

// Synthetic test trees do not contain the allowance owners.
export function checkConnectorDispatchBoundary(root: string, allowanceOwnersRequired = false) {
  const connectors = readdirSync(join(root, 'src/connectors'), {withFileTypes: true})
    .filter(entry => entry.isDirectory()).map(entry => entry.name);
  const roots = ['src/connector_sdk', 'src/query_planning', 'src/physical_host', 'src/physical_host_dispatch',
    'src/physical_strategy', 'src/physical_strategy_host', 'src/physical_resources', 'src/physical_cost', 'adapters/host-node',
    'adapters/host-common',
    'scripts/templates'];
  const failures: {path: string; token: string; line?: number; reason?: string}[] = [];
  let count = 0;
  const inspected = new Set<string>();
  function inspect(directory: string) {
    for (const entry of readdirSync(join(root, directory), {withFileTypes: true})) {
      if (isConnectorTestFixture(directory + '/' + entry.name + (entry.isDirectory() ? '/' : ''))) continue;
      if (entry.isDirectory()) { inspect(directory + '/' + entry.name); continue; }
      if (!entry.isFile() || !/\.(mbt|mjs)$/.test(entry.name) || /(?:_test|_wbtest|_bbtest|\.test)\./.test(entry.name)) continue;
      const path = directory + '/' + entry.name;
      // The installed Local Host is a concrete adapter, not shared dispatch.
      if (path === 'adapters/host-node/embedded-local.mjs') continue;
      count += 1;
      const source = readFileSync(join(root, path), 'utf8');
      // Test-only custody does not exempt an implementation that imports it.
      for (const match of source.matchAll(/(?:\bfrom\s*|\bimport\s*(?:\(\s*)?|\brequire\s*\(\s*)(['"])([^'"]+\.mjs)\1/gu)) {
        if (isConnectorTestFixture(match[2])) failures.push({path, token: match[2], reason: 'test fixture imported by common implementation'});
      }
      const {violations, unused} = scanConnectorDispatch(source, connectors, path);
      for (const violation of violations) failures.push({path, ...violation});
      // An allowance that no longer matches a literal must be removed.
      for (const token of unused) failures.push({path, token, reason: 'unused literal allowance'});
      inspected.add(path);
    }
  }
  for (const directory of roots) inspect(directory);
  for (const path of literalAllowances.keys()) {
    if (!inspected.has(path) && allowanceOwnersRequired) failures.push({path, token: '', reason: 'literal allowance for a file that is not inspected'});
  }
  if (failures.length) throw new Error('Concrete connector dispatch in common code: ' + JSON.stringify(failures));
  return count;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../', import.meta.url));
  console.log(`${checkConnectorDispatchBoundary(root, true)} common implementation files have no concrete dispatch IDs.`);
}
