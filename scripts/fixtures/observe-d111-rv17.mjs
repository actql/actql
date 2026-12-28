import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {closeSync, openSync, readFileSync, realpathSync, writeSync} from 'node:fs';
import {Session} from 'node:inspector';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

export function observeRv17Returns(componentPath, map, record) {
  const component = realpathSync(componentPath);
  const bytes = readFileSync(component);
  assert.equal(createHash('sha256').update(bytes).digest('hex'), map.sha256);
  const point = map.points.find(({label}) => label === 'advance-model');
  assert(point);
  const url = pathToFileURL(component).href;
  const session = new Session();
  session.connect();
  const returnBreakpoints = new Set();
  let attached = false;
  let entryBreakpoint;
  let returnedFromFirstTurn = false;
  const started = process.hrtime.bigint();
  function post(method, params = {}) {
    let reply;
    session.post(method, params, (error, result) => {
      assert.ifError(error);
      reply = result;
    });
    assert(reply);
    return reply;
  }
  function isModelYield(value) {
    // These constructors are from the packaged ABI pinned by the map digest.
    if (value?.className !== 'IL' || !value.objectId) return false;
    const {result: properties} = post('Runtime.getProperties', {
      objectId: value.objectId, ownProperties: true,
    });
    return properties.find(property => property.name === '_0')?.value?.className === 'jNd';
  }
  function event(label, phase) {
    record({label, phase, atMs: Date.now(), elapsedMs: Number(process.hrtime.bigint() - started) / 1e6});
  }

  session.on('Debugger.scriptParsed', ({params}) => {
    if (attached || params.url !== url) return;
    attached = true;
    for (const position of point.returns) {
      const {breakpointId} = post('Debugger.setBreakpoint', {
        location: {...position, scriptId: params.scriptId},
      });
      returnBreakpoints.add(breakpointId);
    }
    event('component', 'attached');
  });
  session.on('Debugger.paused', ({params}) => {
    const hits = params.hitBreakpoints ?? [];
    const entered = hits.includes(entryBreakpoint);
    if (!entered && !hits.some(id => returnBreakpoints.has(id))) return;
    try {
      if (entered) {
        event(point.label, 'next-entry');
        post('Debugger.removeBreakpoint', {breakpointId: entryBreakpoint});
        entryBreakpoint = undefined;
        return;
      }
      const frame = params.callFrames[0];
      const yielded = isModelYield(frame?.returnValue);
      if (!returnedFromFirstTurn && yielded) {
        returnedFromFirstTurn = true;
        event(point.label, 'first-yield-return');
        ({breakpointId: entryBreakpoint} = post('Debugger.setBreakpoint', {
          location: {...point.entry, scriptId: frame.location.scriptId},
        }));
        return;
      }
      event(point.label, returnedFromFirstTurn
        ? (yielded ? 'next-yield-return' : 'next-other-return')
        : 'first-non-yield-return');
      for (const breakpointId of returnBreakpoints) {
        post('Debugger.removeBreakpoint', {breakpointId});
      }
      returnBreakpoints.clear();
    } finally {
      post('Debugger.resume');
    }
  });
  post('Debugger.enable');
  return () => session.disconnect();
}

const [root, transport, , , phase, inputShape] = process.argv.slice(2);
if (process.argv[1]?.endsWith('/source-multi-infer-evidence-worker.fixture.mjs') &&
    transport === 'https' && phase === 'approve-before-empty-middle-adopted' && inputShape === 'empty-middle') {
  const map = JSON.parse(readFileSync(new URL('./rv17-d111-boundaries.json', import.meta.url), 'utf8'));
  const component = join(process.cwd(), 'node_modules', '@actql', 'local-node', '_build', 'js', 'release',
    'build', 'client_values_host_abi', 'client_values_host_abi.js');
  const fd = openSync(join(root, 'rv17-cut.jsonl'), 'ax', 0o600);
  const record = event => writeSync(fd, JSON.stringify(event) + '\n');
  const disconnect = observeRv17Returns(component, map, record);
  process.once('exit', () => {
    disconnect();
    closeSync(fd);
  });
}
