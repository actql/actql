import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {closeSync, openSync, readFileSync, realpathSync, writeSync} from 'node:fs';
import {channel} from 'node:diagnostics_channel';
import {Session} from 'node:inspector';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

export function observeRv17Returns(componentPath, map, record) {
  const component = realpathSync(componentPath);
  const bytes = readFileSync(component);
  assert.equal(createHash('sha256').update(bytes).digest('hex'), map.sha256);
  const url = pathToFileURL(component).href;
  const session = new Session();
  session.connect();
  const breakpoints = new Map();
  const previous = new Map();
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
  function tags(value) {
    const chain = [];
    for (let remaining = 4; value?.objectId && remaining > 0; remaining--) {
      const {result: properties} = post('Runtime.getProperties', {
        objectId: value.objectId, ownProperties: true,
      });
      const tag = properties.find(property => property.name === '$tag')?.value?.value;
      chain.push({kind: value.className, tag: typeof tag === 'number' ? tag : undefined});
      value = properties.find(property => property.name === '_0')?.value;
    }
    return chain;
  }
  function event(label, phase, chain) {
    record({label, phase, atMs: Date.now(), elapsedMs: Number(process.hrtime.bigint() - started) / 1e6, tags: chain});
  }

  session.on('Debugger.scriptParsed', ({params}) => {
    if (params.url !== url) return;
    for (const point of map.points) {
      // The general scheduler can yield repeatedly during the earlier HTTP
      // work. Observe its returns without adding a second pause per turn.
      const positions = point.label === 'advance-model' ? point.returns :
        [point.entry, ...point.returns];
      for (const position of positions) {
        const {breakpointId} = post('Debugger.setBreakpoint', {
          location: {...position, scriptId: params.scriptId},
        });
        breakpoints.set(breakpointId, {label: point.label, entry: position === point.entry});
      }
    }
    event('component', 'attached');
  });
  session.on('Debugger.paused', ({params}) => {
    const point = params.hitBreakpoints?.map(id => breakpoints.get(id)).find(Boolean);
    if (!point) return;
    try {
      if (point.entry) {
        event(point.label, 'entry');
      } else {
        const chain = tags(params.callFrames[0]?.returnValue);
        if (point.label === 'advance-model') {
          const signature = JSON.stringify(chain);
          if (previous.get(point.label) === signature) return;
          previous.set(point.label, signature);
        }
        event(point.label, 'return', chain);
      }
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
  const stages = [
    ['undici:request:create', 'post'],
    ['undici:request:headers', 'response-headers'],
    ['undici:request:trailers', 'response-body-complete'],
    ['undici:request:error', 'transport-error'],
  ].map(([name, phase]) => {
    const service = channel(name);
    const handler = ({request}) => {
      if (request?.method !== 'POST' || request.path !== '/v1/chat/completions') return;
      record({label: 'physical-http', phase, atMs: Date.now()});
    };
    service.subscribe(handler);
    return {service, handler};
  });
  process.once('exit', () => {
    for (const {service, handler} of stages) service.unsubscribe(handler);
    disconnect();
    closeSync(fd);
  });
}
