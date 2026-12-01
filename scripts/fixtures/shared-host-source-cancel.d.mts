import type {EventEmitter} from 'node:events';

type HostClose = {storeCleanupPending: boolean; pendingRetention: readonly unknown[];
  authorizationCleanupPending: boolean; diagnosticDeliveryPending: boolean};
type Host = {handler(...args: unknown[]): unknown; close(): Promise<HostClose>};
type FixtureServer = EventEmitter & {
  listen(port: number, address: string, callback: () => unknown): unknown;
  close(callback: (error?: unknown) => unknown): unknown;
};
export function runSharedHostSourceFixture(config: {outputRoot: string; certificate: string; privateKey: string},
  ports: {openHost(): Promise<Host>; serverFactory(): FixtureServer}): Promise<unknown>;
