import {createHmac, randomBytes, timingSafeEqual} from 'node:crypto';
import {bindDeliveryStorageRead, decodeJournalWord64, encodeJournalWord64}
  from '../host-common/runtime-result-delivery-control.mjs';
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {WireSubmissionEpoch} from '../../packages/client-wire/index.js';
import {maxEpochTtlMs} from './client-request-journal-format.mjs';
import type {bindLocalSqliteStore} from '../store-local/local-sqlite-store.mjs';

type Runtime = Readonly<{
  clientSubmissionEpochCustodyBodyLimit(): number;
  clientVisitSubmissionEpochCustody(body: Uint8Array,
    visit: ((custody: object, key: Uint8Array, low: number, high: number) => boolean) | undefined): boolean;
  clientEncodeSubmissionEpochCustody(key: Uint8Array, low: number, high: number): unknown;
  clientSelectAuthenticatedNodeSubmissionEpochClock(custody: object, epochWire: string,
    authorityScopeCid: string, nowLow: number, nowHigh: number, previous: object | undefined,
    authenticate: (payload: string, tag: Uint8Array) => boolean): unknown;
}>;
type ClockSelection = Readonly<{
  original: object;
  observedAt: bigint;
  persistedFloor: bigint;
  validity: 'admissible' | 'not_yet_valid' | 'expired';
}>;
type Rows = Parameters<typeof bindDeliveryStorageRead>[0];
type FundBody = Parameters<typeof bindDeliveryStorageRead>[1];
type Original = Readonly<{
  custody: object;
  authenticate(payload: string, tag: Uint8Array): boolean;
  seal(payload: string): string;
  observedAt: bigint;
  revision: bigint;
  body: Uint8Array;
}>;
const authorityTarget = Object.freeze({namespace: 'client_submission_epoch', key: 'authority'});

export function bindNodeSubmissionEpochCustody(moon: unknown) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientVisitSubmissionEpochCustody !== 'function' ||
      typeof runtime.clientEncodeSubmissionEpochCustody !== 'function' ||
      typeof runtime.clientSubmissionEpochCustodyBodyLimit !== 'function' ||
      typeof runtime.clientSelectAuthenticatedNodeSubmissionEpochClock !== 'function') {
    throw new TypeError('ClientSubmissionEpochCustodyUnavailable');
  }
  const selected = runtime.clientSubmissionEpochCustodyBodyLimit();
  if (!Number.isSafeInteger(selected) || selected <= 0) {
    throw new TypeError('InvalidClientSubmissionEpochCustodyBodyLimit');
  }
  const maxBodyBytes = BigInt(selected);
  const maximum = encodeJournalWord64(maxBodyBytes, 'i64');
  const activeOriginals = new WeakSet<Original>();
  return Object.freeze({
    // Format admission is used by the startup inspector only. The operation
    // below reads its own current row and cannot receive a startup proof.
    profile: Object.freeze({maxBodyBytes,
      admit: (body: Uint8Array) => runtime.clientVisitSubmissionEpochCustody(body, undefined) === true,
    }),
    withOriginal<Result extends SynchronousRuntimeData>(rows: Rows, fundBody: FundBody,
      use: (original: Original) => Result): Result {
      const read = bindDeliveryStorageRead(rows, fundBody, 'singleton');
      const row = read(authorityTarget.namespace, authorityTarget.key, maximum);
      if (row === undefined) throw new Error('ClientSubmissionEpochCustodyLost');
      let selected: Readonly<{value: Result}> | undefined;
      const ready = runtime.clientVisitSubmissionEpochCustody(row.body, (custody, authenticationKey, low, high) => {
        if (selected !== undefined || custody === null || typeof custody !== 'object' ||
            !(authenticationKey instanceof Uint8Array) ||
            authenticationKey.byteLength !== 32) return false;
        const observedAt = decodeJournalWord64(low, high, 'i64');
        const revision = decodeJournalWord64(...row.revision, 'i64');
        if (observedAt < 0n || revision < 0n) return false;
        const digest = (payload: string) => {
          if (!activeOriginals.has(original)) throw new TypeError('ClientSubmissionEpochOriginalUnavailable');
          return createHmac('sha256', authenticationKey).update(payload, 'utf8').digest();
        };
        const original: Original = Object.freeze({custody, observedAt, revision, body: row.body,
          authenticate(payload: string, tag: Uint8Array) {
            return tag.byteLength === 32 && timingSafeEqual(digest(payload), tag);
          },
          seal(payload: string) {return digest(payload).toString('hex');},
        });
        activeOriginals.add(original);
        let value: Result;
        try {
          value = use(original);
        } finally {
          activeOriginals.delete(original);
        }
        if (value !== null && (typeof value === 'object' || typeof value === 'function') &&
            Reflect.has(value, 'then')) throw new TypeError('ClientSubmissionEpochUseMustBeSynchronous');
        selected = {value};
        return true;
      });
      if (ready !== true || selected === undefined) throw new Error('ClientSubmissionEpochCustodyLost');
      return selected.value;
    },
    selectClock(original: Original, epochWire: string, authorityScopeCid: string, now: bigint,
      previous: ClockSelection | undefined): ClockSelection {
      if (!activeOriginals.has(original)) throw new TypeError('ClientSubmissionEpochOriginalUnavailable');
      const result = runtime.clientSelectAuthenticatedNodeSubmissionEpochClock(
        original.custody, epochWire, authorityScopeCid, ...encodeJournalWord64(now, 'i64'),
        previous?.original, original.authenticate);
      if (runtimeIsError(result)) {
        const code = runtimeField(result, 0);
        if (typeof code !== 'string') {
          throw new TypeError('InvalidClientSubmissionEpochClockIssue');
        }
        throw Object.assign(new Error(code), {code});
      }
      const selected = checked(result);
      const clock = runtimeField(selected, 0);
      const validity = runtimeField(selected, 5);
      const readClock = (lowIndex: number, highIndex: number) => {
        const low = runtimeField(selected, lowIndex);
        const high = runtimeField(selected, highIndex);
        if (typeof low !== 'number' || typeof high !== 'number') {
          throw new TypeError('InvalidClientSubmissionEpochClockProjection');
        }
        return decodeJournalWord64(low, high, 'i64');
      };
      const observedAt = readClock(1, 2);
      const persistedFloor = readClock(3, 4);
      if (clock === null || typeof clock !== 'object' ||
          (validity !== 'admissible' && validity !== 'not_yet_valid' && validity !== 'expired') ||
          persistedFloor < original.observedAt || persistedFloor > observedAt) {
        throw new TypeError('InvalidClientSubmissionEpochClockProjection');
      }
      return Object.freeze({original: clock, observedAt, persistedFloor, validity});
    },
    encode(key: Uint8Array, observedAt: bigint): Uint8Array {
      const body = checked(runtime.clientEncodeSubmissionEpochCustody(key, ...encodeJournalWord64(observedAt, 'i64')));
      if (!(body instanceof Uint8Array) || BigInt(body.byteLength) > maxBodyBytes) {
        throw new TypeError('InvalidClientSubmissionEpochCustodyBody');
      }
      return body;
    },
  });
}

type EpochIssuerRuntime = Readonly<{
  clientSubmissionEpochIssueScopeProblem(scope: unknown, current: unknown): string | undefined;
  clientNodeSubmissionEpochClockAccepts(now: number): boolean;
  clientPrepareNodeSubmissionEpochIssue(custody: object, scope: string, nonce: string,
    nowLow: number, nowHigh: number, ttl: number, revisionLow: number, revisionHigh: number): unknown;
}>;
type Journal = Readonly<{
  epoch: ReturnType<typeof bindNodeSubmissionEpochCustody>;
  store: ReturnType<typeof bindLocalSqliteStore>;
}>;
type Issuer = Readonly<{fundBody: FundBody; submissionEpochNow(): number; submissionEpochTtlMs: number}>;
type EpochScope = Readonly<{authorityScopeCid?: unknown; currentAuthorization?: unknown}>;

const epochIssue = (code: string) => Object.assign(new Error(code), {code});

export function installNodeSubmissionEpochIssuer(moon: unknown, journal: Journal, issuer: Issuer) {
  const runtime = moon as EpochIssuerRuntime;
  if (typeof runtime?.clientPrepareNodeSubmissionEpochIssue !== 'function' ||
      typeof runtime.clientSubmissionEpochIssueScopeProblem !== 'function' ||
      typeof runtime.clientNodeSubmissionEpochClockAccepts !== 'function' ||
      typeof issuer?.fundBody !== 'function' || typeof issuer.submissionEpochNow !== 'function' ||
      !Number.isSafeInteger(issuer.submissionEpochTtlMs) || issuer.submissionEpochTtlMs < 1 ||
      issuer.submissionEpochTtlMs > maxEpochTtlMs) throw epochIssue('InvalidClientSubmissionEpochOperation');
  const {fundBody, submissionEpochNow, submissionEpochTtlMs} = issuer;
  const observeClock = () => {
    const observed = submissionEpochNow();
    if (typeof observed !== 'number' || !runtime.clientNodeSubmissionEpochClockAccepts(observed)) {
      throw epochIssue('ClientSubmissionEpochClockInvalid');
    }
    return BigInt(observed);
  };
  return Object.freeze({
    observeClock,
    issueSubmissionEpoch({authorityScopeCid: scope, currentAuthorization}: EpochScope): WireSubmissionEpoch {
      const scopeProblem = runtime.clientSubmissionEpochIssueScopeProblem(scope, currentAuthorization);
      if (scopeProblem !== undefined) throw epochIssue(scopeProblem);
      const authorityScopeCid = scope as string;
      // The returned token stays inside the original Write until COMMIT has
      // returned. A missing return never issues a second token or retries SQL.
      return journal.store.write(rows => journal.epoch.withOriginal(rows, fundBody, authority => {
        const now = observeClock();
        const epochNonce = randomBytes(32).toString('hex');
        const prepared = runtime.clientPrepareNodeSubmissionEpochIssue(authority.custody,
          authorityScopeCid, epochNonce, ...encodeJournalWord64(now, 'i64'), submissionEpochTtlMs,
          ...encodeJournalWord64(authority.revision, 'i64'));
        if (runtimeIsError(prepared)) {
          const code = runtimeField(prepared, 0);
          if (typeof code === 'string') throw epochIssue(code);
        }
        const selected = checked(prepared);
        const wire = runtimeField(selected, 0);
        const notBefore = runtimeField(selected, 1), expiresAt = runtimeField(selected, 2);
        const successor = runtimeUnboxedReferenceOption(runtimeField(selected, 3));
        if (typeof wire !== 'string' || typeof notBefore !== 'number' || typeof expiresAt !== 'number' ||
            successor !== undefined && !(successor instanceof Uint8Array)) {
          throw epochIssue('InvalidClientSubmissionEpochOperation');
        }
        const authenticator = authority.seal(wire);
        if (successor !== undefined) rows.compareExchange(authorityTarget, authority.revision, successor);
        return Object.freeze({version: 'actql-submission-epoch/0.1' as const,
          authorityScopeCid, epochNonce, notBefore, expiresAt, authenticator});
      }));
    },
  });
}
