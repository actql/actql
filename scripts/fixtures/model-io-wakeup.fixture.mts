// One outstanding poll per fixture. A wake only permits the next poll.
export function modelIoWakeup() {
  let ready = Promise.withResolvers<void>();
  return {
    notify: () => ready.resolve(),
    async wait() {
      await ready.promise;
      ready = Promise.withResolvers<void>();
    },
  };
}
