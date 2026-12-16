// The shared Reader owns the HTTPS request and response charge. The Sheets
// codec owns the admitted frame, provider document and typed response.
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption}
  from '../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';

type Column = Readonly<{name: string; nullable: boolean; type: string}>;
type Range = Readonly<Record<typeof rangeFields[number], number>>;
type Limits = Readonly<Record<typeof limitFields[number], number>>;
type Frame = Readonly<{pageIndex: number; rowCount: number}>;
type Response = Readonly<{accepted: boolean; statusCode: number | undefined; body: ArrayBufferView}>;
type Projection = (method: (...args: never[]) => unknown, receiver: unknown, args: unknown[]) => unknown;
type Request = Readonly<{method: 'GET' | 'POST'; path: string; query: string[][]; headers: string[][];
  responseHeaders: string[]; body?: string}>;
type GridRequest = Request & Readonly<{method: 'POST'; body: string}>;
type TargetRequestCodec = Readonly<{
  sheetsRangeTargetHttpRequest(spreadsheetId: string): Readonly<{method: 'GET'; path: string}>;
}>;
type PageCodec = Readonly<{
  sheetsOpenSourcePage(spreadsheetId: string, schema: string, coordinates: readonly number[],
    names: readonly string[], limits: readonly number[], target: boolean): unknown;
  sheetsSourcePageRequest(read: unknown, pageIndex: number, rowCount: number): unknown;
}>;
type ResponseCodec = (read: unknown, pageIndex: number, rowCount: number, accepted: () => boolean,
  status: () => number | undefined, body: () => ArrayBufferView) => unknown;
type GridCodec = PageCodec & Readonly<{sheetsSourceGridResponse: ResponseCodec}>;
type TargetCodec = PageCodec & Readonly<{sheetsSourceTargetResponse: ResponseCodec}>;
type Options = Readonly<{spreadsheetId: string; columns: readonly Column[]; range: Range; names: readonly string[]; limits: Limits}>;

const rangeFields = ['sheetId', 'startRow', 'endRow', 'startColumn', 'endColumn'] as const;
const limitFields = ['maxRequestBytes', 'maxResponseBytes', 'maxNodes', 'maxDepth', 'maxCells', 'maxRows'] as const;
const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};

export const SHEETS_GRID_PAGES_OPERATION = 'sheets:grid:read';

export class SheetsGridPagesFailure extends Error {
  declare readonly code: 'SheetsGridPagesFailed';
  constructor(cause: unknown) {
    super('SheetsGridPagesFailed', {cause});
    this.code = 'SheetsGridPagesFailed';
  }
}

export function checkedSheetsSourcePage(result: unknown): unknown {
  if (!runtimeIsError(result)) return checked(result);
  const refusal = runtimeField(result, 0);
  const code = runtimeField(refusal, 0) as string;
  const detail = runtimeUnboxedReferenceOption(runtimeField(refusal, 1)) as string | undefined;
  throw Object.assign(new Error(code, {cause: detail === undefined ? undefined : JSON.parse(detail)}), {code});
}

function sourcePageConfiguration({columns, range, limits}: Options) {
  if (!Array.isArray(columns) || columns.length === 0 || columns.length > 64 ||
      !range || typeof range !== 'object' || Object.keys(range).length !== rangeFields.length ||
      !rangeFields.every(field => Object.prototype.propertyIsEnumerable.call(range, field)) ||
      !limits || typeof limits !== 'object') fail('InvalidSheetsGridPages');
  const schema = columns.map(column => {
    if (!column || typeof column !== 'object' || Array.isArray(column) ||
        Object.keys(column).sort().join('\0') !== 'name\0nullable\0type' ||
        typeof column.name !== 'string' || typeof column.type !== 'string' ||
        typeof column.nullable !== 'boolean') fail('InvalidSheetsGridPages');
    return {name: column.name, type: column.type, nullable: column.nullable};
  });
  return [JSON.stringify(schema), rangeFields.map(name => range[name]), limitFields.map(name => limits[name])] as const;
}

function prepareSourcePage(options: Options & {moon: PageCodec},
  project: Projection, response: ResponseCodec, target: boolean) {
  const invalid = target ? 'InvalidSheetsRangeTargetPages' : 'InvalidSheetsGridPages';
  const {moon, names, spreadsheetId} = options;
  if (!Array.isArray(names) || typeof project !== 'function' || typeof spreadsheetId !== 'string' ||
      typeof response !== 'function') fail(invalid);
  const open = moon?.sheetsOpenSourcePage;
  const request = moon?.sheetsSourcePageRequest;
  if (typeof open !== 'function' || typeof request !== 'function') fail(invalid);
  const [schema, coordinates, limits] = sourcePageConfiguration(options);
  const read = checkedSheetsSourcePage(project(open, moon, [spreadsheetId, schema, coordinates, names, limits, target]));
  return {
    fetchPage(frame: Frame) {
      return checkedSheetsSourcePage(project(request, moon, [read, frame?.pageIndex, frame?.rowCount]));
    },
    decodePage(value: Response, frame: Frame) {
      return checkedSheetsSourcePage(project(response, moon, [read, frame?.pageIndex, frame?.rowCount,
        () => value.accepted, () => value.statusCode, () => value.body]));
    },
    onError(cause: unknown) {return new SheetsGridPagesFailure(cause);},
  };
}

// Installed Effect metadata and Source metadata use the same original path.
export function prepareSheetsTargetRequest(moon: TargetRequestCodec, spreadsheetId: string) {
  return moon.sheetsRangeTargetHttpRequest(spreadsheetId);
}

export function prepareSheetsGridPages(options: Options & {moon: GridCodec}, project: Projection) {
  const page = prepareSourcePage(options, project, options.moon?.sheetsSourceGridResponse, false);
  return Object.freeze({
    ...page,
    fetchPage(frame: Frame) {return page.fetchPage(frame) as GridRequest;},
    decodePage(response: Response, frame: Frame) {
      const projected = page.decodePage(response, frame);
      return {rowsWire: runtimeField(projected, 0) as string, rowCount: runtimeField(projected, 1) as number,
        done: true};
    },
  });
}

// The nominal ResourceRef remains the one supplied by the installed Source.
export function prepareSheetsRangeTargetPages(options: Options & {moon: TargetCodec; target: object},
  project: Projection) {
  const {target} = options;
  if (!target || typeof target !== 'object') fail('InvalidSheetsRangeTargetPages');
  const page = prepareSourcePage(options, project, options.moon?.sheetsSourceTargetResponse, true);
  return Object.freeze({
    ...page,
    fetchPage(frame: Frame) {return page.fetchPage(frame) as Request;},
    decodePage(response: Response, frame: Frame) {
      page.decodePage(response, frame);
      return {rows: [{target}], done: true};
    },
  });
}
