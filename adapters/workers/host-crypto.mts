type WorkerdSubtle = SubtleCrypto & {
  timingSafeEqual(left: Uint8Array, right: Uint8Array): boolean;
};

type NodeCrypto = typeof import('node:crypto');

type CryptoHost = {
  clientWorkerdCrypto(
    random: (count: number) => Uint8Array | undefined,
    compare: (left: Uint8Array, right: Uint8Array) => boolean | -1,
    generate: () => Uint8Array | undefined,
    projectOriginal: (pem: Uint8Array) => Uint8Array | undefined,
    projectPublic: (pem: string) => Uint8Array | undefined,
    signOriginal: (pem: Uint8Array, expected: Uint8Array, message: Uint8Array) => Uint8Array | undefined,
    verify: (pem: string, message: Uint8Array, signature: Uint8Array) => boolean | -1,
  ): unknown;
};

// The shared Library checks length, lifetime and HMAC input. Keep the
// platform comparison synchronous and preserve a failed call as unavailable.
export function workerdCrypto(host: CryptoHost) {
  const node = typeof process === 'object' ? process.getBuiltinModule?.('node:crypto') as NodeCrypto | undefined : undefined;
  const privateKey = (pem: Uint8Array) => {
    if (node === undefined || pem.includes(0)) throw new Error('Invalid Ed25519 private key');
    const key = node.createPrivateKey({key: Buffer.from(pem.buffer, pem.byteOffset, pem.byteLength), format: 'pem'});
    if (key.asymmetricKeyType !== 'ed25519') throw new Error('Invalid Ed25519 private key');
    return key;
  };
  const publicKey = (pem: string) => {
    const begin = '-----BEGIN PUBLIC KEY-----';
    const end = '-----END PUBLIC KEY-----';
    const start = pem.indexOf(begin);
    const final = pem.indexOf(end, start + begin.length);
    if (node === undefined || start === -1 || (start > 0 && pem[start - 1] !== '\n') || final === -1) {
      throw new Error('Invalid Ed25519 public key');
    }
    const der = atob(pem.slice(start + begin.length, final));
    const key = node.createPublicKey({key: Buffer.from(der, 'latin1'), format: 'der', type: 'spki'});
    if (key.asymmetricKeyType !== 'ed25519') throw new Error('Invalid Ed25519 public key');
    return key;
  };
  const raw32 = (key: ReturnType<NodeCrypto['createPublicKey']>) => {
    const der = key.export({format: 'der', type: 'spki'});
    const prefix = [0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00];
    if (der.length !== prefix.length + 32 || !prefix.every((byte, index) => byte === der[index])) {
      throw new Error('Invalid Ed25519 public key');
    }
    return new Uint8Array(der.subarray(prefix.length));
  };
  return host.clientWorkerdCrypto(count => {
    try { return crypto.getRandomValues(new Uint8Array(count)); }
    catch { return undefined; }
  }, (left, right) => {
    // The pinned MoonBit JS boundary represents an absent Bool as -1.
    try { return (crypto.subtle as WorkerdSubtle).timingSafeEqual(left, right); }
    catch { return -1; }
  }, () => {
    try {
      const pair = node?.generateKeyPairSync('ed25519', {privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
        publicKeyEncoding: {type: 'spki', format: 'pem'}});
      return pair === undefined ? undefined : new TextEncoder().encode(pair.privateKey);
    } catch { return undefined; }
  }, pem => {
    try { return node === undefined ? undefined : raw32(node.createPublicKey(privateKey(pem))); }
    catch { return undefined; }
  }, pem => {
    try { return raw32(publicKey(pem)); }
    catch { return undefined; }
  }, (pem, expected, message) => {
    try {
      if (node === undefined) return undefined;
      const key = privateKey(pem);
      if (!node.timingSafeEqual(raw32(node.createPublicKey(key)), expected)) return undefined;
      return new Uint8Array(node.sign(null, message, key));
    } catch { return undefined; }
  }, (pem, message, signature) => {
    try { return node === undefined ? -1 : node.verify(null, message, publicKey(pem), signature); }
    catch { return -1; }
  });
}
