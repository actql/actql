const {createHash} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {Session} = require('node:inspector');
const {fileURLToPath} = require('node:url');
const assert = require('node:assert/strict');

function locateUnreachableReturn(source) {
  const name = String.raw`[\w$]+`;
  const start = new RegExp(
    String.raw`function ${name}\([^)]*\)\{if\(${name}\.max_entries<0\|\|!${name}&&` +
    String.raw`${name}\.max_entries>4096\|\|${name}\.max_total_bytes<1\|\|!${name}&&` +
    String.raw`${name}\.max_total_bytes>16777216`, 'gu',
  );
  const [validator, duplicate] = source.matchAll(start);
  if (!validator || duplicate) return;
  const startIndex = validator.index;
  const endIndex = source.indexOf('function ', startIndex + validator[0].length);
  const body = source.slice(startIndex, endIndex);
  const finish = new RegExp(
    String.raw`const (${name})=(${name})\.len,(${name})=\2\.buf;let ${name}=0;for\(;;\)\{` +
    String.raw`const ${name}=${name};if\(${name}<\1\)\{const (${name})=\3\[${name}\];` +
    String.raw`if\(!${name}\(${name},1\)\)return ${name};if\(\4!==2\)return ${name};`, 'gu',
  );
  const [walk, duplicateWalk] = body.matchAll(finish);
  if (!walk || duplicateWalk) return;
  const marker = walk[0].lastIndexOf('return ');
  return {
    offset: startIndex + walk.index + marker,
    length: walk[0].length - marker,
    count: walk[1],
    colors: walk[3],
  };
}

function setProbe(session, scriptId, source, marker, callback) {
  const prefix = source.slice(0, marker.offset);
  const lineNumber = prefix.split('\n').length - 1;
  const columnNumber = prefix.length - prefix.lastIndexOf('\n') - 1;
  session.post('Debugger.setBreakpoint', {location: {scriptId, lineNumber, columnNumber}},
    (error, result) => {
      assert.ifError(error);
      const location = result.actualLocation;
      assert.equal(location.lineNumber, lineNumber);
      assert(location.columnNumber >= columnNumber &&
        location.columnNumber < columnNumber + marker.length, 'Debugger moved outside the scalar observation');
      callback(result.breakpointId);
    });
}

module.exports = {locateUnreachableReturn};

if (process.argv[1] === 'submit') {
  const cohort = JSON.parse(readFileSync(process.env.ACTQL_TABLE111_INSTALLED_COHORT, 'utf8'));
  const session = new Session();
  let probe;
  let unreachable;
  session.connect();
  session.on('Debugger.scriptParsed', ({params}) => {
    if (!params.url.endsWith('/client_values_host_abi/client_values_host_abi.js')) return;
    const source = readFileSync(fileURLToPath(params.url), 'utf8');
    assert.equal(createHash('sha256').update(source).digest('hex'), cohort.nodeAbiSha256);
    const markers = [...source.matchAll(/Object\.freeze\(\{actqlInventoryDiagnostic:([\w$]+)\}\)/gu)];
    assert.equal(markers.length, 1, 'Missing or duplicate generated inventory observer');
    const [match] = markers;
    setProbe(session, params.scriptId, source, {offset: match.index, length: match[0].length}, id => {
      probe = {id, wire: match[1]};
    });
    const graph = locateUnreachableReturn(source);
    if (graph) {
      setProbe(session, params.scriptId, source, graph, id => {
        unreachable = {...graph, id};
      });
    }
  });
  session.on('Debugger.paused', ({params}) => {
    if (probe && params.hitBreakpoints.includes(probe.id)) {
      session.post('Debugger.evaluateOnCallFrame', {callFrameId: params.callFrames[0].callFrameId,
        expression: probe.wire, returnByValue: true}, (error, result) => {
        assert.ifError(error);
        const value = JSON.parse(result.result.value);
        const allowed = ['stage', 'closedType', 'managed', 'entries', 'wires', 'roots',
          'retainedRemaining', 'executionRemaining'];
        const record = Object.fromEntries(allowed.filter(key => Object.hasOwn(value, key))
          .map(key => [key, value[key]]));
        process.stderr.write('ACTQL_EFFECT_INVENTORY_DIAGNOSTIC ' + JSON.stringify(record) + '\n');
      });
    }
    if (unreachable && params.hitBreakpoints.includes(unreachable.id)) {
      const {colors, count} = unreachable;
      session.post('Debugger.evaluateOnCallFrame', {
        callFrameId: params.callFrames[0].callFrameId, returnByValue: true,
        expression: `(() => { let unused = 0; for (let i = 0; i < ${count}; i++) if (${colors}[i] !== 2) unused++; return unused; })()`,
      }, (error, result) => {
        assert.ifError(error);
        const number = result.result.value;
        assert(Number.isSafeInteger(number) && number > 0);
        process.stderr.write('ACTQL_EFFECT_INVENTORY_DIAGNOSTIC ' + JSON.stringify({
          stage: 'dependency_reachability', closedType: 'UnusedDependency', unreachable: number,
        }) + '\n');
      });
    }
    session.post('Debugger.resume');
  });
  session.post('Debugger.enable');
}
