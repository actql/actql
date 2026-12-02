// Independent canonical JSON identity for fixture oracles. No product
// compiler, canonicalizer, manifest generator or execution output is imported.
import {createHash, type BinaryLike} from 'node:crypto';

const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const canonical = (value: unknown): string => {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value !== null && typeof value === 'object') return `{${Object.keys(value)
    .sort().map(key => `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`;
  return JSON.stringify(value);
};
export const signatureRoleCid = (body: unknown) => `sha256:${sha(Buffer.from(canonical(body), 'utf8'))}`;
