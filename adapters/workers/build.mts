import {build} from 'esbuild';
import {createHash} from 'node:crypto';
import {mkdirSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {gzipSync} from 'node:zlib';
import {checkWorkersArtifact,
  finiteConformanceModules, finiteRuntimeModules, finiteRuntimeEntry} from './artifact.mjs';

async function buildProfile(entry: string, name: string, allowed: Parameters<typeof checkWorkersArtifact>[2]) {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  const output = `${root}_build/workers`;
  mkdirSync(output, {recursive:true});
  const result = await build({
    absWorkingDir:root, entryPoints:[entry],
    bundle:true, platform:'browser', format:'esm', target:'es2022',
    minify: name === 'finite-runtime',
    metafile:true, write:false, outfile:`${output}/${name}.mjs`,
  });
  const source = result.outputFiles[0].text;
  checkWorkersArtifact(result.metafile, source, allowed);
  writeFileSync(`${output}/${name}.mjs`, source);
  writeFileSync(`${output}/${name}.metafile.json`, JSON.stringify(result.metafile,null,2));
  return {source, metafile:result.metafile, bytes:result.outputFiles[0].contents.length,
    gzipBytes:gzipSync(result.outputFiles[0].contents).length};
}

export const buildFiniteConformance = () => buildProfile('adapters/workers/finite-runtime-fixture.mjs',
  'finite-conformance', finiteConformanceModules);
export const buildCoreConformance = () => buildProfile('adapters/workers/core-conformance-fixture.mjs',
  'core-conformance', ['adapters/workers/core-conformance-fixture.mjs', '_build/workers/modules/fixture.mjs']);
export async function buildFiniteRuntime() {
  const artifact = await buildProfile(finiteRuntimeEntry, 'finite-runtime', finiteRuntimeModules);
  const metadata = {
    componentCid: 'sha256:' + createHash('sha256').update(artifact.source).digest('hex'),
    componentBytes: artifact.bytes,
  };
  writeFileSync(new URL('../../_build/workers/finite-test-runtime.mjs', import.meta.url),
    "export {createWorkersFiniteRuntime} from './finite-runtime.mjs';\n" +
    `export const workersFiniteArtifact = Object.freeze(${JSON.stringify(metadata)});\n`);
  return artifact;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  for (const [profile, build] of [['finite-runtime',buildFiniteRuntime],['finite-conformance',buildFiniteConformance],
    ['core-conformance',buildCoreConformance]] as const) {
    const {bytes, gzipBytes, metafile} = await build();
    console.log(JSON.stringify({profile,bytes,gzipBytes,modules:Object.keys(metafile.inputs)}));
  }
}
