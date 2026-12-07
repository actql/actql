import {rm} from 'node:fs/promises';

type FixtureServer = {
  closeAllConnections?(): void;
  close(done: (error?: Error) => void): void;
};
type FixtureHost = {close(): Promise<unknown>};

export function githubSourceFixtureClose(server: FixtureServer, host: FixtureHost) {
  let closed = false, serverClosed = false, closeFlight: Promise<void> | undefined;
  return () => {
    if (closed) return Promise.resolve();
    if (closeFlight !== undefined) return closeFlight;
    // A transport close and Host retirement have separate acknowledgements.
    closeFlight = Promise.resolve().then(async () => {
      if (!serverClosed) {
        server.closeAllConnections?.();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
        serverClosed = true;
      }
      await host.close();
      closed = true;
    }).finally(() => {closeFlight = undefined;});
    return closeFlight;
  };
}

export async function cleanUpGitHubSourceFixture(closers: (() => unknown)[], root: string) {
  const failures = [];
  for (const close of closers.reverse()) {
    try {await close();}
    catch (error) {failures.push(error);}
  }
  // A failed closer leaves its original evidence and does not skip the others.
  if (failures.length !== 0)
    throw new AggregateError(failures, 'GitHubSourceFixtureCleanupPending', {cause: failures[0]});
  if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
    console.error(`GitHub standard Host custody retained: ${root}`);
  } else {
    await rm(root, {recursive: true, force: true});
  }
}
