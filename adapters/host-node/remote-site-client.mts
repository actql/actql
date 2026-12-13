import {request as httpsRequest, type RequestOptions} from 'node:https';
import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';

type SiteControl = ReturnType<typeof remoteSiteControl>;
type ResponseProjectionControl = Pick<SiteControl,
  'identity' | 'responseProjection' | 'responseEvidence' | 'responseSubject' |
  'responseMeasurement' | 'evidenceIdentity' | 'evidenceJson' |
  'managedOutputMeasurementIdentity' | 'managedOutputMeasurementJson' |
  'managedOutputSubjectIdentity' | 'managedOutputSubjectJson'>;
type DispatchControl = ResponseProjectionControl & Pick<SiteControl,
  'requestJson' | 'prepareInputBinding' | 'pollJson' | 'journalKey' | 'admitResponseJson' |
  'responseLimitIssue' | 'decodeHttpReply'>;
type DispatchOptions = Readonly<{
  origin: string;
  ca: NonNullable<RequestOptions['ca']>;
  cert: NonNullable<RequestOptions['cert']>;
  key: NonNullable<RequestOptions['key']>;
  servername?: string;
  control: DispatchControl;
  dispatch: Parameters<DispatchControl['requestJson']>[0];
  inputBindingBody?: string;
  signal?: AbortSignal;
  maxResponseBytes?: number;
}>;

const fail: (code: string, cause?: unknown, details?: object) => never =
    (code, cause, details = {}) => {
  throw Object.assign(new Error(code, {cause}), {code, ...details});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;

export function projectRemoteDispatchResponse(
  control: ResponseProjectionControl,
  dispatch: Parameters<ResponseProjectionControl['identity']>[0],
  admitted: Parameters<ResponseProjectionControl['responseProjection']>[0],
  {statusReply = false} = {},
) {
  const projection = control.responseProjection(admitted);
  const evidence = control.responseEvidence(admitted);
  const subject = control.responseSubject(admitted);
  const measurement = control.responseMeasurement(admitted);
  return Object.freeze({
    dispatchRequestCid: control.identity(dispatch),
    revision: projection[0],
    state: Object.freeze(projection.slice(1)),
    ...(statusReply ? {
      evidence,
      evidenceCid: evidence === undefined
        ? undefined
        : control.evidenceIdentity(evidence),
      evidenceWire: evidence === undefined
        ? undefined
        : control.evidenceJson(evidence),
      measurement,
      measurementCid: measurement === undefined
        ? undefined
        : control.managedOutputMeasurementIdentity(measurement),
      measurementWire: measurement === undefined
        ? undefined
        : control.managedOutputMeasurementJson(measurement),
      subject,
      subjectCid: subject === undefined
        ? undefined
        : control.managedOutputSubjectIdentity(subject),
      subjectWire: subject === undefined
        ? undefined
        : control.managedOutputSubjectJson(subject),
    } : {}),
  });
}

async function exchangeRemoteDispatch({
  origin,
  ca,
  cert,
  key,
  servername = 'localhost',
  control,
  dispatch,
  inputBindingBody,
  signal,
  maxResponseBytes = 16_384,
}: DispatchOptions = {} as DispatchOptions,
operation: 'dispatch' | 'query' | 'cancel' | 'release' = 'dispatch'): Promise<ReturnType<typeof projectRemoteDispatchResponse>> {
  if (!text(origin) || ca === undefined || cert === undefined ||
      key === undefined || !text(servername) ||
      control === null || typeof control !== 'object' ||
      typeof control.requestJson !== 'function' ||
      typeof control.prepareInputBinding !== 'function' ||
      typeof control.pollJson !== 'function' ||
      typeof control.journalKey !== 'function' ||
      typeof control.identity !== 'function' ||
      typeof control.admitResponseJson !== 'function' ||
      typeof control.responseLimitIssue !== 'function' ||
      typeof control.decodeHttpReply !== 'function' ||
      typeof control.responseProjection !== 'function' ||
      typeof control.responseEvidence !== 'function' ||
      typeof control.responseSubject !== 'function' ||
      typeof control.responseMeasurement !== 'function' ||
      dispatch === undefined || !Number.isSafeInteger(maxResponseBytes) ||
      maxResponseBytes <= 0 ||
      (operation === 'dispatch' && typeof inputBindingBody !== 'string')) {
    fail('InvalidRemoteSiteClientConfiguration');
  }
  const body = operation === 'dispatch'
    ? control.pollJson(
      dispatch,
      control.prepareInputBinding(inputBindingBody as string),
    )
    : control.requestJson(dispatch);
  const bodyBytes = Buffer.from(body, 'utf8');
  const parts = control.journalKey(dispatch);
  const suffix = operation === 'query'
    ? '/query'
    : operation === 'cancel'
      ? '/cancel'
      : operation === 'release' ? '/release' : '';
  const path = `/v1/sites/${encodeURIComponent(parts[1])}/generations/` +
    `${parts[2]}/dispatches${suffix}`;
  const limit = BigInt(maxResponseBytes);
  const reply = await new Promise<Readonly<{status: number; chunks: Buffer[]; length: number}>>((resolve, reject) => {
    const request = httpsRequest(new URL(path, origin), {
      method: 'POST',
      ca,
      cert,
      key,
      servername,
      minVersion: 'TLSv1.3',
      signal,
      headers: {
        'content-type': 'application/json',
        'content-length': String(bodyBytes.byteLength),
        'actql-dispatch-cid': control.identity(dispatch),
      },
    }, response => {
      const chunks: Buffer[] = [];
      let length = 0;
      response.on('data', (chunk: Buffer) => {
        length += chunk.byteLength;
        const issue = control.responseLimitIssue(BigInt(length), limit);
        if (issue !== '') response.destroy(Object.assign(new Error(issue), {code: issue}));
        else chunks.push(chunk);
      });
      response.on('error', reject);
      response.on('end', () => resolve({
        status: response.statusCode ?? 0,
        chunks, length,
      }));
    });
    request.on('error', reject);
    request.end(bodyBytes);
  });
  let decoded;
  try {
    decoded = control.decodeHttpReply(reply.status, () => Buffer.concat(reply.chunks, reply.length));
  } catch (cause) {
    fail('InvalidRemoteSiteResponse', cause);
  }
  if (decoded.code !== '') fail(decoded.code, undefined,
    decoded.status === 0 ? {} : {status: decoded.status});
  const statusReply = operation === 'query' || operation === 'release';
  let admitted;
  try {
    admitted = control.admitResponseJson(decoded.body, dispatch, statusReply);
  } catch (cause) {
    fail('InvalidRemoteSiteResponse', cause);
  }
  return projectRemoteDispatchResponse(control, dispatch, admitted, {statusReply});
}

export function sendRemoteDispatch(options: DispatchOptions & {inputBindingBody: string}) {
  return exchangeRemoteDispatch(options, 'dispatch');
}

export function queryRemoteDispatch(options: DispatchOptions) {
  return exchangeRemoteDispatch(options, 'query');
}

export function cancelRemoteDispatch(options: DispatchOptions) {
  return exchangeRemoteDispatch(options, 'cancel');
}

export function releaseRemoteDispatch(options: DispatchOptions) {
  return exchangeRemoteDispatch(options, 'release');
}
