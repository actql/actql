const {Session} = require('node:inspector');
const {readFileSync} = require('node:fs');

if (process.argv[1] === 'submit') {
  const plan = JSON.parse(readFileSync(process.env.ACTQL_TABLE111_SDK_PROBES, 'utf8'));
  const session = new Session();
  session.connect();
  const urlRegex = '/client_values_host_abi/client_values_host_abi\\.js$';
  const first = new Set();
  const arm = new Map();
  function report(body) {
    process.stderr.write('ACTQL_TABLE111_SDK ' + JSON.stringify({pid: process.pid, ...body}) + '\n');
  }
  session.post('Debugger.enable');
  for (const {stage, lineNumber, columnNumber, parameters} of plan.observations) {
    session.post('Debugger.setBreakpointByUrl', {urlRegex, lineNumber, columnNumber}, (error, result) => {
      if (error) report({stage, setupError: String(error)});
      else arm.set(result.breakpointId, {stage, parameters});
    });
  }
  session.on('Debugger.paused', ({params}) => {
    for (const id of params.hitBreakpoints) {
      const probe = arm.get(id);
      if (!probe || first.has(id)) continue;
      first.add(id);
      const {stage, parameters} = probe;
      if (!parameters.length) {
        report({stage, atMs: performance.now()});
      } else {
        const expression = '[' + parameters.map(name =>
          '[' + [name + '?.$tag', name + '?._0?.$tag', name + '?._0?._0?.$tag'].join(',') + ']').join(',') + ']';
        session.post('Debugger.evaluateOnCallFrame', {callFrameId: params.callFrames[0].callFrameId,
          expression, returnByValue: true}, (error, result) => {
          const tags = result?.result?.value;
          report({stage, closedTags: tags, original: plan.sourceTags[tags?.[0]?.[0]],
            proposal: plan.proposalTags[tags?.[1]?.[0]], ...(error && {observationError: String(error)})});
        });
      }
      session.post('Debugger.removeBreakpoint', {breakpointId: id});
    }
    session.post('Debugger.resume');
  });
  report({stage: 'attached'});
}
