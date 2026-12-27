// Keep concrete connector choices at their implementation and registration boundaries.
import {execFileSync} from 'node:child_process';
import {lstatSync, readFileSync, readdirSync} from 'node:fs';
import {join, posix, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import ts from 'typescript';
import {productionPackageImports} from './source-dependency-closure.mjs';

const sourceRoots = ['src', 'adapters', 'packages'];
const connectorRoots = ['src/connectors', 'adapters/connectors'];
const registrationRoots = new Set([
  'src/connectors_builtin',
  'src/connectors_workers_async', 'src/connectors_workers_async_bridge',
  'adapters/connectors-builtin',
  'adapters/connectors-workers', 'adapters/connectors-workers-async',
]);
const assemblyEntries = new Set([
  'src/cmd/native_client/moon.pkg',
  'src/cmd/native_remote_application_site/moon.pkg',
  'src/cmd/native_remote_resident_site/moon.pkg',
]);
// These outputs mirror connector names from their existing generators.
// Other generated files can be scanned without a dispatch exemption.
const generatedOutputs = new Set([
  'packages/client-wire/client-host.generated.js', // generate-client-host-wire
  'packages/client-wire/policy.generated.js', // CI compares with the client_wire_policy compiler artifact
  'src/workers_conformance/host.generated.mbt', // workers-fixtures
]);
const dependencyOnly = new Set(['local', 'mock', 'calendar']);
const providerNames = ['anthropic', 'gemini', 'openai'];
// Public integration fixtures exercise an explicitly selected original
// connector. All other connector names and production imports stay checked.
const ownedIntegrationFixtures = new Map([
  ['adapters/workers/adopted-operator-effect.fixture.mts', 'github'],
  ['adapters/workers/adopted-operator-effect.test.mts', 'github'],
  ['adapters/workers/model-http-transport.test.mts', 'openai'],
  ['src/query_integration/notion_original_mapping_wbtest.mbt', 'notion'],
]);
const notionConformanceCatalog = 'actql/actql/connectors/notion/catalog';
// Dedicated fixture packages compile these imports as ordinary package inputs.
const connectorFixtureManifests = new Set([
  'src/connectors/duckdb/conformance/moon.pkg',
]);
const hostDependencies = new Set([
  'execution_relation', 'physical_resources', 'query_planning', 'client_row_source_host', 'source_value',
]);
const baselineFile = 'scripts/connector-dispatch-baseline.json';
const jsSource = /\.(?:[cm]?[jt]s|[jt]sx)$/u;
const otherSource = /(?:^|\/)moon\.(?:pkg|mod)(?:\.json)?$|\.(?:mbti?|pyi?|sh|c|cc|cpp|cxx|h|hh|hpp|inc|json|toml|ya?ml)$/u;
const moonInfoHeader = "// Generated using `moon info`, DON'T EDIT IT";

export const isConnectorTestFixture = (path: string) => /(?:^|\/)fixtures\//u.test(path) ||
  /(?:\.|-)fixture\.(?:mjs|mts|cts|tsx?)$/u.test(path);
const isTest = (path: string) => isConnectorTestFixture(path) ||
  /(?:^|\/)(?:tests?|native_test)\/|\.(?:test|typecheck)\.|_(?:wb|bb)?test\.mbt$/u.test(path);

type ConnectorImportBaseline = {imports: Record<string, number>; reason?: string};

type Violation = {line: number; token: string; kind: 'dependency' | 'name' | 'fixture dependency'};

function hasWordBoundary(text: string, index: number) {
  const before = text[index - 1] ?? '', after = text[index] ?? '';
  return !/[a-z]/iu.test(before) || !/[a-z]/iu.test(after) ||
    (/[A-Z]/u.test(after) && (/[a-z]/u.test(before) || /[a-z]/u.test(text[index + 1] ?? '')));
}

function wordPattern(names: ReadonlySet<string>) {
  const namesInCode = [...names].filter(name => !dependencyOnly.has(name))
    .sort((a, b) => b.length - a.length || (a < b ? -1 : 1));
  const alternatives = namesInCode.map(name => name.split(/[_-]/u).map(part =>
    part.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&')).join('[_ -]*'));
  return new RegExp(alternatives.join('|'), 'giu');
}

function connectorDependency(path: string, specifier: string, names: ReadonlySet<string>) {
  const target = specifier.startsWith('.') ? posix.normalize(posix.join(posix.dirname(path), specifier)) : specifier;
  const name = /(?:^|\/)(?:connectors|@actql-connectors)\/([^/]+)/u.exec(target)?.[1];
  const normalized = name?.toLowerCase().replaceAll('-', '_');
  return normalized !== undefined && names.has(normalized) ? normalized : undefined;
}

function isModuleSpecifier(node: ts.StringLiteralLike): boolean {
  const parent = node.parent;
  if ((ts.isImportDeclaration(parent) || ts.isExportDeclaration(parent)) && parent.moduleSpecifier === node) return true;
  if (ts.isExternalModuleReference(parent)) return parent.expression === node;
  if (ts.isLiteralTypeNode(parent) && ts.isImportTypeNode(parent.parent)) return parent.parent.argument === parent;
  if (!ts.isCallExpression(parent) || parent.arguments[0] !== node) return false;
  const callee = parent.expression;
  return callee.kind === ts.SyntaxKind.ImportKeyword ||
    (ts.isIdentifier(callee) && callee.text === 'require') ||
    (ts.isPropertyAccessExpression(callee) && ts.isIdentifier(callee.expression) &&
      callee.expression.text === 'require' && callee.name.text === 'resolve');
}

function literalValue(token: string) {
  return token.replace(/\\(?:u\{([0-9a-fA-F]+)\}|u([0-9a-fA-F]{4})|x([0-9a-fA-F]{2})|(.))/gs,
    (whole, point: string | undefined, unit: string | undefined, byte: string | undefined, escaped: string) => {
      if (!point && !unit && !byte) {
        return ({n: '\n', r: '\r', t: '\t', b: '\b', f: '\f', v: '\v', '0': '\0'} as Record<string, string>)[escaped] ?? escaped;
      }
      const code = parseInt((point ?? unit ?? byte)!, 16);
      return code <= 0x10ffff ? String.fromCodePoint(code) : whole;
    });
}

function scanConnectorDispatch(source: string, names: ReadonlySet<string>, words: RegExp, path: string): Violation[] {
  const result: Violation[] = [];
  const fixtureConnector = isTest(path) ? ownedIntegrationFixtures.get(path) : undefined;
  const notionTestOnly = path === 'src/query_integration/moon.pkg' &&
    !productionPackageImports(source).includes('connectors/notion/catalog');
  const add = (text: string, line: number, module = false) => {
    const dependency = module ? connectorDependency(path, text, names) : undefined;
    if (dependency !== undefined) {
      if (dependency !== fixtureConnector && !(notionTestOnly && text === notionConformanceCatalog)) {
        result.push({line, token: text, kind: 'dependency'});
      }
    } else if (module && jsSource.test(path) && !isTest(path) && isConnectorTestFixture(text)) {
      result.push({line, token: text, kind: 'fixture dependency'});
    } else {
      for (const match of text.matchAll(words)) {
        if (match[0].toLowerCase() !== fixtureConnector &&
            hasWordBoundary(text, match.index) && hasWordBoundary(text, match.index + match[0].length)) {
          result.push({line, token: match[0], kind: 'name'});
        }
      }
    }
  };
  if (jsSource.test(path)) {
    const file = ts.createSourceFile(path, source, ts.ScriptTarget.Latest, true);
    function visit(node: ts.Node) {
      if (ts.isIdentifier(node) || ts.isPrivateIdentifier(node) || ts.isStringLiteralLike(node) || ts.isTemplateLiteralToken(node)) {
        const line = file.getLineAndCharacterOfPosition(node.getStart(file)).line + 1;
        add(node.text, line, ts.isStringLiteralLike(node) && isModuleSpecifier(node));
      }
      ts.forEachChild(node, visit);
    }
    visit(file);
    return result;
  }
  const quoted = /"""[\s\S]*?"""|'''[\s\S]*?'''|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'/u;
  const manifest = /(?:^|\/)moon\.(?:pkg|mod)(?:\.json)?$|\.mbti$/u.test(path);
  const moon = manifest || path.endsWith('.mbt');
  const comments = /\.(?:pyi?|sh|toml|ya?ml)$/u.test(path) ? /#[^\n]*/u : /\/\/[^\n]*|\/\*[\s\S]*?\*\//u;
  const tokens = [quoted.source, comments.source, '[A-Za-z_][A-Za-z0-9_]*', '\\n'];
  if (moon) tokens.push(/#\|[^\n]*/u.source);
  const lexer = new RegExp(tokens.join('|'), 'gu');
  let line = 1;
  for (const [token] of source.matchAll(lexer)) {
    if (moon && token.startsWith('#|')) add(token.slice(2), line);
    else if (/^["']/u.test(token)) {
      const quote = token.startsWith('"""') || token.startsWith("'''") ? 3 : 1;
      add(literalValue(token.slice(quote, -quote)), line, manifest);
    } else if (/^[A-Za-z_]/u.test(token)) add(token, line);
    for (const _ of token.matchAll(/\n/gu)) line++;
  }
  return result;
}

export function collectConnectorDispatchBoundary(root: string) {
  const names = new Set(providerNames);
  for (const directory of connectorRoots) {
    for (const entry of readdirSync(join(root, directory), {withFileTypes: true})) {
      if (entry.isDirectory()) names.add(entry.name.toLowerCase().replaceAll('-', '_'));
    }
  }
  const words = wordPattern(names);
  // The Git inventory includes new source files while excluding ignored emit and build output.
  const paths = new Set(execFileSync('git', ['ls-files', '--cached', '--others', '--exclude-standard', '-z', '--', ...sourceRoots],
    {cwd: root, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024}).split('\0'));
  let inspected = 0;
  const connectorImports = new Map<string, string[]>();
  const violations = new Map<string, Violation[]>();
  for (const path of [...paths].sort()) {
    if ((!jsSource.test(path) && !otherSource.test(path)) || generatedOutputs.has(path) || assemblyEntries.has(path)) continue;
    const [surface, area] = path.split('/');
    const scope = `${surface}/${area}`;
    const connectorManifest = scope === 'src/connectors' && posix.basename(path) === 'moon.pkg' &&
      !isTest(path) && !connectorFixtureManifests.has(path);
    if (!connectorManifest && (connectorRoots.includes(scope) || registrationRoots.has(scope))) continue;
    const file = join(root, path);
    if (!lstatSync(file, {throwIfNoEntry: false})?.isFile()) continue;
    const source = readFileSync(file, 'utf8');
    if (connectorManifest) {
      const imports = productionPackageImports(source).filter(dependency =>
        hostDependencies.has(dependency.split('/', 1)[0]));
      if (imports.length > 0) connectorImports.set(path, imports);
      continue;
    }
    const directory = posix.dirname(path);
    // check-moonbit-api owns moon info output in src packages.
    if (path === `${directory}/pkg.generated.mbti` &&
        (directory === 'src' || directory.startsWith('src/')) &&
        (paths.has(`${directory}/moon.pkg`) || paths.has(`${directory}/moon.pkg.json`)) &&
        source.split(/\r?\n/u, 1)[0] === moonInfoHeader) continue;
    inspected++;
    const matches = scanConnectorDispatch(source, names, words, path);
    if (matches.length > 0) violations.set(path, matches);
  }
  return {inspected, violations, connectorImports};
}

export function checkConnectorDispatchBoundary(root: string) {
  const {connectorProductionImports = {}, ...baseline} = JSON.parse(readFileSync(join(root, baselineFile), 'utf8')) as
    Record<string, number> & {connectorProductionImports?: Record<string, ConnectorImportBaseline>};
  const {inspected, violations, connectorImports} = collectConnectorDispatchBoundary(root);
  const failures: string[] = [];
  for (const path of [...new Set([...Object.keys(baseline), ...violations.keys()])].sort()) {
    const matches = violations.get(path) ?? [];
    const expected = Object.hasOwn(baseline, path) ? baseline[path] : 0;
    if (matches.length === expected) continue;
    const first = matches[0];
    const detail = first ? `; first occurrence line ${first.line} (${first.kind}: ${JSON.stringify(first.token)})` : '';
    failures.push(`${path}: expected ${expected}, found ${matches.length}${detail}`);
  }
  for (const path of [...new Set([...Object.keys(connectorProductionImports), ...connectorImports.keys()])].sort()) {
    const expectedImports = connectorProductionImports[path]?.imports ?? {};
    const counts = new Map<string, number>();
    for (const dependency of connectorImports.get(path) ?? []) {
      counts.set(dependency, (counts.get(dependency) ?? 0) + 1);
    }
    for (const dependency of [...new Set([...Object.keys(expectedImports), ...counts.keys()])].sort()) {
      const expected = expectedImports[dependency] ?? 0;
      const count = counts.get(dependency) ?? 0;
      if (count !== expected) failures.push(`${path}: production import ${dependency}: expected ${expected}, found ${count}`);
    }
  }
  if (failures.length > 0) throw new Error('Connector dispatch boundary differs from its baseline:\n' + failures.join('\n'));
  return {inspected, files: violations.size,
    productionImports: [...connectorImports.values()].reduce((sum, imports) => sum + imports.length, 0),
    occurrences: [...violations.values()].reduce((sum, file) => sum + file.length, 0)};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const {inspected, files, occurrences, productionImports} = checkConnectorDispatchBoundary(fileURLToPath(new URL('../', import.meta.url)));
  console.log(`Checked ${inspected} common files; the baseline matches ${occurrences} occurrences in ${files} files.`);
  console.log(`Checked ${productionImports} existing Connector imports of common Host packages.`);
}
