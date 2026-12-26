import {createHash} from 'node:crypto';

const fail: (code: string, detail?: unknown) => never = (code, detail) => {
  throw Object.assign(new Error(code, {cause: detail}), {code});
};

function fixtureText(value: string, dataKeys: boolean) {
  if (typeof value.isWellFormed === 'function' && !value.isWellFormed()) {
    fail('InvalidCanonicalText');
  }
  return dataKeys ? value : value.normalize('NFC');
}

// Preserve the canonical spelling of authored configuration fixtures.
function encode(value: unknown, dataKeys: boolean): string {
  if (value === null || typeof value === 'boolean') return JSON.stringify(value);
  if (typeof value === 'number') {
    if (!Number.isFinite(value) || Object.is(value, -0)) fail('InvalidCanonicalNumber');
    return JSON.stringify(value);
  }
  if (typeof value === 'string') return JSON.stringify(fixtureText(value, dataKeys));
  if (Array.isArray(value)) return `[${value.map(item => encode(item, dataKeys)).join(',')}]`;
  if (typeof value !== 'object' || Object.getPrototypeOf(value) !== Object.prototype) {
    fail('InvalidCanonicalValue');
  }
  const entries = Object.entries(value)
    .filter(([, item]) => item !== undefined)
    .map(([key, item]): [string, unknown] => [fixtureText(key, dataKeys), item]);
  entries.sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0);
  return `{${entries.map(([key, item]) =>
    `${JSON.stringify(key)}:${encode(item, dataKeys)}`).join(',')}}`;
}

export const canonicalJson = (value: unknown) => encode(value, false);
export const canonicalDataJson = (value: unknown) => encode(value, true);

export function contentCid(value: unknown) {
  return `sha256:${createHash('sha256').update(canonicalJson(value), 'utf8')
    .digest('hex')}`;
}

// Canonical text of an explicit one-entry configuration for reading one
// source resource (`outcome` may also be `delegate` or `deny`). A helper for
// writing an operator-owned file; nothing installs it implicitly.
export function sourceReadAccountConfiguration({connection, resource,
  outcome = 'allow', accountId = 'local-account', entryId = 'source-read'}:
  Readonly<{connection: string; resource: string; outcome?: 'allow' | 'delegate' | 'deny'; accountId?: string; entryId?: string}>) {
  return canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: accountId,
    entries: [{
      entry_id: entryId,
      outcome,
      principal: {all: true},
      connection: {any_of: [connection]},
      resource: {any_of: [resource]},
      operation: {any_of: ['read']},
      exclusions: [],
    }],
  });
}
