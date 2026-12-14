// These adapters bind the installed reader's existing authority and physical
// callbacks to the original MoonBit statement. Common still owns RowRun custody.
import {gunzipSync} from 'node:zlib';
import {setTimeout as delay} from 'node:timers/promises';
import {checked} from '../../../host-common/runtime-result.mjs';
import {AcquisitionOpenError} from '../../../host-common/acquisition-outcome.mjs';

type Runtime = Readonly<{
  clientProgramSnowflakeAdoptManagedRead(description: unknown, borrow: unknown,
    response: unknown, descriptionLimits: unknown, contractPairs: number): unknown;
  clientProgramSnowflakeNextRequest(statement: unknown): unknown;
  clientProgramSnowflakeAdoptManagedResponse(statement: unknown, request: unknown, status: number, charge: unknown): unknown;
  clientProgramSnowflakeRecordDecoderRefusal(statement: unknown, ticket: unknown): unknown;
  clientProgramSnowflakeRetireManagedRead(read: unknown): boolean;
  clientProgramSnowflakeManagedRead(read: unknown, requestId: string, warehouse: string, role: string,
    timeoutSeconds: number, maxRequests: number, maxRequestBytes: number, maxBytes: number,
    pollDelayMs: number, authenticationType: string, retire: (read: unknown) => boolean): ManagedRead;
}>;
type Input = Readonly<{responseBorrow: unknown; preparedRead: string}>;
type Limits = Readonly<{maxContractPairs: number; timeoutSeconds: number; maxRequests: number;
  maxRequestBytes: number; maxBytes: number; pollDelayMs: number}>;
type Options = {moon: Runtime; description: unknown; descriptionLimits: unknown; input: Input;
  limits: Limits; warehouse: string; role: string; authenticationType: 'OAUTH' | 'KEYPAIR_JWT'; responseBound: unknown};
type Response = Readonly<{body: Uint8Array; statusCode: number; headers?: readonly (readonly [string, string])[]}>;
type Prepared = Readonly<{original: unknown; request: Readonly<{
  method: unknown; path: unknown; body?: unknown; headers: readonly (readonly [string, string])[];
  responseHeaders: readonly string[]}>; project(response: Response): Response}>;
type ReadContext = Readonly<{signal: AbortSignal;
  project(method: Runtime['clientProgramSnowflakeNextRequest'], receiver: Runtime, args: readonly unknown[]): unknown;
  readChild(options: {operation: string; prepare(): Prepared}): Promise<Response>;
  consumeChargedResponse(project: (charge: unknown) => number): Promise<unknown>}>;
type ManagedRead = Readonly<{
  read(ports: Readonly<{
    next(statement: unknown): unknown;
    send(prepare: () => Prepared): Promise<Response>;
    consume(callback: (charge: unknown) => number): Promise<unknown>;
    adopt(statement: unknown, request: unknown, status: number, charge: unknown): unknown;
    refuse(statement: unknown, ticket: unknown): unknown;
    gunzip(wire: Uint8Array, maxBytes: number): Uint8Array;
    wait(milliseconds: number): Promise<void>;
  }>): Promise<void>;
  onError(cause: unknown, retained: Response | undefined, confirmTransportStop: () => boolean,
    makeError: (cause: unknown, outcome: AcquisitionOpenError['outcome']) => AcquisitionOpenError): AcquisitionOpenError;
  retire(): boolean;
}>;

export const SNOWFLAKE_SQL_READ_OPERATION = 'snowflake:sql:read';

export function prepareSnowflakeManagedRead({moon, description, descriptionLimits,
  input, limits, warehouse, role, authenticationType, responseBound}: Options) {
  const original = checked(moon.clientProgramSnowflakeAdoptManagedRead(description, input.responseBorrow,
    responseBound, descriptionLimits, limits.maxContractPairs));
  const controller = moon.clientProgramSnowflakeManagedRead(original, input.preparedRead, warehouse, role,
    limits.timeoutSeconds, limits.maxRequests, limits.maxRequestBytes, limits.maxBytes, limits.pollDelayMs,
    authenticationType, read => moon.clientProgramSnowflakeRetireManagedRead(read));
  return Object.freeze({
    read(context: ReadContext) {
      return controller.read({
        next: statement => checked(context.project(moon.clientProgramSnowflakeNextRequest, moon, [statement])),
        send: prepare => context.readChild({operation: SNOWFLAKE_SQL_READ_OPERATION, prepare}),
        consume: callback => context.consumeChargedResponse(callback),
        adopt: (statement, request, status, charge) =>
          checked(moon.clientProgramSnowflakeAdoptManagedResponse(statement, request, status, charge)),
        refuse: (statement, ticket) => checked(moon.clientProgramSnowflakeRecordDecoderRefusal(statement, ticket)),
        gunzip: (wire, maxOutputLength) => gunzipSync(wire, {maxOutputLength}),
        wait: milliseconds => delay(milliseconds, undefined, {signal: context.signal}),
      });
    },
    onError(cause: unknown, retained: Response | undefined, confirmTransportStop: () => boolean) {
      return controller.onError(cause, retained, confirmTransportStop,
        (original, outcome) => new AcquisitionOpenError(original, outcome));
    },
    retire: () => controller.retire(),
  });
}
