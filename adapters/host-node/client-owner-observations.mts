// Read-only composition of admitted Owner views. No events are synthesized,
// persisted, or ordered across Owners, and no execution hook is installed.
import {validRunRef, snapshotClientRequest, ownerHostKey, validOwnerHostCursors, prepareOwnerSources,
  projectOwnerSnapshot, planOwnerHistory, projectOwnerHistory, ownerDisclosure, projectObservedOwner,
  setUnmatchedOwnerCursors, fitOwnerProjection}
  from '../../packages/client-wire/index.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';

import type {WireOwnerCursor, WireOwnerObservations, WireOwnerRef, WireRunRef} from '@actql/client-wire';
import type {createClientOwnerCursorCodec} from './client-owner-cursor.mjs';

export type OwnerObservationRequest = Readonly<{
  ref: WireRunRef; principalId: string; connection: unknown;
  maxEntries?: number; maxWireBytes?: number; cursors?: readonly WireOwnerCursor[];
  signal?: AbortSignal;
}>;
type Owner = WireOwnerRef['kind'];
type Snapshot = Readonly<{revision?: number; value: unknown}>;
type CursorCodec = ReturnType<typeof createClientOwnerCursorCodec>;
type Position = {generation: string; revision: number; entryCid: string};
type HistoryHead = Omit<Position, 'generation'>;
type HistoryRow = HistoryHead & {entryJson: string};
type HistoryProblem = 'retention_expired' | 'history_unrecoverable' |
  'cursor_mismatch' | 'cursor_expired' | 'limit_exceeded';
type HistoryPage = {kind: HistoryProblem} | {
  kind: 'page'; generation: string | null; head: HistoryHead | null; previous: HistoryHead | null;
  entries: readonly HistoryRow[];
};
type ReadPage = (
  request: OwnerObservationRequest & {after: Position | null; maxEntries: number; maxWireBytes: number},
) => HistoryPage | PromiseLike<HistoryPage>;
type UnavailableProblem = NonNullable<
  Extract<WireOwnerObservations['owners'][number], {kind: 'unavailable'}>['problem']
>;
type Authorize = (request: OwnerObservationRequest) => unknown;
export type OwnerObservationSource = Readonly<{authorize: Authorize}> & (
  Readonly<{kind: 'problem'; ownerKind: Owner; problem: UnavailableProblem['kind']}> |
  Readonly<{kind?: undefined; owner: WireOwnerRef;
    readSnapshot(request: OwnerObservationRequest & {maxWireBytes: number}): Snapshot | PromiseLike<Snapshot>;
  }> & (Readonly<{history: 'formal'; readPage: ReadPage}> | Readonly<{history: 'not_provided'}>)
);
export type OwnerObservationControl = Readonly<{
  observe(request: OwnerObservationRequest, ports: ObservationPorts, maxEntries: number, maxWireBytes: number):
    Promise<{value: WireOwnerObservations} | {failure: unknown}>;
  sourcesValid(kinds: readonly string[], keys: readonly string[], problems: readonly string[]): boolean;
  positionValid(wire: string): boolean;
  ownerKey(wire: string): string;
  historyProblem(kind: string | undefined): boolean;
  history(wire: string, after: string, maxEntries: number, maxWireBytes: number): string;
  disclose(kinds: readonly Owner[], dispositions: readonly number[], keys: readonly string[], cursorKeys: readonly string[]): string;
  limits(installedEntries: number, installedBytes: number, requestedEntries: number, requestedBytes: number): readonly number[];
  snapshotProblem(fields: readonly string[], revision: () => number, limit: number, measure: () => number): '' | 'acquisition_failed' | 'limit_exceeded';
  fit(slotBytes: number, hasHistory: boolean, hasSnapshot: boolean, measure: (step: 'full' | 'drop_history' | 'drop_snapshot') => number): boolean;
  cursorExpiry(wire: string, domain: string, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, ownerKey: string): number;
}>;
type InstallOptions = Readonly<{
  control: OwnerObservationControl;
  authorizeRun: Authorize;
  sourcesFor(request: OwnerObservationRequest): readonly OwnerObservationSource[] |
    PromiseLike<readonly OwnerObservationSource[]>;
  codec?: CursorCodec;
  maxEntries: number;
  maxWireBytes: number;
}>;
type ObservationPorts = Readonly<{
  authorize(): unknown;
  sources(): unknown;
  prepare(sources: readonly OwnerObservationSource[]): ReturnType<typeof prepareOwnerSources>;
  copy: typeof own;
  bytes(value: unknown): number;
  key(value: unknown): string;
  snapshot(value: unknown, limit: number): ReturnType<typeof projectOwnerSnapshot>;
  historyPlan(owner: WireOwnerRef, formal: boolean, index: number): ReturnType<typeof planOwnerHistory>;
  history(page: unknown, owner: WireOwnerRef, after: unknown, maxEntries: number, limit: number):
    ReturnType<typeof projectOwnerHistory>;
  canonical(input: unknown): string;
  project: typeof projectObservedOwner;
  disclose(records: readonly unknown[], keys: readonly string[]): {selected:number[];unmatched:number[]};
  unmatched: typeof setUnmatchedOwnerCursors;
  fit(view: unknown, vector: unknown, limit: number, appendView: () => void, appendVector: () => void): boolean;
}>;
const numberOrNaN = (value: unknown) => typeof value === 'number' ? value : NaN;
const wireBytes = (value: unknown) => Buffer.byteLength(JSON.stringify(value), 'utf8');
const own = <Value,>(value: Value): Value => {
  const copy = snapshotClientRequest(value);
  const freeze = (item: unknown): unknown => {
    if (item !== null && typeof item === 'object') {
      Object.values(item).forEach(freeze); Object.freeze(item);
    }
    return item;
  };
  return freeze(copy) as Value;
};

export function installClientOwnerObservations({control, authorizeRun, sourcesFor, codec,
  maxEntries:installedMaxEntries, maxWireBytes:installedMaxWireBytes}: InstallOptions) {
  if (typeof authorizeRun !== 'function' || typeof sourcesFor !== 'function' ||
      codec !== undefined && (typeof codec.issue !== 'function' || typeof codec.read !== 'function') ||
      !control.limits(numberOrNaN(installedMaxEntries), numberOrNaN(installedMaxWireBytes),
        installedMaxEntries, installedMaxWireBytes).length) {
    throw new TypeError('InvalidClientOwnerObservationInstallation');
  }
  const ownerKey = (value: unknown) => ownerHostKey(value, owner => control.ownerKey(JSON.stringify(owner)));
  return async (request: OwnerObservationRequest) => {
    if (!validRunRef(request?.ref) || !validOwnerHostCursors(request.cursors, ownerKey)) {
      throw new TypeError('InvalidClientOwnerObservationRequest');
    }
    const {signal,...data}=request;
    const selected = Object.freeze({...own(data),...(signal === undefined ? {} : {signal})});
    const [maxEntries, maxWireBytes] = control.limits(installedMaxEntries, installedMaxWireBytes,
      +(selected.maxEntries ?? installedMaxEntries), +(selected.maxWireBytes ?? installedMaxWireBytes));
    if (maxEntries === undefined || maxWireBytes === undefined) {
      throw new TypeError('InvalidClientOwnerObservationRequest');
    }
    const result = await control.observe(selected, {
      authorize: () => authorizeRun(selected),
      sources: () => sourcesFor(selected),
      prepare: supplied => prepareOwnerSources(supplied, codec !== undefined, (source, problem) =>
        Object.freeze({...source, ...(problem ? {} : {
          owner:own((source as Extract<OwnerObservationSource, {owner: WireOwnerRef}>).owner),
        })}), ownerKey, control.sourcesValid.bind(control)),
      copy: own,
      bytes: wireBytes,
      key: ownerKey,
      snapshot: (value, limit) => projectOwnerSnapshot(value, limit, control.snapshotProblem.bind(control),
        () => wireBytes(value), () => own(value)),
      historyPlan: (owner, formal, index) => planOwnerHistory(formal, index,
        () => codec!.read(selected.cursors![index].value, {ref:selected.ref, owner})),
      history: (page, owner, after, entries, limit) =>
        projectOwnerHistory(page, owner, control.historyProblem.bind(control),
          () => JSON.parse(control.history(JSON.stringify(page), JSON.stringify(after), entries, limit)),
          position => codec!.issue({ref:selected.ref, owner, position})),
      canonical: input => canonicalValueJson(input, {dataKeys:true}),
      project: projectObservedOwner,
      disclose: (records, keys) => ownerDisclosure(records, keys, ownerKey,
        (...input) => JSON.parse(control.disclose(...input))),
      unmatched: setUnmatchedOwnerCursors,
      fit: (view, vector, limit, appendView, appendVector) => fitOwnerProjection(view, vector,
        limit, control.fit.bind(control), () => wireBytes(view) + wireBytes(vector), appendView, appendVector),
    }, maxEntries, maxWireBytes);
    if ('failure' in result) throw result.failure;
    return result.value;
  };
}
