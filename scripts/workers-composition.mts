// Explicit build-time composition. Never resolve unused connector declarations
// or rely on tree shaking to remove their initialization and dependencies.
import {fileURLToPath} from 'node:url';
import {checkNodeAssembly} from './connector-node-bundles.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
// The common Host ABI owns its execution authorization adapter.
checkNodeAssembly(root, process.argv.includes('--write'), {
  names:['local'], assembly:'connectors_builtin', bridge:'client_values_host_abi',
  reuseComputeAssembly:true, bridgeImportAliases:{publication_host:'host'},
  adapter:'connectors-workers', loading:'static', emitStrategyModule:false, nativeRemoteStandard:false, credentialHttp:false,
});
console.log('Local-only Workers Compute composition verified.');
checkNodeAssembly(root, process.argv.includes('--write'), {
  names:['reference_compute'], assembly:'connectors_workers_async',
  bridge:'connectors_workers_async_bridge', adapter:'connectors-workers-async',
  loading:'static', emitStrategyModule:false, nativeRemoteStandard:false, credentialHttp:false,
});
console.log('Independent numeric Workers test composition verified.');
