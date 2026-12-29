import {channel} from 'node:diagnostics_channel';
import {appendFileSync} from 'node:fs';
import {mock} from 'node:test';

import type {Server} from 'node:https';

type Boundary =
  | 'child-start' | 'runtime-imported'
  | 'provider-listening' | 'native-adopt-start' | 'native-adopt-end'
  | 'host-open-start' | 'host-open-end' | 'https-listening'
  | 'sdk-connect-start' | 'sdk-connect-end'
  | 'answer-1-start' | 'answer-1-end' | 'answer-2-start' | 'answer-2-end'
  | 'model-request-created' | 'model-connect-start' | 'model-connected'
  | 'model-headers-sent' | 'provider-headers-received' | 'model-response-received' | 'model-original-deadline';

type TransportEvent = {
  request?: {origin?: string; path?: string};
  connectParams?: {port?: string | number};
};

const checkpointAnswerStages: ReadonlySet<string> = new Set([
  'item', 'read-entry', 'select', 'read', 'replay', 'policy-recheck',
  'reviewer-verify', 'host-grant', 'host-sign', 'host-sign-use', 'commit', 'return',
]);

// This fixture process can be stopped by its parent at any point. Write each
// closed label synchronously, with no exit handler or buffered timing report.
export function startModelBatchBoundaryTrace(file: string) {
  const start = performance.now();
  const mark = (event: Boundary) => appendFileSync(file, JSON.stringify({
    event, elapsedMs: performance.now() - start,
  }) + '\n');
  const checkpointTiming = channel('actql:test:checkpoint-answer-timing');
  const recordSpan = (message: unknown) => {
    const {stage, began, ended} = message as {stage: string; began: number; ended: number};
    if (checkpointAnswerStages.has(stage) && Number.isFinite(began) && Number.isFinite(ended) &&
      began >= start && ended >= began) {
      appendFileSync(file, JSON.stringify({
        event: 'checkpoint-answer-stage', stage, elapsedMs: ended - start, durationMs: ended - began,
      }) + '\n');
    }
  };
  mark('child-start');

  function observeProvider(server: Server, port: number) {
    const origin = `https://localhost:${port}`;
    const requests = new WeakSet<object>();
    let modelInvoked = false;
    channel('undici:request:create').subscribe(message => {
      const {request} = message as TransportEvent;
      if (request?.origin === origin && request.path === '/v1/chat/completions') {
        requests.add(request);
        modelInvoked = true;
        mark('model-request-created');
      }
    });
    for (const [name, label] of [
      ['undici:client:beforeConnect', 'model-connect-start'],
      ['undici:client:connected', 'model-connected'],
    ] as const) {
      channel(name).subscribe(message => {
        const {connectParams} = message as TransportEvent;
        if (Number(connectParams?.port) === port) mark(label);
      });
    }
    channel('undici:client:sendHeaders').subscribe(message => {
      const {request} = message as TransportEvent;
      if (request !== undefined && requests.has(request)) mark('model-headers-sent');
    });
    channel('undici:request:trailers').subscribe(message => {
      const {request} = message as TransportEvent;
      if (request !== undefined && requests.has(request)) mark('model-response-received');
    });
    server.prependListener('request', () => mark('provider-headers-received'));

    // Observe the original transport abort. Starting a second timer would
    // only show the diagnostic timer's order relative to the physical call.
    const abort = AbortController.prototype.abort;
    mock.method(AbortController.prototype, 'abort', function (this: AbortController,
      ...args: Parameters<AbortController['abort']>) {
      const [reason] = args;
      if (modelInvoked && typeof reason === 'object' && reason !== null &&
          'code' in reason && reason.code === 'UndiciOriginalCallTimeout') {
        mark('model-original-deadline');
      }
      return Reflect.apply(abort, this, args);
    });
    mark('provider-listening');
  }

  return {mark(event: Boundary) {
    if (event === 'answer-2-start') checkpointTiming.subscribe(recordSpan);
    if (event === 'answer-2-end') checkpointTiming.unsubscribe(recordSpan);
    mark(event);
  }, observeProvider};
}
