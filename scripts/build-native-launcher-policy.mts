import {execFileSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {checkPureRuntime} from '../adapters/workers/moon-runtime.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const sourcePackage = 'physical_operations/startup/launcher_export';
const destination = join(root, 'packages/native-cli/lib/startup-platform.generated.mjs');
const output = execFileSync('moon',
  ['build', '--target', 'js', '--release', '--frozen', '--output-json', `src/${sourcePackage}`],
  {cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']});
const artifact = output.trim().split('\n').map(line => JSON.parse(line) as {
  $message_type?: string; package?: string; target_backend?: string; path?: string;
}).find(entry => entry.$message_type === 'artifact' && entry.package === `actql/actql/${sourcePackage}`
  && entry.target_backend === 'js');
if (!artifact?.path) throw Error('MissingNativeLauncherPolicyArtifact');
const bytes = readFileSync(artifact.path, 'utf8');
checkPureRuntime(bytes);
if (process.argv.includes('--write')) writeFileSync(destination, bytes);
else if (readFileSync(destination, 'utf8') !== bytes) throw Error('StaleNativeLauncherPolicy');
