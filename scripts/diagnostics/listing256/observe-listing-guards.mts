import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

const sha = text => createHash('sha256').update(text).digest('hex');
const locations = new Map(readFileSync(new URL('./guard-locations.jsonl', import.meta.url),
  'utf8').trim().split('\n').map(line => {
  const point = JSON.parse(line);
  return [point.originalLine, point];
}));
const checks = [
  [1969123, 'original-reference-issuer-present', 'return WNw(s,a,t,_,n,l)', 'l!==void 0'],
  [1527443, 'restore-quote-refused', 'return new $M(new TL(q))', '[q?.$tag,q?._0?.$tag]'],
  [1527487, 'restore-reservation-refused', 'return new $M(new TL(D))', '[D?.$tag,D?._0?.$tag]'],
  [1527520, 'restore-rows-refused', 'new $M(new ik_(D))', '[D?.$tag,D?._0?.$tag]'],
  [1999226, 'snapshot-refused', 'const xe=H(cq)', '[Oe?._0?.$tag,Oe?._0?._0?.$tag]'],
  [1999235, 'restored-input-unavailable', 'const Ne=H(cq)', 'true'],
  [1997083, 'restored-dag-loan-refused', 'const sn=new TMe', 'true'],
  [1997152, 'begin-original-evidence', 'const Ft=x84(Zgs', 'true'],
  [1938817, 'query-logical-wire-matches', 'if(Te.wire===we.logical)', 'Te.wire===we.logical'],
  [1938936, 'whole-logical-wire-matches', 'if(me.wire===we)', 'me.wire===we'],
  [1938539, 'begin-sealed-evidence-restore', 's=qWp(t,n,i,64', 'true'],
  [1939055, 'begin-model-source-admission', 'const r=pmw(o.occurrence', 'true'],
  [1939061, 'model-source-admission-refused', 'return new J8t(cq)', '[r?._0?.$tag]'],
  [1939080, 'compare-selected-dag-membership', 'if(va0(g,f,_,!1))', 'true'],
  [1939127, 'model-source-dag-membership-refused', 'return new J8t(cq)', 'true'],
  [1997160, 'model-source-custody-loan-refused', 'return new B5(cq)', 'true'],
];

const capturing = process.env.ACTQL_TEST_LISTING256_APPROVE === '1' &&
  process.argv[1]?.endsWith('/model-resume-public-process.mjs');
if (capturing || process.argv.includes('--validate-only')) {
  const root = process.env.ACTQL_TEST_LISTING256_DIAGNOSTIC_ROOT;
  assert.ok(root);
  const verified = JSON.parse(readFileSync(join(root, 'verified.json'), 'utf8'));
  assert.equal(verified.sourceSha, '2058e4408c298db9d0a802f528211039ad5a72b6');
  assert.equal(verified.run, 52675927454);
  assert.equal(verified.attempt, 1);
  const packedFile = realpathSync(capturing
    ? 'node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js'
    : join(root, 'packed-abi.js'));
  const packed = readFileSync(packedFile, 'utf8');
  const digest = sha(packed);
  assert.equal(digest, verified.packedAbiSha256);
  const packedLines = packed.split('\n');
  const points = checks.map(([originalLine, name, anchor, expression]) => {
    const position = locations.get(originalLine);
    assert.ok(position, name);
    const line = packedLines[position.line];
    const whitespace = /^\s{0,2}/u.exec(line.slice(position.column))[0].length;
    const column = position.column + whitespace;
    assert.equal(line.slice(column, column + anchor.length), anchor, name);
    return {name, expression, anchor, ...position, column};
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
    const validTag = tag => tag === undefined || (Number.isSafeInteger(tag) && tag >= 0 && tag <= 65535);
    Object.defineProperty(globalThis, Symbol.for(key), {
      value(name, fact) {
        if (observations.length < 24 && names.has(name) &&
          (typeof fact === 'boolean' || Array.isArray(fact) && fact.length <= 2 && fact.every(validTag))) {
          observations.push({name, fact});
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
