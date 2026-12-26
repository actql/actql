type WorkerdSubtle = SubtleCrypto & {
  timingSafeEqual(left: Uint8Array, right: Uint8Array): boolean;
};

type CryptoHost = {
  clientWorkerdCrypto(
    random: (count: number) => Uint8Array | undefined,
    compare: (left: Uint8Array, right: Uint8Array) => boolean | -1,
  ): unknown;
};

// The shared Library checks length, lifetime and HMAC input. Keep the
// platform comparison synchronous and preserve a failed call as unavailable.
export function workerdCrypto(host: CryptoHost) {
  return host.clientWorkerdCrypto(count => {
    try { return crypto.getRandomValues(new Uint8Array(count)); }
    catch { return undefined; }
  }, (left, right) => {
    // The pinned MoonBit JS boundary represents an absent Bool as -1.
    try { return (crypto.subtle as WorkerdSubtle).timingSafeEqual(left, right); }
    catch { return -1; }
  });
}
