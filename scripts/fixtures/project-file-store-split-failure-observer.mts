import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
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
let hostTag: number | undefined;
for (const [_, type, variant, printedTag] of raw.matchAll(
  /^_M0DTPC15error5Error\d+[\w$]*_2e([A-Z][\w]*)_2e([A-Z][\w]*)\.prototype\.\$tag = (\d+);/gmu,
)) {
  const tag = Number(printedTag);
  const name = `${type}.${variant}`;
  if (closedNames.has(tag) && closedNames.get(tag) !== name) ambiguous.add(tag);
  closedNames.set(tag, name);
  if (name === 'NativeLocalDirectFileEffectIssue.Authority') authorityTag = tag;
  if (name === 'NativeLocalDirectFileEffectIssue.Host') hostTag = tag;
}
assert(authorityTag !== undefined && hostTag !== undefined);

function enumNames(pattern: RegExp) {
  const names = new Map<number, string>();
  for (const [_, spellingLength, name, tag] of raw.matchAll(pattern)) {
    assert.equal(Number(spellingLength), name.length);
    assert(!names.has(Number(tag)));
    names.set(Number(tag), name);
  }
  assert(names.size > 0, 'Resolve the closed enum from the admitted raw ABI');
  return names;
}

// These enums have independent tag spaces. Only read the managed value
// within Host and the child enum selected by that managed constructor.
const managedNames = enumNames(
  /^_M0DTP35actql5actql19client__local__host30ClientInstalledManagedRunIssue(\d+)([A-Z][A-Za-z]+)\.prototype\.\$tag = (\d+);$/gmu,
);
const preparationNames = enumNames(
  /^_M0DTP35actql5actql19physical__resources24PreparationCapacityIssue(\d+)([A-Z][A-Za-z]+)\.prototype\.\$tag = (\d+);$/gmu,
);
const resourceNames = enumNames(
  /^_M0DTP35actql5actql19physical__resources24ImportedChildLedgerIssue(\d+)([A-Z][A-Za-z]+)\.prototype\.\$tag = (\d+);$/gmu,
);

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

// The installed Local Host compiles the admitted packed bytes as a vm.Script.
// Its only transformation is to wrap the module and return the existing export.
const vmPrefix = '"use strict";(()=>{';
const tail = packed.slice(-256);
const trailer = /;export\{([\w$]+) as instantiate\};\s*$/u.exec(tail);
assert(trailer, 'Match the installed Host export');
const vmDigest = sha256(vmPrefix + packed.slice(0, packed.length - tail.length + trailer.index) +
  ';return ' + trailer[1] + ';})()');

const observer = new Session();
let verifiedBreakpoint = false;
let firstTag: number | undefined;
let managedIssue: string | undefined;
let allocationIssue: string | undefined;
let emitted = false;
function emitObservation() {
  if (emitted) return;
  const available = verifiedBreakpoint;
  const closedType = available && firstTag !== undefined && !ambiguous.has(firstTag)
    ? closedNames.get(firstTag) : undefined;
  writeSync(2, `STORE_FIRST_FAILURE ${JSON.stringify({available, closedType, managedIssue, allocationIssue})}\n`);
  emitted = true;
}
const capture = Symbol.for('actql.test.project-file-store-split-error');
Object.defineProperty(globalThis, capture, {value(tag: unknown, managedTag: unknown, allocationTag: unknown) {
  if (firstTag === undefined && verifiedBreakpoint && typeof tag === 'number' && Number.isSafeInteger(tag)) {
    firstTag = tag;
    if (tag === hostTag && typeof managedTag === 'number') {
      managedIssue = managedNames.get(managedTag);
      if (typeof allocationTag === 'number') {
        if (managedIssue === 'Preparation') allocationIssue = preparationNames.get(allocationTag);
        if (managedIssue === 'Resource') allocationIssue = resourceNames.get(allocationTag);
      }
    }
    emitObservation();
  }
}});
observer.connect();
observer.on('Debugger.scriptParsed', ({params}) => {
  if (params.url !== url) return;
  observer.post('Debugger.getScriptSource', {scriptId: params.scriptId}, (error, script) => {
    if (error) return;
    const digest = sha256(script.scriptSource);
    if (digest !== packedDigest && digest !== vmDigest) return;
    const column = columnNumber + (lineNumber === 0 && digest === vmDigest ? vmPrefix.length : 0);
    const parentTag = `${argument}?.$tag`;
    const managedTag = `${parentTag}===${hostTag}?${argument}._0?.$tag:undefined`;
    const allocationTag = `${parentTag}===${hostTag}?${argument}._0?._0?.$tag:undefined`;
    observer.post('Debugger.setBreakpoint', {
      location: {scriptId: params.scriptId, lineNumber, columnNumber: column},
      condition: `(globalThis[Symbol.for(${JSON.stringify(Symbol.keyFor(capture))})](${parentTag}, ${managedTag}, ${allocationTag}), false)`,
    }, (issue, result) => {
      if (!issue && result.actualLocation.lineNumber === lineNumber &&
          result.actualLocation.columnNumber === column + 'switch('.length + argument.length + 1) {
        verifiedBreakpoint = true;
      }
    });
  });
});
process.once('exit', () => {
  emitObservation();
  observer.disconnect();
});
await new Promise<void>((done, fail) => observer.post('Debugger.enable', error => error ? fail(error) : done()));
