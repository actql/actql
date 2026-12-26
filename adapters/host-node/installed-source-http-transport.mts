import {credentialTokenFits} from '@actql/client-wire';
import {execFile} from 'node:child_process';
import {constants as cryptoConstants, createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {promisify} from 'node:util';
import {constants} from 'node:fs';
import {open} from 'node:fs/promises';
import {gunzipSync} from 'node:zlib';
import {bindOriginalUndiciCredentialPort, standardOriginalModelAcquisitionLimits} from './original-model-http-transport.mjs';
import {httpsCredentialResponseHeaderByteLimit} from '../host-common/node-http-request-validation.mjs';

type InstalledSourceGzipResult =
  | {kind: 'decoded'; body: Uint8Array}
  | {kind: 'limit' | 'invalid'};

export function decodeInstalledSourceGzip(body: Uint8Array, maxOutputLength: number): InstalledSourceGzipResult {
  try {
    return {kind: 'decoded', body: gunzipSync(body, {maxOutputLength})};
  } catch (error) {
    return {kind: (error as NodeJS.ErrnoException).code === 'ERR_BUFFER_TOO_LARGE' ? 'limit' : 'invalid'};
  }
}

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
type SourceCredentialMaterial = Readonly<{$tag: 0 | 1; _0: string} | {$tag: 2}>;

type PreparedSourceTransport = Pick<
  Awaited<ReturnType<ReturnType<typeof bindOriginalUndiciCredentialPort>>>, 'invoke' | 'cleanup'>;

type SourceKeyPair = Readonly<{privateKeyEnvironment: string; passphraseEnvironment?: string;
  lifetimeSeconds: number;
  unsigned(fingerprint: Uint8Array, issued: number, expires: number, maximum: number): Uint8Array | undefined}>;

type SourceCredentialResolution = Readonly<{kind: 'acquired'; bytes: Uint8Array; expiresAt?: number} |
  {kind: 'refused'; issue: Error; close: () => Promise<boolean>}>;


const executeSourceCredentialCommand = promisify(execFile);

export async function runInstalledSourceCredentialCommand(executable: string, argv: readonly string[],
  names: readonly string[], values: readonly string[], maxBytes: number, timeout: number) {
  const env = {...process.env, ...Object.fromEntries(names.map((name, index) => [name, values[index]]))};
  try {
    const {stdout, stderr} = await executeSourceCredentialCommand(executable, argv, {
      env, encoding: 'buffer', maxBuffer: maxBytes, timeout, killSignal: 'SIGKILL',
    });
    stderr.fill(0);
    return stdout;
  } catch (cause) {
    const output = cause as {stdout?: Buffer; stderr?: Buffer};
    output?.stdout?.fill(0);
    output?.stderr?.fill(0);
    return undefined;
  }
}

export function bindInstalledSourceHttp(files: ReturnType<typeof createInstalledSourcePhysicalFiles>,
  resolveSecret?: unknown) {
  const resolve = async (selection: SourceCredentialMaterial, maxSecretBytes: number,
    expiresAt: number, scope: SourceScope, grantCid: string, keyPair?: SourceKeyPair): Promise<SourceCredentialResolution> => {
    const controller = new AbortController();
    const context = {grantCid, principal: scope.principal, namespaceId: scope.namespace_id,
      environment: scope.environment, operation: scope.operation, resourceOrigin: scope.resource_origin,
      siteKey: scope.site_key, siteGeneration: scope.site_generation, connectorRegistration: scope.connector_registration};
    const readKeyMaterial = async (materialEnvironment: string, allowEmpty: boolean) => {
      if (Date.now() >= expiresAt) throw new TypeError('SourceCredentialExpired');
      const value: unknown = typeof resolveSecret === 'function'
        ? await resolveSecret(Object.freeze({...context, materialEnvironment}), controller.signal)
        : process.env[materialEnvironment];
      if (typeof value !== 'string' || !value.isWellFormed() || (!allowEmpty && value.length === 0) ||
          Buffer.byteLength(value) > maxSecretBytes) throw new TypeError('SourceCredentialUnavailable');
      return Buffer.from(value, 'utf8');
    };
    try {
      if (keyPair !== undefined) {
        if (selection.$tag !== 2) throw new TypeError('SourceCredentialUnavailable');
        const pem = await readKeyMaterial(keyPair.privateKeyEnvironment, false);
        let passphrase: Buffer | undefined;
        try {
          if (keyPair.passphraseEnvironment !== undefined) {
            passphrase = await readKeyMaterial(keyPair.passphraseEnvironment, true);
          }
          const now = Date.now();
          if (now >= expiresAt) throw new TypeError('SourceCredentialExpired');
          const issued = Math.floor(now / 1000);
          const expires = issued + keyPair.lifetimeSeconds;
          const privateKey = createPrivateKey({key: pem, format: 'pem',
            ...(passphrase === undefined ? {} : {passphrase})});
          if (privateKey.asymmetricKeyType !== 'rsa' || (privateKey.asymmetricKeyDetails?.modulusLength ?? 0) < 2048) {
            throw new TypeError('SourceCredentialUnavailable');
          }
          const spki = createPublicKey(privateKey).export({type: 'spki', format: 'der'});
          const fingerprint = createHash('sha256').update(spki).digest();
          const unsigned = keyPair.unsigned(fingerprint, issued, expires, maxSecretBytes);
          if (unsigned === undefined || unsigned.length >= maxSecretBytes) {
            throw new TypeError('SourceCredentialUnavailable');
          }
          const signature = sign('RSA-SHA256', unsigned,
            {key: privateKey, padding: cryptoConstants.RSA_PKCS1_PADDING}).toString('base64url');
          if (unsigned.length + 1 + signature.length > maxSecretBytes) {
            throw new TypeError('SourceCredentialUnavailable');
          }
          const keyExpiry = Math.min(expiresAt, expires * 1000);
          if (Date.now() >= keyExpiry) throw new TypeError('SourceCredentialExpired');
          return {kind: 'acquired', bytes: Buffer.concat([unsigned, Buffer.from('.' + signature, 'ascii')]),
            expiresAt: keyExpiry};
        } finally {
          pem.fill(0);
          passphrase?.fill(0);
        }
      }
      let token: unknown;
      if (selection.$tag === 0) {
        const bytes = await files.read(selection._0, maxSecretBytes);
        try {token = bytes.toString('latin1').replace(/[\r\n]+$/u, '');} finally {bytes.fill(0);}
      } else if (typeof resolveSecret === 'function') {
        token = await resolveSecret(Object.freeze(context), controller.signal);
      } else if (selection.$tag === 1) {
        token = process.env[selection._0];
      }
      if (Date.now() >= expiresAt) throw new TypeError('SourceCredentialExpired');
      if (typeof token !== 'string' || !credentialTokenFits(token, maxSecretBytes)) {
        throw new TypeError('SourceCredentialUnavailable');
      }
      return {kind: 'acquired', bytes: Buffer.from(token, 'ascii')};
    } catch (cause) {
      const issue = cause instanceof TypeError && cause.message === 'SourceCredentialExpired'
        ? cause : Object.assign(new Error('SourceCredentialUnavailable',
          keyPair === undefined ? {cause} : undefined), {code: 'SourceCredentialUnavailable'});
      const close = cause instanceof SourceCredentialClosePending ? cause.retry : async () => true;
      return {kind: 'refused', issue, close};
    }
  };
  const prepare = async (ca: Uint8Array | undefined, maxResponseBytes: number,
    maxRequestBytes: number, origin: string, url: string, credential: Uint8Array,
    authentication: Readonly<{name: string; prefix: string}>, expiresAt: number, requestTimeoutMs: number, verb: string,
    names: readonly string[], values: readonly string[], observedHeaders: readonly string[],
    body: string): Promise<PreparedSourceTransport> => {
    if ((verb !== 'GET' && verb !== 'POST') || !url.startsWith(origin + '/') ||
        names.length !== values.length || expiresAt <= Date.now()) {
      throw new TypeError('InvalidInstalledSourceHttp');
    }
    const requestNames = [...names];
    const requestValues = [...values];
    if (verb === 'POST' && !requestNames.includes('content-type')) {
      requestNames.push('content-type');
      requestValues.push('application/json');
    }
    const chunkBytes = Math.min(4096, maxResponseBytes);
    const maxReads = Math.ceil(maxResponseBytes / chunkBytes) + 1;
    const {maxPlaintextBytes, maxBorrowedBackingBytes, maxReads: parserReads} =
      standardOriginalModelAcquisitionLimits;
    const controller = new AbortController();
    const bind = bindOriginalUndiciCredentialPort<Uint8Array>({
      origin, path: url.slice(origin.length), endpoint: url, method: verb,
      certificateAuthority: ca === undefined ? undefined : Buffer.from(ca.buffer, ca.byteOffset, ca.byteLength),
      requestLimits: {maxBytes: Math.max(1, maxRequestBytes), maxHeaderBytes: httpsCredentialResponseHeaderByteLimit,
        maxHeaders: requestNames.length + 1},
      responseLimits: {maxBytes: maxResponseBytes, maxChunkBytes: chunkBytes, maxChunks: maxReads,
        maxHeaderBytes: httpsCredentialResponseHeaderByteLimit, observedHeaders},
      physicalAcquisitionLimits: {
        maxPlaintextBytes: Math.max(maxResponseBytes + httpsCredentialResponseHeaderByteLimit, maxPlaintextBytes),
        maxBorrowedBackingBytes: Math.max(maxResponseBytes + httpsCredentialResponseHeaderByteLimit, maxBorrowedBackingBytes),
        maxReads: Math.max(2 * maxReads, parserReads),
      },
      transportTimeouts: {connectMs: 5000, headersMs: requestTimeoutMs, bodyMs: requestTimeoutMs,
        callMs: Math.max(1, Math.min(requestTimeoutMs, expiresAt - Date.now()))},
    }, controller, async (bytes, expires) => {
      if (Date.now() >= expires) throw new TypeError('SourceCredentialExpired');
      const token = Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength).toString('ascii');
      return [authentication.name, authentication.prefix + token];
    });
    return bind(url, credential, expiresAt, verb, requestNames, requestValues, body);
  };
  return {resolve, prepare};
}
