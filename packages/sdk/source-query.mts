import {captureQueryResultRead, collectCapturedResult} from './internal/result-read.mjs';
import {selectSourceQueryResult} from './internal/client-observation.generated.mjs';

import type {ClientError as PublicClientError, Execution, QueryOptions, Result,
  ResultPromise, RunState, SourceRunOptions, SubmissionInput} from './index.mjs';
import type {ClientSourceFormat} from '@actql/client-wire';
import type {ClientError as ClientErrorConstructor} from './internal/errors.mjs';

type RetainResult = (original: object, result?: object) => SubmissionInput | undefined;
type RetainFailure = (execution: Execution, error: PublicClientError, cause?: unknown) => void;
type SubmitText = (text: string, options: SourceRunOptions) => Promise<Execution>;
type CaptureAdmission = (format: ClientSourceFormat, text: string, parameters: unknown,
  options: QueryOptions | undefined, capture: (submit: SubmitText) => Promise<Execution>) => Promise<Execution>;
type ReadKind = Parameters<typeof captureQueryResultRead>[2];

// A query composes existing admission, observation and Result owners. It never
// resubmits, reconciles a Run, answers a Checkpoint, or retries a Result read.
const queryOptionNames = new Set(['requestId', 'submissionRef', 'attemptId', 'signal', 'result',
  'parameterDeclarations', 'executionProfile']);

function executionError(ClientError: typeof ClientErrorConstructor, retainFailure: RetainFailure,
  code: string, execution: Execution, requestId: string, state?: RunState, cause?: unknown) {
  const error = new ClientError(code, {requestId,
    executionRef: execution.ref});
  // Live handles, observations and underlying failures are explicit inspection
  // material, not part of a default JSON diagnostic.
  Object.defineProperties(error, {
    execution: {value: execution},
    ...(state === undefined ? {} : {observation: {value: state}}),
    ...(cause === undefined ? {} : {cause: {value: cause}}),
  });
  retainFailure(execution, error, cause);
  return error;
}

function collectAfterQuery<T,>(query: Promise<Result>, retainResult: RetainResult, capture: () => T,
  read: (result: Result, captured: T) => Promise<unknown>) {
  let captured: T, captureError: unknown, captureFailed = false;
  try { captured = capture(); }
  catch (cause) { captureFailed = true; captureError = cause; }
  // Capture arguments immediately, but always observe the eager query. Its
  // admission/held/observation failure takes precedence and keeps its identity;
  // a local argument failure must not leave that query rejection orphaned.
  const collected = query.then(result => {
    if (captureFailed) throw captureError;
    return read(result, captured!);
  });
  retainResult(query, collected);
  return collected;
}

export function sourceQuery(run: SubmitText, ClientError: typeof ClientErrorConstructor,
  retainResult: RetainResult, retainFailure: RetainFailure, format: ClientSourceFormat,
  text: string, parameters: unknown, options: QueryOptions | undefined,
  beforeResultRead?: Parameters<typeof captureQueryResultRead>[0],
  assertResultReadCurrent?: Parameters<typeof captureQueryResultRead>[1], captureAdmission?: CaptureAdmission): ResultPromise {
  let requestId: string | undefined, admission: Promise<Execution>, signal: AbortSignal | undefined,
    selectedResult: string | undefined;
  const capture = (submit: SubmitText) => {
    // A selected query intake observes the original omission before this
    // SDK-owned default or any caller option/property access is performed.
    if (options === undefined) options = {};
    requestId = options?.submissionRef?.nonce ?? options?.requestId;
    if (requestId !== undefined && (typeof requestId !== 'string' || !requestId)) {
      throw new ClientError('InvalidRequestId');
    }
    if (options === null || typeof options !== 'object' ||
        Array.isArray(options) ||
        Object.keys(options).some(key => !queryOptionNames.has(key))) {
      throw new ClientError('InvalidQueryOptions');
    }
    selectedResult = options.result;
    if (selectedResult !== undefined &&
        (typeof selectedResult !== 'string' || !selectedResult)) {
      throw new ClientError('InvalidResultName');
    }
    if (parameters !== undefined && parameters !== null &&
        (typeof parameters !== 'object' || Array.isArray(parameters))) {
      throw new ClientError('InvalidQueryParameters');
    }
    signal = options.signal;
    const executionProfile = options.executionProfile;
    if (Object.hasOwn(options, 'executionProfile') && executionProfile !== 'debug') {
      throw new ClientError('InvalidQueryOptions');
    }
    // The submit path captures source/declarations/parameters synchronously,
    // before credentials or I/O. Do not serialize caller-owned inputs twice.
    const attemptId = options.attemptId;
    const namedRequestId = options.requestId;
    const submissionRef = options.submissionRef;
    const parameterDeclarations = options.parameterDeclarations;
    const named = namedRequestId === undefined ? {} : {requestId: namedRequestId};
    const identity = submissionRef === undefined ? named : {...named, submissionRef};
    return submit(text, {format, parameters, ...(signal === undefined ? {} : {signal}), readOnly: true,
      ...(executionProfile === undefined ? {} : {executionProfile}),
      ...(attemptId === undefined ? {} : {attemptId}), ...identity,
      ...(parameterDeclarations === undefined ? {} : {parameterDeclarations})});
  };
  try {
    admission = captureAdmission === undefined ? capture(run)
      : captureAdmission(format, text, parameters, options, capture);
  } catch (cause) {
    // An unreadable option has no admission identity; expose one local call ID
    // consistently without evaluating the accessor again or sending anything.
    requestId ??= crypto.randomUUID();
    admission = Promise.reject(cause);
  }
  requestId = retainResult(admission)?.requestId ?? requestId ?? crypto.randomUUID();
  const query = admission.then(async execution => {
    let state;
    try { state = await execution.wait({until: 'terminal', ...(signal === undefined ? {} : {signal})}); }
    catch (cause) {
      throw executionError(ClientError, retainFailure, 'QueryObservationUnknown', execution,
        requestId!, undefined, cause);
    }
    const selection = selectSourceQueryResult(state, selectedResult);
    if ('code' in selection) {
      throw executionError(ClientError, retainFailure, selection.code, execution, requestId!, state);
    }
    const result = execution.result(selection.name);
    retainResult(execution, result);
    return result;
  });
  retainResult(admission, query);
  const collectSelected = (kind: ReadKind, schemaOrOptions: unknown, options?: unknown) => collectAfterQuery(query,
    retainResult, () => captureQueryResultRead(beforeResultRead, assertResultReadCurrent,
      kind, schemaOrOptions, options), (result, token) => collectCapturedResult(result, token));
  // Keep one native Promise. Native chaining/assimilation and repeated awaits
  // share this operation; each explicitly requested collection opens a read.
  Object.defineProperties(query, {
    requestId: {value: requestId, enumerable: true},
    // Both transport modes consume this call's captured options and schema
    // through the existing nominal Result, rather than a second public intake.
    all: {value: (schemaOrOptions: unknown, options?: unknown) => collectSelected('all', schemaOrOptions, options)},
    one: {value: (options?: unknown) => collectSelected('one', options, undefined)},
    scalar: {value: (options?: unknown) => collectSelected('scalar', options, undefined)},
  });
  // The SDK properties above are immutable, but the native Promise must stay
  // extensible: Node attaches async-context state when hooks become active.
  return query as ResultPromise;
}
