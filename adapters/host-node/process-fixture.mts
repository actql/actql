import {processRuntime} from './process-channel-test-fixture.mjs';
import { serveManagedExecution } from './worker-channel.mjs';

type FixtureRequest = {command?: unknown; value?: unknown};
serveManagedExecution(async (request, signal, context) => {
  switch ((request as FixtureRequest).command) {
    case 'echo': return { value: (request as FixtureRequest).value, pid: process.pid };
    case 'host-call': return {value: await context.callHost((request as FixtureRequest).value), pid: process.pid};
    case 'host-caught':
      try { await context.callHost((request as FixtureRequest).value); return {failed: false}; }
      catch { return {failed: true}; }
    case 'undefined-failure': return Promise.reject();
    case 'crash': process.exit(9); break;
    case 'hang': return new Promise(() => { setInterval(() => {}, 1000); });
    case 'wait': return new Promise((resolve, reject) => {
      const timer = setTimeout(() => resolve({ finished: true }), 10000);
      signal.addEventListener('abort', () => { clearTimeout(timer); reject(signal.reason); }, { once: true });
    });
    default: throw Error('Unsupported test command');
  }
}, { maxBytes: 4096, maxNodes: 100, maxDepth: 10 }, processRuntime);
