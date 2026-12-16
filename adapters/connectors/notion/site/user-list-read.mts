// The installed Host owns authentication, accounting and transport. The
// Notion MoonBit reader owns the original cursor, identity set and row wire.
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../../../host-common/compiler-binding.generated.mjs';
import {requestTarget} from '../../../host-common/http-exchange.mjs';
import type {RestReadOriginal} from '../../../host-node/rest-read-original.mjs';
import {notionUserListOperation, notionUserListRequest as userListRequest} from './user-list-read-wire.generated.mjs';

export const NOTION_USER_LIST_REQUEST = userListRequest;
export const NOTION_USER_LIST_OPERATION = notionUserListOperation;
export const NOTION_USER_LIST_API_VERSION = userListRequest.read.versionHeader.value;

const limitFields = ['maxResponseBytes', 'maxTotalResponseBytes', 'maxNodes', 'maxDepth',
  'maxRows', 'maxTotalRows', 'maxPages', 'pageSize', 'maxCursorBytes', 'maxIdentityBytes',
  'maxTargetBytes', 'maxValueNodes', 'maxValueTextBytes',
  'maxRowsWireBytes', 'maxRowsWireNodes', 'maxRowsWireDepth'] as const;

export type NotionPageLimits = Readonly<Record<typeof limitFields[number], number>>;
export type NotionUserListBindings = Readonly<{
  notionUserListColumnNames(): string[];
  notionUserListStartReader(names: readonly string[], limits: readonly number[], declaredPageSize: number | undefined): unknown;
  notionUserListNextRequest(reader: unknown, pageIndex: number, rowCount: number): unknown;
  notionUserListCheckTargetBytes(reader: unknown, targetBytes: number): unknown;
  notionUserListAcceptPage(reader: unknown, pageIndex: number, rowCount: number, receivedBodyBytes: bigint,
    accepted: boolean, status: () => number | undefined, body: ArrayBufferView): unknown;
}>;
export const notionUserListReaderPorts = ['notionUserListStartReader', 'notionUserListNextRequest',
  'notionUserListCheckTargetBytes', 'notionUserListAcceptPage'] as const satisfies readonly (keyof NotionUserListBindings)[];
export type NotionSynchronousProjection = <Result>(method: (...args: never[]) => Result, receiver: unknown,
  args: readonly unknown[]) => Result;

type Inputs = Readonly<{moon: NotionUserListBindings; names: readonly string[];
  limits: NotionPageLimits; request: RestReadOriginal}>;
type Frame = Readonly<{pageIndex: number; rowCount: number}>;
type Response = Readonly<{accepted: boolean; statusCode: number; body: ArrayBufferView}>;

function refuse(code: string, cause?: unknown): never {
  throw Object.assign(new Error(code, {cause}), {code});
}

function fromReader(result: unknown) {
  if (runtimeIsError(result)) refuse(runtimeField(result, 0) as string);
  return checked(result);
}

export class NotionUserListReadFailure extends Error {
  declare readonly code: 'NotionUserListReadFailed';

  constructor(cause: unknown) {
    super('NotionUserListReadFailed', {cause});
    this.code = 'NotionUserListReadFailed';
  }
}

export function prepareNotionUserListPages({moon, names, limits, request}: Inputs,
  applySynchronousProjection: NotionSynchronousProjection) {
  const [startReader, nextRequest, checkTargetBytes, acceptPage] = notionUserListReaderPorts.map(name => {
    const original = moon?.[name];
    if (typeof original !== 'function') refuse('InvalidNotionUserListRead');
    return (...args: unknown[]) => applySynchronousProjection(original, moon, args);
  });
  const reader = fromReader(startReader(names, limitFields.map(name => limits[name]), request.pageSize));
  return Object.freeze({
    fetchPage({pageIndex, rowCount}: Frame) {
      const frame = fromReader(nextRequest(reader, pageIndex, rowCount));
      const cursor = runtimeUnboxedReferenceOption(runtimeField(frame, 2)) as string | undefined;
      const target = request.page(runtimeField(frame, 0) as number, runtimeField(frame, 1) as number, cursor);
      fromReader(checkTargetBytes(reader, Buffer.byteLength(requestTarget(target.path, target.query))));
      return target;
    },
    decodePage(response: Response, {pageIndex, rowCount, receivedBodyBytes}: Frame & Readonly<{receivedBodyBytes: bigint}>) {
      const result = acceptPage(reader, pageIndex, rowCount, receivedBodyBytes,
        response.accepted, () => response.statusCode, response.body);
      if (runtimeIsError(result)) {
        const issue = runtimeField(result, 0);
        refuse(runtimeField(issue, 0) as string, runtimeUnboxedReferenceOption(runtimeField(issue, 1)));
      }
      const frame = checked(result);
      return {rowsWire: runtimeField(frame, 0) as string, rowCount: runtimeField(frame, 1) as number,
        done: runtimeField(frame, 2) as boolean};
    },
    onError(cause: unknown) {return new NotionUserListReadFailure(cause);},
  });
}
