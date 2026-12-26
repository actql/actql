// Run only after the caller has verified one coherent normal installation.
// Product imports resolve from that installation, never from checkout source.
import assert from 'node:assert/strict';
import {readFile, writeFile, mkdir} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {performance} from 'node:perf_hooks';
import {captureStandardRestRead, recoverStandardRestRead, observeOwnScopedStateFds} from './conformance.mjs';
import {projectCustomersQuery, externalRestProvider} from './provider.fixture.mjs';
import {assertAuthorRestRows, type AuthorRestCase} from './conformance-input.mjs';
import {loadInstalledRestProject} from '../independent-rest/installed-project.mjs';
import type {LocalHostInstallation} from '@actql/local-node';
import {notionUsersProgram,notionUsersProvider} from './notion-users.fixture.mjs';

import type {Client, DynamicRow, RunReference} from '@actql/node';
type Configuration = {
  consumerRoot: string; outputRoot: string;
  installation: Pick<LocalHostInstallation, 'authorization' | 'directory' | 'sourceProfilePath'>;
  stateRoots: string[];
  author?: Pick<AuthorRestCase, 'program' | 'parameters' | 'expected'>; mode?: string;
} & ({family: 'notion-users'; connectorId: string; fixtureSecretPath: string} | {family: 'rest'; connection: string});

const [configurationPath, phase] = process.argv.slice(2);
assert(configurationPath && (phase === 'read' || phase === 'saved'),
  'Usage: consumer.mjs <fresh-own-configuration.json> read|saved');
const configuration: Configuration = JSON.parse(await readFile(configurationPath, 'utf8'));
const consumerRoot = resolve(configuration.consumerRoot);
const {connect, publicSdk, paths: productModules} = await loadInstalledRestProject(consumerRoot);
const outputRoot = resolve(configuration.outputRoot, phase);
await mkdir(outputRoot, {recursive: true});
await writeFile(join(outputRoot, 'installation-module.json'), JSON.stringify({
  productModules, HostOpened: false,
}, null, 2) + '\n', {flag: 'wx'});
const startedAt = new Date().toISOString(), started = performance.now();
const sourceProfileKeys = configuration.family === 'notion-users'
  ? ['authorization', 'directory', 'sourceProfilePath'] : ['authorization', 'directory'];
assert(configuration.installation && Object.keys(configuration.installation)
  .every(key => sourceProfileKeys.includes(key)), 'Only original public installation configuration is accepted');
const author = configuration.author;
const provider = author ? undefined : configuration.family==='notion-users'?notionUsersProvider():externalRestProvider({mode: configuration.mode});
let original: {reference: RunReference; originalRows: DynamicRow[]} | undefined;
if (phase === 'saved') {
  const originalRoot = resolve(configuration.outputRoot, 'read');
  const outcome = JSON.parse(await readFile(join(originalRoot, 'outcome.json'), 'utf8'));
  assert.equal(outcome.passed, true);
  assert.equal(outcome.publicCloseAcknowledged, true);
  assert.equal(outcome.scopedStateFd0, true);
  original = {
    reference: JSON.parse(await readFile(join(originalRoot, 'original-reference.json'), 'utf8')),
    originalRows: JSON.parse(await readFile(join(originalRoot, 'original-rows.json'), 'utf8')),
  };
}
let secretResolutions = 0;
let client: Client;
try {
  const installation = configuration.family === 'notion-users' ? {
    ...configuration.installation,
    async resolveSourceSecret() {
      secretResolutions++;
      return readFile(configuration.fixtureSecretPath, 'utf8');
    },
  } : configuration.installation;
  client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation});
} catch (failure) {
  const cause = failure as {name?: unknown; message?: unknown; code?: unknown} | null | undefined;
  await writeFile(join(outputRoot, 'connect-failure.json'), JSON.stringify({clientReturned: false,
    publicCloseAttempted: false, publicCloseAcknowledged: false,
    primary: {name: String(cause?.name ?? 'Error'), message: String(cause?.message ?? cause),
      ...(typeof cause?.code === 'string' ? {code: cause.code} : {})},
    ownPhysicalObservation: observeOwnScopedStateFds(configuration.stateRoots)}, null, 2) + '\n', {flag: 'wx'});
  throw cause;
}
const connected = performance.now();
const common = {outputRoot, stateRoots: configuration.stateRoots,
  assertRows: (rows: DynamicRow[]) => author ? assertAuthorRestRows(author.expected, rows) : provider!.assertRows(rows)};
let outcome;
if (phase === 'read') {
  outcome = await captureStandardRestRead(client, {...common, publicSdk,
    program: author?.program ?? (configuration.family==='notion-users'
      ? notionUsersProgram(configuration.connectorId) : projectCustomersQuery(configuration.connection)),
    parameters: author?.parameters, programInput: author !== undefined});
} else {
  // The parent must spawn this phase asynchronously while it owns TLS. It
  // uses only the successfully completed original, never a failed Run retry.
  outcome = await recoverStandardRestRead(client, {...common, ...original!});
}
await writeFile(join(outputRoot, 'consumer-binding.json'), JSON.stringify({
  phase, startedAt, endedAt: new Date().toISOString(),
  connectMs: connected - started, wholeConsumerMs: performance.now() - started,
  productModules,
  secretResolutions, reference: outcome!.reference,
  actualPublicCloseAndFdFacts: 'first-close.json',
  instrumentedOrPerformanceAcceptance: false,
}, null, 2) + '\n', {flag: 'wx'});
