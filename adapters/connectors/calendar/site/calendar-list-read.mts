import {acceptedCredentialResponse} from '../../../host-common/credential-http-status.mjs';
// Calendar request and checked page meaning only. The shared Host reader owns
// authentication, accounting, current checks, cancellation and physical cleanup.
import {checked} from '../../../host-common/runtime-result.mjs';

const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const positive = (value: number) => Number.isSafeInteger(value) && value > 0 && value < 2147483647;
export const calendarListReadPorts = Object.freeze(['calendarProjectCalendarList', 'calendarListRowsWire',
  'calendarListColumnNames', 'calendarStartListRead', 'calendarListHttpRequest',
  'calendarListPageRows', 'calendarListAcceptPage'] as const);
const limitFields = ['maxResponseBytes', 'maxNodes', 'maxDepth', 'maxPages', 'maxRows',
  'maxRequests', 'perPage', 'maxCursorUnits', 'maxValueNodes', 'maxValueTextBytes',
  'maxRowsWireBytes', 'maxRowsWireNodes', 'maxRowsWireDepth'] as const;

export type CalendarListLimits = Readonly<Record<typeof limitFields[number], number>>;

// The checked page and its read state stay in the original Calendar namespace.
export type CalendarListBindings = Readonly<{
  calendarProjectCalendarList(body: ArrayBufferView, maxBytes: number, maxNodes: number,
    maxDepth: number, maxRows: number, maxCursorUnits: number,
    maxValueNodes: number, maxValueTextBytes: number): unknown;
  calendarListRowsWire(page: unknown, names: readonly string[], maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
  calendarListColumnNames(): string[];
  calendarStartListRead(maxPages: number, maxRequests: number, maxRows: number, perPage: number): unknown;
  calendarListHttpRequest(read: unknown, pageIndex: number, rowCount: number): Readonly<{
    method: 'GET'; path: string; query: string[][]; headers: string[][]; responseHeaders: string[];
  }>;
  calendarListPageRows(read: unknown, rowCount: number): number;
  calendarListAcceptPage(read: unknown, page: unknown, pageIndex: number, rowCount: number): boolean;
}>;
type ListInput = Readonly<{moon: Partial<CalendarListBindings> | undefined;
  names: readonly string[]; limits: CalendarListLimits}>;
export type CalendarListProjection = <Result>(method: (...args: never[]) => Result,
  receiver: unknown, args: readonly unknown[]) => Result;
type Progress = Readonly<{pageIndex: number; rowCount: number}>;
type Response = Readonly<{accepted: boolean; statusCode: number; body: ArrayBufferView}>;
type CalendarRow = Readonly<{access_role: string; id: string; summary: string; time_zone: string}>;

export class CalendarListReadFailure extends Error {
  declare readonly code: 'CalendarListReadFailed';

  constructor(cause: unknown) {
    super('CalendarListReadFailed', {cause});
    this.code = 'CalendarListReadFailed';
  }
}

export function prepareCalendarListPages({moon, names, limits}: ListInput, applySynchronousProjection: CalendarListProjection) {
  if (!Array.isArray(names) || new Set(names).size !== names.length ||
      !limits || typeof limits !== 'object') fail('InvalidCalendarListRead');
  if (typeof applySynchronousProjection !== 'function') fail('InvalidCalendarListRead');
  const provider = Object.freeze(Object.fromEntries(calendarListReadPorts.map(name => {
    const original = moon?.[name];
    if (typeof original !== 'function') fail('InvalidCalendarListRead');
    return [name, (...args: unknown[]) => applySynchronousProjection(original, moon, args)];
  }))) as CalendarListBindings;
  const bound = Object.freeze({...limits});
  if (!limitFields.every(key => positive(bound[key])) || bound.perPage > 250 ||
      bound.maxPages > bound.maxRequests) fail('InvalidCalendarListRead');
  const declared = provider.calendarListColumnNames();
  if (names.some(name => !declared.includes(name))) fail('InvalidCalendarListRead');
  // RowRun captures every declared cell, including an unselected identity.
  const selected = Object.freeze(declared.slice());
  const read = provider.calendarStartListRead(bound.maxPages, bound.maxRequests, bound.maxRows, bound.perPage);
  return Object.freeze({
    fetchPage({pageIndex, rowCount}: Progress) {
      return provider.calendarListHttpRequest(read, pageIndex, rowCount);
    },
    decodePage(response: Response, {pageIndex, rowCount}: Progress) {
      if (!acceptedCredentialResponse(response)) fail('CalendarListReadRejected');
      const page = checked(provider.calendarProjectCalendarList(response.body,
        bound.maxResponseBytes, bound.maxNodes, bound.maxDepth,
        provider.calendarListPageRows(read, rowCount), bound.maxCursorUnits,
        bound.maxValueNodes, bound.maxValueTextBytes));
      const done = provider.calendarListAcceptPage(read, page, pageIndex, rowCount);
      const rows = JSON.parse(checked(provider.calendarListRowsWire(page, selected,
        bound.maxRowsWireBytes, bound.maxRowsWireNodes, bound.maxRowsWireDepth)) as string) as readonly CalendarRow[];
      return {rows, done};
    },
    onError(cause: unknown) {return new CalendarListReadFailure(cause);},
  });
}
