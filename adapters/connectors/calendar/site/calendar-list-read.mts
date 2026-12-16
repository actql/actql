// The shared Host owns the credentials, transport and charge. The MoonBit
// declared reader owns the original pages, their keys and the continuation.
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';

const limitFields = ['maxResponseBytes', 'maxNodes', 'maxDepth', 'maxPages', 'maxRows',
  'maxRequests', 'perPage', 'maxCursorUnits', 'maxValueNodes', 'maxValueTextBytes',
  'maxRowsWireBytes', 'maxRowsWireNodes', 'maxRowsWireDepth'] as const;
export type CalendarListLimits = Readonly<Record<typeof limitFields[number], number>>;
type CalendarRequest = Readonly<{
  method: 'GET'; path: string; query: string[][]; headers: string[][]; responseHeaders: string[];
}>;
export type CalendarListBindings = Readonly<{
  calendarOpenListRead(names: readonly string[], limits: readonly number[]): unknown;
  calendarListHttpRequest(read: unknown, pageIndex: number, rowCount: number): unknown;
  calendarListResponseWire(read: unknown, pageIndex: number, rowCount: number, accepted: boolean,
    status: () => number | undefined, body: ArrayBufferView): unknown;
}>;
export const calendarListReadPorts = Object.freeze(['calendarOpenListRead', 'calendarListHttpRequest',
  'calendarListResponseWire'] as const satisfies readonly (keyof CalendarListBindings)[]);

type ListInput = Readonly<{moon: Partial<CalendarListBindings> | undefined;
  names: readonly string[]; limits: CalendarListLimits}>;
export type CalendarListProjection = <Result>(method: (...args: never[]) => Result,
  receiver: unknown, args: readonly unknown[]) => Result;
type Progress = Readonly<{pageIndex: number; rowCount: number}>;
type Response = Readonly<{accepted: boolean; statusCode: number | undefined; body: ArrayBufferView}>;

function refuse(code: string, cause?: unknown): never {
  throw Object.assign(new Error(code, {cause}), {code});
}

function fromReader(result: unknown) {
  if (runtimeIsError(result)) refuse(runtimeField(result, 0) as string);
  return checked(result);
}

export class CalendarListReadFailure extends Error {
  declare readonly code: 'CalendarListReadFailed';

  constructor(cause: unknown) {
    super('CalendarListReadFailed', {cause});
    this.code = 'CalendarListReadFailed';
  }
}

export function prepareCalendarListPages({moon, names, limits}: ListInput, applySynchronousProjection: CalendarListProjection) {
  if (typeof applySynchronousProjection !== 'function') refuse('InvalidCalendarListRead');
  const [open, request, consume] = calendarListReadPorts.map(name => {
    const original = moon?.[name];
    if (typeof original !== 'function') refuse('InvalidCalendarListRead');
    return (...args: unknown[]) => applySynchronousProjection(original, moon, args);
  });
  const read = fromReader(open(names, limitFields.map(name => limits[name])));
  return Object.freeze({
    fetchPage({pageIndex, rowCount}: Progress) {
      return fromReader(request(read, pageIndex, rowCount)) as CalendarRequest;
    },
    decodePage(response: Response, {pageIndex, rowCount}: Progress) {
      const result = consume(read, pageIndex, rowCount, response.accepted,
        () => response.statusCode, response.body);
      if (runtimeIsError(result)) {
        const issue = runtimeField(result, 0);
        refuse(runtimeField(issue, 0) as string, runtimeUnboxedReferenceOption(runtimeField(issue, 1)));
      }
      const page = checked(result);
      return {rowsWire: runtimeField(page, 0) as string, rowCount: runtimeField(page, 1) as number,
        done: runtimeField(page, 2) as boolean};
    },
    onError(cause: unknown) {return new CalendarListReadFailure(cause);},
  });
}
