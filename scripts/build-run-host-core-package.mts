import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {deferredFunctionRuntime} from './deferred-function-runtime.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const source = join(root, '_build/js/release/build/actql/actql/client_values_host_abi',
  'client_values_host_abi.js');
const destination = join(root, 'packages/run-host-core/dist',
  'client_values_host_abi.js');
const bytes = deferredFunctionRuntime(source, {minify: true});
// Reuse the existing storage-free Checkpoint bridge. The package does not
// supply a clock, reviewer authority, persistence or another lifecycle Owner.
const checkpointDestination = join(root, 'packages/run-host-core/dist',
  'checkpoint_runtime_node.js');
const checkpointBytes = deferredFunctionRuntime(join(root,
  '_build/js/release/build/actql/actql/checkpoint_runtime_node/checkpoint_runtime_node.js'),
{minify: true});
const accessSource = readFileSync(join(root, 'adapters/host-common',
  'result-access.mjs'), 'utf8');
const access = accessSource.replace(
  "'../../packages/client-wire/index.mjs'", "'@actql/client-wire'");
if (access === accessSource) {
  throw new Error('RunHostResultAccessImportChanged');
}
const delivery = readFileSync(join(root, 'adapters/host-common', 'result-delivery.mjs'));
const deliveryStoreSource = readFileSync(join(root, 'adapters/host-common',
  'result-delivery-store.mjs'), 'utf8');
const packagedDeliveryStore = deliveryStoreSource.replace(
  '../../_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js',
  './dist/client_values_host_abi.js');
if (packagedDeliveryStore === deliveryStoreSource) {
  throw new Error('RunHostResultDeliveryImportChanged');
}
const deliveryStore = Buffer.from(packagedDeliveryStore);
const action = readFileSync(join(root, 'adapters/host-common',
  'publication-action.mjs'));
const failure = readFileSync(join(root, 'adapters/host-common',
  'managed-failure.mjs'));
const accessFile = join(root, 'packages/run-host-core',
  'result-access.mjs');
const deliveryFile = join(root, 'packages/run-host-core',
  'result-delivery.mjs');
const deliveryStoreFile = join(root, 'packages/run-host-core', 'result-delivery-store.mjs');
const actionFile = join(root, 'packages/run-host-core',
  'publication-action.mjs');
const failureFile = join(root, 'packages/run-host-core',
  'managed-failure.mjs');
if (process.argv.includes('--check')) {
  if (!readFileSync(destination).equals(bytes)) {
    throw new Error('StaleRunHostCorePackage');
  }
  if (!readFileSync(checkpointDestination).equals(checkpointBytes)) {
    throw new Error('StaleRunHostCheckpointPackage');
  }
  if (readFileSync(accessFile, 'utf8') !== access ||
      !readFileSync(deliveryFile).equals(delivery) ||
      !readFileSync(deliveryStoreFile).equals(deliveryStore) ||
      !readFileSync(actionFile).equals(action) ||
      !readFileSync(failureFile).equals(failure)) {
    throw new Error('StaleRunHostResultAccessService');
  }
} else {
  mkdirSync(join(root, 'packages/run-host-core/dist'), {recursive: true});
  writeFileSync(destination, bytes);
  writeFileSync(checkpointDestination, checkpointBytes);
  if (!process.argv.includes('--runtime-only')) {
    writeFileSync(accessFile, access);
    writeFileSync(deliveryFile, delivery);
    writeFileSync(deliveryStoreFile, deliveryStore);
    writeFileSync(actionFile, action);
    writeFileSync(failureFile, failure);
  }
}
