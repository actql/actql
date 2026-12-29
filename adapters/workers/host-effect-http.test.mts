import assert from 'node:assert/strict';
import test from 'node:test';
import {build} from 'esbuild';
import {Miniflare, convertV4MiniflareOptions} from 'miniflare';
import {checkWorkerNodeBuiltins, runtimeProfile} from './runtime.mjs';

test('the Workerd Effect port lends only the original request and returns its response', async () => {
  const {outputFiles} = await build({
    stdin: {resolveDir: import.meta.dirname, contents: `
      import {bindWorkerdEffectHttp} from './host-effect-http.mjs';
      export default {async fetch() {
        const origin = 'https://owned-effect-fixture.invalid';
        const path = '/graphql';
        const body = '{"subjectId":"I_7","body":"fixture comment"}';
        const scoped = [];
        let fetches = 0;
        const fetch = globalThis.fetch;
        globalThis.fetch = input => {fetches++; return fetch(input);};
        try {
          const host = {clientWorkerdHttp: ca => ca ? {$tag: 0, _0: 'custom CA'} : {$tag: 1, _0: 4096}};
          let completeSecret;
          const resolve = scope => {
            scoped.push(scope);
            return new Promise(done => {completeSecret = done;});
          };
          const site = bindWorkerdEffectHttp(host, resolve);
          const expires = Date.now() + 10000;
          const request = {
            origin, path, url: origin + path, body, verb: 'POST',
            grant_cid: 'sha256:' + 'e'.repeat(64), expires_at_milliseconds: expires,
            max_request_bytes: 4096, max_response_bytes: 4096, max_secret_bytes: 32,
            credential_environment: 'EFFECT_TOKEN', principal: 'reviewed-operator',
            namespace_id: 'fixture-store', environment: 'local', site_key: 'fixture-site', site_generation: 1,
            connector_registration: 'fixture', operation: 'fixture:records:create',
            headers: [], names: ['accept', 'content-type'], values: ['application/json', 'application/json'],
            response_headers: ['x-request-id'],
          };
          async function refuses(operation) {
            try {await operation();} catch {return true;}
            return false;
          }
          const invalid = [
            await refuses(() => site.prepareAdoptedCreateHttp({...request, url: origin + '/foreign'})),
            await refuses(() => site.prepareAdoptedCreateHttp({...request, ca: Uint8Array.of(1)})),
            await refuses(() => site.prepareAdoptedCreateHttp({...request, expires_at_milliseconds: 0})),
          ];
          const readClock = Date.now;
          let now = expires;
          let expiryLoans = 0;
          const expirySite = bindWorkerdEffectHttp(host, () => {
            expiryLoans++;
            now = expires;
            return 'fixture-effect-token';
          });
          async function refusal(operation) {
            try {await operation();} catch (error) {return error.code ?? error.message;}
          }
          let deadline;
          try {
            let clockReads = 0;
            Date.now = () => {clockReads++; return now;};
            const mismatch = await refusal(() => expirySite.prepareAdoptedCreateHttp({...request, url: origin + '/foreign'}));
            const mismatchClockReads = clockReads;
            const beforeLoan = await refusal(() => expirySite.prepareAdoptedCreateHttp(request));
            now = Number.MIN_SAFE_INTEGER;
            const invalidRemaining = await refusal(() => expirySite.prepareAdoptedCreateHttp(
              {...request, expires_at_milliseconds: Number.MAX_SAFE_INTEGER}));
            now = expires - 10_000;
            const invalidType = await refusal(() => expirySite.prepareAdoptedCreateHttp(
              {...request, expires_at_milliseconds: expires + 0.5}));
            const earlyLoans = expiryLoans;
            const afterLoan = await refusal(() => expirySite.prepareAdoptedCreateHttp(request));
            now = expires - 10_000;
            const invocationSite = bindWorkerdEffectHttp(host, () => 'fixture-effect-token');
            const ready = await invocationSite.prepareAdoptedCreateHttp(request);
            now = expires;
            const atInvoke = await refusal(() => ready.invoke());
            const closed = await ready.cleanup();
            deadline = {mismatch, mismatchClockReads, beforeLoan, invalidRemaining, invalidType, earlyLoans,
              afterLoan, atInvoke, closed, expiryLoans, fetches};
          } finally {Date.now = readClock;}
          const revoked = new Error('OriginalEffectNotCurrent');
          const denied = new AbortController();
          let revokedLoans = 0;
          const deniedSite = bindWorkerdEffectHttp(host, async () => {
            revokedLoans++;
            denied.abort(revoked);
            return undefined;
          }, denied.signal);
          const duringLoan = await refusal(() => deniedSite.prepareAdoptedCreateHttp(request));
          const beforeLoan = await refusal(() => deniedSite.prepareAdoptedCreateHttp(request));
          const stopped = new AbortController();
          const stoppedSite = bindWorkerdEffectHttp(host, () => 'fixture-effect-token', stopped.signal);
          const stoppedTransport = await stoppedSite.prepareAdoptedCreateHttp(request);
          stopped.abort(revoked);
          const beforeSend = await refusal(() => stoppedTransport.invoke());
          const stoppedClosed = await stoppedTransport.cleanup();
          const revocation = {duringLoan, beforeLoan, beforeSend, closed: stoppedClosed, revokedLoans, fetches};
          let commandCalls = 0;
          const missingSecret = bindWorkerdEffectHttp(host, () => undefined);
          const noFallback = await refusal(() => missingSecret.prepareAdoptedCreateHttp({
            ...request, resolve_command: () => {commandCalls++; throw new Error('UnexpectedCredentialCommand');},
          }));
          const cancelledAfterLoan = [];
          for (const mode of ['site', 'source']) {
            const source = new AbortController();
            let completeLoan;
            const loan = new Promise(done => {completeLoan = done;});
            const selected = bindWorkerdEffectHttp(host, () => loan, source.signal);
            const previousFetches = fetches;
            const pending = selected.prepareAdoptedCreateHttp(request);
            completeLoan('fixture-effect-token');
            if (mode === 'site') selected.abort();
            else queueMicrotask(() => source.abort());
            let issued = false, refusal;
            try {
              const transport = await pending;
              issued = true;
              try { await transport.invoke(); }
              finally { await transport.cleanup(); }
            } catch (error) { refusal = error.name; }
            cancelledAfterLoan.push({mode, issued, refusal, fetches: fetches - previousFetches});
          }
          const beforePrepare = {loans: scoped.length, fetches};
          const preparing = site.prepareAdoptedCreateHttp(request);
          completeSecret('fixture-effect-token');
          const transport = await preparing;
          const afterPrepare = {loans: scoped.length, fetches};
          const response = await transport.invoke();
          const reader = response.body.getReader();
          const text = new TextDecoder();
          let receipt = '';
          for (;;) {
            const next = await reader.read();
            if (next.done) break;
            receipt += text.decode(next.value, {stream: true});
          }
          receipt += text.decode();
          reader.releaseLock();
          const closed = await transport.cleanup();
          const duplicate = await refuses(() => transport.invoke());
          return Response.json({invalid, deadline, revocation, noFallback, commandCalls,
            cancelledAfterLoan, beforePrepare, afterPrepare, scoped, expires,
            status: response.status, requestId: response.headers.get('x-request-id'),
            receipt, closed, duplicate, fetches, sizing: site.effectHttpSizing});
        } finally {globalThis.fetch = fetch;}
      }};
    `},
    bundle: true, platform: 'browser', format: 'esm', write: false,
  });
  const script = outputFiles[0].text;
  checkWorkerNodeBuiltins(script);
  const visits: unknown[] = [];
  const bodies: Promise<string>[] = [];
  const runtime = new Miniflare(convertV4MiniflareOptions({
    ...runtimeProfile, modules: true, script,
    outboundService(request) {
      visits.push({url: request.url, method: request.method, authorization: request.headers.get('authorization')});
      bodies.push(request.text());
      return new Response('original fixture response', {status: 201, headers: {'x-request-id': 'fixture-receipt'}});
    },
  }));
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {signal: AbortSignal.timeout(15000)});
    assert.equal(response.status, 200, await response.clone().text());
    const {expires, ...result} = await response.json() as {expires: number} & Record<string, unknown>;
    assert.ok(Number.isSafeInteger(expires));
    assert.deepEqual(result, {
      invalid: [true, true, true], beforePrepare: {loans: 0, fetches: 0}, afterPrepare: {loans: 1, fetches: 0},
      deadline: {
        mismatch: 'ForeignInstalledEffectTransport', mismatchClockReads: 0,
        beforeLoan: 'InstalledEffectCredentialExpired', invalidRemaining: 'InstalledEffectCredentialExpired',
        invalidType: 'InstalledEffectCredentialExpired', earlyLoans: 0,
        afterLoan: 'InstalledEffectCredentialExpired', atInvoke: 'OriginalHttpExpired', closed: true, expiryLoans: 1, fetches: 0,
      },
      revocation: {
        duringLoan: 'OriginalEffectNotCurrent', beforeLoan: 'OriginalEffectNotCurrent',
        beforeSend: 'OriginalHttpUnavailable', closed: true, revokedLoans: 1, fetches: 0,
      },
      noFallback: 'RemoteCredentialSecretUnavailable', commandCalls: 0,
      cancelledAfterLoan: [
        {mode: 'site', issued: false, refusal: 'AbortError', fetches: 0},
        {mode: 'source', issued: false, refusal: 'AbortError', fetches: 0},
      ],
      scoped: [{
        principal: 'reviewed-operator', connectorRegistration: 'fixture', resourceOrigin: 'https://owned-effect-fixture.invalid',
        namespaceId: 'fixture-store', environment: 'local', siteKey: 'fixture-site', siteGeneration: 1,
        operation: 'fixture:records:create', grantCid: 'sha256:' + 'e'.repeat(64),
        secretPath: 'EFFECT_TOKEN', expiresAtMilliseconds: expires,
      }],
      status: 201, requestId: 'fixture-receipt', receipt: 'original fixture response',
      sizing: {response_header_bytes: 16_384, response_read_quantum: 16_384, max_reads: 256,
        may_use_credential_command: false},
      closed: true, duplicate: true, fetches: 1,
    });
    assert.deepEqual(visits, [{
      url: 'https://owned-effect-fixture.invalid/graphql', method: 'POST', authorization: 'Bearer fixture-effect-token',
    }]);
    assert.deepEqual(await Promise.all(bodies), ['{"subjectId":"I_7","body":"fixture comment"}']);
  } finally {await runtime.dispose();}
});
