// Read-only composition of admitted Owner views. No events are synthesized,
// persisted, or ordered across Owners, and no execution hook is installed.
import {validRunRef, snapshotClientRequest} from '../../packages/client-wire/index.mjs';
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
  acquisitionBytes(limit: number, envelopeBytes: number): number;
  slotBytes(limit: number, baseBytes: number, owners: number): number;
  fit(slotBytes: number, candidates: number, measure: (index: number) => number): number;
  snapshotCid(canonicalWire: string): string;
  cursorExpiry(wire: string, domain: string, namespaceId: string, authorityScopeCid: string,
    runDefinitionCid: string, ownerKey: string): number;
  effectSources(scopeCid: string, outcome: string, locators: readonly string[], hasMore: boolean): string;
  effectState(entryWire: string): string;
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
type ProjectedHistory = {kind: HistoryProblem | 'acquisition_failed'} | {
  kind: 'page'; entries: Extract<Observed['history'], {kind: 'page'}>['entries'];
  position: Position | null; head: Position | null;
};

const count = (value: unknown): value is number => Number.isSafeInteger(value) && (value as number) >= 0;
const positive = (value: unknown): value is number => count(value) && value > 0;
const wireBytes = (value: unknown) => Buffer.byteLength(JSON.stringify(value), 'utf8');
const exact = (value: unknown, fields: readonly string[]): value is Record<string, unknown> => value !== null && typeof value === 'object' &&
  !Array.isArray(value) && Object.keys(value).sort().join(',') === [...fields].sort().join(',');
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
      !positive(installedMaxEntries) || installedMaxEntries > 1000 ||
      !positive(installedMaxWireBytes) || installedMaxWireBytes < 1024 || installedMaxWireBytes > 65536) {
    throw new TypeError('InvalidClientOwnerObservationInstallation');
  }
  const ownerKey = (value: unknown) => exact(value, ['kind', 'scopeCid', 'streamCid']) &&
    typeof value.kind === 'string' && typeof value.scopeCid === 'string' && typeof value.streamCid === 'string'
    ? control.ownerKey(JSON.stringify(value)) : '';
  return async (request: OwnerObservationRequest) => {
    if (!validRunRef(request?.ref) || request.cursors !== undefined &&
        (!Array.isArray(request.cursors) || request.cursors.length > 5 ||
          request.cursors.some(cursor => !exact(cursor,['owner','value']) ||
            ownerKey(cursor.owner) === '' || typeof cursor.value !== 'string' || cursor.value.length > 8192))) {
      throw new TypeError('InvalidClientOwnerObservationRequest');
    }
    const {signal,...data}=request;
    const selected = Object.freeze({...own(data),...(signal === undefined ? {} : {signal})});
    const maxEntries=Math.min(installedMaxEntries,selected.maxEntries ?? installedMaxEntries);
    const maxWireBytes=Math.min(installedMaxWireBytes,selected.maxWireBytes ?? installedMaxWireBytes);
    if (!positive(maxEntries) || !positive(maxWireBytes) || maxWireBytes < 1024) {
      throw new TypeError('InvalidClientOwnerObservationRequest');
    }
    if (await authorizeRun(selected) !== true) throw denied();
    const supplied = await sourcesFor(selected);
    // Installation hooks and identities are one admission snapshot. Their
    // authorization functions still consult live authority on every call.
    const sources: readonly OwnerObservationSource[] = Array.isArray(supplied) ? supplied.map((source: OwnerObservationSource) =>
      Object.freeze({...source,...(source.kind === 'problem' ? {} : {owner:own(source.owner)})})) : supplied;
    if (!Array.isArray(sources) || sources.some(source => typeof source.authorize !== 'function' ||
        source.kind !== 'problem' && (typeof source.readSnapshot !== 'function' ||
          !['formal', 'not_provided'].includes(source.history) ||
          source.history === 'formal' && (typeof source.readPage !== 'function' || codec === undefined))) ||
        !control.sourcesValid(sources.map(source => source.kind === 'problem' ? source.ownerKind : ''),
          sources.map(source => source.kind === 'problem' ? '' : ownerKey(source.owner)),
          sources.map(source => source.kind === 'problem' ? source.problem : ''))) {
      throw new TypeError('InvalidClientOwnerObservationSources');
    }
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
        if (!(exact(value,['value']) || exact(value,['revision','value']) && count(value.revision))) {
          throw new Error('InvalidOwnerSnapshot');
        }
        if (wireBytes(value) > acquisitionBytes) snapshotProblem = {kind:'limit_exceeded'};
        else snapshot = own(value as Snapshot);
      } catch {snapshotProblem = {kind:'acquisition_failed'};}
      if (!await permitted()) {unavailable(owner.kind); continue;}
      const cursorIndex = control.matchCursor(cursorKeys, ownerKey(owner), source.history === 'formal');
      let history: Observed['history'] = {kind: cursorIndex === -2 ? 'cursor_mismatch' : 'not_provided'};
      let historyHead: Position | null | undefined;
      if (source.history === 'formal' && cursorIndex !== -2) {
        let after: Position | null = null;
        if (cursorIndex >= 0) {
          const decoded = codec!.read(cursors[cursorIndex].value, {ref:selected.ref, owner});
          if (decoded.kind === 'matched') after = decoded.position;
          else history = {kind: decoded.kind};
        }
        if (history.kind === 'not_provided') {
          try {
            const page = await source.readPage({...selected, after, maxEntries, maxWireBytes:acquisitionBytes});
            if (control.historyProblem(page?.kind)) history = {kind: page.kind as HistoryProblem};
            else {
              const projection: ProjectedHistory = JSON.parse(control.history(
                JSON.stringify(page), JSON.stringify(after), maxEntries, acquisitionBytes));
              if (projection.kind !== 'page') history = {kind: projection.kind};
              else {
                const {entries, position, head} = projection;
                history = {kind:'page', entries, ...(position === null ? {} :
                  {cursor:{owner, value:codec!.issue({ref:selected.ref, owner, position})}})};
                historyHead = head;
              }
            }
          } catch {history = {kind:'acquisition_failed'};}
        }
      }
      // Authorization may have changed during either asynchronous Owner read.
      // Discard all buffered details instead of revealing a protected gap.
      if (!await permitted()) {unavailable(owner.kind); continue;}
      const view: View = {owner:owner.kind,ownerRef:owner,kind:'observed',...(snapshot === undefined
        ? {snapshotProblem} : {snapshot}),history};
      // A current-only view has no semantic replay revision. Bind its exact
      // content separately; Run control.revision remains inside its own fact
      // and is the only revision used by the cancellation operation.
      const vector: Vector = {owner, ...(snapshot === undefined ? {} : {snapshotCid: control.snapshotCid(
        canonicalValueJson({version:'actql-owner-snapshot/0.1', ref:selected.ref, owner, snapshot}, {dataKeys:true}))}),
        ...(historyHead === undefined ? {} : {historyHead})};
      collected.push({source, view, vector});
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
    const disclosure: {selected: number[]; unmatched: number[]} = JSON.parse(control.disclose(
      collected.map(({view}) => view.owner), collected.map(({source, revoked}) => revoked ? 2 : source === undefined ? 1 : 0),
      collected.map(({view}) => view.kind === 'observed' ? ownerKey(view.ownerRef) : ''), cursorKeys));
    if (disclosure.unmatched.length) envelope.unmatchedCursors = disclosure.unmatched.map(index => ({index, kind:'unavailable'}));
    else delete envelope.unmatchedCursors;
    const slotBytes = control.slotBytes(maxWireBytes, wireBytes(envelope), disclosure.selected.length);
    for (const index of disclosure.selected) {
      const {view, vector} = collected[index];
      if (view.kind === 'unavailable') {owners.push(view); continue;}
      const candidates = [[view, vector!] as const];
      if (view.history.kind === 'page') {
        const {historyHead: _, ...withoutHead} = vector!;
        candidates.push([{...view, history:{kind:'limit_exceeded'}}, withoutHead]);
      }
      const [lastView, lastVector] = candidates.at(-1)!;
      if (lastView.snapshot !== undefined) {
        const {snapshot: _, ...withoutSnapshot} = lastView;
        const {snapshotCid: _cid, ...withoutCid} = lastVector;
        candidates.push([{...withoutSnapshot, snapshotProblem:{kind:'limit_exceeded'}}, withoutCid]);
      }
      const fit = control.fit(slotBytes, candidates.length, index => wireBytes(candidates[index][0]) + wireBytes(candidates[index][1]));
      if (fit < 0) throw limited();
      const [ownerView, revision] = candidates[fit];
      owners.push(ownerView);
      revisionVector.push(revision);
    }
    if (await authorizeRun(selected) !== true) throw denied();
    if (wireBytes(envelope) > maxWireBytes) throw limited();
    return own(envelope);
  };
}
