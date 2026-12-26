import {createHash, type BinaryLike} from 'node:crypto';

const fail: (code: string, detail?: unknown) => never = (code, detail) => {
  throw Object.assign(new Error(code, {cause: detail}), {code});
};

function normalizedText(value: string) {
  if (typeof value.isWellFormed === 'function' && !value.isWellFormed()) {
    fail('InvalidCanonicalText');
  }
  return value.normalize('NFC');
}

// Preserve the canonical spelling of authored configuration fixtures.
export function canonicalJson(value: unknown): string {
  if (value === null || typeof value === 'boolean') return JSON.stringify(value);
  if (typeof value === 'number') {
    if (!Number.isFinite(value) || Object.is(value, -0)) fail('InvalidCanonicalNumber');
    return JSON.stringify(value);
  }
  if (typeof value === 'string') return JSON.stringify(normalizedText(value));
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`;
  if (typeof value !== 'object' || Object.getPrototypeOf(value) !== Object.prototype) {
    fail('InvalidCanonicalValue');
  }
  const entries = Object.entries(value)
    .filter(([, item]) => item !== undefined)
    .map(([key, item]): [string, unknown] => [normalizedText(key), item]);
  entries.sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0);
  return `{${entries.map(([key, item]) =>
    `${JSON.stringify(key)}:${canonicalJson(item)}`).join(',')}}`;
}

export function contentCid(value: unknown) {
  return `sha256:${createHash('sha256').update(canonicalJson(value), 'utf8')
    .digest('hex')}`;
}

export function bytesCid(bytes: BinaryLike) {
  return `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
}
