import {prepareInstalledRemoteRuntimeRegistration} from
  './remote-dispatch-runtime.mjs';
import type {remoteStandardSourceControl} from '../host-common/remote-standard-source-control.mjs';

type Common = ReturnType<typeof remoteStandardSourceControl>;
type CommonClaim = Parameters<Common['authorize']>[1];
type Portable<Claim> = Pick<Common, 'requestCid' | 'feed' | 'finish' | 'cancel' |
  'captured' | 'release' | 'failureCode' | 'failureCleanupPending' | 'retryFailureCleanup'> & {
  start(factory: unknown, dispatch: unknown, binding: unknown, claim: Claim,
    available: PhysicalObservation, release: PhysicalObservation): unknown;
  authorize(session: unknown, claim: Claim): boolean;
};
type PhysicalObservation = () => boolean;
type Signal = Readonly<{signal?: AbortSignal}>;
type CleanupState = {pending: boolean; errors: readonly unknown[]};
type CleanupHandle = {status(): CleanupState; retry(): Promise<CleanupState>};
type CleanupError = Error & {code: string; primaryFailure?: unknown; cleanupPending?: boolean;
  cleanupErrors?: readonly unknown[]; cleanupHandle?: CleanupHandle};
type FailureControl = Pick<Common, 'cancel' | 'failureCode' | 'failureCleanupPending' | 'retryFailureCleanup'>;

type SourceOptions<Claim, Output> = {
  portable?: Portable<Claim>; factory?: unknown;
  executeCaptured?: (source: unknown, options: Signal) => Output | PromiseLike<Output>;
};
type Receiver<Claim> = {
  claim(requestCid: string): Claim;
  consume(requestCid: string, authorize: (claim: Claim) => boolean,
    accept: (index: number, frame: Uint8Array) => Promise<void>, signal?: AbortSignal): unknown;
};
type SessionControl<Claim, Output> = FailureControl & {
  requestCid(dispatch: unknown, binding: unknown): unknown;
  prepare(dispatch: unknown, binding: unknown, claim: Claim,
    available: PhysicalObservation, release: PhysicalObservation): unknown;
  authorize(session: unknown, claim: Claim): unknown;
  feed(session: unknown, index: number, frame: Uint8Array): unknown;
  finish(session: unknown, options: Signal): Output | PromiseLike<Output>;
};
type DirectOptions<Claim, Output> = {receiver?: Receiver<Claim>; control?: SessionControl<Claim, Output>};
type Invocation = Signal & Readonly<{dispatch?: unknown; inputBinding?: unknown}>;

type Registration = NonNullable<Parameters<typeof prepareInstalledRemoteRuntimeRegistration>[0]>;
type Load = NonNullable<Registration['load']>;
type Output = Awaited<ReturnType<Awaited<ReturnType<Load>>>>;
type RegistrationOptions = Omit<Registration, 'load'> & {
  receiver?: Receiver<CommonClaim>; portable?: Portable<CommonClaim>;
  loadSourceExecution?: (bundle: Parameters<Load>[0]) => Omit<SourceOptions<CommonClaim, Output>, 'portable'> |
    PromiseLike<Omit<SourceOptions<CommonClaim, Output>, 'portable'>>;
};

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};

function method<Name extends string>(value: unknown, name: Name): value is Record<Name, (...args: never[]) => unknown> {
  return value !== null && typeof value === 'object' && typeof (value as Record<string, unknown>)[name] === 'function';
}

const member = (value: unknown, name: string): unknown => {
  try {
    return value !== null &&
      (typeof value === 'object' || typeof value === 'function')
      ? (value as Record<string, unknown>)[name] : undefined;
  } catch { return undefined; }
};

const cleanupState = (handle: unknown, required: boolean): CleanupState => {
  if (!required) return {pending: false, errors: []};
  if (!method(handle, 'status')) return {pending: true, errors: []};
  try {
    const state = handle.status() as {pending?: unknown; errors?: unknown} | null;
    return state !== null && typeof state === 'object' &&
      typeof state.pending === 'boolean'
      ? {pending: state.pending,
        errors: Array.isArray(state.errors) ? [...state.errors] : []}
      : {pending: true, errors: []};
  } catch (error) {
    return {pending: true, errors: [error]};
  }
};

function outputCleanupFailure(primary: unknown, output: unknown) {
  const diagnostics: unknown[] = [];
  let closed = false;
  const close = async () => {
    if (closed) return;
    if (!method(output, 'close')) {
      diagnostics.push(new Error('RemoteStandardOutputCleanupUnavailable'));
      return;
    }
    try {
      await output.close();
      closed = true;
    } catch (error) {
      diagnostics.push(error);
    }
  };
  const failure: CleanupError = Object.assign(
    new Error('RemoteStandardInputReleasePending', {cause: primary}),
    {code: 'RemoteStandardInputReleasePending'},
  );
  const status = () => Object.freeze({
    pending: !closed,
    errors: Object.freeze([...diagnostics]),
  });
  const handle = Object.freeze({
    status,
    async retry() {
      await close();
      failure.cleanupPending = !closed;
      failure.cleanupErrors = status().errors;
      return status();
    },
  });
  failure.cleanupPending = true;
  failure.cleanupErrors = Object.freeze([]);
  failure.cleanupHandle = handle;
  return failure;
}

async function failureEnvelope(primary: unknown, session: unknown, control: FailureControl) {
  const diagnostics: unknown[] = [];
  const upstreamRequired = member(primary, 'cleanupPending') === true;
  const upstream = upstreamRequired
    ? member(primary, 'cleanupHandle') : undefined;
  let inputFailure: unknown;
  let inputOwned = true;
  let envelope: CleanupError | undefined;
  const upstreamState = () => cleanupState(upstream, upstreamRequired);
  const inputState = () => {
    if (inputOwned) return {pending: true, errors: []};
    try {
      return {
        pending: control.failureCleanupPending(inputFailure) === true,
        errors: [],
      };
    } catch (error) {
      return {pending: true, errors: [error]};
    }
  };
  const status = () => {
    const execution = upstreamState();
    const input = inputState();
    return Object.freeze({
      pending: execution.pending || input.pending,
      errors: Object.freeze([
        ...execution.errors,
        ...input.errors,
        ...diagnostics,
      ]),
    });
  };
  const retry = async () => {
    let execution = upstreamState();
    if (execution.pending && method(upstream, 'retry')) {
      try { await upstream.retry(); }
      catch (error) { diagnostics.push(error); }
      execution = upstreamState();
    }
    if (!execution.pending && inputOwned) {
      try {
        inputFailure = control.cancel(session);
        inputOwned = false;
      } catch (error) {
        diagnostics.push(error);
      }
    }
    if (!inputOwned && inputState().pending) {
      try { control.retryFailureCleanup(inputFailure); }
      catch (error) { diagnostics.push(error); }
    }
    const state = status();
    if (envelope !== undefined) {
      envelope.cleanupPending = state.pending;
      envelope.cleanupErrors = state.errors;
    }
    return state;
  };
  await retry();
  let code = typeof member(primary, 'code') === 'string'
    ? member(primary, 'code') as string : 'RemoteStandardExecutionFailed';
  if (!inputOwned) {
    try { code = control.failureCode(inputFailure); }
    catch (error) { diagnostics.push(error); }
  }
  envelope = Object.assign(
    new Error(code, {cause: primary}),
    {code, primaryFailure: primary},
  );
  const handle = Object.freeze({
    status,
    retry,
  });
  envelope.cleanupHandle = handle;
  envelope.cleanupPending = status().pending;
  envelope.cleanupErrors = status().errors;
  return envelope;
}

/**
 * Adapt the generated MoonBit direct-source control to the asynchronous
 * execution hook owned by one verified runtime component. MoonBit keeps the
 * input admission and release owner; the hook only executes the captured
 * source after verification has completed.
 */
export function createRemoteStandardSourceSessionControl<Claim, Output>({
  portable,
  factory,
  executeCaptured,
}: SourceOptions<Claim, Output> = {}) {
  if (portable === null || typeof portable !== 'object' ||
      typeof portable.requestCid !== 'function' ||
      typeof portable.start !== 'function' ||
      typeof portable.authorize !== 'function' ||
      typeof portable.feed !== 'function' ||
      typeof portable.finish !== 'function' ||
      typeof portable.cancel !== 'function' ||
      typeof portable.captured !== 'function' ||
      typeof portable.release !== 'function' ||
      typeof portable.failureCode !== 'function' ||
      typeof portable.failureCleanupPending !== 'function' ||
      typeof portable.retryFailureCleanup !== 'function' ||
      factory === undefined || typeof executeCaptured !== 'function') {
    fail('InvalidRemoteStandardSourceSessionControl');
  }
  return Object.freeze({
    requestCid(_dispatch: unknown, binding: unknown) {
      return portable.requestCid(factory, binding);
    },
    prepare(dispatch: unknown, binding: unknown, claim: Claim,
      available: PhysicalObservation, release: PhysicalObservation) {
      return portable.start(
        factory,
        dispatch,
        binding,
        claim,
        available,
        release,
      );
    },
    authorize: portable.authorize,
    feed: portable.feed,
    async finish(session: unknown, {signal}: Signal = {}) {
      signal?.throwIfAborted();
      const source = portable.finish(session);
      if (source === undefined) fail('RemoteStandardInputRejected');
      const captured = portable.captured(source);
      signal?.throwIfAborted();
      const output = await executeCaptured(captured, {signal});
      if (signal?.aborted) {
        const primary = signal.reason;
        if (!method(output, 'close')) {
          throw outputCleanupFailure(primary, output);
        }
        try { await output.close(); }
        catch { throw outputCleanupFailure(primary, output); }
        throw primary;
      }
      let releaseFailure: unknown;
      try {
        if (portable.release(source) !== true) {
          releaseFailure = new Error('RemoteStandardInputReleasePending');
        }
      } catch (error) {
        releaseFailure = error;
      }
      if (releaseFailure !== undefined) {
        throw outputCleanupFailure(releaseFailure, output);
      }
      return output;
    },
    cancel: portable.cancel,
    failureCode: portable.failureCode,
    failureCleanupPending: portable.failureCleanupPending,
    retryFailureCleanup: portable.retryFailureCleanup,
  });
}

/**
 * Connect a retained direct-Transfer receiver to a registered MoonBit task
 * session. JavaScript owns only asynchronous physical streaming. The supplied
 * control owns binding admission, framing, row verification, Run creation,
 * execution, output facts, and cleanup eligibility.
 */
export function createRemoteStandardDirectExecution<Claim, Output>({receiver, control}: DirectOptions<Claim, Output> = {}) {
  if (!method(receiver, 'claim') || !method(receiver, 'consume') ||
      control === null || typeof control !== 'object' ||
      typeof control.requestCid !== 'function' ||
      typeof control.prepare !== 'function' ||
      typeof control.authorize !== 'function' ||
      typeof control.feed !== 'function' ||
      typeof control.finish !== 'function' ||
      typeof control.cancel !== 'function' ||
      typeof control.failureCode !== 'function' ||
      typeof control.failureCleanupPending !== 'function' ||
      typeof control.retryFailureCleanup !== 'function') {
    fail('InvalidRemoteStandardDirectExecution');
  }
  return async function execute({dispatch, inputBinding, signal}: Invocation = {}) {
    if (dispatch === undefined || inputBinding === undefined) {
      fail('RemoteStandardInputBindingMissing');
    }
    signal?.throwIfAborted();
    const requestCid = control.requestCid(dispatch, inputBinding);
    if (typeof requestCid !== 'string' || requestCid.length === 0) {
      fail('RemoteStandardTransferRequestMissing');
    }
    const claimed = receiver.claim(requestCid);
    let physicalAvailable = true;
    let terminal = false;
    let session: unknown;
    try {
      session = control.prepare(
        dispatch,
        inputBinding,
        claimed,
        () => physicalAvailable,
        () => {
          physicalAvailable = false;
          return true;
        },
      );
      await receiver.consume(
        requestCid,
        current => control.authorize(session, current) === true,
        async (index, frame) => {
          signal?.throwIfAborted();
          if (control.feed(session, index, frame) !== true) {
            fail('RemoteStandardInputRejected');
          }
        },
        signal,
      );
      signal?.throwIfAborted();
      const output = await control.finish(session, {signal});
      terminal = true;
      return output;
    } catch (primary) {
      if (session === undefined || terminal) throw primary;
      throw await failureEnvelope(primary, session, control);
    }
  };
}

/**
 * Register one direct-input task from the exact verified active component.
 * The component loader returns only a MoonBit session control; it cannot
 * replace the common runtime registration or install an arbitrary executor.
 */
export async function prepareInstalledRemoteStandardDirectRegistration({
  receiver,
  portable,
  loadSourceExecution,
  ...registration
}: RegistrationOptions = {}): Promise<Awaited<ReturnType<typeof prepareInstalledRemoteRuntimeRegistration>>> {
  if (typeof loadSourceExecution !== 'function') {
    fail('InvalidRemoteStandardSourceLoader');
  }
  return await prepareInstalledRemoteRuntimeRegistration({
    ...registration,
    load: async bundle => {
      const selected = await loadSourceExecution(bundle);
      if (selected === null || typeof selected !== 'object') {
        fail('InvalidRemoteStandardSourceExecution');
      }
      const control = createRemoteStandardSourceSessionControl({
        portable,
        factory: selected.factory,
        executeCaptured: selected.executeCaptured,
      });
      return createRemoteStandardDirectExecution({receiver, control});
    },
  });
}
