import {originalLocalModelHttpTransport} from './local-model-http-transport.mjs';
import {
  bindSdkTransportCredential, cancelSdkPreparation, cleanupSdkPreparation,
  confirmSavedSdkTransportResponse, pollSdkDecode, pollSdkPreparation, pollSdkTransport,
  prepareRegisteredSdkLanguageModel, prepareSdkTransport, progressSdkOriginalIoCleanup,
  projectSdkCallOptions, readSavedSdkReportedResponse, sdkOriginalIoObservationAvailable,
  sdkPreparedRequest, sdkTransportRawObservation, startSdkTransport,
  type ReportedResponse, type ReportedUsage,
} from './intercepted-request.mjs';

type Preparation = Parameters<typeof prepareRegisteredSdkLanguageModel>[0];
type Transport = Parameters<ReturnType<typeof originalLocalModelHttpTransport>['createOriginalUndiciFetch']>[0];
type Raw = NonNullable<ReturnType<typeof sdkTransportRawObservation>>;
type Notification = Parameters<typeof prepareSdkTransport>[1]['observeAt'];

interface PhysicalRoute {
  route: Readonly<{selector: string; modelId: string; apiMode: string; endpoint: string}>;
  sdkProvider: string;
  createLanguageModel: Preparation['createLanguageModel'];
  verifyRequest(body: string, options: Preparation['options']): unknown;
  providerOptions: Preparation['options']['providerOptions'];
  credential: Readonly<{transport: object; profile: Readonly<{reference: string}>}>;
  readReportedUsage?: ReportedUsage;
  readReportedResponse?: ReportedResponse;
}

// Common supplies the nominal selected route, Task projection and current
// Project credential reference, then consumes the Entry before transport.
export function prepareSharedRegisteredSdkCall(input: Readonly<{
  moon: Preparation['moon'];
  admission: unknown;
  registered: PhysicalRoute;
  instructions: string;
  inputWire: string;
  schemaWire: string;
  generation: unknown;
  request: Transport['requestLimits'];
  response: Transport['responseLimits'];
  credential: string;
  maxSecretBytes: number;
  observeAt?: Notification;
}>) {
  const {registered, request, response} = input;
  if (registered.credential.profile.reference !== input.credential) {
    throw new TypeError('RegisteredSdkCredentialMismatch');
  }
  const options = projectSdkCallOptions(input.instructions, input.inputWire, input.schemaWire,
    input.generation, registered.providerOptions);
  let wake: (() => void) | undefined;
  const changed = () => {const resume = wake; wake = undefined; resume?.();};
  const next = () => new Promise<void>(resolve => {wake = resolve;});
  const handle = prepareRegisteredSdkLanguageModel({
    ...registered.route, moon: input.moon, admission: input.admission,
    sdkProvider: registered.sdkProvider, createLanguageModel: registered.createLanguageModel,
    options, verifyRequest: body => registered.verifyRequest(body, options),
    maxRequestBytes: request.maxBytes, maxHeaderBytes: request.maxHeaderBytes,
    maxHeaders: request.maxHeaders, notify: changed,
  });
  let raw: Raw | undefined;
  return Object.freeze({
    poll() {
      const observed = pollSdkPreparation(handle);
      if (observed.kind === 'pending') return {kind: 'pending'} as const;
      if (observed.kind === 'rejected') return {kind: 'rejected'} as const;
      const wire = sdkPreparedRequest(handle);
      if (wire === undefined) return {kind: 'rejected'} as const;
      return {kind: 'prepared', bytes: wire.requestBytes} as const;
    },
    async invoke(certificateAuthority: Uint8Array, timeout: Transport['transportTimeouts'],
      authorize: () => boolean) {
      let entered = false;
      try {
        const transport = originalLocalModelHttpTransport();
        const fetch = transport.createOriginalUndiciFetch({
          endpoint: registered.route.endpoint,
          requestLimits: request,
          responseLimits: response,
          physicalAcquisitionLimits: transport.standardOriginalModelAcquisitionLimits,
          transportTimeouts: timeout,
          registeredCredential: {...registered.credential.transport, maxBytes: input.maxSecretBytes},
          certificateAuthority: Buffer.from(certificateAuthority.buffer, certificateAuthority.byteOffset,
            certificateAuthority.byteLength),
        });
        prepareSdkTransport(handle, {fetch, responseLimits: response, observeAt: input.observeAt, responseMode: 'saved-sdk'});
        if (sdkOriginalIoObservationAvailable(handle) && authorize()) {
          bindSdkTransportCredential(handle);
          startSdkTransport(handle);
          entered = true;
          while (pollSdkTransport(handle).kind === 'pending') await next();
          raw = sdkTransportRawObservation(handle);
        }
      } catch { /* Keep the confirmed entry and original physical handles for retirement. */ }
      if (!entered) cancelSdkPreparation(handle);
      const retired = () => entered
        ? progressSdkOriginalIoCleanup(handle) === true
        : cleanupSdkPreparation(handle);
      return {entered, raw, stopPending: retired() ? undefined : retired};
    },
    async confirmSaved(receipt: unknown, bytes: Uint8Array) {
      try {
        confirmSavedSdkTransportResponse(handle, raw, {receipt, bytes});
        while (pollSdkDecode(handle).kind === 'pending') await next();
      } catch { /* Common classifies an unavailable decoder for the saved response. */ }
    },
    readDecoded(receipt: unknown, bytes: Uint8Array) {
      if (pollSdkDecode(handle).kind !== 'ready') return undefined;
      return readSavedSdkReportedResponse(handle, receipt, bytes,
        registered.readReportedUsage, registered.readReportedResponse);
    },
    async retireUnentered(timeoutMs: number) {
      if (cleanupSdkPreparation(handle)) return true;
      // Cancelling the intercepted fetch wakes the same SDK operation. Keep
      // its owner pending if the project's deadline expires before that ACK.
      let expired = false;
      const deadline = setTimeout(() => {expired = true; changed();}, timeoutMs);
      try {
        while (!expired) {
          await next();
          if (cleanupSdkPreparation(handle)) return true;
        }
        return false;
      } finally {
        clearTimeout(deadline);
      }
    },
    cancel: () => cancelSdkPreparation(handle, true),
    cleanup: () => cleanupSdkPreparation(handle),
  });
}
