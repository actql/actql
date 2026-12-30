import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

const sha = text => createHash('sha256').update(text).digest('hex');
// These offsets address only the verified packed ABI. Their values are closed
// numeric tags from the existing result and return branches.
const checks = readFileSync(new URL('./guard-locations.jsonl', import.meta.url),
  'utf8').trim().split('\n').map(line => JSON.parse(line));
const capturing = process.env.ACTQL_TEST_LISTING256_APPROVE === '1' &&
  process.argv[1]?.endsWith('/model-resume-public-process.mjs');
if (capturing || process.argv.includes('--validate-only')) {
  const root = process.env.ACTQL_TEST_LISTING256_DIAGNOSTIC_ROOT;
  assert.ok(root);
  const verified = JSON.parse(readFileSync(join(root, 'verified.json'), 'utf8'));
  assert.equal(verified.sourceSha, 'ab6dbd09c85d5be9c6ee73a21d4a617515aedc0a');
  assert.equal(verified.run, 52684573644);
  assert.equal(verified.attempt, 1);
  const packedFile = realpathSync(capturing
    ? 'node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js'
    : join(root, 'packed-abi.js'));
  const packed = readFileSync(packedFile, 'utf8');
  const digest = sha(packed);
  assert.equal(digest, verified.packedAbiSha256);
  const packedLines = packed.split('\n');
  const points = checks.map(position => {
    const {name, anchor} = position;
    const line = packedLines[position.line];
    const whitespace = /^\s{0,2}/u.exec(line.slice(position.column))[0].length;
    const column = position.column + whitespace;
    assert.equal(line.slice(column, column + anchor.length), anchor, name);
    return {...position, column};
  });

  if (capturing) {
    const url = pathToFileURL(packedFile).href;
    const vmPrefix = '"use strict";(()=>{';
    const trailer = /;export\{([\w$]+) as instantiate\};\s*$/u.exec(packed);
    assert.ok(trailer, 'Missing installed ABI export');
    const vmDigest = sha(vmPrefix + packed.slice(0, trailer.index) + ';return ' + trailer[1] + ';})()');
    const session = new Session();
    const observations = [];
    const attached = [];
    const key = 'actql.test.listing256.closed-guards';
    const names = new Set(points.map(point => point.name));
    const normalize = value => typeof value === 'bigint' ? BigInt.asIntN(64, value).toString() : value;
    const scalar = value => value === undefined || value === null || typeof value === 'boolean' ||
      Number.isSafeInteger(value) || typeof value === 'string' && /^-?[0-9]{1,20}$/u.test(value);
    Object.defineProperty(globalThis, Symbol.for(key), {
      value(name, fact) {
        const numbers = Array.isArray(fact) && fact.length <= 20 ? fact.map(normalize) : null;
        if (observations.length < 24 && names.has(name) &&
          !observations.some(item => item.name === name) &&
          (typeof fact === 'boolean' || numbers?.every(scalar))) {
          observations.push({name, fact: numbers ?? fact});
        }
      },
    });
    session.connect();
    session.on('Debugger.scriptParsed', ({params}) => {
      if (params.url !== url) return;
      session.post('Debugger.getScriptSource', {scriptId: params.scriptId}, (error, script) => {
        if (error) return;
        const actual = sha(script.scriptSource);
        if (actual !== digest && actual !== vmDigest) return;
        for (const point of points) {
          const lineNumber = point.line;
          const columnNumber = point.column + (lineNumber === 0 && actual === vmDigest ? vmPrefix.length : 0);
          const condition = `(globalThis[Symbol.for(${JSON.stringify(key)})](${JSON.stringify(point.name)},${point.expression}),false)`;
          session.post('Debugger.setBreakpoint', {
            location: {scriptId: params.scriptId, lineNumber, columnNumber}, condition,
          }, (failure, reply) => {
            if (!failure && reply.actualLocation.lineNumber === lineNumber &&
              reply.actualLocation.columnNumber >= columnNumber &&
              reply.actualLocation.columnNumber <= columnNumber + point.anchor.length) attached.push(point.name);
          });
        }
      });
    });
    process.once('exit', status => {
      if (status !== 0) writeSync(2, `LISTING256_GUARDS ${JSON.stringify({attached, observations})}\n`);
      session.disconnect();
    });
    await new Promise((resolve, reject) => session.post('Debugger.enable', error => error ? reject(error) : resolve()));
  } else {
    console.log(JSON.stringify({validated: points.length, head: verified.sourceSha, packedDigest: digest}));
  }
}
