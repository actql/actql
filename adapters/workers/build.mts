import {build} from 'esbuild';
import {mkdirSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {gzipSync} from 'node:zlib';
import {checkWorkersArtifact} from './artifact.mjs';

export async function buildCoreConformance() {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  const output = `${root}_build/workers`;
  const entry = 'adapters/workers/core-conformance-fixture.mjs';
  const name = 'core-conformance';
  mkdirSync(output, {recursive: true});
  const result = await build({
    absWorkingDir: root, entryPoints: [entry],
    bundle: true, platform: 'browser', format: 'esm', target: 'es2022',
    metafile: true, write: false, outfile: `${output}/${name}.mjs`,
  });
  const source = result.outputFiles[0].text;
  checkWorkersArtifact(result.metafile, source, [entry, '_build/workers/modules/fixture.mjs']);
  writeFileSync(`${output}/${name}.mjs`, source);
  writeFileSync(`${output}/${name}.metafile.json`, JSON.stringify(result.metafile, null, 2));
  return {source, metafile: result.metafile, bytes: result.outputFiles[0].contents.length,
    gzipBytes: gzipSync(result.outputFiles[0].contents).length};
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const {bytes, gzipBytes, metafile} = await buildCoreConformance();
  console.log(JSON.stringify({profile: 'core-conformance', bytes, gzipBytes, modules: Object.keys(metafile.inputs)}));
}
