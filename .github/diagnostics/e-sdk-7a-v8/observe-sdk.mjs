import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {Session} from 'node:inspector';
import {appendFileSync, readFileSync} from 'node:fs';
import {promisify} from 'node:util';

if (['submit','approve'].includes(process.argv[1])) {
  const phase = process.argv[1];
  const plan = JSON.parse(readFileSync(process.env.ACTQL_LOCAL_DIAG_PLAN || '/trial/probe-plan.json'));
  const bundlePath = (process.env.ACTQL_LOCAL_DIAG_CONSUMER || '/trial/consumer') + '/node_modules/@actql/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
  const digest = createHash('sha256').update(readFileSync(bundlePath)).digest('hex');
  assert.equal(digest,readFileSync(process.env.ACTQL_LOCAL_DIAG_DIGEST || '/trial/candidate-abi.sha256','utf8').trimEnd().split('\n').at(-1).split(' ')[0]);
  const event = (name, more) => appendFileSync((process.env.ACTQL_LOCAL_DIAG_OUTPUT || '/trial')+'/sdk-phases.jsonl',JSON.stringify({phase,pid:process.pid,name,...more})+'\n');
  Object.defineProperty(globalThis,'listingReportObservation',{value(name, position, issue) {
    if (issue === undefined) {
      event(name,{position});
      return;
    }
    const tags=[];
    for (let current=issue; tags.length<7 && current && typeof current==='object'; current=current._0) {
      const originalName = current.constructor?.name;
      tags.push({type:plan.issueNames[originalName] ?? originalName,tag:current.$tag ?? null});
    }
    event(name,{position,tags,stack: new Error().stack?.split('\n').slice(2,8)});
  }});
  event('observer-start',{});
  const session = new Session();
  session.connect();
  const post = promisify(session.post).bind(session);
  session.on('Debugger.scriptParsed', ({params}) => {
    if (params.url.endsWith('client_values_host_abi/client_values_host_abi.js')) {
      event('candidate-loaded',{});
    }
  });
  await post('Debugger.enable');
  for (const point of plan.markers) {
    await post('Debugger.setBreakpointByUrl',{
      urlRegex:'client_values_host_abi/client_values_host_abi\\.js$',
      lineNumber:point.generatedLine,
      columnNumber:point.column,
      condition:`(globalThis.listingReportObservation(${JSON.stringify(point.name)},${point.column},${point.detail}),false)`,
    });
  }
}
