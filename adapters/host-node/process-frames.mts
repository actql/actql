// Private bounded local IPC framing, not ActQL wire/identity or execution proof.
import { Buffer } from 'node:buffer';
import type {SynchronousAction} from './installed-host-cleanup.mjs';

export type FrameLimits = Readonly<{maxBytes: number; maxNodes: number; maxDepth: number}>;
type FrameObject = {[key: string]: ProcessFrameValue};
export type ProcessFrameValue = null | boolean | number | string | FrameObject | ProcessFrameValue[];
// Unchecked projections for the two installed endpoints' existing envelope checks.
type FrameEnvelopeBody = ProcessFrameValue & Readonly<{
  terminal?: unknown; usage?: unknown; call?: unknown; payload?: unknown;
  resourceLimits?: unknown; value?: ProcessFrameValue;
}>;
export type UncheckedProcessEnvelope = ProcessFrameValue & Readonly<{
  protocol: unknown; session: string; run: string; kind: string; sequence: number;
  body: FrameEnvelopeBody | null;
}>;
type BodyGeometry = Readonly<{nodes: number; fields: number; objects: number; arrays: number; utf16Units: number}>;
type SynchronousObserver<T> = (value: T) => ReturnType<SynchronousAction>;

export const executionProtocol = 'actql-local-execution/0.1';

export class ProcessProtocolError extends Error {
  declare code: string;
  constructor(code: string) { super(code); this.code = code; }
}
const fail: (code: string) => never = code => { throw new ProcessProtocolError(code); };

export function validateFrameLimits(limits: unknown) {
  const copy = { ...limits as FrameLimits };
  for (const key of ['maxBytes', 'maxNodes', 'maxDepth'] as const) {
    if (!Number.isSafeInteger(copy[key]) || copy[key] < 1) fail('InvalidFrameLimits');
  }
  if (copy.maxBytes > 16 * 1024 * 1024 || copy.maxDepth > 64) fail('InvalidFrameLimits');
  return Object.freeze(copy);
}

function snapshot(value: unknown, limits: FrameLimits, plainObjects = false, observed?: SynchronousObserver<BodyGeometry>) {
  let nodes = 0;
  let bytes = 0, fields = 0, objects = 0, arrays = 0, utf16Units = 0;
  const parents = new Set<object>();
  const charge = (count: number) => {
    if (count > limits.maxBytes - bytes) fail('FrameByteLimit');
    bytes += count;
  };
  const textSize = (text: string) => {
    utf16Units += text.length;
    if (text.length > limits.maxBytes - bytes) fail('FrameByteLimit');
    return Buffer.byteLength(JSON.stringify(text));
  };
  const read = (item: unknown, depth: number): ProcessFrameValue => {
    if (++nodes > limits.maxNodes || depth > limits.maxDepth) fail('FrameShapeLimit');
    if (item === null) { charge(4); return item; }
    if (typeof item === 'boolean') { charge(item ? 4 : 5); return item; }
    if (typeof item === 'string') { charge(textSize(item)); return item; }
    if (typeof item === 'number' && Number.isFinite(item)) {
      charge(JSON.stringify(item).length); return plainObjects && item === 0 ? 0 : item;
    }
    if (typeof item !== 'object' || parents.has(item)) fail('InvalidFrameValue');
    const array = Array.isArray(item);
    if (array) arrays++; else objects++;
    const proto = Object.getPrototypeOf(item);
    if (!array && proto !== Object.prototype && proto !== null) fail('InvalidFrameValue');
    parents.add(item);
    charge(2);
    const result: ProcessFrameValue[] | FrameObject = array ? [] : plainObjects ? {} : Object.create(null) as FrameObject;
    if (array) {
      if (item.length > limits.maxNodes - nodes) fail('FrameShapeLimit');
      for (let index = 0; index < item.length; index++) {
        if (index) charge(1);
        const property = Object.getOwnPropertyDescriptor(item, String(index));
        if (!property || !Object.hasOwn(property, 'value')) fail('InvalidFrameValue');
        (result as ProcessFrameValue[]).push(read(property.value, depth + 1));
      }
    } else {
      let count = 0;
      for (const key in item) {
        if (!Object.hasOwn(item, key)) fail('InvalidFrameValue');
        fields++;
        if (count++) charge(1);
        charge(textSize(key) + 1);
        const property = Object.getOwnPropertyDescriptor(item, key);
        if (!property || !Object.hasOwn(property, 'value')) fail('InvalidFrameValue');
        const child = read(property.value, depth + 1);
        if (plainObjects) Object.defineProperty(result, key,
          {value: child, enumerable: true, writable: true, configurable: true});
        else (result as FrameObject)[key] = child;
      }
    }
    parents.delete(item);
    return result;
  };
  const result = read(value, 0);
  if (observed !== undefined) observed({nodes, fields, objects, arrays, utf16Units});
  return result;
}

// Pure configuration validation can retain the same bounded JSON snapshot
// without manufacturing a transport frame that will never be sent.
export function snapshotProcessValue(value: unknown, inputLimits: unknown) {
  return snapshot(value, validateFrameLimits(inputLimits), true);
}

export function encodeProcessFrame(value: unknown, inputLimits: unknown) {
  const limits = validateFrameLimits(inputLimits);
  const body = Buffer.from(JSON.stringify(snapshot(value, limits)));
  if (body.length > limits.maxBytes) fail('FrameByteLimit');
  const frame = Buffer.allocUnsafe(4 + body.length);
  frame.writeUInt32BE(body.length, 0);
  body.copy(frame, 4);
  return frame;
}

declare const processLengthFramesIdentity: unique symbol;
type ProcessLengthFrames = {readonly [processLengthFramesIdentity]: true};
export type ProcessFrameRuntime = Readonly<{
  processLengthFrames(limit: number): ProcessLengthFrames;
  processBeginFrameFeed(reader: ProcessLengthFrames): boolean;
  processFinishFrameFeed(reader: ProcessLengthFrames, failed: boolean): void;
  processEndFrames(reader: ProcessLengthFrames): string;
  processFeedFrames(reader: ProcessLengthFrames, length: number,
    copy: (header: boolean, destination: number, source: number, length: number) => void,
    announced: () => number, admit: (length: number) => void, allocate: (length: number) => void,
    received: () => void, decode: () => void, deliver: () => void): string;
}>;

declare const processSequenceIdentity: unique symbol;
type ProcessRequestSequence = {readonly [processSequenceIdentity]: true};
export type ProcessChannelRuntime = ProcessFrameRuntime & Readonly<{
  processRequestSequence(limit: number): ProcessRequestSequence;
  processRequestCurrent(count: ProcessRequestSequence): number;
  processRequestNext(count: ProcessRequestSequence): number;
  processRecordRequest(count: ProcessRequestSequence, number: number): boolean;
}>;

export function createProcessFrameReader(runtime: ProcessFrameRuntime, inputLimits: unknown,
  accept: SynchronousObserver<ProcessFrameValue>, beforeBodyAllocation?: SynchronousObserver<number>,
  bodyReceived?: SynchronousObserver<Buffer>, bodySnapshot?: SynchronousObserver<BodyGeometry>) {
  const limits = validateFrameLimits(inputLimits);
  if (beforeBodyAllocation !== undefined && typeof beforeBodyAllocation !== 'function' ||
      bodyReceived !== undefined && typeof bodyReceived !== 'function' ||
      bodySnapshot !== undefined && typeof bodySnapshot !== 'function') {
    fail('InvalidFrameCapacityHandoff');
  }
  const cursor = runtime.processLengthFrames(limits.maxBytes);
  const header = Buffer.alloc(4);
  let body: Buffer | undefined;
  return Object.freeze({
    feed(chunk: unknown) {
      if (!runtime.processBeginFrameFeed(cursor)) fail('FrameReaderClosed');
      if (!Buffer.isBuffer(chunk)) {
        runtime.processFinishFrameFeed(cursor, false);
        fail('InvalidFrameBytes');
      }
      let value: ProcessFrameValue;
      try {
        const issue = runtime.processFeedFrames(cursor, chunk.length,
          (isHeader, destination, source, length) => {
            chunk.copy(isHeader ? header : body!, destination, source, source + length);
          },
          () => header.readUInt32BE(0),
          length => beforeBodyAllocation?.(length),
          length => {body = Buffer.allocUnsafe(length);},
          () => bodyReceived?.(body!),
          () => {
            const text = new TextDecoder('utf-8', {fatal: true}).decode(body);
            value = snapshot(JSON.parse(text), limits, false, bodySnapshot);
          },
          () => {body = undefined; accept(value);});
        if (issue) fail(issue);
        runtime.processFinishFrameFeed(cursor, false);
      } catch (error) {
        runtime.processFinishFrameFeed(cursor, true);
        body = undefined;
        throw error;
      }
    },
    end() {
      const issue = runtime.processEndFrames(cursor);
      if (issue === 'TruncatedFrame') body = undefined;
      if (issue) fail(issue);
    },
  });
}
