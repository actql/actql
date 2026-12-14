// Physical cold-read probe only. The caller supplies an explicit semantic
// binding fixture, not an installation observation, grant or Common issuer.
import {createHash} from 'node:crypto';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

type ColdInput = Readonly<{
  configuration: Parameters<typeof openCombinedWorkspaceContent>[0];
  binding: Readonly<{name: string; semanticCid: string; holdingCid: string}>;
  keyByte: number | null;
}>;
const {configuration, binding, keyByte} = JSON.parse(process.argv[2]) as ColdInput;
const store = await openCombinedWorkspaceContent(configuration,
  {privateEvidence: keyByte === null ? false : Buffer.alloc(32, keyByte)});
try {
  const bytes = await store.readPrivateEvidence(binding.name,
    binding.semanticCid, binding.holdingCid);
  const record = await store.confirmPrivateEvidence({...binding, wire: bytes.toString('utf8')});
  console.log(JSON.stringify({pid: process.pid,
    bytes: bytes.byteLength,
    digest: createHash('sha256').update(bytes).digest('hex'),
    holdingCid: record!.holding_cid}));
} finally {
  if (await store.close() !== true) throw new Error('ColdPublicationStoreClosePending');
}
