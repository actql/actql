import {readFileSync, writeFileSync} from 'node:fs';
import {emitInterfaceTypeScript} from './typescript-interface-emit.mjs';

// One authored physical reader, packaged independently. Runtime and declarations
// come from the same strict compilation, never an ignored bootstrap output.
const root = new URL('../', import.meta.url);
const source = new URL('adapters/host-common/model-response-reader.mts', root);
if (process.argv.length !== 3 || !['--check', '--write'].includes(process.argv[2]!)) {
  throw new Error('Usage: generate-model-response-reader.mjs --check|--write');
}
const outputs = emitInterfaceTypeScript(root, source);
// Compilation of both outputs succeeds before either file is written.
for (const [extension, body] of outputs) {
  const target = new URL(`packages/provider-ai-sdk/_internal/bounded-response${extension}`, root);
  let actual: string | undefined;
  try { actual = readFileSync(target, 'utf8'); }
  catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error; }
  if (actual === body) continue;
  if (process.argv[2] === '--check') throw new Error('Model response reader drift: ' + target.pathname);
  writeFileSync(target, body);
}
