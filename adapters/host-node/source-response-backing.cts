'use strict';

// Physical byte storage only. This helper does not authenticate a startup,
// create Source capacity, admit managed decode or authorize HTTP. The actual
// private installation retains ONE instance and its original Resource ports;
// another instance or a scope-looking object cannot replace that membership.
import bufferModule = require('node:buffer');
import util = require('node:util');

const {Buffer} = bufferModule;
const {isPromise} = util.types;

type Buffer = bufferModule.Buffer;
type Ports = {
  assertSourceCurrent(scope: unknown): unknown;
  reserveResponseStorage(scope: unknown, bytes: number): unknown;
  borrowResponseStorage(scope: unknown, original: unknown, read: object, offset: number, bytes: number): unknown;
  returnResponseBorrow(scope: unknown, original: unknown, read: object, borrowed: object): unknown;
};
type Failure = Readonly<{cause: unknown}>;
type FailureState = {firstError?: Failure; lastError?: Failure};
type PoolState = FailureState & {
  scope: unknown;
  bytes: number;
  maxLoans: number;
  allocated: number;
  children: LoanState[];
  original: unknown;
  closing: boolean;
};
type LoanState = FailureState & {
  parent: PoolState;
  scope: unknown;
  readOriginal: object;
  offset: number;
  maxBytes: number;
  written: number;
  borrowed?: object;
  borrowObservation: unknown;
  buffer?: Buffer;
  entered: boolean;
  finished: boolean;
  failed: boolean;
  writerStopped: boolean;
  aliasesReleased: boolean;
  returned: boolean;
  body?: Buffer;
};
const alloc = Buffer.alloc, isBuffer = Buffer.isBuffer;
const copy = Buffer.prototype.copy, subarray = Buffer.prototype.subarray;
const apply = Reflect.apply, descriptor = Object.getOwnPropertyDescriptor;
const freeze = Object.freeze, integer = Number.isSafeInteger;
const NativeWeakMap = WeakMap;
const get = WeakMap.prototype.get, set = WeakMap.prototype.set;
const NativeError = Error;

function fail(code: string): never { throw Object.assign(new NativeError(code), {code}); }
function callback<Key extends keyof Ports>(receiver: object, name: Key): Ports[Key] {
  const d = descriptor(receiver, name);
  if (d === undefined || !Object.hasOwn(d, 'value') || typeof d.value !== 'function') {
    fail('InvalidSourceResponseBackingPorts');
  }
  return d.value as Ports[Key];
}

function createSourceResponseBackingOwner(ports: object) {
  const current = callback(ports, 'assertSourceCurrent');
  const reserve = callback(ports, 'reserveResponseStorage');
  const borrow = callback(ports, 'borrowResponseStorage');
  const returned = callback(ports, 'returnResponseBorrow');
  const pools = new NativeWeakMap<object, PoolState>(), loans = new NativeWeakMap<object, LoanState>();
  // Strong original records deliberately survive alias-cut and child return.
  // The process/module domain, not GC or a Source close, owns this allocation.
  // Each supported installation has one finite reservation. Every response
  // gets a separate actual ArrayBuffer: exposing Buffer.buffer must not expose
  // another response. No returned allocation is reused or replenished.
  const originals: PoolState[] = [];
  let attempted = false;
  const requireCurrent = (scope: unknown) => apply(current, ports, [scope]);
  function poolFor(pool: object, scope: unknown) {
    const state = apply(get, pools, [pool]) as PoolState | undefined;
    if (state === undefined || state.scope !== scope) fail('ForeignSourceResponseBacking');
    return state;
  }
  function loanFor(loan: object) {
    const state = apply(get, loans, [loan]) as LoanState | undefined;
    if (state === undefined) fail('ForeignSourceResponseBacking');
    return state;
  }
  function remember(state: FailureState, cause: unknown) {
    const record = freeze({cause});
    state.firstError ??= record;
    state.lastError = record;
  }
  function allocate(scope: unknown, bytes: number, maxLoans: number) {
    requireCurrent(scope);
    if (attempted || !integer(bytes) || bytes < 1 || bytes > 2147483647 ||
        !integer(maxLoans) || maxLoans < 1 || maxLoans > 128) {
      fail('SourceResponseBackingUnavailable');
    }
    attempted = true;
    const pool: object = freeze(Object.create(null));
    const state: PoolState = {scope, bytes, maxLoans, allocated: 0, children: [],
      original: undefined, closing: false,
      firstError: undefined, lastError: undefined};
    apply(set, pools, [pool, state]);
    originals[originals.length] = state;
    try {
      // Reserve through the original Resource before allocation. Returning
      // DATA here is not itself a capacity proof: only the actual private
      // installation may supply these fixed original ports and use its pool.
      state.original = apply(reserve, ports, [scope, bytes]);
      if (state.original === undefined || isPromise(state.original)) {
        fail('SourceResponseBackingUnavailable');
      }
      requireCurrent(scope);
      return pool;
    } catch (cause) {
      state.closing = true;
      remember(state, cause);
      // An allocation/reservation failure retains its original record and
      // cause. Never retry alloc, fabricate zero use or return parent credit.
      throw cause;
    }
  }
  function acquire(pool: object, scope: unknown, readOriginal: unknown, maxBytes: number) {
    const parent = poolFor(pool, scope);
    requireCurrent(scope);
    if (parent.closing || parent.original === undefined || !integer(maxBytes) ||
        maxBytes < 1 || maxBytes > parent.bytes - parent.allocated ||
        parent.children.length >= parent.maxLoans ||
        readOriginal === null || (typeof readOriginal !== 'object' && typeof readOriginal !== 'function')) {
      fail('SourceResponseBackingUnavailable');
    }
    const loan: object = freeze(Object.create(null));
    const state: LoanState = {parent, scope, readOriginal, offset: parent.allocated, maxBytes,
      written: 0, borrowed: undefined, borrowObservation: undefined, buffer: undefined,
      entered: false, finished: false, failed: false,
      writerStopped: false, aliasesReleased: false, returned: false,
      body: undefined, firstError: undefined, lastError: undefined};
    // Commit the non-reusable window and partial original BEFORE the original
    // borrow callback can fail or reenter. Other children remain independent.
    parent.allocated += maxBytes;
    parent.children[parent.children.length] = state;
    apply(set, loans, [loan, state]);
    try {
      const borrowed = apply(borrow, ports,
        [scope, parent.original, readOriginal, state.offset, maxBytes]);
      state.borrowObservation = borrowed;
      if (borrowed === null || (typeof borrowed !== 'object' && typeof borrowed !== 'function') ||
          isPromise(borrowed)) {
        fail('SourceResponseBackingUnavailable');
      }
      state.borrowed = borrowed;
      requireCurrent(scope);
      // Allocate the full original response backing BEFORE httpsRequest/read.
      // Never use pooled slices: the consumer can observe Buffer.buffer.
      // offset is only the monotonic reservation census, not a physical
      // pointer or a claim that different native allocations share a mapping.
      state.buffer = apply(alloc, Buffer, [maxBytes]);
      requireCurrent(scope);
      return loan;
    } catch (cause) {
      remember(state, cause);
      // No writer, loan token or body escaped this failed constructor. Its
      // write path and external aliases are absent by construction, NOT by a
      // socket/Promise/GC observation. The same acquired borrow still needs
      // the captured original Resource return. The physical Buffer, if any,
      // remains charged to this process/module even after that child return.
      state.failed = true;
      state.writerStopped = true;
      state.aliasesReleased = true;
      const cleanupHandle = freeze({status: () => status(loan), retry: () => settle(loan)});
      const carrier = new NativeError('SourceResponseBackingCleanupPending', {cause}) as Error & {
        code: string; cleanupHandle: typeof cleanupHandle;
      };
      carrier.code = 'SourceResponseBackingCleanupPending';
      carrier.cleanupHandle = cleanupHandle;
      throw carrier;
    }
  }
  function start(loan: object, scope: unknown, readOriginal: unknown) {
    const state = loanFor(loan);
    requireCurrent(scope);
    if (state.scope !== scope || state.readOriginal !== readOriginal || state.entered ||
        state.parent.closing || state.borrowed === undefined || state.writerStopped) {
      fail('ForeignSourceResponseBacking');
    }
    state.entered = true;
    return freeze({
      write(chunk: unknown) {
        try {
          requireCurrent(state.scope);
          if (state.parent.closing || state.writerStopped || state.finished ||
              state.failed || !isBuffer(chunk) || chunk.length > state.maxBytes - state.written) {
            fail('SourceResponseBodyLimit');
          }
          apply(copy, chunk, [state.buffer, state.written]);
          state.written += chunk.length;
          requireCurrent(state.scope);
        } catch (cause) {
          state.failed = true;
          remember(state, cause);
          throw cause;
        }
      },
      finish(): Buffer | undefined {
        requireCurrent(state.scope);
        if (state.parent.closing || state.writerStopped || state.finished || state.failed) {
          fail('SourceResponseBodyUnavailable');
        }
        state.finished = true;
        state.body = apply(subarray, state.buffer, [0, state.written]);
        requireCurrent(state.scope);
        return state.body;
      },
      // The original receive owner calls this after cutting its write path.
      // It is not a socket/FD/native ACK and releases no physical byte credit.
      stop() { state.writerStopped = true; },
    });
  }
  function releaseAliases(loan: object, scope: unknown, readOriginal: unknown) {
    const state = loanFor(loan);
    if (state.scope !== scope || state.readOriginal !== readOriginal) {
      fail('ForeignSourceResponseBacking');
    }
    state.aliasesReleased = true;
    state.body = undefined;
  }
  function settle(loan: object) {
    const state = loanFor(loan);
    // A missing/invalid borrow reply is Unknown, not an empty borrow to return.
    // Its original partial record stays retained; never call Resource with an
    // invented token or infer that the failed producer acquired nothing.
    if (state.borrowed === undefined || state.returned ||
        !state.writerStopped || !state.aliasesReleased) return status(loan);
    try {
      // Only the original Resource return may acknowledge the child borrow.
      // Promise/undefined/truthiness or writer.stop alone never does so.
      if (apply(returned, ports, [state.scope, state.parent.original,
          state.readOriginal, state.borrowed]) === true) state.returned = true;
    } catch (cause) { remember(state, cause); }
    return status(loan);
  }
  function status(loan: object) {
    const state = loanFor(loan);
    return freeze({pending: !state.returned, writerStopped: state.writerStopped,
      aliasesReleased: state.aliasesReleased, borrowReturned: state.returned,
      parentBytesReleased: false});
  }
  function close(pool: object, scope: unknown) { poolFor(pool, scope).closing = true; }
  function poolStatus(pool: object, scope: unknown) {
    const state = poolFor(pool, scope);
    return freeze({bytes: state.bytes, allocated: state.allocated,
      children: state.children.length, closing: state.closing,
      backingRetained: state.children.some(child => child.buffer !== undefined),
      parentBytesReleased: false});
  }
  return freeze({allocate, acquire, start, releaseAliases, settle, status, close, poolStatus});
}
const backing = module.exports = {createSourceResponseBackingOwner};
freeze(module.exports);
export = backing as Readonly<typeof backing>;
