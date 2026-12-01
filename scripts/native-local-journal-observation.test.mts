import assert from 'node:assert/strict';
import {test} from 'node:test';
import {describeNativeLocalJournal, assertNativeLocalJournalUnchanged} from './native-local-journal-observation.mjs';

const key = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
const keySha256 = '66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925';
const records = [
  {namespace: 'client_submission_epoch', record_key: 'authority', revision: 0,
    body: Buffer.from(JSON.stringify({authentication_key: key, observed_at: 100,
      version: 'actql-native-submission-epoch-custody/0.1'}))},
  {namespace: 'original-run', record_key: 'original', revision: 2, body: Buffer.from('immutable-run')},
];
const capacity = [{namespace: 'original-run', reservation_key: 'reserved-original',
  reserved_bytes: 1024, reserved_objects: 1}];
const claims = [{namespace: 'original-run', claim_key: 'original-claim', ordinal: 1}];
const original = () => describeNativeLocalJournal(records, structuredClone(capacity), structuredClone(claims));
type Snapshot = ReturnType<typeof original>;
const changeEpoch = (snapshot: Snapshot, values: Partial<NonNullable<Snapshot['epoch']>>) => {
  assert(snapshot.epoch);
  Object.assign(snapshot.epoch, values);
};

test('Native journal diagnostics retain exact originals without publishing secret key bytes', () => {
  const snapshot = original();
  assert.equal(snapshot.epoch?.authenticationKeySha256, keySha256);
  assert.equal(JSON.stringify(snapshot).includes(key), false);
  assert.equal(JSON.stringify(snapshot).includes('immutable-run'), false);
  assertNativeLocalJournalUnchanged(snapshot, original());
});

test('Native original lookup permits only the durable epoch clock progression', () => {
  const before = original(), after = original();
  changeEpoch(after, {revision: 1, observedAt: 101});
  assertNativeLocalJournalUnchanged(before, after);
  const sameTime = original(); changeEpoch(sameTime, {revision: 1});
  assertNativeLocalJournalUnchanged(before, sameTime);
  const mutations: readonly ((snapshot: Snapshot) => void)[] = [
    value => changeEpoch(value, {authenticationKeySha256: 'changed-key'}),
    value => changeEpoch(value, {observedAt: 99}),
    value => changeEpoch(value, {revision: -1}),
    value => changeEpoch(value, {observedAt: 101}),
    value => { value.epoch = null; },
  ];
  for (const change of mutations) {
    const changed = original(); change(changed);
    assert.throws(() => assertNativeLocalJournalUnchanged(before, changed));
  }
});

test('Native clock advancement cannot hide operation grant capacity or claim mutations', () => {
  const before = original();
  const mutations: readonly ((snapshot: Snapshot) => void)[] = [
    value => { value.records[0].revision++; },
    value => { value.records[0].bodySha256 = 'changed-original'; },
    value => { value.records.push({namespace: 'new-grant', record_key: 'new', revision: 0, bodySha256: 'unexpected'}); },
    value => { value.records = []; },
    value => { value.capacity[0].reserved_bytes--; },
    value => { value.capacity = []; },
    value => { value.claims[0].ordinal++; },
    value => { value.claims = []; },
  ];
  for (const change of mutations) {
    const changed = original(); changeEpoch(changed, {revision: 1, observedAt: 101});
    change(changed);
    assert.throws(() => assertNativeLocalJournalUnchanged(before, changed));
  }
});

test('Native Store journals without epoch history require complete unchanged custody', () => {
  const snapshot = describeNativeLocalJournal(records.slice(1), capacity, claims);
  assert.equal(snapshot.epoch, null);
  assertNativeLocalJournalUnchanged(snapshot, structuredClone(snapshot));
  const changed = structuredClone(snapshot); changed.epoch = original().epoch;
  assert.throws(() => assertNativeLocalJournalUnchanged(snapshot, changed));
});

test('Native malformed epoch custody refuses without showing the original body', () => {
  const secret = 'retained-secret-must-not-be-printed';
  assert.throws(() => describeNativeLocalJournal([{...records[0], body: Buffer.from(secret)}], [], []),
    error => error instanceof Error && error.message === 'Malformed original epoch custody' && !error.message.includes(secret));
  assert.throws(() => describeNativeLocalJournal([{...records[0], record_key: 'foreign'}], [], []));
  assert.throws(() => describeNativeLocalJournal([records[0], records[0]], [], []));
});
