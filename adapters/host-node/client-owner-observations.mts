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
  sourcesValid(kinds: readonly string[], keys: readonly string[], problems: readonly string[]): boolean;
  positionValid(wire: string): boolean;
  ownerKey(wire: string): string;
  matchCursor(keys: readonly string[], owner: string, formal: boolean): number;
  historyProblem(kind: string | undefined): boolean;
  history(wire: string, after: string, maxEntries: number, maxWireBytes: number): string;
  disclose(kinds: readonly Owner[], dispositions: readonly number[], keys: readonly string[], cursorKeys: readonly string[]): string;
  limits(installedEntries: number, installedBytes: number, requestedEntries: number, requestedBytes: number): readonly number[];
  snapshotProblem(fields: readonly string[], revision: () => number, limit: number, measure: () => number): '' | 'acquisition_failed' | 'limit_exceeded';
  acquisitionBytes(limit: number, envelopeBytes: number): number;
  slotBytes(limit: number, baseBytes: number, owners: number): number;
  fit(slotBytes: number, hasHistory: boolean, hasSnapshot: boolean, measure: (step: 'full' | 'drop_history' | 'drop_snapshot') => number): boolean;
  snapshotCid(canonicalWire: string): string;
  cursorExpiry(wire: string, domain: string, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, ownerKey: string): number;
  effectSources(scopeCid: string, outcome: string, locators: readonly string[], hasMore: boolean): string;
  effectState(entryWire: string): unknown;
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
type Observed = Extract<WireOwnerObservations['owners'][number], {kind: 'observed'}>;
type View = {owner: Owner; kind: 'unavailable'; problem?: UnavailableProblem} | {
  owner: Owner; ownerRef: WireOwnerRef; kind: 'observed'; history: Observed['history'];
  snapshot?: Snapshot; snapshotProblem?: {kind: 'limit_exceeded' | 'acquisition_failed'};
};
type Vector = {owner: WireOwnerRef; snapshotCid?: string; historyHead?: Position | null};
type Collection = {source?: OwnerObservationSource; view: View; vector?: Vector; revoked?: true};
const numberOrNaN = (value: unknown) => typeof value === 'number' ? value : NaN;
const wireBytes = (value: unknown) => Buffer.byteLength(JSON.stringify(value), 'utf8');
const denied = () => Object.assign(new Error('RunObservationAccessDenied'), {code:'RunObservationAccessDenied'});
const limited = () => Object.assign(new Error('ClientOwnerObservationLimit'),{code:'ClientOwnerObservationLimit'});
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
    if (await authorizeRun(selected) !== true) throw denied();
    const supplied = await sourcesFor(selected);
    // Installation hooks and identities are one admission snapshot. Their
    // authorization functions still consult live authority on every call.
    const sources = prepareOwnerSources(supplied, codec !== undefined, (source, problem) =>
      Object.freeze({...source, ...(problem ? {} : {
        owner:own((source as Extract<OwnerObservationSource, {owner: WireOwnerRef}>).owner),
      })}), ownerKey, control.sourcesValid.bind(control));
    if (sources === undefined) throw new TypeError('InvalidClientOwnerObservationSources');
    if (await authorizeRun(selected) !== true) throw denied();
    const cursors = selected.cursors ?? [];
    const cursorKeys = cursors.map(cursor => ownerKey(cursor.owner));
    const owners: View[] = [], revisionVector: Vector[] = [];
    const unmatchedCursors = cursors.map((_, index) => ({index, kind: 'unavailable' as const}));
    const envelope = {ref:selected.ref, consistency:'non_atomic', ordering:'owner_local', owners, revisionVector,
      ...(unmatchedCursors.length ? {unmatchedCursors} : {})};
    const acquisitionBytes = control.acquisitionBytes(maxWireBytes, wireBytes(envelope));
    if (acquisitionBytes === 0) throw limited();
    const collected: Collection[] = [];
    const unavailable = (owner: Owner) => collected.push({view:{owner, kind:'unavailable'}});
    for (const source of sources) {
      const permitted = async () => await authorizeRun(selected) === true &&
        await source.authorize(selected) === true;
      if (source.kind === 'problem') {
        if(await permitted()){
          const view: View={owner:source.ownerKind,kind:'unavailable',problem:{kind:source.problem}};
          collected.push({source,view});
        }
        else unavailable(source.ownerKind);
        continue;
      }
      const owner = own(source.owner);
      if (!await permitted()) {unavailable(owner.kind); continue;}
      let snapshot: Snapshot | undefined, snapshotProblem: Extract<View, {kind: 'observed'}>['snapshotProblem'];
      try {
        const value = await source.readSnapshot({...selected,maxWireBytes:acquisitionBytes});
        ({snapshot, snapshotProblem} = projectOwnerSnapshot(value, acquisitionBytes,
          control.snapshotProblem.bind(control), () => wireBytes(value), () => own(value)));
      } catch {snapshotProblem = {kind:'acquisition_failed'};}
      if (!await permitted()) {unavailable(owner.kind); continue;}
      const cursorIndex = control.matchCursor(cursorKeys, ownerKey(owner), source.history === 'formal');
      const plan = planOwnerHistory(source.history === 'formal', cursorIndex,
        () => codec!.read(cursors[cursorIndex].value, {ref:selected.ref, owner}));
      let history = plan.history, historyHead: Position | null | undefined;
      if (plan.read && source.history === 'formal') {
        try {
          const {after} = plan;
          const page = await source.readPage({...selected, after, maxEntries, maxWireBytes:acquisitionBytes});
          ({history, head:historyHead} = projectOwnerHistory(page, owner, control.historyProblem.bind(control),
            () => JSON.parse(control.history(JSON.stringify(page), JSON.stringify(after), maxEntries, acquisitionBytes)),
            position => codec!.issue({ref:selected.ref, owner, position})));
        } catch {history = {kind:'acquisition_failed'};}
      }
      // Authorization may have changed during either asynchronous Owner read.
      // Discard all buffered details instead of revealing a protected gap.
      if (!await permitted()) {unavailable(owner.kind); continue;}
      // Bind exact current content without creating a replay revision.
      const projected = projectObservedOwner(owner, snapshot, snapshotProblem, history, historyHead,
        () => control.snapshotCid(canonicalValueJson(
          {version:'actql-owner-snapshot/0.1', ref:selected.ref, owner, snapshot}, {dataKeys:true})));
      collected.push({source, ...projected});
    }
    if (await authorizeRun(selected) !== true) throw denied();
    // Retain the original disclosure recheck across all earlier Owner reads.
    for (const record of collected) {
      if (record.source === undefined) continue;
      if (await authorizeRun(selected) !== true) throw denied();
      if (await record.source.authorize(selected) !== true) {
        record.revoked = true;
        record.view = {owner:record.view.owner, kind:'unavailable'};
        delete record.vector;
      }
    }
    const disclosure = ownerDisclosure(collected, cursorKeys, ownerKey,
      (...input): {selected:number[];unmatched:number[]} => JSON.parse(control.disclose(...input)));
    setUnmatchedOwnerCursors(envelope, disclosure.unmatched);
    const slotBytes = control.slotBytes(maxWireBytes, wireBytes(envelope), disclosure.selected.length);
    for (const index of disclosure.selected) {
      const {view, vector} = collected[index];
      if (!fitOwnerProjection(view, vector, slotBytes, control.fit.bind(control),
        () => wireBytes(view) + wireBytes(vector), () => owners.push(view), () => revisionVector.push(vector!))) {
        throw limited();
      }
    }
    if (await authorizeRun(selected) !== true) throw denied();
    if (wireBytes(envelope) > maxWireBytes) throw limited();
    return own(envelope);
  };
}
