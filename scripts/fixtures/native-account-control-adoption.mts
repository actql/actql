import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import {writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

const [directory, runtime, input] = process.argv.slice(2);
assert(directory && runtime && input && isAbsolute(directory) && isAbsolute(runtime));
const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact, directory});
const accountFile = join(source, 'account.json');
const account = JSON.parse(input) ?? JSON.parse(await readFile(accountFile, 'utf8'));
const configFile = join(source, 'config.json');
const config = JSON.parse(await readFile(configFile, 'utf8'));
config.native.local.account_id = account.account_id;
const original = canonicalText(account);
await Promise.all([
  writeFile(accountFile, ' '.repeat(1048577) + original),
  writeFile(configFile, canonicalText(config)),
]);
await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source});
process.stdout.write(original);
