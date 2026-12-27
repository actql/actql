// Build-time adaptation of audited pinned builtins.
// The runtime's physical hash seed is supplied by its Host, never used as an
// identity, authorization token or replacement for canonical SHA-256.
import {parse, type AnyNode} from 'acorn';
import {createHash} from 'node:crypto';
import {readFileSync, mkdirSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';

const entropyDeclaration = 'b0d523d1c44b7fe6f6f0a43622f14206347fa53e8be44474955357c891e47bf9';
// Re-audit the pinned declarations and timer call when upgrading MoonBit.
// Remove the timer adaptation when the pinned MoonBit runtime provides a Host scheduler entry point.
const nextTurnTimerDeclaration = 'fd8ecf2769fcac16ec26ad324e395617b5efaadc940ec66b5629414e66241c7b';
const nextTurnTimer = '_M0FPC35async8internal11event__loop12set__timeout';
const reschedule = '_M0FPC35async8internal11event__loop10reschedule';

export type WorkersRuntimeInputs = Readonly<{
  hashSeed: number;
  scheduleNextTurn?: (callback: () => void) => void;
}>;

type RuntimeAdaptation = Readonly<{adaptNextTurnScheduler?: boolean; sharedHost?: boolean}>;

export function walk(node: unknown, visit: (node: AnyNode) => void) {
  if (!node || typeof node !== 'object') return;
  if (typeof (node as {type?: unknown}).type === 'string') visit(node as AnyNode);
  for (const [key, value] of Object.entries(node)) {
    if (key === 'start' || key === 'end') continue;
    if (Array.isArray(value)) value.forEach(child => walk(child, visit));
    else if (value && typeof value === 'object') walk(value, visit);
  }
}

export function checkPureRuntime(source: string, sharedHost = false) {
  const ast = parse(source, {ecmaVersion:'latest', sourceType:'module'});
  const denied = new Set(['globalThis', 'fetch', 'process', 'require', 'crypto',
    'Date', 'performance', 'setTimeout', 'setInterval', 'WebSocket', 'XMLHttpRequest',
    'eval', 'Function', 'WebAssembly', 'console', 'Buffer', 'Deno', 'Bun']);
  // Web Crypto is available in both JS environments. Pinned hash-table
  // entropy is still replaced by the caller's explicit seed before validation.
  if (sharedHost) denied.delete('crypto');
  const portableReferences = new Set<AnyNode>();
  if (sharedHost) walk(ast, node => {
    // These generated Local operations use only standard timers and clocks.
    if (node.type === 'MemberExpression' && !node.computed) {
      if (node.object.type === 'Identifier' && node.property.type === 'Identifier' &&
          node.property.name === 'now' && ['Date', 'performance'].includes(node.object.name)) {
        portableReferences.add(node.object);
      }
    }
    if (node.type === 'CallExpression' && node.callee.type === 'Identifier' &&
        node.callee.name === 'setTimeout') portableReferences.add(node.callee);
  });
  walk(ast, node => {
    if (node.type === 'ImportDeclaration' || node.type === 'ImportExpression') {
      throw new Error('GeneratedRuntimeImport');
    }
    if (node.type === 'Identifier' && denied.has(node.name) && !portableReferences.has(node)) {
      throw new Error(`GeneratedRuntimeIO: ${node.name}`);
    }
    if (node.type === 'MemberExpression' && (node.object as {name?: unknown}).name === 'Math' &&
        ((node.property as {name?: unknown}).name === 'random' || (node.property as {value?: unknown}).value === 'random')) {
      throw new Error('GeneratedRuntimeIO: Math.random');
    }
  });
}

function nextTurnTimerEdit(ast: ReturnType<typeof parse>, source: string) {
  const declaration = ast.body.find(node => node.type === 'VariableDeclaration' &&
    node.declarations.length === 1 && node.declarations[0].id.type === 'Identifier' &&
    node.declarations[0].id.name === nextTurnTimer);
  if (!declaration || createHash('sha256').update(source.slice(declaration.start, declaration.end)).digest('hex') !==
      nextTurnTimerDeclaration) throw new Error('UnauditedMoonSchedulerBuiltin');

  let references = 0, nextTurnCalls = 0;
  walk(ast, node => {
    if (node.type === 'Identifier' && node.name === nextTurnTimer) references++;
    if (node.type !== 'ExpressionStatement' || node.expression.type !== 'CallExpression') return;
    const {callee, arguments: args, optional} = node.expression;
    if (callee.type !== 'Identifier' || callee.name !== nextTurnTimer || optional || args.length !== 2) return;
    const [delay, callback] = args;
    if (delay.type === 'Literal' && delay.value === 0 &&
        callback.type === 'Identifier' && callback.name === reschedule) nextTurnCalls++;
  });
  if (references !== 2 || nextTurnCalls !== 1) throw new Error('UnexpectedMoonSchedulerUse');
  return {start: declaration.start, end: declaration.end,
    text: `const ${nextTurnTimer} = (_, callback) => scheduleNextTurn(callback);`};
}

export function adaptWorkersRuntime(source: string, {adaptNextTurnScheduler = false, sharedHost = false}: RuntimeAdaptation = {}) {
  const ast = parse(source, {ecmaVersion:'latest', sourceType:'module'});
  const exports: string[] = [], edits: {start: number; end: number; text: string}[] = [];
  if (adaptNextTurnScheduler) edits.push(nextTurnTimerEdit(ast, source));
  let count = 0;
  for (const node of ast.body) {
    if (node.type === 'ExportNamedDeclaration') {
      if (node.source || node.declaration || node.specifiers.some(x => x.type !== 'ExportSpecifier')) {
        throw new Error('UnknownMoonExport');
      }
      exports.push(...node.specifiers.map(x => `${(x.exported as {name?: unknown}).name}: ${(x.local as {name?: unknown}).name}`));
      edits.push({start:node.start,end:node.end,text:''});
    } else if (node.type === 'VariableDeclaration' && node.declarations.some(x => (x.id as {name?: unknown}).name === '_M0FPB12random__seed')) {
      const digest = createHash('sha256').update(source.slice(node.start,node.end)).digest('hex');
      if (digest !== entropyDeclaration) throw new Error('UnauditedMoonEntropyBuiltin');
      count++;
      edits.push({start:node.start,end:node.end,text:'const _M0FPB12random__seed = () => hashSeed;'});
    }
  }
  if (count !== 1 || exports.length === 0) throw new Error('UnexpectedMoonRuntimeShape');
  for (const edit of edits.sort((a,b) => b.start-a.start)) {
    source = source.slice(0,edit.start)+edit.text+source.slice(edit.end);
  }
  checkPureRuntime(source, sharedHost);
  return `// Generated from pinned MoonBit output; explicit physical hash seed.\n` +
    `export function instantiate({hashSeed, scheduleNextTurn}) {\n` +
    `if (!Number.isInteger(hashSeed) || hashSeed < -2147483648 || hashSeed > 2147483647) throw new TypeError('Invalid physical hash seed');\n` +
    source + `\nreturn Object.freeze({${exports.join(',')}});\n}\n`;
}

function prepareSelectedRuntimeModules(entries: readonly (readonly [string, string, RuntimeAdaptation?])[]) {
  const root = fileURLToPath(new URL('../../',import.meta.url));
  const directory = `${root}_build/workers/modules`;
  mkdirSync(directory,{recursive:true});
  for (const [name,pkg,adaptation] of entries) {
    const source = readFileSync(`${root}_build/js/release/build/actql/actql/${pkg}/${pkg}.js`,'utf8');
    writeFileSync(`${directory}/${name}.mjs`, adaptation?.sharedHost
      ? adaptSharedHostRuntime(source) : adaptWorkersRuntime(source, adaptation));
  }
}

// Local SDK and Workers wrap the same MoonBit linked application. Only the
// supplied caller, entropy and physical ports distinguish runtime instances.
export function adaptSharedHostRuntime(source: string) {
  const factory = adaptWorkersRuntime(source, {sharedHost: true});
  const declaration = '\nexport function instantiate(';
  if (!factory.includes(declaration) || !factory.endsWith('}\n')) {
    throw new Error('UnexpectedSharedHostFactory');
  }
  // Let V8 compile the outer factory early. Each call still receives its own
  // physical seed and allocates independent Host state.
  return factory.trimEnd().replace(declaration, '\nexport const instantiate = (function(') + ');\n';
}

// The installed Worker links only the shared Host.
export const productionRuntimeModules = Object.freeze([
  Object.freeze(['bridge', 'client_values_host_abi', {sharedHost: true}] as const),
]);
export function prepareProductionRuntimeModule() {
  prepareSelectedRuntimeModules(productionRuntimeModules);
}

export function prepareRuntimeModules() {
  prepareProductionRuntimeModule();
  prepareSelectedRuntimeModules([['finite_bridge', 'workers_finite_conformance', {sharedHost: true}],
    ['fixture', 'workers_conformance', {adaptNextTurnScheduler: true}],
    ['async_bridge', 'connectors_workers_async_bridge', {adaptNextTurnScheduler: true}]]);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) prepareRuntimeModules();
