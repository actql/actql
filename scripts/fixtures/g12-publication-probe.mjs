import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
import {pathToFileURL} from 'node:url';
import {join} from 'node:path';

const abiSha256 = 'b92153b3b07e8e6c4470e39adf53d00d53d7b4f7c36c7f5c4fde60f403df0356';
const abiMember = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';

const slotExpression = `({
  accepted:K,source:D,task:z,slot:Q,content:h.len!==0,
  stopped:i.stopped,completed:i.done?.buf?.[z]===true,
  producerLive:i.lifetimes?.buf?.[z]?.live===true,
  producerOutputPresent:i.outputs?.buf?.[z]!==undefined,
  sameOriginalSlot:i.supplied_reads?.buf?.[z]?.buf?.[Q]!==undefined&&
    j.owner?.$tag===1&&
    i.supplied_reads.buf[z].buf[Q].identity===j.owner._0.read.identity&&
    i.supplied_reads.buf[z].buf[Q].receiver===j.owner._0.read.receiver&&
    i.supplied_reads.buf[z].buf[Q].input_index===j.owner._0.read.input_index
})`;

export function observeG12Publication(filename, record) {
  const component = realpathSync(filename);
  const abi = readFileSync(component);
  assert.equal(createHash('sha256').update(abi).digest('hex'), abiSha256);
  const source = abi.toString('utf8');
  const url = pathToFileURL(component).href;
  const binderStart = source.indexOf('function _ep(t,e,n,_,i,c,o,s,a,r,l){');
  const binderEnd = source.indexOf('function myw(', binderStart + 1);
  assert(binderStart >= 0 && binderEnd > binderStart);
  const binding = source.slice(binderStart, binderEnd);
  assert.match(binding, /K=LQo\(i,Z,z\)\|\|AQo\(i,Z,z\)/u);
  const failureBranch = 'A=>new EZ(new eVn(A))';
  const directBinding = source.indexOf('tVh(_ep(r,F,G,D,L,m,h,v,o.policy,');
  assert(directBinding > binderEnd);
  const bindingFailure = source.indexOf(failureBranch, directBinding);
  assert(bindingFailure > directBinding && bindingFailure - directBinding < 200);
  const points = [
    ['source-slot', binderStart + binding.indexOf('if(!K){return new HT(Qd)}'), slotExpression],
    ['invocation', binderStart + binding.indexOf('if(!P){return new HT(Qd)}'), '({accepted:P})'],
    ['binding-refusal', bindingFailure + 'A=>'.length, '({tag:A.$tag,childTag:A._0?.$tag})'],
  ];
  assert(points.slice(0, 2).every(([,offset]) => offset > binderStart && offset < binderEnd));

  const session = new Session();
  session.connect();
  function post(method, params = {}) {
    let reply;
    session.post(method, params, (error, result) => {
      assert.ifError(error);
      reply = result;
    });
    assert(reply);
    return reply;
  }
  const active = new Map();
  const observed = new Set();
  session.on('Debugger.scriptParsed', ({params}) => {
    if (params.url !== url) return;
    for (const [label, offset, expression] of points) {
      const before = source.slice(0, offset);
      const lineNumber = before.split('\n').length - 1;
      const columnNumber = offset - before.lastIndexOf('\n') - 1;
      const {breakpointId, actualLocation} = post('Debugger.setBreakpoint', {location: {
        scriptId: params.scriptId,
        lineNumber,
        columnNumber,
      }});
      assert.equal(actualLocation.lineNumber, lineNumber);
      assert(actualLocation.columnNumber >= columnNumber && actualLocation.columnNumber - columnNumber < 18);
      active.set(breakpointId, {label, expression});
    }
    record({stage: 'attached', points: active.size});
  });
  session.on('Debugger.paused', ({params}) => {
    try {
      const point = params.hitBreakpoints?.map(id => active.get(id)).find(Boolean);
      if (!point || observed.has(point.label)) return;
      observed.add(point.label);
      const evidence = post('Debugger.evaluateOnCallFrame', {
        callFrameId: params.callFrames[0].callFrameId, expression: point.expression,
        returnByValue: true, silent: true, throwOnSideEffect: true,
      });
      record(evidence.exceptionDetails === undefined
        ? {stage: point.label, ...evidence.result.value}
        : {stage: point.label, valuesUnavailable: true});
    } finally {
      post('Debugger.resume');
    }
  });
  post('Debugger.enable');
  return () => session.disconnect();
}

if (process.argv[1]?.endsWith('/calendar-adopted-list.fixture.mjs') &&
    process.argv[2] !== 'calendar-model-cold-read') {
  const consumer = process.env.ACTQL_TEST_CALENDAR_CONSUMER;
  assert(consumer);
  const disconnect = observeG12Publication(join(consumer, 'node_modules', '@actql/local-node', abiMember),
    event => writeSync(2, 'G12_PUBLICATION ' + JSON.stringify(event) + '\n'));
  process.once('exit', disconnect);
}
