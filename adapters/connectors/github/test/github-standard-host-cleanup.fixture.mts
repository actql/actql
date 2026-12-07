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
