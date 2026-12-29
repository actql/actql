const {createHash} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {Session} = require('node:inspector');
const {fileURLToPath} = require('node:url');
const assert = require('node:assert/strict');

if (process.argv[1] === 'submit') {
  const cohort = JSON.parse(readFileSync(process.env.ACTQL_TABLE111_INSTALLED_COHORT, 'utf8'));
  const session = new Session();
  let probe;
  session.connect();
  session.on('Debugger.scriptParsed', ({params}) => {
    if (!params.url.endsWith('/client_values_host_abi/client_values_host_abi.js')) return;
    const source = readFileSync(fileURLToPath(params.url), 'utf8');
    assert.equal(createHash('sha256').update(source).digest('hex'), cohort.nodeAbiSha256);
    const markers = [...source.matchAll(/Object\.freeze\(\{actqlInventoryDiagnostic:([\w$]+)\}\)/gu)];
    assert.equal(markers.length, 1, 'Missing or duplicate generated inventory observer');
    const [match] = markers;
    const prefix = source.slice(0, match.index);
    const lineNumber = prefix.split('\n').length - 1;
    const columnNumber = match.index - prefix.lastIndexOf('\n') - 1;
    session.post('Debugger.setBreakpoint', {location: {scriptId: params.scriptId, lineNumber, columnNumber}},
      (error, result) => {
        assert.ifError(error);
        const location = result.actualLocation;
        assert.equal(location.lineNumber, lineNumber);
        assert(location.columnNumber >= columnNumber &&
          location.columnNumber < columnNumber + match[0].length, 'Debugger moved outside the scalar observer');
        probe = {id: result.breakpointId, wire: match[1]};
      });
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
    session.post('Debugger.resume');
  });
  session.post('Debugger.enable');
}
