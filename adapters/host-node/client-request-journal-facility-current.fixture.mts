import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import fields from './host-journal-facility-fields.cjs';
import {originalClientRequestJournalFacility} from './client-request-journal-facility.mjs';

const {assertOriginalClientRequestJournalFacilityCurrent: current} = originalClientRequestJournalFacility;

export function nativeBindings() {
  const iterator = Object.getOwnPropertyDescriptor(globalThis, 'Iterator');
  assert(iterator && typeof iterator.value === 'function');
  const iteratorConstructor: object = iterator.value;
  const receivers = {
    fs, promises: fs.promises, crypto, constants: fs.constants,
    directory: fs.Dir.prototype, hash: crypto.Hash.prototype, hmac: crypto.Hmac.prototype,
    realpath: fs.realpathSync, iteratorGlobal: globalThis, iteratorConstructor,
  };
  const groups = Object.keys(receivers) as (keyof typeof receivers)[];
  return Object.freeze(Object.fromEntries(groups.map(group => [group,
    Object.freeze(Object.fromEntries(fields[group].map(name => {
      const descriptor = Object.getOwnPropertyDescriptor(receivers[group], name);
      assert(descriptor && 'value' in descriptor);
      const value: unknown = descriptor.value;
      return [name, value] as const;
    }))),
  ])));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const operation = process.argv[2];
  assert(operation === 'promises' || operation === 'crypto' || operation === 'directory' ||
    operation === 'realpath');
  const bindings = nativeBindings();
  const held = operation === 'promises'
    ? Object.freeze({...bindings, promises: Object.freeze({...fs.promises})})
    : bindings;
  const [receiver, name] = ({
    promises: [fs.promises, 'open'],
    crypto: [crypto, 'randomBytes'],
    directory: [fs.Dir.prototype, 'readSync'],
    realpath: [fs.realpathSync, 'native'],
  } as const)[operation];
  current(DatabaseSync, StatementSync, held);
  const original = Object.getOwnPropertyDescriptor(receiver, name);
  assert(original);
  try {
    Object.defineProperty(receiver, name, {...original,
      value() {throw Error('MustNotDispatchReplacement');}});
    syncBuiltinESMExports();
    assert.throws(() => current(DatabaseSync, StatementSync, held),
      {code: 'ClientRequestJournalFacilityUnavailable'});
  } finally {
    Object.defineProperty(receiver, name, original);
    syncBuiltinESMExports();
  }
  assert.throws(() => current(DatabaseSync, StatementSync, held),
    {code: 'ClientRequestJournalFacilityUnavailable'});
}
