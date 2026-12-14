import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import type * as resultAccess from '../../adapters/host-common/result-access.mjs';
import type {DeliveryContractView, IssuedDeliveryAttemptOriginal, ResultDeliveryControl}
  from '../../packages/run-host-core/index.mjs';

type Api = Pick<typeof resultAccess, 'installResultAccessAuthority' | 'installResultAccessService' |
  'deliverAuthorizedResult'>;
type Service = Parameters<Api['installResultAccessService']>[0];
type Authority = Parameters<Api['installResultAccessAuthority']>[0];
type ReadRequest = Parameters<Api['deliverAuthorizedResult']>[1];
type Sink = Parameters<Api['deliverAuthorizedResult']>[2];
type LookupRequest = Omit<ReadRequest, 'format'>;
type ConfirmIndex = Service['store']['confirmCommittedIndex'];
type ReadRows = NonNullable<Service['store']['withCommittedResultRows']>;
type ReadDemand = Parameters<ConfirmIndex>[1];
type Attempt = DeliveryContractView<'delivery_attempt'>;
type Record = DeliveryContractView<'delivery_record'>;
type ReadGrant = DeliveryContractView<'result_read_grant'>;
type Index = DeliveryContractView<'public_index_entry'>;
type Manifest = DeliveryContractView<'result_manifest'>;
type Selection = Readonly<{created: boolean; attempt: unknown; original?: unknown}>;
type DeliveryAuthorization = Parameters<Authority['authorizeResultRead']>[0];
type AuthorizationFacts = DeliveryAuthorization | ReadRequest | Parameters<NonNullable<Authority['authorizeDeliveryAttemptLookup']>>[0];
type DeliveryState = {
  now: string;
  allowed: boolean;
  selected?: Attempt;
  record?: Record;
  admissions: number;
  grantUses: number;
  readers: number;
  records: string[];
  chunks: string[];
  finishes: number;
  authorizations: DeliveryAuthorization['delivery'][];
  receiptReads: number;
};
type FixtureReadRows = (accept: ((row: string) => unknown) &
  Readonly<{batch?(rows: readonly string[], firstIndex: number): unknown}>,
  beforeBufferGrowth?: (required: number) => number | PromiseLike<number>) => Promise<unknown>;
type FixtureOptions = Readonly<{
  rows?: readonly string[];
  authorize?: (facts: AuthorizationFacts, operation: Omit<ReadRequest, 'format'>) => boolean | PromiseLike<boolean>;
  lookup?: (selection: {attempt: unknown; record: unknown; hostReleaseReceipt: unknown},
    request: LookupRequest) => unknown;
  selection?: (proposed: Attempt, originals: {index: Index; manifest: Manifest; grant: ReadGrant}) => Selection;
  beforeAppend?: (record: Record) => unknown;
  resultSchemaWire?: string;
  readRows?: FixtureReadRows;
  maxBytes?: number;
  deliveryLimits?: Service['limits'];
  frameLimits?: Service['frameLimits'];
  readWorkspace?: NonNullable<Service['readWorkspace']>;
  format?: ReadRequest['format'];
  createDigest?: Service['createDigest'];
  afterWrite?: (state: DeliveryState) => unknown;
  afterFinish?: (state: DeliveryState) => unknown;
}>;
type CleanupStatus = Readonly<{pending: boolean; errors: readonly unknown[]}>;
type DeliveryFailure = Error & Readonly<{
  primaryFailure?: unknown;
  cleanupPending: boolean;
  cleanupErrors: readonly unknown[];
  cleanupHandle: Readonly<{status(): CleanupStatus; retry(): Promise<CleanupStatus>}>;
}>;

function deliveryFailure(error: unknown): DeliveryFailure {
  assert(error instanceof Error && 'cleanupHandle' in error);
  const handle = error.cleanupHandle;
  assert(handle && typeof handle === 'object' && 'retry' in handle && 'status' in handle &&
    typeof handle.retry === 'function' && typeof handle.status === 'function');
  return error as DeliveryFailure;
}

const cid = (value: string) => `sha256:${value.repeat(64)}`;
const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
const canonical = (value: unknown): unknown => Array.isArray(value) ? value.map(canonical)
  : value !== null && typeof value === 'object'
    ? Object.fromEntries(Object.keys(value).sort().map(key => [key, canonical((value as {[field: string]: unknown})[key])]))
    : value;
const instant = (seconds: number) => `2026-10-01T00:00:${String(seconds).padStart(2, '0')}.000Z`;

// A bounded physical Store/CAS and sink fixture, not Cloud durability evidence.
// All contract admission, binding, grants, records, receipts and serialization
// use the actual portable owner through the public package API.
function fixture(api: Api, control: ResultDeliveryControl, options: FixtureOptions = {}) {
  const rows = options.rows ?? ['{"value":7}'];
  const contracts = new Map<string, DeliveryContractView>();
  const retain = <Kind extends string>(name: Kind, field: string, body: object) => {
    const identity = `sha256:${createHash('sha256')
      .update(JSON.stringify(canonical(body))).digest('hex')}`;
    const value = control.admit(name, JSON.stringify({...body, [field]: identity}), limits);
    contracts.set(identity, value);
    return value;
  };
  const retention = retain('result_retention_policy', 'effective_retention_policy_cid', {
    version: 'actql-result-retention-policy/0.1', retention_contract_cid: cid('b'),
    effective_data_policy_cid: cid('a'), available_until: '2027-01-01T00:00:00.000Z',
    delete_by: '2027-01-02T00:00:00.000Z', extension_ceiling_at: '2027-01-03T00:00:00.000Z',
    metadata_retention_policy_cid: cid('c'), metadata_delete_by: '2027-01-04T00:00:00.000Z',
    clock_contract_cid: cid('d'),
  });
  const artifact = retain('result_artifact', 'result_artifact_cid', {
    version: 'actql-result-artifact/0.1', result_definition_cid: cid('1'),
    invocation_cid: cid('2'), logical_result_cid: cid('3'), result_schema_cid: cid('4'),
    ordering_evidence_cid: cid('5'), actual_row_count: rows.length, actual_completeness: 'complete',
    effective_data_policy_cid: cid('a'), effective_retention_policy_cid: retention.identity,
    provenance_evidence_cids: [cid('8')],
  });
  const manifest = retain('result_manifest', 'result_manifest_cid', {
    version: 'actql-result-manifest/0.1', run_definition_cid: cid('9'),
    invocation_cid: cid('2'), results: {answer: JSON.parse(artifact.wire)},
  });
  const index = retain('public_index_entry', 'public_index_entry_cid', {
    version: 'actql-public-index-entry/0.1', namespace_id: 'namespace',
    authority_scope_cid: cid('a'), run_definition_cid: cid('9'), invocation_cid: cid('2'),
    result_manifest_cid: manifest.identity, run_receipt_cid: cid('b'), captured_run_cid: cid('c'),
    durable_result_binding_cids: [cid('d')], publication_request_cid: cid('e'),
    publication_attempt_cid: cid('f'), committed_at: instant(0),
  });
  const state: DeliveryState = {now: instant(1), allowed: true, selected: undefined, record: undefined,
    admissions: 0, grantUses: 0, readers: 0, records: [], chunks: [], finishes: 0,
    authorizations: [], receiptReads: 0};
  const read = (identity: string, name: string) => {
    const value = contracts.get(identity);
    assert.equal(value?.name, name, `missing ${name}: ${identity}`);
    if (name === 'result_delivery_receipt') state.receiptReads++;
    assert(value);
    return value;
  };
  let claiming = false;
  const append = async (record: Record, attempt: Attempt, receipt?: DeliveryContractView) => {
    assert.equal(JSON.parse(record.wire).delivery_attempt_cid, attempt.identity);
    await options.beforeAppend?.(record);
    if (state.record?.wire === record.wire) return;
    assert.equal(control.deliveryTransition(state.record, record), true);
    if (receipt !== undefined) contracts.set(receipt.identity, receipt);
    state.record = record;
    state.records.push(record.wire);
  };
  const store = {
    async confirmCommittedIndex(_key: Parameters<ConfirmIndex>[0], readDemand?: ReadDemand) {
      readDemand?.(Buffer.byteLength(index.wire));
      const value = JSON.parse(index.wire);
      readDemand?.retain(5, index, 0);
      readDemand?.finish();
      return value;
    },
    async readPublicationContract(identity: string, name: string, readDemand?: ReadDemand) {
      const original = read(identity, name);
      readDemand?.(Buffer.byteLength(original.wire));
      return original;
    },
    async readCommittedResultRetentionExtension() {},
    ...(typeof options.lookup === 'function' ? {async lookupDeliveryAttempt(request: LookupRequest) {
      if (!state.selected) return undefined;
      const attempt = JSON.parse(state.selected.wire);
      if (attempt.attempt_id !== request.attemptId ||
          attempt.run_definition_cid !== request.indexKey.runDefinitionCid ||
          attempt.result_name !== request.resultName) return undefined;
      const record = state.record && JSON.parse(state.record?.wire);
      const hostReleaseReceipt = record?.result_delivery_receipt_cid === undefined
        ? undefined : JSON.parse(read(record.result_delivery_receipt_cid,
          'result_delivery_receipt').wire);
      assert(options.lookup);
      return options.lookup({attempt, record, hostReleaseReceipt}, request);
    }} : {}),
    async observeTrustedClock() {},
    async beginDeliveryAttempt(original: IssuedDeliveryAttemptOriginal, streaming: Record): Promise<Selection> {
      state.admissions++;
      if (claiming) throw Object.assign(new Error('ResultDeliveryAttemptUnresolved'),
        {code: 'ResultDeliveryAttemptUnresolved'});
      if (state.selected) return {created: false, attempt: JSON.parse(state.selected.wire)};
      const {attempt: proposed, grant} = control.readIssuedDeliveryAttempt(original);
      const injected = options.selection?.(proposed, {index, manifest, grant});
      if (injected !== undefined) return injected;
      claiming = true;
      try {
        await append(streaming, proposed);
        state.selected = proposed;
        state.grantUses++;
        return {created: true, attempt: JSON.parse(proposed.wire), original};
      } finally {
        claiming = false;
      }
    },
    async latestDeliveryRecordContract(identity: string) {
      assert(state.selected);
      assert.equal(identity, state.selected.identity, 'lookup must use canonical attempt');
      return state.record;
    },
    async latestDeliveryRecord(identity: string) {
      const record = await store.latestDeliveryRecordContract(identity);
      return record && JSON.parse(record.wire);
    },
    async confirmDeliveryRecord(wire: unknown) { assert(state.record); assert.equal(wire, state.record.wire); },
    async appendDeliveryRecord(wire: string) {
      assert(state.selected);
      await append(control.admit('delivery_record', wire, limits), state.selected);
    },
    async appendDeliveryCompletion(attempt: Attempt, receipt: DeliveryContractView, record: Record) {
      assert.equal(attempt, state.selected);
      await append(record, attempt, receipt);
    },
    async withCommittedResultRows(
      _key: Parameters<ReadRows>[0], definition: string,
      authorize: (facts: {resultDefinitionCid: string}) => unknown,
      _limits: Parameters<ReadRows>[3],
      use: (metadata: Parameters<Parameters<ReadRows>[4]>[0], reader: FixtureReadRows) => unknown,
      _control: Parameters<ReadRows>[5], attempt?: unknown, readDemand?: ReadDemand,
    ) {
      assert.equal(definition, cid('1'));
      assert(state.selected);
      assert.equal(attempt, state.selected.identity, 'reader must use canonical attempt');
      assert.equal(await authorize({resultDefinitionCid: definition}), true);
      state.readers++;
      const resultSchemaWire = options.resultSchemaWire ?? '{"value":{"nullable":false,"type":"integer"}}';
      readDemand?.(Buffer.byteLength(resultSchemaWire));
      readDemand?.data(9, 3, resultSchemaWire.length + 5);
      readDemand?.finish();
      return use({durableResultBindingCid: cid('d'), logicalResultCid: cid('3'),
        resultSchemaCid: cid('4'), resultSchemaWire,
        resultFields: ['value'], rowCount: rows.length,
        payloadBytes: rows.reduce((bytes, row) => bytes + Buffer.byteLength(row), Math.max(0, rows.length - 1))},
      options.readRows ?? (async accept => {
        for (const row of rows) await accept(row);
      }));
    },
  };
  const authority = api.installResultAccessAuthority({
    authorizeResultReadRequest: (facts, operation) => options.authorize === undefined
      ? true : options.authorize(facts, operation),
    ...(typeof options.lookup === 'function' ? {authorizeDeliveryAttemptLookup: (
      facts: Parameters<NonNullable<Authority['authorizeDeliveryAttemptLookup']>>[0],
      operation: Parameters<NonNullable<Authority['authorizeDeliveryAttemptLookup']>>[1],
    ) =>
      options.authorize === undefined ? state.allowed : options.authorize(facts, operation)} : {}),
    admitResultRead: () => ({authorizationContextCid: cid('2'), dataCeilingCid: cid('a'),
      egressAdmissionCid: cid('3'), expiresAt: '2026-10-02T00:00:00.000Z',
      maxBytes: options.maxBytes ?? 1024, maxUses: 1}),
    authorizeResultRead(facts, operation) {
      state.authorizations.push(facts.delivery);
      return options.authorize === undefined ? state.allowed : options.authorize(facts, operation);
    },
  });
  // The acceptance fixture supplies lightweight in-memory acknowledgments
  // while the public service validates the actual portable delivery control.
  const service = api.installResultAccessService({
    store: store as unknown as Service['store'], control: control as unknown as Service['control'], authority,
    now: () => state.now, limits: options.deliveryLimits ?? limits,
    frameLimits: options.frameLimits ?? {maxRowBytes: 4096, maxDepth: 32, maxFrameBytes: 4096},
    ...(options.readWorkspace === undefined ? {} : {readWorkspace: options.readWorkspace}),
    createDigest: options.createDigest ?? (() => {
      const digest = createHash('sha256');
      return {update: bytes => digest.update(bytes), finish: () => digest.digest('hex')};
    }),
  });
  return {state, service, index, manifest, store, deliver: (sink?: Sink, signal?: AbortSignal) => api.deliverAuthorizedResult(service, {
    indexKey: {namespaceId: 'namespace', authorityScopeCid: cid('a'), runDefinitionCid: cid('9')},
    principalId: 'principal', purpose: 'download', resultName: 'answer', format: options.format ?? 'json',
    attemptId: 'same-logical-attempt',
  }, sink ?? {async write(bytes) {
    state.chunks.push(new TextDecoder().decode(bytes));
    await options.afterWrite?.(state);
    return {confirmedBytes: bytes.byteLength};
  }, async finish() {
    state.finishes++;
    await options.afterFinish?.(state);
    return {confirmed: true};
  }}, signal)};
}

export {fixture as createResultDeliveryFixture};

export const deliveryAcceptanceCases: {
  [name: string]: (api: Api, control: ResultDeliveryControl) => Promise<void>;
} = {
  async 'missing delivery ports refuse before claiming or exposing bytes'(api, control) {
    function assertUnopened(state: DeliveryState) {
      assert.equal(state.selected, undefined);
      assert.equal(state.admissions, 0);
      assert.equal(state.grantUses, 0);
      assert.equal(state.readers, 0);
      assert.deepEqual(state.records, []);
      assert.deepEqual(state.chunks, []);
      assert.equal(state.finishes, 0);
    }
    for (const method of ['beginDeliveryAttempt', 'appendDeliveryCompletion'] as const) {
      const f = fixture(api, control);
      Reflect.deleteProperty(f.store, method);
      await assert.rejects(f.deliver(), {code: 'InvalidResultDeliveryStore'});
      assertUnopened(f.state);
    }
    const withoutOriginal = {...control};
    Reflect.deleteProperty(withoutOriginal, 'captureIssuedDeliveryAttempt');
    const f = fixture(api, withoutOriginal);
    await assert.rejects(f.deliver(), {code: 'InvalidResultDeliveryControl'});
    assertUnopened(f.state);
  },
  async 'the original start persists delivery before the first sink write'(api, control) {
    const f = fixture(api, control, {
      authorize(facts) {
        if ('delivery' in facts && facts.delivery?.stage === 'attempt') {
          f.store.beginDeliveryAttempt = async () => assert.fail('A late Store method cannot claim the original read');
        }
        return true;
      },
      afterWrite(state) {
        assert.ok(state.selected);
        assert.ok(state.record);
        assert.equal(JSON.parse(state.record.wire).state, 'streaming');
        assert.equal(JSON.parse(state.record.wire).delivery_attempt_cid, state.selected.identity);
        assert.equal(state.admissions, 1);
        assert.equal(state.grantUses, 1);
      },
    });
    const begin = f.store.beginDeliveryAttempt;
    f.store.beginDeliveryAttempt = function (original, streaming) {
      assert.equal(this, f.store);
      const issued = control.readIssuedDeliveryAttempt(original);
      const {attempt, index, manifest, grant, limits: issuedLimits} = issued;
      assert.strictEqual(control.captureIssuedDeliveryAttempt(attempt, index, manifest, grant, issuedLimits), original);
      assert.equal(control.captureIssuedDeliveryAttempt(attempt, index, manifest, grant,
        {...issuedLimits, maxNodes: issuedLimits.maxNodes + 1}), undefined);
      const readmitted = control.admit(attempt.name, attempt.wire, issuedLimits);
      assert.equal(control.captureIssuedDeliveryAttempt(readmitted, index, manifest, grant, issuedLimits), undefined);
      let foreignReads = 0;
      const foreign = new Proxy(original, {get() {
        foreignReads++;
        throw new Error('Foreign delivery attempt was inspected');
      }});
      assert.throws(() => control.readIssuedDeliveryAttempt(foreign), TypeError);
      assert.equal(foreignReads, 0);
      assert.throws(() => control.readIssuedDeliveryAttempt({...original}), TypeError);
      return begin.call(this, original, streaming);
    };
    f.store.appendDeliveryRecord = async () => assert.fail('A confirmed start already holds the initial record');
    const delivered = await f.deliver();
    assert.equal(delivered.idempotent, false);
    assert.equal(f.state.chunks.join(''), '[{"value":7}]');
    assert.equal(f.state.admissions, 1);
    assert.equal(f.state.grantUses, 1);
    assert.deepEqual(f.state.records.map(wire => JSON.parse(wire).state), ['streaming', 'succeeded']);
  },
  async 'a framed batch transfers one sink-owned buffer'(api, control) {
    const rows = ['{"value":7}', '{"value":8}', '{"value":9}'];
    const funded: (readonly string[])[] = [];
    const readWorkspace: NonNullable<Service['readWorkspace']> = {
      begin() {}, close() {}, metadata() {}, metadataRetain() {}, metadataData() {},
      metadataRelease() {}, metadataFinish() {}, serializer() {},
      prepare() { return 4096; },
      row(_request: ReadRequest, units: number) {
        assert.equal(units, rows[0]!.length);
        return {units, window: 4096};
      },
      rows(_request, batch) { funded.push(batch); },
    };
    const f = fixture(api, control, {format: 'jsonl', rows, readWorkspace, async readRows(accept) {
      assert.equal(typeof accept.batch, 'function');
      await accept.batch!(rows, 0);
    }});
    const accepted: Uint8Array[] = [];
    const delivered = await f.deliver({
      write(bytes) {
        const confirmedBytes = bytes.byteLength;
        assert(bytes.buffer instanceof ArrayBuffer);
        accepted.push(structuredClone(bytes, {transfer: [bytes.buffer]}));
        return {confirmedBytes};
      },
      finish() { return {confirmed: true}; },
    });
    assert.deepEqual(funded, [rows]);
    assert.equal(accepted.length, 1);
    const output = Buffer.concat(accepted);
    assert.equal(output.toString('utf8'), `${rows.join('\n')}\n`);
    const receipt = JSON.parse(delivered.receipt.wire);
    assert.equal(receipt.delivered_byte_count, output.length);
    assert.equal(receipt.delivered_sha256, createHash('sha256').update(output).digest('hex'));
  },
  async 'a configured single-row workspace retains its callback contract'(api, control) {
    const rows = ['{"value":7}', '{"value":8}'];
    const funded: string[] = [];
    const readWorkspace: NonNullable<Service['readWorkspace']> = {
      begin() {}, close() {}, metadata() {}, metadataRetain() {}, metadataData() {},
      metadataRelease() {}, metadataFinish() {}, serializer() {},
      prepare() { return 4096; },
      row(_request, value: number | string) {
        if (typeof value === 'string') funded.push(value);
        return {units: typeof value === 'string' ? value.length : value, window: 4096};
      },
    };
    const f = fixture(api, control, {format: 'jsonl', rows, readWorkspace, async readRows(accept) {
      assert(accept.batch);
      await accept.batch(rows, 0);
    }});
    const delivered = await f.deliver();
    assert.deepEqual(funded, rows);
    assert.equal(f.state.chunks.join(''), rows.join('\n') + '\n');
    assert.equal(JSON.parse(delivered.receipt.wire).delivered_byte_count, Buffer.byteLength(f.state.chunks.join('')));
  },
  async 'sink ownership does not change the accepted bytes or receipt'(api, control) {
    const expected = Buffer.from('[{"value":7}]');
    const digest = createHash('sha256').update(expected).digest('hex');
    for (const mode of ['unchanged', 'transfer', 'mutate'] as const) {
      const f = fixture(api, control);
      const accepted: Uint8Array[] = [];
      const delivered = await f.deliver({
        write(bytes) {
          const length = bytes.byteLength;
          if (mode === 'transfer') {
            assert(bytes.buffer instanceof ArrayBuffer);
            accepted.push(structuredClone(bytes, {transfer: [bytes.buffer]}));
            assert.equal(bytes.byteLength, 0, mode);
          } else {
            accepted.push(Buffer.from(bytes));
            if (mode === 'mutate') bytes.fill(0);
          }
          return {confirmedBytes: length};
        },
        finish() { return {confirmed: true}; },
      });
      assert.deepEqual(Buffer.concat(accepted), expected, mode);
      const receipt = JSON.parse(delivered.receipt.wire);
      assert.equal(receipt.delivered_byte_count, expected.length, mode);
      assert.equal(receipt.delivered_sha256, digest, mode);
    }
  },
  async 'a hash failure after a sink write records the accepted bytes'(api, control) {
    const failure = new Error('digest update failed');
    const f = fixture(api, control, {
      format: 'jsonl',
      createDigest: () => ({update() { throw failure; }, finish() { throw failure; }}),
    });
    await assert.rejects(f.deliver(), error => error === failure || (error instanceof Error && error.cause === failure));
    const output = f.state.chunks.join('');
    assert.equal(output, '{"value":7}\n');
    assert.equal(f.state.finishes, 0);
    const [streaming, terminal] = f.state.records.map(wire => JSON.parse(wire));
    assert.equal(f.state.records.length, 2);
    assert.equal(streaming.state, 'streaming');
    assert.equal(terminal.state, 'failed');
    assert.equal(terminal.confirmed_byte_count, Buffer.byteLength(output));
  },
  async 'a failed success append retries the same original without repeating the delivery'(api, control) {
    let receipts = 0;
    const f = fixture(api, {...control, prepareResultDeliverySuccess(...input) {
      receipts++;
      return control.prepareResultDeliverySuccess(...input);
    }}, {authorize(facts) {
      if ('delivery' in facts && facts.delivery?.stage === 'attempt') {
        f.store.appendDeliveryCompletion = async () => assert.fail('A late Store method cannot complete the original read');
      }
      return true;
    }});
    const append = f.store.appendDeliveryCompletion;
    const refused = new Error('original success append refused before saving');
    let original: Parameters<typeof append> | undefined;
    let appends = 0;
    f.store.appendDeliveryCompletion = async function (...input) {
      assert.equal(this, f.store);
      appends++;
      if (original === undefined) {
        original = input;
        throw refused;
      }
      for (const [index, contract] of original.entries()) assert.strictEqual(input[index], contract);
      await append.apply(this, input);
    };

    let failure!: DeliveryFailure;
    await assert.rejects(f.deliver(), error => {
      failure = deliveryFailure(error);
      assert.equal(Reflect.get(failure, 'code'), 'ResultDeliveryDurabilityPending');
      assert.equal(failure.cleanupPending, true);
      assert.equal(failure.cleanupErrors[0], refused);
      return true;
    });
    const [streaming] = f.state.records;
    const chunks = [...f.state.chunks];
    assert.ok(streaming);
    assert.equal(JSON.parse(streaming).state, 'streaming');
    assert.equal(chunks.join(''), '[{"value":7}]');
    assert.equal(appends, 1);
    assert.equal(receipts, 1);
    assert.equal(f.state.finishes, 1);
    const first = failure.cleanupHandle.retry();
    const second = failure.cleanupHandle.retry();
    assert.equal(first, second);
    assert.equal((await first).pending, false);
    assert.ok(original);
    assert.deepEqual(f.state.records, [streaming, original[2].wire]);
    const replay = await f.deliver();
    assert.equal(replay.idempotent, true);
    assert.equal(replay.receipt.wire, original[1].wire);
    assert.equal(replay.record.wire, original[2].wire);
    assert.deepEqual(f.state.chunks, chunks);
    assert.equal(appends, 2);
    assert.equal(receipts, 1);
    assert.equal(f.state.readers, 1);
    assert.equal(f.state.grantUses, 1);
    assert.equal(f.state.finishes, 1);
  },
  async 'repeated cleanup retains first/latest failures without repeating the original delivery'(api, control) {
    const original = Object.freeze(new Error('reading result material failed'));
    const firstAppend = Object.freeze(new Error('terminal append failed'));
    const retries = [undefined, Object.freeze(new Error('retry failure')), 'primitive retry', null];
    const wires: string[] = [];
    const f = fixture(api, control, {
      format: 'jsonl',
      async readRows() { throw original; },
      beforeAppend(record) {
        if (JSON.parse(record.wire).state === 'streaming') return;
        wires.push(record.wire);
        if (wires.length === 1) throw firstAppend;
        if (wires.length <= retries.length + 1) throw retries[wires.length - 2];
      },
    });
    let failure!: DeliveryFailure;
    await assert.rejects(f.deliver(), error => {failure = deliveryFailure(error); return true;});
    const initial = failure.cleanupHandle.status();
    assert.deepEqual(initial.errors, [firstAppend]);
    for (let index = 0; index < retries.length; index++) {
      const status = await failure.cleanupHandle.retry();
      assert.equal(status.pending, true);
      assert.deepEqual(status.errors, [firstAppend, retries[index]]);
      assert.deepEqual(initial.errors, [firstAppend]);
      assert.equal(f.state.readers, 1); assert.deepEqual(f.state.chunks, []);
      assert.equal(f.state.finishes, 0);
      assert.deepEqual(f.state.records.map(wire => JSON.parse(wire).state), ['streaming']);
      assert.equal(wires.at(-1), wires[0]);
    }
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cause, original); assert.equal(failure.primaryFailure, original);
    assert.deepEqual(failure.cleanupErrors, [firstAppend, retries.at(-1)]);
    assert.deepEqual(f.state.records.map(wire => JSON.parse(wire).state), ['streaming', 'failed']);
    assert.equal(f.state.readers, 1); assert.deepEqual(f.state.chunks, []);
    assert.equal(f.state.finishes, 0);
    const finishedAppends = wires.length;
    await failure.cleanupHandle.retry(); assert.equal(wires.length, finishedAppends);
  },
  async 'concurrent cleanup shares one pending append and retry Promise'(api, control) {
    let entered!: () => void, release!: () => void;
    let appends = 0;
    const arrived = new Promise<void>(resolve => { entered = resolve; });
    const gate = new Promise<void>(resolve => { release = resolve; });
    const original = Object.freeze(new Error('reading result material failed'));
    const firstAppend = Object.freeze(new Error('terminal append failed'));
    const f = fixture(api, control, {
      format: 'jsonl',
      async readRows() { throw original; },
      async beforeAppend(record) {
        if (JSON.parse(record.wire).state === 'streaming') return;
        if (++appends === 1) throw firstAppend;
        if (appends === 2) { entered(); await gate; }
      },
    });
    let failure!: DeliveryFailure;
    await assert.rejects(f.deliver(), error => { failure = deliveryFailure(error); return true; });
    const first = failure.cleanupHandle.retry();
    await arrived;
    const second = failure.cleanupHandle.retry();
    try {
      assert.equal(first, second, 'concurrent callers must join the same Promise');
      assert.equal(appends, 2, 'a hanging append must not start another loop');
      assert.equal(failure.cleanupHandle.status().pending, true);
    } finally { release(); await Promise.allSettled([first, second]); }
    assert.equal(failure.cleanupPending, false);
    assert.equal(failure.cause, original);
    assert.equal(failure.primaryFailure, original);
    assert.deepEqual(failure.cleanupErrors, [firstAppend]);
    assert.deepEqual(f.state.records.map(wire => JSON.parse(wire).state),
      ['streaming', 'failed']);
    assert.equal(appends, 2);
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(appends, 2, 'settled retries must not append again');
    assert.equal(f.state.readers, 1);
    assert.deepEqual(f.state.chunks, []);
    assert.equal(f.state.finishes, 0);
  },
  async 'concurrent cleanup cannot skip a failed terminal append'(api, control) {
    let entered!: () => void, release!: () => void;
    const arrived = new Promise<void>(resolve => { entered = resolve; });
    const gate = new Promise<void>(resolve => { release = resolve; });
    const original = new Error('reading result material failed');
    const firstAppend = new Error('terminal append failed');
    const terminalFailure = new Error('terminal append unavailable');
    const attempted: string[] = [];
    const f = fixture(api, control, {
      format: 'jsonl',
      async readRows() { throw original; },
      async beforeAppend(record) {
        if (JSON.parse(record.wire).state === 'streaming') return;
        attempted.push(record.wire);
        if (attempted.length === 1) throw firstAppend;
        if (attempted.length === 2) { entered(); await gate; throw terminalFailure; }
      },
    });
    let failure!: DeliveryFailure;
    await assert.rejects(f.deliver(), error => { failure = deliveryFailure(error); return true; });
    const first = failure.cleanupHandle.retry();
    await arrived;
    const second = failure.cleanupHandle.retry();
    assert.equal(first, second);
    release();
    const [firstStatus, secondStatus] = await Promise.all([first, second]);
    assert.equal(firstStatus.pending, true);
    assert.equal(secondStatus.pending, true, 'no caller may discharge an unpersisted terminal');
    assert.equal(firstStatus, secondStatus);
    assert.equal(failure.cleanupPending, true);
    assert(f.state.record);
    assert.equal(JSON.parse(f.state.record.wire).state, 'streaming');
    assert.deepEqual(failure.cleanupErrors, [firstAppend, terminalFailure]);
    assert.equal(failure.cause, original);
    assert.equal(failure.primaryFailure, original);
    const resumed = failure.cleanupHandle.retry();
    assert.notEqual(resumed, first, 'a failed flight must allow a later retry');
    assert.equal((await resumed).pending, false);
    assert.equal(failure.cleanupPending, false);
    assert.deepEqual(f.state.records.map(wire => JSON.parse(wire).state),
      ['streaming', 'failed']);
    assert.equal(attempted[0], attempted[1]);
    assert.equal(attempted[1], attempted[2], 'retry must retain the exact terminal wire');
    assert.deepEqual(failure.cleanupErrors, [firstAppend, terminalFailure]);
    await failure.cleanupHandle.retry();
    assert.equal(attempted.length, 3);
    assert.equal(f.state.readers, 1);
    assert.deepEqual(f.state.chunks, []);
    assert.equal(f.state.finishes, 0);
  },
  async 'a rejected cleanup flight releases its guard for a later retry'(api, control) {
    const original = new Error('reading result material failed');
    const firstAppend = new Error('terminal append failed');
    const observeFailure = new Error('cleanup handle could not be observed');
    const interruptedAppend = Object.defineProperty(new Error('retry append failed'), 'cleanupHandle', {
      get() { throw observeFailure; },
    });
    let appends = 0;
    const f = fixture(api, control, {
      format: 'jsonl',
      async readRows() { throw original; },
      beforeAppend(record) {
        if (JSON.parse(record.wire).state === 'streaming') return;
        if (++appends === 1) throw firstAppend;
        if (appends === 2) throw interruptedAppend;
      },
    });
    let failure!: DeliveryFailure;
    await assert.rejects(f.deliver(), error => { failure = deliveryFailure(error); return true; });
    const first = failure.cleanupHandle.retry();
    assert.equal(failure.cleanupHandle.retry(), first);
    await assert.rejects(first, error => error === observeFailure);
    assert.equal(failure.cleanupPending, true);
    assert.deepEqual(failure.cleanupErrors, [firstAppend]);
    assert.equal(appends, 2);
    const resumed = failure.cleanupHandle.retry();
    assert.notEqual(resumed, first);
    assert.equal((await resumed).pending, false);
    assert.equal(appends, 3);
    assert.equal(failure.cause, original);
    assert.equal(f.state.readers, 1);
    assert.deepEqual(f.state.chunks, []);
    assert.equal(f.state.finishes, 0);
  },
  async 'advanced-time replay uses the retained attempt without another reader'(api, control) {
    const f = fixture(api, control);
    const first = await f.deliver();
    assert.equal(f.state.chunks.join(''), '[{"value":7}]');
    const before = {records: [...f.state.records], chunks: [...f.state.chunks],
      receipt: first.receipt.wire, record: first.record.wire};
    f.state.now = instant(2);
    const replay = await f.deliver();
    assert.equal(replay.idempotent, true);
    assert.equal(replay.attempt.identity, first.attempt.identity);
    assert.equal(replay.attempt.wire, first.attempt.wire);
    assert.equal(replay.receipt.wire, before.receipt);
    assert.equal(replay.record.wire, before.record);
    assert.deepEqual(f.state.records, before.records);
    assert.deepEqual(f.state.chunks, before.chunks);
    assert.equal(f.state.readers, 1);
    assert.equal(f.state.grantUses, 1);
    assert.equal(f.state.finishes, 1);
    assert.equal(f.state.receiptReads, 1);
    assert.equal(f.state.authorizations.length, 2);
    const lastAuthorization = f.state.authorizations.at(-1);
    assert.equal(lastAuthorization?.stage, 'attempt');
    assert.equal(lastAuthorization?.observedAt, instant(2));
    f.state.allowed = false;
    await assert.rejects(f.deliver(), {code: 'ResultDeliveryDenied'});
    assert.equal(f.state.receiptReads, 1);
    assert.equal(f.state.readers, 1);
    f.state.allowed = true;
    f.state.now = '2026-10-03T00:00:00.000Z';
    await assert.rejects(f.deliver(), {code: 'ResultDeliveryDenied'});
    assert.equal(f.state.readers, 1);
  },
  async 'concurrent first requests cannot start a second stream before the first record'(api, control) {
    let entered!: () => void, release!: () => void;
    let appends = 0;
    const arrived = new Promise<void>(resolve => { entered = resolve; });
    const gate = new Promise<void>(resolve => { release = resolve; });
    const f = fixture(api, control, {beforeAppend: async () => {
      if (++appends === 1) { entered(); await gate; }
    }});
    const first = f.deliver();
    await arrived;
    try {
      await assert.rejects(f.deliver(), {code: 'ResultDeliveryAttemptUnresolved'});
      assert.equal(f.state.readers, 0);
      assert.equal(f.state.chunks.length, 0);
      assert.equal(f.state.records.length, 0);
      assert.equal(f.state.grantUses, 0);
    } finally { release(); await first; }
    assert.equal(f.state.readers, 1);
    assert.equal(f.state.finishes, 1);
    assert.equal(f.state.records.length, 2);
    assert.equal(f.state.grantUses, 1);
  },
  async 'malformed or differently bound Store selections never expose bytes'(api, control) {
    for (const variant of ['cid', 'format', 'attemptId', 'grant', 'created-time']) {
      const f = fixture(api, control, {selection(proposed, {index, manifest, grant}) {
        const body = JSON.parse(proposed.wire);
        if (variant === 'cid') return {created: false,
          attempt: {...body, delivery_attempt_cid: cid('e')}};
        const otherGrant = variant === 'format' || variant === 'grant'
          ? control.issueResultReadGrant(index, manifest, {
            resultNames: ['answer'], formats: ['json', 'jsonl'],
            principalId: 'principal', purpose: variant === 'grant' ? 'other' : 'download',
            dataCeilingCid: cid('a'), maxBytes: 1024, maxUses: 1,
            expiresAt: '2026-10-02T00:00:00.000Z',
            authorizationContextCid: cid('2'), egressAdmissionCid: cid('3'),
          }, limits) : grant;
        const other = control.issueDeliveryAttempt(index, manifest, otherGrant, {
          resultName: 'answer', format: variant === 'format' ? 'jsonl' : 'json',
          attemptId: variant === 'attemptId' ? 'foreign-attempt' : body.attempt_id,
          requestedAt: variant === 'created-time' ? instant(0) : body.requested_at,
        }, limits);
        return {created: variant === 'created-time', attempt: JSON.parse(other.wire)};
      }});
      await assert.rejects(f.deliver(), {code: 'InvalidResultDeliveryAttemptState'});
      assert.equal(f.state.readers, 0);
      assert.equal(f.state.records.length, 0);
      assert.equal(f.state.chunks.length, 0);
    }
  },
};

export async function exerciseResultDeliveryAcceptance(api: Api, controlFactory: () => ResultDeliveryControl) {
  const passed = [];
  for (const [name, run] of Object.entries(deliveryAcceptanceCases)) {
    await run(api, controlFactory());
    passed.push(name);
  }
  return passed;
}
