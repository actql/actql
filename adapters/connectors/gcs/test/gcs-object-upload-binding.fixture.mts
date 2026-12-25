import {checked} from '../../../host-common/runtime-result.mjs';
import {gcsUploadResult} from '../site/gcs-owned-upload-request.mjs';

type Provider = Pick<typeof import('../../../../_build/js/release/build/connectors/gcs/host_node/host_node.js'),
  'gcsCollectionBinding' | 'gcsUploadBinding' | 'gcsUploadFailureCode'>;
type Options = Readonly<{
  permissions?: readonly string[];
  metadata: Readonly<{maxBytes: number; maxNodes: number; maxDepth: number; maxEntries: number}>;
}>;

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

// Physical upload and compose tests use an isolated MoonBit binding.
export function gcsUploadBindingFixture(moon: Provider, {
  permissions = ['storage.objects.create', 'storage.objects.delete', 'storage.objects.get'],
  metadata,
}: Options) {
  const collection = checked(moon.gcsCollectionBinding('project', 'bucket', 'in/',
    'connector://exports/objects', 'file_collection', cid('a'), cid('b'), 8192, 100, 8));
  return gcsUploadResult(moon, moon.gcsUploadBinding(collection, cid('c'), permissions,
    metadata.maxBytes, metadata.maxNodes, metadata.maxDepth, metadata.maxEntries,
    32, 2048, 4096, 4096));
}
