import type * as core from '../../packages/run-host-core/index.mjs';
import type * as access from '../../packages/run-host-core/result-access-public.mjs';
import type {WireRunRef} from '@actql/client-wire';
import type {AuthorizeResultRows, ReadRows, ResultReadMetadata} from '../host-common/result-delivery-store.mjs';

const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const now = () => '2026-10-01T00:00:01.000Z';
const storedRow = '{"value":7}';
const schema = '{"value":{"nullable":false,"type":"integer"}}';

export function createResultDeliveryWorker({openResultDeliveryControl}: Pick<typeof core, 'openResultDeliveryControl'>,
  {deliverAuthorizedResult, installResultAccessAuthority, installResultAccessService}:
    Pick<typeof access, 'deliverAuthorizedResult' | 'installResultAccessAuthority' | 'installResultAccessService'>) {
  return {
    async fetch(request: Request) {
      const {indexWire, manifestWire, retentionWire} = await request.json() as {
        indexWire: string; manifestWire: string; retentionWire: string;
      };
      const control = openResultDeliveryControl();
      const index = control.admit('public_index_entry', indexWire, limits);
      const manifest = control.admit('result_manifest', manifestWire, limits);
      const retention = control.admit('result_retention_policy', retentionWire, limits);
      const originals = new Map([index, manifest, retention].map(original => [original.identity, original]));
      let starts = 0, readers = 0;
      const records: string[] = [];
      const chunks: string[] = [];
      const authority = installResultAccessAuthority({
        authorizeResultReadRequest: () => true,
        admitResultRead: () => ({authorizationContextCid: cid('2'), dataCeilingCid: cid('a'),
          egressAdmissionCid: cid('3'), expiresAt: '2026-10-02T00:00:00.000Z', maxBytes: 1024, maxUses: 1}),
        authorizeResultRead: () => true,
      });
      const store = {
        async confirmCommittedIndex() { return JSON.parse(index.wire); },
        async readPublicationContract(identity: string, name: string) {
          const original = originals.get(identity);
          if (original?.name !== name) throw new Error(`Missing saved contract: ${name}`);
          return original;
        },
        async readCommittedResultRetentionExtension() {},
        async observeTrustedClock() {},
        async beginDeliveryAttempt(original: core.IssuedDeliveryAttemptOriginal, record: core.DeliveryContractView<'delivery_record'>) {
          starts++;
          records.push(JSON.parse(record.wire).state);
          return {created: true, original};
        },
        async latestDeliveryRecordContract() {},
        async confirmDeliveryRecord() { throw new Error('Unexpected retained attempt'); },
        async appendDeliveryRecord() { throw new Error('Unexpected terminal failure'); },
        async appendDeliveryCompletion(_attempt: unknown, _receipt: unknown, record: core.DeliveryContractView<'delivery_record'>) {
          records.push(JSON.parse(record.wire).state);
        },
        async withCommittedResultRows(key: WireRunRef, definition: string, authorize: AuthorizeResultRows,
          _frameLimits: unknown, use: (metadata: ResultReadMetadata, rows: ReadRows) => unknown) {
          const metadata = {durableResultBindingCid: cid('d'), logicalResultCid: cid('3'),
            resultSchemaCid: cid('4'), resultSchemaWire: schema, resultFields: ['value'],
            rowCount: 1, payloadBytes: storedRow.length};
          if (definition !== cid('1') || await authorize({...key, resultDefinitionCid: definition}) !== true) {
            throw new Error('Wrong saved Result');
          }
          readers++;
          return use(metadata, async accept => {
            await accept(storedRow, 0);
            return {bytes: storedRow.length, rows: 1};
          });
        },
      };
      const service = installResultAccessService({
        store, control, authority, now, limits,
        frameLimits: {maxRowBytes: 4096, maxDepth: 32, maxFrameBytes: 4096},
        createDigest() {
          const bytes: number[] = [];
          return {update(chunk: Uint8Array) { bytes.push(...chunk); }, async finish() {
            const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', Uint8Array.from(bytes)));
            return Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('');
          }};
        },
      });
      try {
        await deliverAuthorizedResult(service, {
          indexKey: {namespaceId: 'namespace', authorityScopeCid: cid('a'), runDefinitionCid: cid('9')},
          principalId: 'principal', purpose: 'download', resultName: 'answer', attemptId: 'worker-read', format: 'jsonl',
        }, {
          async write(bytes) {
            chunks.push(new TextDecoder().decode(bytes));
            return {confirmedBytes: bytes.byteLength};
          },
          async finish() { return {confirmed: true}; },
        });
        return Response.json({output: chunks.join(''), starts, readers, records});
      } catch (cause) {
        return Response.json({cause: String(cause), starts, readers, records}, {status: 500});
      }
    },
  };
}
