import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session, type Debugger} from 'node:inspector';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';

function sha256(source: string) {
  return createHash('sha256').update(source).digest('hex');
}

function verifiedSource(file: string, expected: string | undefined) {
  assert.match(expected ?? '', /^[0-9a-f]{64}$/u, 'Provide the SHA-256 from the admitted distribution');
  const source = readFileSync(file, 'utf8');
  assert.equal(sha256(source), expected, 'The observer must use the admitted ABI bytes');
  return source;
}

const rawFile = process.env.ACTQL_TEST_STORE_SPLIT_RAW_ABI;
assert(rawFile, 'Provide the original Runtime artifact ABI for its closed error names');
const raw = verifiedSource(rawFile, process.env.ACTQL_TEST_STORE_SPLIT_RAW_SHA256);
const packedFile = realpathSync(resolve(
  'node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
));
const packedDigest = process.env.ACTQL_TEST_STORE_SPLIT_PACKED_SHA256;
const packed = verifiedSource(packedFile, packedDigest);
const url = pathToFileURL(packedFile).href;

// MoonBit erases constructor names in the packed ABI. Only the original
// compiler's Error tags are comparable across the two artifacts.
const closedNames = new Map<number, string>();
const ambiguous = new Set<number>();
let authorityTag: number | undefined;
for (const [_, type, variant, printedTag] of raw.matchAll(
  /^_M0DTPC15error5Error\d+[\w$]*_2e([A-Z][\w]*)_2e([A-Z][\w]*)\.prototype\.\$tag = (\d+);/gmu,
)) {
  const tag = Number(printedTag);
  const name = `${type}.${variant}`;
  if (closedNames.has(tag) && closedNames.get(tag) !== name) ambiguous.add(tag);
  closedNames.set(tag, name);
  if (name === 'NativeLocalDirectFileEffectIssue.Authority') authorityTag = tag;
}
assert(authorityTag !== undefined);

const classifier = /function [\w$]+file__effect__terminal__failure_2einner\(issue, resumed\) \{/u.exec(raw);
assert(classifier);
const entry = /switch \(issue\.\$tag\) \{\s*case (\d+): \{\s*const _Authority = issue;\s*const (\w+) = _Authority\._0;\s*if \(\2\.\$tag === (\d+)\)/u
  .exec(raw.slice(classifier.index, classifier.index + 2400));
assert(entry && Number(entry[1]) === authorityTag);
const packedEntry = new RegExp(String.raw`switch\(([\w$]+)\.\$tag\)\{case ${authorityTag}:\{if\(\1\._0\.\$tag===${entry[3]}\)`, 'gu');
const occurrences = [...packed.matchAll(packedEntry)];
assert.equal(occurrences.length, 1, 'Identify one packed receiver before exercising the case');
const [{index: offset, 1: argument}] = occurrences;
const lineNumber = packed.slice(0, offset).split('\n').length - 1;
const columnNumber = offset - packed.lastIndexOf('\n', offset) - 1;

const observer = new Session();
const resolved = new Set<string>();
let breakpointId: string | undefined;
let verifiedLoadedBytes = false;
let firstTag: number | undefined;
let emitted = false;
function emitObservation() {
  if (emitted) return;
  const available = verifiedLoadedBytes && breakpointId !== undefined && resolved.has(breakpointId);
  const closedType = available && firstTag !== undefined && !ambiguous.has(firstTag)
    ? closedNames.get(firstTag) : undefined;
  writeSync(2, `STORE_FIRST_FAILURE ${JSON.stringify({available, closedType})}\n`);
  emitted = true;
}
const capture = Symbol.for('actql.test.project-file-store-split-error');
Object.defineProperty(globalThis, capture, {value(tag: unknown) {
  if (firstTag === undefined && verifiedLoadedBytes && typeof tag === 'number' && Number.isSafeInteger(tag)) {
    firstTag = tag;
    emitObservation();
  }
}});
observer.connect();
observer.on('Debugger.scriptParsed', ({params}) => {
  if (params.url !== url) return;
  observer.post('Debugger.getScriptSource', {scriptId: params.scriptId}, (error, script) => {
    verifiedLoadedBytes = !error && sha256(script.scriptSource) === packedDigest;
  });
});
observer.on('Debugger.breakpointResolved', ({params}) => {
  if (params.location.lineNumber === lineNumber &&
      params.location.columnNumber === columnNumber + 'switch('.length + argument.length + 1) {
    resolved.add(params.breakpointId);
  }
});
process.once('exit', () => {
  emitObservation();
  observer.disconnect();
});
await new Promise<void>((done, fail) => observer.post('Debugger.enable', error => error ? fail(error) : done()));
const breakpoint = await new Promise<Debugger.SetBreakpointByUrlReturnType>((done, fail) => {
  observer.post('Debugger.setBreakpointByUrl', {url, lineNumber, columnNumber,
    condition: `(globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(capture))})](${argument}?.$tag), false)`,
  }, (error, result) => error ? fail(error) : done(result));
});
breakpointId = breakpoint.breakpointId;
for (const location of breakpoint.locations) {
  if (location.lineNumber === lineNumber &&
      location.columnNumber === columnNumber + 'switch('.length + argument.length + 1) resolved.add(breakpointId);
}
