// Link the shared initial-control policy into its Node receivers.
import {dirname, join} from 'node:path';
import {buildSync} from 'esbuild';
import {compileSynchronousFunctionRuntime} from './deferred-function-runtime.mjs';

// Both installed layouts link the dependency-free MoonBit bootstrap into the
// synchronous CommonJS receivers before constructing the larger Host runtime.
export const initialControlPackage = 'initial_control_bootstrap';
export const initialControlImageReader = 'adapters/host-node/initial-control-image-source.cjs';
export const initialControlPhaseEnvelope = 'adapters/host-node/initial-control-phase-envelope.cjs';
export const initialControlPolicyModules = [initialControlImageReader, initialControlPhaseEnvelope] as const;

export function initialControlBuiltPolicy(repository: string): string {
  return join(repository, '_build/js/release/build/actql/actql',
    initialControlPackage, initialControlPackage + '.js');
}

export function linkInitialControlReceiver(receiver: Buffer, compiledPolicy: string): Buffer {
  const {exports} = compileSynchronousFunctionRuntime(compiledPolicy, {minify: true});
  const functions = exports.join(', ');
  // Link to a local object literal. A generated CommonJS export shim would
  // read additional ambient Object methods while the Host is being initialized.
  const {outputFiles} = buildSync({stdin: {
    contents: `import {${functions}} from ${JSON.stringify(compiledPolicy)};
    __actqlInitialControlPolicy = {${functions}};`,
    resolveDir: dirname(compiledPolicy),
  }, bundle: true, format: 'iife', platform: 'neutral', target: 'es2022', minify: true, write: false});
  // The private function declaration is hoisted in the original receiver.
  // Its body runs after that receiver checks its synchronous startup.
  return Buffer.concat([receiver, Buffer.from(`
function loadInitialControlPolicy() {
  let __actqlInitialControlPolicy;
${outputFiles[0].text}
  return __actqlInitialControlPolicy;
}
`)]);
}
