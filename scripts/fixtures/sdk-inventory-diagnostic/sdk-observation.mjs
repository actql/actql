import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';

const [official, raw, packed, output] = process.argv.slice(2);
const require = createRequire(resolve(official, 'package.json'));
const {transformSync} = require('esbuild');
const {decode} = require('@jridgewell/sourcemap-codec');
const {adaptSharedHostRuntime} = await import(pathToFileURL(resolve(official, 'adapters/workers/moon-runtime.mjs')));
const digest = value => createHash('sha256').update(value).digest('hex');
const linked = readFileSync(raw);
assert.equal(digest(linked), '99c55f8560147e21fdb520d7316feba9ed1c6c412f2a46798400117a34a832cb');
const source = adaptSharedHostRuntime(linked.toString('utf8'));
const {code, map} = transformSync(source, {loader: 'js', format: 'esm', target: 'node22',
  minify: true, legalComments: 'inline', sourcemap: 'external', sourcefile: 'original.mjs', sourcesContent: false});
const expected = '508a80dd4bcbf3903a7fe7ee1203e56b324473bc3697c882a0e04d857531dce8';
assert.equal(digest(readFileSync(packed)), expected);
assert.equal(digest(code), expected);
const lines = source.split('\n');
const compiled = code.split('\n');
const mappings = decode(JSON.parse(map).mappings);
const intervals = [
  ['installed__local__file__effect__issue', 'effect_issue', 3],
  ['finish__project__file__content', 'finish_file_capture'],
  ['read__project__file__contentN16_2aasync__driverS682426', 'read_file_capture'],
];
const observations = intervals.map(([name, stage, parameterCount]) => {
  const line = lines.findIndex(text => new RegExp('^function \\w+' + name + '\\(').test(text));
  assert(line > 0, name);
  const parameterStart = lines[line].indexOf('(') + 1;
  for (const [lineNumber, entries] of mappings.entries()) {
    const entry = entries.find(segment => segment[2] === line && segment[3] === parameterStart);
    if (!entry) continue;
    const [column] = entry;
    const parameters = /^([\w$]+(?:,[\w$]+)*)\)\{/.exec(compiled[lineNumber].slice(column));
    if (!parameters) continue;
    const names = parameters[1].split(',');
    if (parameterCount !== undefined) assert.equal(names.length, parameterCount);
    return {stage, lineNumber, columnNumber: column + parameters[0].length,
      parameters: parameterCount === undefined ? [] : names};
  }
  throw new Error('No exact original mapping for ' + name);
});
const tags = type => Object.fromEntries([...source.matchAll(
  new RegExp('^\\w+' + type + '\\d+([A-Z]\\w+)\\.prototype\\.\\$tag = (\\d+);', 'gm'))]
  .map(match => [match[2], match[1]]));
const linesFromMapper = lines.slice(lines.findIndex(line => /^function \w+installed__local__file__effect__issue\(/.test(line)));
const end = linesFromMapper.findIndex((line, index) => index > 0 && line.startsWith('function '));
const sourceTags = Object.fromEntries([...linesFromMapper.slice(0, end).join('\n')
  .matchAll(/case (\d+): \{\s+const _([A-Za-z][A-Za-z0-9]*)(?:\$\d+)? = original;/g)]
  .map(match => [match[1], match[2]]));
writeFileSync(output, JSON.stringify({expected, observations, sourceTags,
  proposalTags: tags('NativeLocalEffectProposalIssue')}, null, 2) + '\n', {flag: 'wx'});
