// Protocol-authored authenticated HTTPS peer; it proves delivery/receipt
// plumbing, not a Cloud Run commit or physical Native Checkpoint persistence.
import {createServer, type ServerOptions} from 'node:https';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import type {TLSSocket} from 'node:tls';
const hash = (wire: string) => 'sha256:' + createHash('sha256').update(wire).digest('hex');
const canonical = (value: unknown): string => value && typeof value === 'object'
  ? Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
    : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
  : JSON.stringify(value);
// Authored protocol fixture only. The Native/common admission must still
// verify this reply; generating it proves no Cloud waiting commit or approval.
export function nativeEffectCheckpointReplyFixture(wire: string, foreign = false) {
  const report = JSON.parse(wire);
  const checkpoint = JSON.parse(report.checkpoint_wire);
  if (report.version !== 'actql-remote-effect-checkpoint-report/0.1' ||
      !/^sha256:[0-9a-f]{64}$/.test(report.dispatch_request_cid ?? '') ||
      !/^sha256:[0-9a-f]{64}$/.test(checkpoint.checkpoint_cid ?? '')) {
    throw new Error('InvalidNativeEffectCheckpointFixture');
  }
  return canonical({checkpoint_cid: checkpoint.checkpoint_cid,
    dispatch_request_cid: report.dispatch_request_cid, outcome: 'accepted', reason: '',
    report_cid: foreign ? hash('other-report') : hash(wire),
    version: 'actql-remote-effect-checkpoint-reply/0.1'});
}
export async function startNativeEffectCheckpointServer({host, key, cert, ca}: Pick<ServerOptions, 'key' | 'cert' | 'ca'> & {host: string}) {
  const counts = {accepted: 0, bare: 0, foreign: 0, lost: 0};
  let original: string | undefined;
  const server = createServer({key, cert, ca, requestCert: true, rejectUnauthorized: true}, async (request, response) => {
    try {
      if (!(request.socket as TLSSocket).authorized) { response.writeHead(403).end(); return; }
      const chunks: Buffer[] = []; let bytes = 0;
      for await (const chunk of request) {
        bytes += chunk.length;
        if (bytes > 262144) { response.writeHead(413).end(); return; }
        chunks.push(chunk);
      }
      if (request.url === '/counts') {
        response.writeHead(200, {'content-type': 'application/json'}).end(canonical(counts)); return;
      }
      const route = request.url?.slice(1) as keyof typeof counts;
      if (!Object.hasOwn(counts, route)) { response.writeHead(404).end(); return; }
      counts[route]++;
      const wire = Buffer.concat(chunks).toString('utf8');
      original ??= wire;
      if (wire !== original) { response.writeHead(409).end(); return; }
      if (route === 'lost') { response.destroy(); return; }
      if (route === 'bare') { response.writeHead(200, {'content-type': 'application/json'}).end('{}'); return; }
      response.writeHead(200, {'content-type': 'application/json'}).end(
        nativeEffectCheckpointReplyFixture(wire, route === 'foreign'));
    } catch {
      response.writeHead(500).end();
    }
  });
  server.listen(0, host); await once(server, 'listening');
  const address = server.address();
  if (!address || typeof address === 'string') throw new Error('Checkpoint fixture listener unavailable');
  return {origin: `https://${host}:${address.port}`, counts: () => ({...counts}),
    close: async () => {server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server.close(resolve));}};
}
