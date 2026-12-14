import {createServer, type ServerOptions} from 'node:https';
import type {RequestListener} from 'node:http';
import {httpsListenerPort, type httpsListenerProgress} from '@actql/client-wire';

export async function openHttpsListener(
  options: Pick<ServerOptions, 'key' | 'cert' | 'ca'>,
  host: string,
  port: number,
  progress: ReturnType<typeof httpsListenerProgress>,
  receive: RequestListener,
  unavailable: () => never,
) {
  const server = createServer({...options,
    requestCert: true,
    rejectUnauthorized: true,
    minVersion: 'TLSv1.3',
  }, receive);
  server.on('clientError', (_error, socket) => socket.destroy());
  server.once('close', progress.recordListenerClosed);
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, host, () => {
      server.off('error', reject);
      resolve();
    });
  });
  const address = server.address();
  if (address === null || typeof address === 'string' || !httpsListenerPort(address.port)) {
    server.close();
    unavailable();
  }
  return Object.freeze({
    port: address.port,
    origin: `https://${host}:${address.port}`,
    async closeListener() {
      if (progress.listenerClosed()) return;
      await new Promise<void>((resolve, reject) => server.close(error => {
        if (error) reject(error);
        else resolve();
      }));
      progress.recordListenerClosed();
    },
  });
}
