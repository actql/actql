import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync, readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
import {registerHooks} from 'node:module';
import {resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const fixtureRoot = process.env.ACTQL_TEST_LISTING256_FIXTURE_ROOT;
if (fixtureRoot) registerHooks({resolve(specifier, context, next) {
  if (context.parentURL?.startsWith('file:') && /^(?:\.{1,2}\/|file:)/u.test(specifier) &&
      specifier.endsWith('.mjs')) {
    const file = fileURLToPath(new URL(specifier, context.parentURL));
    const typed = file.slice(0, -4) + '.mts';
    if (file.startsWith(resolve(fixtureRoot) + '/') && !file.includes('/node_modules/') &&
        !existsSync(file) && existsSync(typed)) return next(pathToFileURL(typed).href, context);
  }
  return next(specifier, context);
}});

export function locateReturn(packed, raw) {
  const rawDriver = /function [\w$]+drive__original__model__targetN[\w$]+\(_state\) \{/u.exec(raw);
  assert(rawDriver, 'Missing original Model driver');
  const original = raw.slice(rawDriver.index, rawDriver.index + 20_000);
  assert(original.includes('const published = _State_1._7;'));
  assert(original.includes('const driven = _State_1._6;'));
  assert(/const closed = [^\n]+Submission\(issue\)\);/u.test(original));
  // Check the same ordered state fields before the existing combined result.
  const identifier = '[A-Za-z_$][\\w$]*';
  const fields = new RegExp(String.raw`const (?<state>${identifier})=${identifier},${identifier}=\k<state>\._9,${identifier}=\k<state>\._8,(?<published>${identifier})=\k<state>\._7,(?<driven>${identifier})=\k<state>\._6,${identifier}=\k<state>\._5,${identifier}=\k<state>\._4,${identifier}=\k<state>\._3,(?<submission>${identifier})=\k<state>\._2,${identifier}=\k<state>\._1,(?<returned>${identifier})=\k<state>\._0,(?<closed>${identifier})=${identifier}\(\k<returned>,${identifier}=>new ${identifier}\(${identifier}\)\);let ${identifier};${identifier}:\{${identifier}:\{(?<boundary>if\(\k<closed>\.\$tag===1\)if\(\k<submission>\.model\.acknowledged_capacity_failure\))`, 'gu');
  const matches = [...packed.matchAll(fields)];
  assert.equal(matches.length, 1, 'Expected one original Model result join');
  const {published, driven, closed, boundary} = matches[0].groups;
  const offset = matches[0].index + matches[0][0].indexOf(boundary);
  return {offset, fields: [driven, published, closed]};
}

function sha256(bytes) { return createHash('sha256').update(bytes).digest('hex'); }
function verified(path, digest) {
  assert.match(digest ?? '', /^[0-9a-f]{64}$/u);
  const source = readFileSync(path, 'utf8');
  assert.equal(sha256(source), digest);
  return source;
}

if (process.env.ACTQL_TEST_LISTING256_APPROVE === '1' &&
    process.argv[1]?.endsWith('/model-resume-public-process.mjs')) {
  const packedFile = realpathSync('node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js');
  const digest = process.env.ACTQL_TEST_LISTING256_PACKED_SHA256;
  const packed = verified(packedFile, digest);
  const raw = verified(process.env.ACTQL_TEST_LISTING256_RAW_ABI, process.env.ACTQL_TEST_LISTING256_RAW_SHA256);
  const {offset, fields} = locateReturn(packed, raw);
  const url = pathToFileURL(packedFile).href;
  const vmPrefix = '"use strict";(()=>{';
  const trailer = /;export\{([\w$]+) as instantiate\};\s*$/u.exec(packed);
  assert(trailer, 'Missing installed ABI export');
  const vmDigest = sha256(vmPrefix + packed.slice(0, trailer.index) + ';return ' + trailer[1] + ';})()');
  const lineNumber = packed.slice(0, offset).split('\n').length - 1;
  const column = offset - packed.lastIndexOf('\n', offset) - 1;
  function tagChain(expression) {
    const tags = [];
    for (let depth = 0; depth < 6; depth++) {
      tags.push(`${expression}?.$tag`);
      expression += '?._0';
    }
    return `[${tags.join(',')}]`;
  }
  const observerKey = 'actql.test.listing256.original-model-return';
  let armed = false;
  let stages;
  Object.defineProperty(globalThis, Symbol.for(observerKey), {value(driven, published, closed) {
    if (!armed || stages || [driven, published, closed].every(tags => tags[0] === 1)) return;
    if (![driven, published, closed].every(tags => tags.every(tag => tag === undefined ||
      (Number.isSafeInteger(tag) && tag >= 0 && tag <= 65535)))) return;
    stages = {driven, published, closed};
  }});
  const session = new Session();
  session.connect();
  session.on('Debugger.scriptParsed', ({params}) => {
    if (params.url !== url) return;
    session.post('Debugger.getScriptSource', {scriptId: params.scriptId}, (error, result) => {
      if (error) return;
      const observed = sha256(result.scriptSource);
      if (observed !== digest && observed !== vmDigest) return;
      const columnNumber = column + (lineNumber === 0 && observed === vmDigest ? vmPrefix.length : 0);
      const condition = `(globalThis[Symbol.for(${JSON.stringify(observerKey)})](${fields.map(tagChain).join(',')}), false)`;
      session.post('Debugger.setBreakpoint', {
        location: {scriptId: params.scriptId, lineNumber, columnNumber}, condition,
      }, (failure, reply) => {
        if (!failure && reply.actualLocation.lineNumber === lineNumber &&
            reply.actualLocation.columnNumber >= columnNumber &&
            reply.actualLocation.columnNumber <= columnNumber + 12) armed = true;
      });
    });
  });
  process.once('exit', status => {
    if (status !== 0) writeSync(2, `LISTING256_RETURN ${JSON.stringify({armed, stages: stages ?? null})}\n`);
    session.disconnect();
  });
  await new Promise((done, fail) => session.post('Debugger.enable', error => error ? fail(error) : done()));
}
