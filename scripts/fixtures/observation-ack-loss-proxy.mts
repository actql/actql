// Test transport only. Forward the actual Site request to the real gateway;
// lose its HTTPS ACK only after the gateway's durable receiver returned 200.
// Holding a poll reply controls arrival order, not execution authorization.
import {X509Certificate} from 'node:crypto';
import {createServer, request, type ServerOptions} from 'node:https';
import {TLSSocket} from 'node:tls';
import type {AddressInfo} from 'node:net';

type CancellationOptions = {
  dispatchRequestCid: string;
  executionState: number;
  cancelOffers: readonly string[];
  lostReply: boolean;
};
type Envelope = {version: string; dispatch_request_cid?: string};
type Status = Envelope & {state: readonly number[]};
type UpstreamReply = {status: number | undefined; body: Buffer};
type Reply = {status: number | undefined; body: string | Uint8Array};
type ProxyOptions = Pick<ServerOptions, 'key' | 'cert' | 'ca'> & {
  origin: string;
  client: {key: Buffer; cert: Buffer};
  loseAck(body: string): boolean;
  allowDispatch(envelope: Envelope): boolean;
  onAckLost(body: string): void;
  transformReply?(body: string, upstream: UpstreamReply): Reply | Promise<Reply> | undefined;
};

// Cancellation and ordinary progress can have identical status bodies. Arm
// this test fault only when forwarding the matching Cancel poll reply.
export function cancellationAckMatches(body: string, {
  dispatchRequestCid, executionState, cancelOffers, lostReply,
}: CancellationOptions) {
  const value: Status = JSON.parse(body);
  return !lostReply && cancelOffers.some(envelope => {
    const offer: Envelope = JSON.parse(envelope);
    return offer.version === 'actql-remote-poll-cancel/0.1' &&
      offer.dispatch_request_cid === dispatchRequestCid;
  }) && value.dispatch_request_cid === dispatchRequestCid &&
    value.version === 'actql-remote-dispatch-status/0.1' &&
    value.state[0] === executionState;
}

export async function observationAckLossProxy({origin, key, cert, ca, client,
  loseAck, allowDispatch, onAckLost, transformReply}: ProxyOptions) {
  const peer = new X509Certificate(client.cert).raw;
  const server = createServer({key, cert, ca, requestCert: true, rejectUnauthorized: true,
    minVersion: 'TLSv1.3'}, async (incoming, outgoing) => {
    try {
      const destination = new URL(incoming.url!, origin);
      if (!(incoming.socket instanceof TLSSocket) ||
          !peer.equals(incoming.socket.getPeerCertificate().raw) || destination.origin !== origin) {
        outgoing.writeHead(404);
        outgoing.end();
        return;
      }
      const chunks: Buffer[] = [];
      for await (const chunk of incoming) chunks.push(chunk);
      const body = Buffer.concat(chunks);
      const observation = incoming.url!.endsWith('/observations');
      const drop = observation && loseAck(body.toString('utf8'));
      const upstream = await new Promise<UpstreamReply>((resolve, reject) => {
        const forwarded = request(destination, {
          method: incoming.method, ca, ...client, headers: incoming.headers,
        }, async response => {
          try {
            const parts: Buffer[] = [];
            for await (const part of response) parts.push(part);
            resolve({status: response.statusCode, body: Buffer.concat(parts)});
          } catch (error) { reject(error); }
        });
        forwarded.on('error', reject);
        forwarded.end(body);
      });
      if (drop && upstream.status === 200) {
        onAckLost(body.toString('utf8'));
        outgoing.destroy();
        return;
      }
      if (!observation && upstream.status === 200) {
        const envelope: Envelope = JSON.parse(upstream.body.toString('utf8'));
        if (envelope.version.startsWith('actql-remote-poll-dispatch') &&
            !allowDispatch(envelope)) {
          outgoing.writeHead(204);
          outgoing.end();
          return;
        }
      }
      const reply = await (transformReply?.(body.toString('utf8'), upstream) ?? upstream);
      outgoing.writeHead(reply.status!, {'content-type': 'application/json'});
      outgoing.end(reply.body);
    } catch (error) { outgoing.destroy(error as Error); }
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  return {origin: `https://127.0.0.1:${(server.address() as AddressInfo).port}`,
    close: async () => {
      server.closeAllConnections();
      await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
    }};
}
