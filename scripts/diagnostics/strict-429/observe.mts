import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {appendFileSync, readFileSync, realpathSync} from 'node:fs';
import {Session} from 'node:inspector';
import {createRequire} from 'node:module';
import {basename, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {types} from 'node:util';

const {ACTQL_MODEL_TERMINAL_ATTACHMENT: attachment, ACTQL_MODEL_TERMINAL_PLAN: planFile,
  ACTQL_MODEL_TERMINAL_OUTPUT: output} = process.env;
if (!attachment) {
  assert.equal(basename(process.argv[1]), 'effect-run.mjs');
  assert.deepEqual(process.argv.slice(2), ['model-answer']);
  assert.equal(process.env.PACKED_RCE_TRANSPORT, 'local');
  assert.equal(process.env.PACKED_MODEL_APPROVAL, '1');
  assert.equal(process.env.PACKED_MODEL_RESPONSE_TERMINAL, 'infer-rate-limit-pure');
  assert.equal(process.env.PACKED_MODEL_RATE_LIMIT, '1');
  assert(output);
  const preload = '--import ' + fileURLToPath(import.meta.url);
  const options = process.env.NODE_OPTIONS;
  if (options === preload) delete process.env.NODE_OPTIONS;
  else {
    assert(options?.endsWith(' ' + preload));
    process.env.NODE_OPTIONS = options.slice(0, -preload.length - 1);
  }
  delete process.env.ACTQL_MODEL_TERMINAL_PLAN;
  delete process.env.ACTQL_MODEL_TERMINAL_OUTPUT;
}
assert(planFile);
const plan = JSON.parse(readFileSync(planFile, 'utf8'));
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const installed = resolve('node_modules/@actql/local-node');
const packed = realpathSync(resolve(installed, '_build/js/release/build/client_values_host_abi/client_values_host_abi.js'));
assert.equal(digest(readFileSync(packed)), plan.packedSha256);
const url = pathToFileURL(packed).href;
const key = 'actql.test.model-terminal-observation';
const selected = new Map(plan.locations.map(location => [location.stage, location]));
const seen = new Set();
let form;

function property(value, name) {
  if ((typeof value !== 'object' && typeof value !== 'function') || value === null || types.isProxy(value)) return;
  const descriptor = Object.getOwnPropertyDescriptor(value, name);
  return descriptor && 'value' in descriptor ? descriptor.value : undefined;
}

function closed(value, family, depth = 0) {
  if (typeof value !== 'object' || value === null || types.isProxy(value) || depth >= 5) return;
  const prototype = Object.getPrototypeOf(value);
  const tag = property(value, '$tag') ?? property(prototype, '$tag');
  if (!Number.isInteger(tag) || tag < 0 || tag >= 65536) return;
  const ctor = property(property(prototype, 'constructor'), 'name');
  const type = plan.names[ctor] ?? plan.tags[family]?.[tag];
  const children = ['_0', '_1', '_2'].map(name => closed(property(value, name), undefined, depth + 1)).filter(Boolean);
  return {tag, ...(type === undefined ? {} : {type}), ...(children.length ? {children} : {})};
}

Object.defineProperty(globalThis, Symbol.for(key), {value(stage, value) {
  if (!form || attachment || seen.size >= 32) return;
  const kind = selected.get(stage)?.kind;
  const fact = {stage};
  if (kind === 'bool' || kind === 'ack') {
    if (typeof value === 'boolean') fact.acknowledged = value;
  } else if (kind === 'present') {
    fact.pending = value !== undefined;
  } else if (kind === 'journal-result') {
    const type = closed(value)?.tag;
    if (type === 0) fact.issue = closed(property(value, '_0'), 'NativeClientRunJournalIssue');
    if (type === 1) fact.returned = true;
  } else if (kind === 'result') {
    const type = closed(value)?.tag;
    if (type === 0) fact.issue = closed(property(value, '_0'), 'InstalledLocalRuntimeIssue');
    if (type === 1) fact.returned = true;
  } else if (kind !== 'stage') {
    fact.issue = closed(value, kind);
  }
  const signature = JSON.stringify(fact);
  if (seen.has(signature)) return;
  seen.add(signature);
  appendFileSync(output, JSON.stringify({pid: process.pid, utc: new Date().toISOString(), ...fact}) + '\n');
}});

const session = new Session();
const breakpoints = new Map();
const resolved = new Map();
session.connect();
session.on('Debugger.scriptParsed', ({params}) => {
  if (params.url !== url) return;
  session.post('Debugger.getScriptSource', {scriptId: params.scriptId}, (error, result) => {
    if (error) return;
    const hash = digest(result.scriptSource);
    if (hash === plan.packedSha256) form = 'packed';
    if (hash === plan.wrappedSha256) form = 'installed-wrapper';
  });
});
session.on('Debugger.breakpointResolved', ({params}) => resolved.set(params.breakpointId, params.location));
const post = (method, params = {}) => new Promise((ready, failed) => {
  session.post(method, params, (error, value) => error ? failed(error) : ready(value));
});
await post('Debugger.enable');
for (const location of plan.locations) {
  const {stage, line, column, argument} = location;
  if (argument !== undefined) assert.match(argument, /^[A-Za-z_$][\w$]*$/u);
  const args = JSON.stringify(stage) + (argument === undefined ? '' : ',' + argument);
  const condition = `(globalThis[Symbol.for(${JSON.stringify(key)})](${args}),false)`;
  const {breakpointId, locations} = await post('Debugger.setBreakpointByUrl', {
    url, lineNumber: line, columnNumber: column, condition,
  });
  breakpoints.set(breakpointId, location);
  if (locations.length) resolved.set(breakpointId, locations[0]);
}

if (attachment === 'packed') {
  assert.equal(typeof createRequire(packed)(packed).instantiate, 'function');
} else if (attachment === 'installed-wrapper') {
  const {instantiateInstalledNodeHost} = await import(pathToFileURL(resolve(installed,
    'adapters/host-node/installed-host-component.mjs')));
  const component = await instantiateInstalledNodeHost();
  assert.equal(component.componentCid, 'sha256:' + plan.packedSha256);
} else {
  assert.equal(attachment, undefined);
}
if (attachment) {
  assert.equal(form, attachment);
  assert.equal(resolved.size, breakpoints.size);
  for (const [id, {stage, line, column}] of breakpoints) {
    const actual = resolved.get(id);
    assert.equal(actual.lineNumber, line, stage);
    assert(actual.columnNumber >= column && actual.columnNumber - column <= 16, stage);
  }
  assert.equal(seen.size, 0);
  console.log(JSON.stringify({form, packedSha256: plan.packedSha256, attached: resolved.size, observations: 0}));
  session.disconnect();
}
