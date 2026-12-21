import {clientPublicHttpError} from '../../packages/client-wire/index.mjs';

export function publicClientErrorReply(error: unknown) {
  const code = (error as {code?: unknown} | null | undefined)?.code;
  return clientPublicHttpError(typeof code === 'string' ? code : '');
}
