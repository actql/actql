import {types} from 'node:util';

declare function loadInitialControlPolicy(): HostInputPolicy;

const isProxy = types.isProxy, isArray = Array.isArray;
const prototype = Object.getPrototypeOf, descriptor = Object.getOwnPropertyDescriptor;
const ownKeys = Reflect.ownKeys, define = Object.defineProperty;
const create = Object.create, freeze = Object.freeze, hasOwn = Object.hasOwn;
const safeInteger = Number.isSafeInteger, NativeArray = Array;
const objectPrototype = Object.prototype, arrayPrototype = Array.prototype;
const NativeMap = Map, NativeSet = Set, NativeError = Error;
const mapHas = Map.prototype.has, mapGet = Map.prototype.get, mapSet = Map.prototype.set;
const setHas = Set.prototype.has, setAdd = Set.prototype.add, setDelete = Set.prototype.delete;
const apply = Reflect.apply;
const unavailable: () => never = () => {
  const error = new NativeError('NodeInitialControlInputUnavailable') as Error & {code: string};
  error.code = 'NodeInitialControlInputUnavailable';
  throw error;
};

type Usage = Readonly<{properties: number; nodes: number; depth: number; stringCodeUnits: number;
  arrayItems: number; opaqueAliases: number; work: number}>;
type InputDisposition = 'text' | 'alias' | 'primitive' | 'refuse' | 'existing_copy' | 'copy';
type SnapshotState = object;
type Cursor = object;
type HostInputPolicy = Readonly<{
  create_host_input_snapshot(readLimit: (name: string) => number, unavailable: () => never): SnapshotState;
  visit_host_input(state: SnapshotState, depth: number): boolean;
  charge_host_input_text(state: SnapshotState, length: number): boolean;
  charge_host_input_alias(state: SnapshotState, pathLength: number): boolean;
  charge_host_input_child(state: SnapshotState, depth: number, pathLength: number): boolean;
  charge_host_input_array(state: SnapshotState, length: number): boolean;
  charge_host_input_properties(state: SnapshotState, count: number): boolean;
  read_host_input_usage(state: SnapshotState, emit: (properties: number, nodes: number, depth: number,
    stringCodeUnits: number, arrayItems: number, opaqueAliases: number, work: number) => void): void;
  is_host_input_root(isObject: boolean, isArray: () => boolean, isProxy: () => boolean,
    hasPlainPrototype: () => boolean): boolean;
  select_host_input_value(kind: string, isNull: boolean, isProxy: () => boolean, pathLength: number,
    pathMatches: (index: number, name: string) => boolean, hasPlainPrototype: () => boolean,
    isActive: () => boolean, hasCopy: () => boolean): InputDisposition;
  create_host_input_cursor(count: number): Cursor;
  next_host_input_key(cursor: Cursor): number;
}>;
let inputPolicy: HostInputPolicy | undefined;
type OriginalReference = Readonly<{path: readonly string[]; original: unknown}>;
type TraversalFrame = {
  value: object;
  result: object;
  path: readonly string[];
  depth: number;
  keys: (string | symbol)[];
  array: boolean;
  cursor: Cursor;
};

// Pure bounded snapshot, not an operational admission or a public validator.
// The actual selected startup MUST already own finite raw acquisition and the
// FIRST ownKeys/descriptor workspace, including rejection, before invoking this
// captured reader. Measuring after ownKeys cannot supply that missing coverage.
// The same supplier must separately admit every original reference's backing
// and extended lifetime; this function neither walks nor certifies that graph.
// Missing supported coverage remains Unavailable, not an invalid public value.
export function snapshotInitialControlHostInput(input: unknown, limits: unknown) {
  if (limits === null || typeof limits !== 'object' || isProxy(limits)) unavailable();
  const policy = inputPolicy ??= loadInitialControlPolicy();
  const state = policy.create_host_input_snapshot(name => {
    const field = descriptor(limits, name);
    return field !== undefined && hasOwn(field, 'value') && safeInteger(field.value) ? field.value as number : NaN;
  }, unavailable);
  if (!policy.is_host_input_root(input !== null && typeof input === 'object', () => isArray(input),
    () => isProxy(input), () => {
      const value = prototype(input as object);
      return value === objectPrototype || value === null;
    })) unavailable();
  const copies = new NativeMap(), active = new NativeSet(),
    originals: OriginalReference[] = [], frames: TraversalFrame[] = [];
  function childPath(path: readonly string[], key: string) {
    const result = new NativeArray<string>(path.length + 1);
    for (let index = 0; index < path.length; index++) result[index] = path[index];
    result[path.length] = key;
    return result;
  }
  function visit(value: unknown, path: readonly string[], depth: number): unknown {
    if (!policy.visit_host_input(state, depth)) unavailable();
    let array = false, originalPrototype: object | null = null;
    const object = value as object;
    switch (policy.select_host_input_value(typeof value, value === null, () => isProxy(object),
      path.length, (index, name) => path[index] === name, () => {
        array = isArray(object);
        originalPrototype = prototype(object);
        return array ? originalPrototype === arrayPrototype :
          originalPrototype === objectPrototype || originalPrototype === null;
      }, () => apply(setHas, active, [object]), () => apply(mapHas, copies, [object]))) {
      case 'text':
        if (!policy.charge_host_input_text(state, (value as string).length)) unavailable();
        return value;
      case 'alias':
        if (!policy.charge_host_input_alias(state, path.length)) unavailable();
        originals[originals.length] = freeze({path: freeze(path), original: value});
        return value;
      case 'primitive': return value;
      case 'refuse': return unavailable();
      case 'existing_copy': return apply(mapGet, copies, [object]);
    }
    let length: number | undefined;
    if (array) {
      const field = descriptor(object, 'length');
      if (field === undefined || !hasOwn(field, 'value') ||
          !safeInteger(field.value) || !policy.charge_host_input_array(state, field.value as number)) unavailable();
      length = field.value as number;
    }
    const keys = ownKeys(object);
    if (!policy.charge_host_input_properties(state, keys.length)) unavailable();
    const result: object = array ? new NativeArray(length!) : create(originalPrototype);
    apply(mapSet, copies, [object, result]);
    apply(setAdd, active, [object]);
    // The supplier's envelope includes these traversal frames and key/path
    // arrays. Do not borrow the VM call stack as an unbounded depth allowance.
    frames[frames.length] = {value: object, result, path, depth, keys, array,
      cursor: policy.create_host_input_cursor(keys.length)};
    return result;
  }
  const packet = visit(input, [], 0) as Readonly<Record<string, unknown>>;
  while (frames.length !== 0) {
    const frame = frames[frames.length - 1];
    const index = policy.next_host_input_key(frame.cursor);
    if (index === -1) {
      apply(setDelete, active, [frame.value]);
      freeze(frame.result);
      frames.length--;
      continue;
    }
    const key = frame.keys[index];
    if (typeof key !== 'string' || !policy.charge_host_input_text(state, key.length)) unavailable();
    const field = descriptor(frame.value, key);
    if (field === undefined || !hasOwn(field, 'value')) unavailable();
    if (frame.array && key === 'length') continue;
    if (!policy.charge_host_input_child(state, frame.depth, frame.path.length)) unavailable();
    define(frame.result, key, {
      value: visit(field.value, childPath(frame.path, key), frame.depth + 1),
      enumerable: field.enumerable, configurable: true, writable: true});
  }
  let usage: Usage | undefined;
  policy.read_host_input_usage(state, (properties, nodes, depth, stringCodeUnits, arrayItems, opaqueAliases, work) => {
    usage = freeze({properties, nodes, depth, stringCodeUnits, arrayItems, opaqueAliases, work});
  });
  return freeze({packet, originalReferences: freeze(originals), usage: usage!});
}
