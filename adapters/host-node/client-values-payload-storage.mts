import {decodeJournalWord64, encodeJournalWord64} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {prepareLocalPayloadReader} from '../connectors/local/site/root-payload-reader.mjs';
import type {prepareLocalPayloadArea} from '../connectors/local/site/root-payload-area.mjs';
import type {ScopedFacts} from './client-values-journal-bootstrap.mjs';
import type {NodeValuesPublicationDatabase} from './ordinary-values-journal-adoption.mjs';

type Database = NodeValuesPublicationDatabase;
type Store = Database['store'];
type ReadRows = Parameters<Parameters<Store['read']>[0]>[0];
type Key = Readonly<{namespace: string; key: string}>;
type Row = Readonly<{revision: bigint; body: Uint8Array}>;
type KeyedRow = Row & Readonly<{key: Key}>;
type Area = ReturnType<typeof prepareLocalPayloadArea>;
export class PayloadAreaStartRefused extends Error {}
export class EffectSourceReplayUnavailable extends Error {}
type File = ReturnType<Area['openFile']>;
type SealedFile = Awaited<ReturnType<File['finalize']>>;
type Reader = Pick<ReturnType<typeof prepareLocalPayloadReader>, 'start' | 'observeGeneration' | 'withReclamation'> &
  Readonly<{close(): Promise<boolean>}>;
type SealedGeneration = Readonly<{directory_name: string; directory: {device: bigint; inode: bigint};
  file_name: string; file: {device: bigint; inode: bigint; size: bigint}; digest: string}>;
type PayloadReleaseStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type RetainedPayload = Readonly<{cid: string; release(): Promise<boolean>;
  retry(): Promise<PayloadReleaseStatus>; status(): PayloadReleaseStatus}>;
type WireLimits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
export type SealedNodeValuesPayload = Readonly<{
  material: string; point: Key; name: string; row: Row; physical: SealedFile; binding: object; prepared: RetainedPayload;
  staging?: KeyedRow;
}>;
type Phase = 'intent' | 'capacity' | 'reserve' | 'write' | 'allocation-intent' | 'allocation-owner' | 'own' | 'seal';
type Capacity = Readonly<{maxBytes: bigint; maxObjects: bigint; maxReservations: bigint}>;
type Initial = Readonly<{material: string; namespace: 'publication_payload'; body: Uint8Array; bytes: number;
  bodyLimit: number; fileName: string; digest: string;
  sourceCustody?: Readonly<{namespace: 'effect_source_custody'; body: Uint8Array}>}>;
type StagedPhysical = Readonly<{staging: KeyedRow; allocation: Row; area: Area; file: File}>;
type Runtime = Readonly<{
  clientReclaimNodeAbortedResultPayload(journal: ScopedFacts, original: object,
    files: unknown, root: unknown, directoryWords: number[], fileWords: number[], current: () => undefined): unknown;
  clientVisitNodeValuesPayloadReservation(original: object, revision: number, body: Uint8Array,
    absent: boolean, words: number[], visit: (namespace: string, key: string, successor: number[]) => boolean,
    stageResult: (namespace: string, key: string, body: Uint8Array) => boolean): unknown;
  clientPrepareNodeValuesPayloadRecordWrite(original: object, operation: 'reserve' | 'write' | 'own' | 'seal',
    revision: number, body: Uint8Array, reservedBytes: number, reservedObjects: number,
    allocationRevision: number, allocationBody: Uint8Array | undefined, physicalWords: number[],
    sealedBytes: number, sealedDigest: string, stage: (revision: number, successor: Uint8Array) => boolean): unknown;
  clientConfirmNodeValuesPayloadRecordWrite(plan: object, revision: number, body: Uint8Array): unknown;
  clientPrepareNodeValuesPayloadAllocation(original: object, recordRevision: number, recordBody: Uint8Array,
    previousRevision: number, previousBody: Uint8Array | undefined, identity: number[],
    stage: (namespace: string, material: string, name: string, revision: number, body: Uint8Array) => boolean): unknown;
  clientConfirmNodeValuesPayloadAllocation(plan: object, revision: number, body: Uint8Array): unknown;
  clientCopyNodeValuesResultPayload(original: object, file: Pick<File, 'write' | 'current'>,
    sourceUnavailable: (cause: unknown) => never): unknown;
  clientVisitNodeValuesOwnedPayloadNames(original: object, revision: number, body: Uint8Array,
    visit: (stage: string, object: string) => boolean): unknown;
  clientBindNodeValuesResultPayload(original: object, body: Uint8Array, revision: number, words: number[],
    size: number, digest: string, maxWireBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientConfirmNodeEffectSourcePayload(original: object, body: Uint8Array, revision: number, words: number[],
    size: number, digest: string): unknown;
  clientSelectNodeSealedEffectSourcePayload(original: object, revision: number, body: Uint8Array,
    allocationRevision: number, allocation: Uint8Array, custodyRevision: number, custody: Uint8Array,
    reservedBytes: number): unknown;
  clientSelectNodeSealedEffectDependencyPayload(original: object, revision: number, body: Uint8Array,
    allocationRevision: number, allocation: Uint8Array, reservedBytes: number): unknown;
  clientOpenNodeStagedResultWriter(stage: object, ports: Readonly<{
    open_directory(directory: string): void;
    sync_directory(): Readonly<{device: bigint; inode: bigint}>;
    open_writer(name: string, maxBytes: bigint): void;
  }>): unknown;
  clientDriveNodeStagedResult(stage: object, next: () => Promise<boolean>,
    write: (bytes: Uint8Array) => void): Promise<void>;
  clientVisitNodeStagedResultStorage(stage: object, visit: (namespace: string, key: string,
    row: Uint8Array, allocationRevision: bigint, allocation: Uint8Array) => boolean): boolean;
  clientCancelNodeStagedResult(stage: object, files: unknown, root: unknown): unknown;
  clientNodeStagedResultPending(stage: object): boolean;
}>;

function fail(): never {
  throw Object.assign(new Error('LocalPublicationPayloadOriginalChanged'), {
    code: 'LocalPublicationPayloadOriginalChanged',
  });
}

function physicalRevision(value: bigint) {
  if (value < 0n || value > 2147483647n) return fail();
  return Number(value);
}

// The Common handle owns each transition. This adapter only observes or
// writes the exact physical row on the admitted AQLP connection.
export function bindNodeValuesPayloadStorage(moon: unknown, database: Database, journal: ScopedFacts, capacity: Capacity,
  requireCurrent: () => undefined, requireStoreCurrent: () => undefined, fundBody: (bytes: bigint) => boolean,
  rawUsage: () => Readonly<{bytes: bigint; objects: bigint}>, prepareArea: (name: string) => Area,
  prepareReader: (assertCurrent: () => undefined) => Reader, publicationStorage: object) {
  const runtime = moon as Runtime;
  if (typeof runtime?.clientVisitNodeValuesPayloadReservation !== 'function' ||
      typeof runtime.clientPrepareNodeValuesPayloadRecordWrite !== 'function' ||
      typeof runtime.clientConfirmNodeValuesPayloadRecordWrite !== 'function' ||
      typeof runtime.clientPrepareNodeValuesPayloadAllocation !== 'function' ||
      typeof runtime.clientConfirmNodeValuesPayloadAllocation !== 'function' ||
      typeof runtime.clientCopyNodeValuesResultPayload !== 'function' ||
      typeof runtime.clientVisitNodeValuesOwnedPayloadNames !== 'function' ||
      typeof runtime.clientBindNodeValuesResultPayload !== 'function' ||
      typeof runtime.clientReclaimNodeAbortedResultPayload !== 'function') return fail();
  const physical = database.observePhysical();
  const store = database.store;
  function confirmPhysical(): undefined {
    if (database.observePhysical() !== physical) return fail();
    return undefined;
  }
  function storeCurrent(): undefined {
    requireStoreCurrent();
    return confirmPhysical();
  }
  function current(): undefined {
    requireCurrent();
    return confirmPhysical();
  }
  function bind(original: object, initial: Initial, staged?: StagedPhysical) {
    const {material, namespace, body, bytes, bodyLimit, fileName, digest, sourceCustody} = initial;
    const initialRecord = Uint8Array.from(body);
    if (namespace !== 'publication_payload' || !/^sha256:[0-9a-f]{64}$/u.test(material) ||
        !Number.isSafeInteger(bytes) || bytes <= 0 ||
        !Number.isSafeInteger(bodyLimit) || bodyLimit < initialRecord.byteLength ||
        typeof fileName !== 'string' || fileName.length === 0 ||
        !/^sha256:[0-9a-f]{64}$/u.test(digest)) return fail();
    const key = Object.freeze({namespace, key: material});
    const reservation = key;
    const source = sourceCustody === undefined ? undefined : {
      key: {namespace: sourceCustody.namespace, key: material}, body: sourceCustody.body,
    };
    const attempted = new Set<Phase>();
    let commitReplyLost = false, sealCommitted = false;
    function read(rows: ReadRows, point: Key, bound = bodyLimit): Row {
      const target = {kind: 'key' as const, key: point};
      const header = rows.observe(target);
      if (header === undefined || header.bodyBytes > BigInt(bound) ||
          fundBody(header.bodyBytes) !== true) return fail();
      return {revision: header.revision, body: rows.copyExact(target, header)};
    }
    function commit<Staged extends SynchronousRuntimeData>(operation: Phase,
      stage: (rows: Parameters<Parameters<Store['write']>[0]>[0]) => Staged,
      confirm: (rows: ReadRows, staged: Staged) => void) {
      if (attempted.has(operation)) return fail();
      attempted.add(operation);
      let staged!: Staged;
      const outcome = store.writeObserved(rows => {
        current();
        staged = stage(rows);
        current();
        return staged;
      }, () => {commitReplyLost = true;});
      store.confirmWrite(outcome, () => store.read(rows => {
        current();
        confirm(rows, staged);
        current();
        return undefined;
      }));
      commitReplyLost = false;
      return staged;
    }
    const allocation = Object.freeze({namespace: 'publication_payload_allocation', key: material});
    const identityWords = (selected: Readonly<{device: bigint; inode: bigint}>) =>
      [selected.device, selected.inode].flatMap(word => [...encodeJournalWord64(word, 'u64')]);
    function advance(operation: 'reserve' | 'write' | 'own' | 'seal',
      opened?: Readonly<{area: Area; file: File}>, sealed?: SealedFile) {
      const exact = commit(operation, rows => {
        const prior = read(rows, key);
        const observed = rows.reservation(reservation);
        if (observed?.bytes !== BigInt(bytes) || observed.objects !== 1n) return fail();
        let next: Row | undefined;
        let physicalError: Readonly<{cause: unknown}> | undefined;
        const allocated = opened === undefined ? undefined : read(rows, allocation);
        sealed?.assertCurrent();
        const identities = opened !== undefined ? [opened.area.confirmed(), opened.file.current()]
          : sealed !== undefined ? [sealed] : [];
        const words = identities.flatMap(identityWords);
        const result = runtime.clientPrepareNodeValuesPayloadRecordWrite(original, operation,
          physicalRevision(prior.revision), prior.body, bytes, 1,
          allocated === undefined ? -1 : physicalRevision(allocated.revision), allocated?.body, words,
          sealed === undefined ? 0 : Number(sealed.size), sealed?.digest ?? '',
          (revision, body) => {
            try {
              if (next !== undefined || BigInt(revision) !== prior.revision) return false;
              next = {revision: rows.compareExchange(key, prior.revision, body), body};
              return true;
            } catch (cause) {
              physicalError = {cause};
              return false;
            }
          });
        if (physicalError !== undefined) throw physicalError.cause;
        const plan = checked(result);
        if (typeof plan !== 'object' || plan === null || next === undefined) return fail();
        opened?.file.current();
        sealed?.assertCurrent();
        return {plan, next};
      }, (rows, staged) => {
        if (!rows.matchExact([{key, ...staged.next}])) return fail();
        opened?.file.current();
        sealed?.assertCurrent();
      });
      if (operation === 'seal') sealCommitted = true;
      checked(runtime.clientConfirmNodeValuesPayloadRecordWrite(exact.plan,
        physicalRevision(exact.next.revision), exact.next.body));
      return exact.next;
    }
    function saveAllocation(phase: 'allocation-intent' | 'allocation-owner', area?: Area) {
      const exact = commit(phase, rows => {
        const record = read(rows, key);
        const previous = area === undefined ? undefined : read(rows, allocation);
        if (area === undefined &&
            rows.observe({kind: 'key', key: allocation}) !== undefined) return fail();
        const identity = area?.confirmed();
        const words = identity === undefined ? [] : [identity.device, identity.inode]
          .flatMap(value => [...encodeJournalWord64(value, 'u64')]);
        let next: Readonly<{name: string; row: Row}> | undefined;
        let physicalError: Readonly<{cause: unknown}> | undefined;
        const expected = previous === undefined ? -1 : physicalRevision(previous.revision);
        const result = runtime.clientPrepareNodeValuesPayloadAllocation(original,
          physicalRevision(record.revision), record.body, expected, previous?.body, words,
          (namespace, materialName, name, revision, body) => {
            try {
              if (next !== undefined || namespace !== allocation.namespace ||
                  materialName !== allocation.key || revision !== expected) return false;
              const written = previous === undefined ? rows.insert(allocation, body)
                : rows.compareExchange(allocation, previous.revision, body);
              next = {name, row: {revision: written, body}};
              return true;
            } catch (cause) {
              physicalError = {cause};
              return false;
            }
          });
        if (physicalError !== undefined) throw physicalError.cause;
        const plan = checked(result);
        if (typeof plan !== 'object' || plan === null || next === undefined) return fail();
        area?.confirmed();
        return {plan, next};
      }, (rows, staged) => {
        if (!rows.matchExact([{key: allocation, ...staged.next.row}])) return fail();
        area?.confirmed();
      });
      checked(runtime.clientConfirmNodeValuesPayloadAllocation(exact.plan,
        physicalRevision(exact.next.row.revision), exact.next.row.body));
      return exact.next;
    }
    function acquireFile(area: Area, ownedArea: Row, stagedFile?: File) {
      store.read(rows => {
        current();
        if (!rows.matchExact([{key: allocation, ...ownedArea}])) return fail();
        area.confirmed();
        return undefined;
      });
      const file = stagedFile ?? area.openFile(fileName, bytes);
      const owned = advance('own', {area, file});
      const names = store.read(rows => {
        current();
        if (!rows.matchExact([{key, ...owned}, {key: allocation, ...ownedArea}])) return fail();
        let selected: Readonly<{stage: string; object: string}> | undefined;
        checked(runtime.clientVisitNodeValuesOwnedPayloadNames(original,
          physicalRevision(owned.revision), owned.body, (stage, object) => {
            if (selected !== undefined || typeof stage !== 'string' || typeof object !== 'string') return false;
            selected = Object.freeze({stage, object});
            return true;
          }));
        if (selected === undefined) return fail();
        file.current();
        return selected;
      });
      let finalizing = false;
      function confirmOwnedWriter() {
        current();
        store.read(rows => {
          current();
          if (!rows.matchExact([{key, ...owned}, {key: allocation, ...ownedArea}])) return fail();
          file.current();
          return undefined;
        });
      }
      function copy() {
        for (;;) {
          const done = checked(runtime.clientCopyNodeValuesResultPayload(original, file, cause => {
            throw new EffectSourceReplayUnavailable('EffectSourceReplayUnavailable', {cause});
          }));
          if (typeof done !== 'boolean') return fail();
          current();
          if (done) return;
        }
      }
      async function seal<Binding>(confirm: (row: Row, physical: SealedFile) => Binding, signal?: AbortSignal) {
        if (finalizing) return fail();
        finalizing = true;
        file.stage(names.stage);
        confirmOwnedWriter();
        if (stagedFile === undefined) copy();
        signal?.throwIfAborted();
        current();
        const physical = await file.finalize(names.object, digest, signal, bytes);
        signal?.throwIfAborted();
        current();
        const row = advance('seal', undefined, physical);
        physical.assertCurrent();
        const binding = confirm(row, physical);
        physical.assertCurrent();
        let pending = true;
        const release = async () => {
          if (pending) pending = !await area.close();
          return !pending;
        };
        const status = (): PayloadReleaseStatus => ({pending, errors: []});
        const prepared = Object.freeze({cid: digest, release, status, async retry() {
          await release();
          return status();
        }});
        return Object.freeze({material, point: key, name: names.object, row, physical, binding, prepared});
      }
      return Object.freeze({
        sealResult(limits: WireLimits, signal?: AbortSignal): Promise<SealedNodeValuesPayload> {
          return seal((row, physical) => {
            const binding = checked(runtime.clientBindNodeValuesResultPayload(original, row.body,
              physicalRevision(row.revision), identityWords(physical), Number(physical.size), physical.digest,
              limits.maxWireBytes, limits.maxNodes, limits.maxDepth));
            if (typeof binding !== 'object' || binding === null) return fail();
            return binding;
          }, signal);
        },
        sealEffectSource() {
          return seal((row, physical) => {
            checked(runtime.clientConfirmNodeEffectSourcePayload(original, row.body,
              physicalRevision(row.revision), identityWords(physical), Number(physical.size), physical.digest));
          });
        },
      });
    }
    async function retainSealed(saved: SealedGeneration, row: Row,
        originals: readonly (Row & Readonly<{key: Key}>)[]) {
      const generation = prepareReader(current);
      const content = prepareReader(current);
      let pending = true;
      const release = async () => {
        if (pending) {
          const results = await Promise.all([generation.close(), content.close()]);
          pending = results.some(closed => !closed);
        }
        return !pending;
      };
      try {
        const file = {name: saved.file_name, bytes: saved.file.size, ...saved.file};
        const pin = generation.observeGeneration({directory: {name: saved.directory_name, ...saved.directory}, file}, bytes);
        const verified = await content.start({...file, sha256: saved.digest.slice(7)},
          {maxFileBytes: bytes, maxReadBytes: bytes, windowBytes: 65536}, undefined);
        const assertCurrent = () => {
          pin.assertCurrent();
          return verified.assertCurrent();
        };
        store.read(rows => {
          if (!rows.matchExact(originals)) return fail();
          assertCurrent();
          return undefined;
        });
        const status = (): PayloadReleaseStatus => ({pending, errors: []});
        const prepared = Object.freeze({cid: digest, release, status, async retry() {
          await release();
          return status();
        }});
        return Object.freeze({material, point: key, name: file.name, row,
          physical: {...verified, assertCurrent}, binding: undefined, prepared});
      } catch (primary) {
        await Promise.allSettled([generation.close(), content.close()]);
        throw primary;
      }
    }
    async function allocate(retain: (area: Area) => void) {
      const {name} = saveAllocation('allocation-intent');
      const area = prepareArea(name);
      retain(area);
      try {
        area.start();
      } catch (cause) {
        if (!await area.close()) throw cause;
        throw new PayloadAreaStartRefused('LocalPublicationPayloadAreaUnavailable', {cause});
      }
      area.sync();
      const acquired = saveAllocation('allocation-owner', area);
      if (acquired.name !== name) return fail();
      return acquireFile(area, acquired.row);
    }

    async function returnFailedResult(area: Area | undefined, cause: unknown): Promise<never> {
      let pending = true;
      let cleanupError: unknown;
      let reader: Reader | undefined;
      let reclaim = !sealCommitted;
      const {directory, file} = area?.acquiredIdentities() ?? {};
      const directoryWords = directory === undefined ? [] : identityWords(directory);
      const fileWords = file === undefined ? [] : identityWords(file);
      const status = () => Object.freeze({pending});
      async function retry() {
        if (!pending || (area !== undefined && !await area.close())) return status();
        if (reader !== undefined) {
          if (!await reader.close()) return status();
          reader = undefined;
        }
        if (reclaim) {
          reader = prepareReader(storeCurrent);
          try {
            reader.withReclamation((files, root) => checked(
              runtime.clientReclaimNodeAbortedResultPayload(journal, original, files, root,
                directoryWords, fileWords, storeCurrent)));
            reclaim = false;
          } finally {
            if (await reader.close()) reader = undefined;
          }
        }
        pending = reader !== undefined;
        return status();
      }
      try {await retry();}
      catch (error) {cleanupError = error;}
      if (!pending) throw cause;
      throw Object.assign(new Error('PublicationStoreCleanupPending', {cause}), {
        code: 'PublicationStoreCleanupPending', cleanupError, cleanupPending: true,
        cleanupHandle: Object.freeze({status, retry}),
      });
    }

    function reserveCapacity() {
      return commit('capacity', rows => {
        const prior = read(rows, key);
        const originalReservation = rows.reservation(reservation);
        const namespace = rows.namespaceUsage(reservation.namespace);
        const total = rows.storeUsage(1n);
        if (total?.records !== null || total.payloadBytes !== null) return fail();
        const raw = rawUsage();
        const remainingBytes = capacity.maxBytes - raw.bytes;
        const remainingObjects = capacity.maxObjects - raw.objects;
        const words = [namespace?.bytes ?? 0n, namespace?.objects ?? 0n, namespace?.reservations ?? 0n,
          total.reservations, remainingBytes > 0n ? remainingBytes : 0n,
          remainingObjects > 0n ? remainingObjects : 0n, capacity.maxReservations]
          .flatMap(value => [...encodeJournalWord64(value, 'i64')]);
        type Usage = NonNullable<ReturnType<ReadRows['namespaceUsage']>>;
        let next: Readonly<{namespace: Usage; total: typeof total}> | undefined;
        let staging: KeyedRow | undefined;
        let physicalError: Readonly<{cause: unknown}> | undefined;
        const result = runtime.clientVisitNodeValuesPayloadReservation(original,
          physicalRevision(prior.revision), prior.body, originalReservation === undefined, words,
          (namespaceName, materialName, successor) => {
            try {
              if (next !== undefined || namespaceName !== reservation.namespace || materialName !== reservation.key ||
                  successor.length !== 10) return false;
              const amount = decodeJournalWord64(successor[0], successor[1], 'i64');
              if (amount !== BigInt(bytes)) return false;
              const values = {bytes: decodeJournalWord64(successor[2], successor[3], 'i64'),
                objects: decodeJournalWord64(successor[4], successor[5], 'i64'),
                reservations: decodeJournalWord64(successor[6], successor[7], 'i64')};
              const all = {...total, reservations: decodeJournalWord64(successor[8], successor[9], 'i64')};
              rows.insertReservation(reservation, {bytes: amount, objects: 1n});
              rows.applyNamespaceUsage(namespaceName, namespace, values);
              rows.replaceStoreUsage(1n, total, all);
              next = {namespace: values, total: all};
              return true;
            } catch (cause) {
              physicalError = {cause};
              return false;
            }
          }, (namespace, key, body) => {
            try {
              const point = {namespace, key};
              staging = {key: point, revision: rows.insert(point, body), body};
              return true;
            } catch (cause) {
              physicalError = {cause};
              return false;
            }
          });
        if (physicalError !== undefined) throw physicalError.cause;
        checked(result);
        if (next === undefined) return fail();
        return {...next, staging};
      }, (rows, staged) => {
        const saved = rows.reservation(reservation);
        const usage = rows.namespaceUsage(reservation.namespace);
        const total = rows.storeUsage(1n);
        if (saved?.bytes !== BigInt(bytes) || saved.objects !== 1n ||
            usage?.bytes !== staged.namespace.bytes || usage.objects !== staged.namespace.objects ||
            usage.reservations !== staged.namespace.reservations || total?.records !== null ||
            total.payloadBytes !== null || total.reservations !== staged.total.reservations ||
            !rows.matchExact([{key, revision: 0n, body: initialRecord},
              ...(staged.staging === undefined ? [] : [staged.staging])])) return fail();
      }).staging;
    }

    function startWriting() {
      advance('reserve');
      advance('write');
    }

    return Object.freeze({
      async writeResult(limits: WireLimits, signal?: AbortSignal) {
        const staging = staged?.staging ?? reserveCapacity();
        let area = staged?.area;
        try {
          startWriting();
          const writer = staged === undefined
            ? await allocate(value => {area = value;})
            : acquireFile(staged.area, staged.allocation, staged.file);
          const sealed = await writer.sealResult(limits, signal);
          return Object.freeze({...sealed, staging});
        } catch (cause) {
          if (commitReplyLost || (sealCommitted && !signal?.aborted)) throw cause;
          return returnFailedResult(area, cause);
        }
      },
      async writeEffectSource() {
        reserveCapacity();
        startWriting();
        return (await allocate(() => undefined)).sealEffectSource();
      },
      saveIntent(kind?: 'effectDependency') {
        const saved = commit('intent', rows => {
          if ((source !== undefined || kind === 'effectDependency') && rows.observe({kind: 'key', key}) !== undefined) {
            const row = read(rows, key);
            const area = read(rows, allocation);
            const reservation = rows.reservation(key);
            if (reservation?.bytes !== BigInt(bytes) || reservation.objects !== 1n) return fail();
            const originals = [{key, ...row}, {key: allocation, ...area}];
            const payload = [original, physicalRevision(row.revision), row.body,
              physicalRevision(area.revision), area.body] as const;
            if (source === undefined) {
              const generation = checked(runtime.clientSelectNodeSealedEffectDependencyPayload(
                ...payload, bytes)) as SealedGeneration;
              return {generation, row, originals};
            }
            const custody = read(rows, source.key, source.body.byteLength);
            const generation = checked(runtime.clientSelectNodeSealedEffectSourcePayload(...payload,
              physicalRevision(custody.revision), custody.body, bytes)) as SealedGeneration;
            return {generation, row, originals: [...originals, {key: source.key, ...custody}]};
          }
          const payload = {key, revision: rows.insert(key, initialRecord), body: initialRecord};
          const originals = source === undefined ? [payload]
            : [payload, {...source, revision: rows.insert(source.key, source.body)}];
          return {generation: undefined, row: payload, originals};
        }, (rows, staged) => {
          if (!rows.matchExact(staged.originals)) return fail();
        });
        const {generation, row, originals} = saved;
        return generation === undefined ? undefined : () => retainSealed(generation, row, originals);
      },
    });
  }

  return Object.freeze(Object.assign(bind, {
    async openStaging(select: (storage: object, device: bigint, inode: bigint, current: () => undefined) => object,
      next: () => Promise<boolean>) {
      current();
      const stage = select(publicationStorage, physical.database.device, physical.database.inode, current);
      let area: Area | undefined;
      let cleanupReader: Reader | undefined;
      const status = () => ({pending: runtime.clientNodeStagedResultPending(stage) || cleanupReader !== undefined});
      async function cancel() {
        if (!status().pending || area !== undefined && !await area.close()) return;
        if (runtime.clientNodeStagedResultPending(stage)) {
          const reader = cleanupReader ??= prepareReader(storeCurrent);
          try {
            reader.withReclamation((files: unknown, root: unknown) => {
              checked(runtime.clientCancelNodeStagedResult(stage, files, root));
            });
          } finally {
            if (await reader.close()) cleanupReader = undefined;
          }
        } else if (cleanupReader !== undefined && await cleanupReader.close()) {
          cleanupReader = undefined;
        }
      }
      async function withdraw(cause: unknown): Promise<never> {
        let cleanup: unknown;
        try {await cancel();}
        catch (failure) {cleanup = failure;}
        if (!status().pending && cleanup === undefined) throw cause;
        throw Object.assign(new Error('PublicationStoreCleanupPending', {cause}), {
          code: 'PublicationStoreCleanupPending', cleanupPending: true, cleanupError: cleanup,
          cleanupHandle: Object.freeze({status, retry: cancel}),
        });
      }
      try {
        let writer: File | undefined;
        checked(runtime.clientOpenNodeStagedResultWriter(stage, {
          open_directory(directory) {
            area = prepareArea(directory);
            area.start();
          },
          sync_directory() {return area!.sync();},
          open_writer(name, maxBytes) {writer = area!.openFile(name, Number(maxBytes), 'private');},
        }));
        const opened = area;
        const file = writer;
        if (opened === undefined || file === undefined) return fail();
        await runtime.clientDriveNodeStagedResult(stage, next, file.write);
        return Object.freeze({
          withdraw,
          async seal(prepare: (stage: object) => Readonly<{original: object; initial: Initial}>,
            limits: WireLimits, signal?: AbortSignal) {
            const selected = prepare(stage);
            let staged: StagedPhysical | undefined;
            if (!runtime.clientVisitNodeStagedResultStorage(stage, (namespace, key, row, revision, allocation) => {
              staged = {staging: {key: {namespace, key}, revision: 0n, body: row},
                allocation: {revision, body: allocation}, area: opened, file};
              return true;
            }) || staged === undefined) return fail();
            return bind(selected.original, selected.initial, staged).writeResult(limits, signal);
          },
        });
      } catch (cause) {
        return withdraw(cause);
      }
    },
  }));
}
