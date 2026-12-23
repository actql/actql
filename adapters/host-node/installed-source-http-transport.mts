import {constants} from 'node:fs';
import {open} from 'node:fs/promises';
import {bindOriginalUndiciCredentialPort, standardOriginalModelAcquisitionLimits} from './original-model-http-transport.mjs';
import {httpsCredentialResponseHeaderByteLimit} from '../site-node/https-credential-response.mjs';

type SourceScope = Readonly<{principal: string; namespace_id: string; environment: string;
  operation: string; resource_origin: string; site_key: string; site_generation: number;
  connector_registration: string}>;

class SourceCredentialClosePending extends Error {
  constructor(cause: unknown, readonly retry: () => Promise<boolean>) {
    super('SourceCredentialClosePending', {cause});
  }
}

export function createInstalledSourcePhysicalFiles() {
  const pending = new Set<Awaited<ReturnType<typeof open>>>();
  async function read(path: string, maxBytes: number): Promise<Buffer> {
    const file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
    pending.add(file);
    let body: Buffer | undefined;
    try {
      const original = await file.stat();
      if (!original.isFile() || original.nlink !== 1 || original.uid !== process.geteuid?.() ||
          (original.mode & 0o077) !== 0 || original.size <= 0 || original.size > maxBytes) {
        throw new TypeError('SourceCredentialUnavailable');
      }
      body = Buffer.alloc(original.size);
      let offset = 0;
      while (offset < body.length) {
        const {bytesRead} = await file.read(body, offset, body.length - offset, offset);
        if (bytesRead === 0) throw new TypeError('SourceCredentialUnavailable');
        offset += bytesRead;
      }
      const observed = await file.stat();
      if (observed.size !== original.size || observed.mtimeMs !== original.mtimeMs ||
          observed.ctimeMs !== original.ctimeMs) {
        throw new TypeError('SourceCredentialUnavailable');
      }
      return body;
    } catch (cause) {
      body?.fill(0);
      throw cause;
    } finally {
      try {
        await file.close();
        pending.delete(file);
      } catch (cause) {
        body?.fill(0);
        throw new SourceCredentialClosePending(cause, async () => {
          if (!pending.has(file)) return true;
          await file.close();
          pending.delete(file);
          return true;
        });
      }
    }
  }
  return Object.freeze({read,
    async close() {
      for (const original of pending) {
        await original.close();
        pending.delete(original);
      }
    },
  });
}

// InstalledHttpSourceSecret is selected in the adopted Source Site.
type SourceCredentialMaterial = Readonly<{$tag: 0 | 1 | 3; _0: string} | {$tag: 2}>;

type PreparedSourceTransport = Pick<
  Awaited<ReturnType<ReturnType<typeof bindOriginalUndiciCredentialPort>>>, 'invoke' | 'cleanup'> &
  Readonly<{preparationFailure?: Error}>;

export function bindInstalledSourceHttp(files: ReturnType<typeof createInstalledSourcePhysicalFiles>,
  resolveSecret?: unknown) {
  return async function prepareInstalledSourceHttp(ca: Uint8Array | undefined, maxResponseBytes: number,
  maxSecretBytes: number, maxRequestBytes: number, origin: string, url: string,
  credential: SourceCredentialMaterial, authentication: Readonly<{name: string; prefix: string}>,
  checkCredential: ((bytes: Uint8Array) => boolean) | undefined,
  expiresAt: number, verb: string,
  names: readonly string[], values: readonly string[], observedHeaders: readonly string[],
  body: string, scope: SourceScope, grantCid: string): Promise<PreparedSourceTransport> {
  if ((verb !== 'GET' && verb !== 'POST') || !url.startsWith(origin + '/') ||
      names.length !== values.length || expiresAt <= Date.now() ||
      (credential.$tag === 3 && typeof checkCredential !== 'function')) {
    throw new TypeError('InvalidInstalledSourceHttp');
  }
  const chunkBytes = Math.min(4096, maxResponseBytes);
  const maxReads = Math.ceil(maxResponseBytes / chunkBytes) + 1;
  const {maxPlaintextBytes, maxBorrowedBackingBytes, maxReads: parserReads} =
    standardOriginalModelAcquisitionLimits;
  const controller = new AbortController();
  const prepare = bindOriginalUndiciCredentialPort<SourceCredentialMaterial>({
    origin, path: url.slice(origin.length), endpoint: url, method: verb,
    certificateAuthority: ca === undefined ? undefined : Buffer.from(ca.buffer, ca.byteOffset, ca.byteLength),
    requestLimits: {maxBytes: Math.max(1, maxRequestBytes), maxHeaderBytes: httpsCredentialResponseHeaderByteLimit,
      maxHeaders: names.length + 1},
    responseLimits: {maxBytes: maxResponseBytes, maxChunkBytes: chunkBytes, maxChunks: maxReads,
      maxHeaderBytes: httpsCredentialResponseHeaderByteLimit, observedHeaders},
    physicalAcquisitionLimits: {
      maxPlaintextBytes: Math.max(maxResponseBytes + httpsCredentialResponseHeaderByteLimit, maxPlaintextBytes),
      maxBorrowedBackingBytes: Math.max(maxResponseBytes + httpsCredentialResponseHeaderByteLimit, maxBorrowedBackingBytes),
      maxReads: Math.max(2 * maxReads, parserReads),
    },
    transportTimeouts: {connectMs: 5000, headersMs: 30000, bodyMs: 30000,
      callMs: Math.max(1, Math.min(30000, expiresAt - Date.now()))},
  }, controller, async (selection, expires) => {
    let token: unknown;
    if (selection.$tag !== 0) {
      if (typeof resolveSecret === 'function') {
        token = await resolveSecret(Object.freeze({
          grantCid, principal: scope.principal, namespaceId: scope.namespace_id,
          environment: scope.environment, operation: scope.operation,
          resourceOrigin: scope.resource_origin, siteKey: scope.site_key,
          siteGeneration: scope.site_generation, connectorRegistration: scope.connector_registration,
        }), controller.signal);
      } else if (selection.$tag === 1 || selection.$tag === 3) {
        token = process.env[selection._0];
      }
    } else {
      const bytes = await files.read(selection._0, maxSecretBytes);
      try {token = bytes.toString('latin1').replace(/[\r\n]+$/u, '');} finally {bytes.fill(0);}
    }
    if (Date.now() >= expires) throw new TypeError('SourceCredentialExpired');
    if (typeof token !== 'string' || token.length > maxSecretBytes || !/^[\x21-\x7e]+$/u.test(token)) {
      throw new TypeError('SourceCredentialUnavailable');
    }
    if (typeof checkCredential === 'function') {
      const bytes = Buffer.from(token, 'ascii');
      try {
        if (!checkCredential(bytes)) {
          throw Object.assign(new TypeError('RemoteCredentialBindingChanged'), {code: 'RemoteCredentialBindingChanged'});
        }
      } finally {bytes.fill(0);}
    }
    return [authentication.name, authentication.prefix + token];
  });
  try {
    return await prepare(url, credential, expiresAt, verb, [...names], [...values], body);
  } catch (cause) {
    if (!(cause instanceof SourceCredentialClosePending)) throw cause;
    return Object.freeze({
      preparationFailure: cause,
      async invoke() {throw cause;},
      cleanup: cause.retry,
    });
  }
  };
}
