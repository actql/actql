import {execFile} from 'node:child_process';
import {resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import {linkedMoonJsSource} from '../../../../../scripts/build-sdk-package.mjs';

const exec = promisify(execFile);
const root = fileURLToPath(new URL('../../../../../', import.meta.url));

export async function duckDBDebugConformanceUrl(): Promise<string> {
  const owner = 'connectors/duckdb/conformance';
  const {stdout} = await exec('moon', ['build', '--target', 'js', '--frozen',
    '--output-json', `src/${owner}`], {cwd: root});
  return pathToFileURL(resolve(root, linkedMoonJsSource(stdout, owner))).href;
}
