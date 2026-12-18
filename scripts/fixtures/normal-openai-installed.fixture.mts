// Copy this authored consumer and external-rest/conformance.mjs into a fresh
// outside-checkout installation. Only installed public package entrances run.
import assert from 'node:assert/strict';
import {createHook} from 'node:async_hooks';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {createRequire, registerHooks} from 'node:module';
import {realpathSync} from 'node:fs';
import type {AddressInfo} from 'node:net';
import {access, lstat, mkdir, readFile, writeFile} from 'node:fs/promises';
import {setTimeout as waitFor} from 'node:timers/promises';
import {createServer} from 'node:https';
import {userInfo} from 'node:os';
import {isAbsolute, relative, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import tls, {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {observeOwnScopedStateFds} from './conformance.mjs';
import {installedDirectDependencyClosure, directProviderRefusalBody} from './direct-model-physical.fixture.mjs';
import {closedModelRawEvidence, normalProviderDiagnostics, observeEnteredCancellation} from './normal-provider-diagnostics.fixture.mjs';
import {assertNoLegacyModelDatabases, modelJournalPath, observeLegacyModelDatabaseOpens, readCombinedModelJournal, readCombinedModelRefusal, readConfirmedModelResourceCut,
  omitFixtureCombinedModelInput, verifyFixtureCombinedModelInputStillAbsent}
  from './model-resource-cut.fixture.mjs';

async function assertPublicationOwnerAvailable() {
  const root = resolve('.state/publication');
  try { await access(root); }
  catch (cause) { if ((cause as NodeJS.ErrnoException).code === 'ENOENT') return; throw cause; }
  const {openStoreOwnerLease} = await import(new URL('./adapters/store-local/publication-store-ownership.mjs',
    import.meta.resolve('@actql/local-node')).href);
  assert.equal(openStoreOwnerLease(root).close(), true);
}

type NodeEntry = typeof import('../../packages/node/index.mjs');
type OpenOptions = NonNullable<Parameters<NodeEntry['open']>[0]>;
type Registration = NonNullable<NonNullable<OpenOptions['installation']>['modelSdkRegistrations']>[number];
type RawEvidenceInput = Parameters<typeof closedModelRawEvidence>[0];
type SdkEntry = typeof import('../../packages/sdk/index.mjs');
type Client = Awaited<ReturnType<NodeEntry['open']>>;
type Run = Awaited<ReturnType<Client['attach']>>;
type RunRef = Run['ref'];
type ModelRoute = ReturnType<typeof route>;
type ModelIssue = Error & {code?: string; cause?: {$tag?: number; kind?: string}};
type BindingProjection = () => [revision: unknown, contract: unknown, wire: string];
type RegisteringContext = {registeredSdkSelected(id: string): boolean; prepareBindingOriginals(project: BindingProjection): unknown};
type UsageAuthorization = Parameters<NonNullable<NonNullable<OpenOptions['installation']>['inferEvidence']>['authorizeCapture']>[0];
type UsageCapture = {wires: Record<string,string>;original: {modelCallSlotCid: string;captureBundleCid: string}; attemptCid: string};
type UsageReceipt = {manifest: {kind: string;status: string;items: {status: string}[]}};
const [phase, adoptedProvisioner, sourceSha] = process.argv.slice(2);
const adoptedRegistered = adoptedProvisioner !== undefined;
assert(['warm', 'cold', 'missing-key', 'project-key', 'rate-limit', 'usage-reported', 'usage-zero', 'usage-absent',
  'timeout-headers', 'timeout-body', 'timeout-call', 'registered-project', 'registered-too-late', 'registered-invalid',
  'registered-credential-reference', 'registered-credential-header', 'registered-anthropic',
  'registered-foreign-model', 'registered-missing-routes',
  'registered-google', 'registered-mixed', 'registered-mistral', 'registered-openai-responses',
  'registered-openai-responses-over-limit', 'registered-external', 'registered-external-double', 'registered-length', 'registered-refusal', 'registered-malformed-complete', 'registered-type-invalid',
  'registered-response-loss', 'registered-entered-cancel', 'registered-http-401', 'registered-http-503',
  'registered-openai-filter', 'registered-google-recitation', 'registered-google-blocklist', 'registered-capabilities',
  'changed-route', 'retained-unbound',
  'direct-anthropic-response-loss', 'direct-anthropic-rate-limit', 'direct-anthropic-complete-refusal',
  'direct-gemini-response-loss', 'direct-gemini-rate-limit', 'direct-gemini-complete-refusal'].includes(phase));
const changedRoute = phase === 'changed-route';
const retainedUnbound = phase === 'retained-unbound';
const fresh = phase !== 'cold' && !changedRoute && !retainedUnbound;
const savedSelection = fresh ? undefined : JSON.parse(await readFile('case-profile.fixture.json', 'utf8'));
const directHttp = fresh ? phase.startsWith('direct-') : savedSelection.directHttp === true;
const directResponseLoss = fresh ? phase.startsWith('direct-') && phase.endsWith('-response-loss') : savedSelection.directResponseLoss === true;
const directCompleteRefusal = fresh ? phase.startsWith('direct-') &&
  (phase.endsWith('-complete-refusal') || phase.endsWith('-rate-limit')) : savedSelection.directCompleteRefusal === true;
const directUnknown = directResponseLoss;
assert(!directUnknown || directHttp);
const directPeerHost = directResponseLoss ? '127.0.0.1' : 'localhost';
const missingKey = phase === 'missing-key';
const credentialMismatch = phase.startsWith('registered-credential-');
const startupRefusal = phase === 'registered-invalid' || phase === 'registered-too-late';
const warmCampaign = fresh ? phase === 'warm' : savedSelection.warmCampaign === true;
const adoptedState = phase === 'registered-too-late' ? '.initial-state' : '.state';
const bindingRefusal = phase === 'registered-foreign-model' || phase === 'registered-missing-routes';
const responsesOverLimit = phase === 'registered-openai-responses-over-limit';
const modules = resolve(realpathSync(process.cwd()), 'node_modules');
assert.equal(realpathSync(modules), modules, 'The fresh node_modules must not redirect to another installation');
const providerPackage = directHttp ? '@actql/local-node' : '@actql/provider-ai-sdk';
const publicModules = new Map(['@actql/node', '@actql/sdk', providerPackage, '@actql/local-node/observation']
  .map(name => [name, import.meta.resolve(name)]));
const standaloneProviderPackages = ['@actql/provider-ai-sdk', '@actql/provider-http', 'ai', '@ai-sdk/openai'];


let directDependencyClosure;
if (directHttp) {
  // The installation must lack the optional SDK and standalone Provider package.
  for (const name of standaloneProviderPackages) {
    assert.throws(() => import.meta.resolve(name), {code: 'ERR_MODULE_NOT_FOUND'},
      'SDK-free installation resolved optional package ' + name);
  }
  directDependencyClosure = await installedDirectDependencyClosure(modules);
}
for (const [name, url] of publicModules) {
  const member = realpathSync(fileURLToPath(url));
  const selected = relative(modules, member);
  assert(!isAbsolute(selected) && selected !== '..' && !selected.startsWith('../'),
    'The public entrance must resolve inside this fresh installation');
  assert.equal(member, name === '@actql/local-node/observation' ? resolve(modules, '@actql/local-node/observation.mjs')
    : resolve(modules, name, 'index.mjs'),
    'The public entrance must be the expected installed package entry');
}
// Resolve and validate all public entrances before any package can execute.
const {open}: Pick<NodeEntry,'open'> = await import(publicModules.get('@actql/node')!);
const {getSubmissionAttempt}: Pick<SdkEntry,'getSubmissionAttempt'> = await import(publicModules.get('@actql/sdk')!);
const providerModule = publicModules.get(providerPackage);
const {createHostObservationConnection} = await import(publicModules.get('@actql/local-node/observation')!);
const {workflowWorkObservation} = await import('./work-observation.fixture.mjs' as string) as typeof import('../../adapters/host-node/fixtures/work-observation.fixture.mjs');

// Local authored fixture configuration only. A cold process must use the same
// selected physical inputs; absence is not a reason to guess another profile.
const alternative = {'registered-anthropic': 'anthropic', 'registered-google': 'google',
  'registered-mixed': 'mixed', 'registered-mistral': 'mistral', 'registered-external': 'external', 'registered-external-double': 'external',
  'registered-openai-responses': 'responses',
  'registered-openai-responses-over-limit': 'responses',
  'registered-google-recitation': 'google', 'registered-google-blocklist': 'google'}[phase] ??
  (/^direct-anthropic(?:-|$)/u.test(phase) ? 'anthropic' : /^direct-gemini(?:-|$)/u.test(phase) ? 'google' : undefined);
const safetyFinish = {'registered-openai-filter': 'content_filter', 'registered-google-recitation': 'RECITATION',
  'registered-google-blocklist': 'BLOCKLIST'}[phase];
const answerFault = {'registered-malformed-complete': 'malformed',
  'registered-type-invalid': 'type-invalid'}[phase];
const terminalFailure = answerFault !== undefined ? 'schema_invalid' : safetyFinish === undefined
  ? {'registered-length': 'truncated', 'registered-refusal': 'refusal'}[phase] : 'safety_rejected';
const httpResponse = directCompleteRefusal && fresh ? (phase.endsWith('-rate-limit') ? 429 : 503)
  : {'rate-limit': 429, 'registered-http-401': 401, 'registered-http-503': 503}[phase];
const selection = fresh ? {
  usage: ['registered-mixed', 'registered-response-loss', 'registered-entered-cancel'].includes(phase) ||
      terminalFailure !== undefined || httpResponse !== undefined || directUnknown
    ? null : phase === 'project-key' || directHttp || phase.startsWith('registered-') ? 'reported'
    : phase.startsWith('usage-') ? phase.slice(6) : null,
  timeout: phase.startsWith('timeout-') ? phase.slice(8) : null,
  httpStatus: httpResponse ?? 200,
  ...(warmCampaign ? {warmCampaign: true} : {}),
  ...(phase === 'registered-response-loss' ? {interruption: 'response-loss'} : {}),
  ...(phase === 'registered-entered-cancel' ? {interruption: 'entered-cancel'} : {}),
  ...(alternative === undefined ? {} : {provider: alternative}),
  ...(phase === 'registered-external-double' ? {externalDuplicate: true} : {}),
  ...(phase === 'registered-capabilities' ? {capabilities: true} : {}),
  ...(terminalFailure === undefined ? {} : {terminalFailure}),
  ...(answerFault === undefined ? {} : {answerFault}),
  ...(directCompleteRefusal ? {directCompleteRefusal} : {}),
  ...(safetyFinish === undefined ? {} : {safetyFinish}),
  ...(directHttp ? {directHttp, directResponseLoss} : {}),
} : savedSelection;
assert([undefined, 'anthropic', 'google', 'mixed', 'mistral', 'responses', 'external'].includes(selection.provider));
const mixed = selection.provider === 'mixed';
const capabilities = selection.capabilities === true;
const assertLegacyModelOpens = directHttp || capabilities ? observeLegacyModelDatabaseOpens() : undefined;
if (changedRoute || retainedUnbound) assert(capabilities);
const external = selection.provider === 'external';
const externalDuplicate = selection.externalDuplicate === true;
if (externalDuplicate) assert(external);
const mistral = selection.provider === 'mistral';
const failedAnswer = selection.terminalFailure;
const selectedAnswerFault = selection.answerFault;
const selectedSafetyFinish = selection.safetyFinish;
const httpStatus = selection.httpStatus;
assert([200, 401, 429, 503].includes(httpStatus));
const httpFailure = httpStatus === 200 ? undefined : httpStatus === 429 ? 'rate_limit' : 'provider_error';
const outcomeFailure = failedAnswer ?? httpFailure;
assert([undefined, 'truncated', 'refusal', 'safety_rejected', 'schema_invalid'].includes(failedAnswer));
assert(selectedAnswerFault === undefined ||
  (failedAnswer === 'schema_invalid' && ['malformed', 'type-invalid'].includes(selectedAnswerFault)));
if (failedAnswer === 'safety_rejected') {
  assert(selection.provider === 'google'
    ? ['RECITATION', 'BLOCKLIST'].includes(selectedSafetyFinish)
    : selection.provider === undefined && selectedSafetyFinish === 'content_filter');
} else assert.equal(selectedSafetyFinish, undefined);
const responses = selection.provider === 'responses';
const interruption = selection.interruption;
assert([undefined, 'response-loss', 'entered-cancel'].includes(interruption));
const trackOriginal = !adoptedRegistered && (directHttp || capabilities || mixed || mistral || responses || external ||
  outcomeFailure !== undefined || interruption !== undefined);
const work = workflowWorkObservation({createObservation: createHostObservationConnection, trackOriginal});
const diagnostic = normalProviderDiagnostics({phase, work, write: writeFile});
assert.deepEqual(Object.keys(selection).sort(),
  [...(selectedAnswerFault === undefined ? [] : ['answerFault']), ...(capabilities ? ['capabilities'] : []),
    ...(directCompleteRefusal ? ['directCompleteRefusal'] : []),
    ...(directHttp ? ['directHttp', 'directResponseLoss'] : []), ...(externalDuplicate ? ['externalDuplicate'] : []), 'httpStatus',
    ...(interruption === undefined ? [] : ['interruption']),
    ...(selection.provider === undefined ? [] : ['provider']),
    ...(selectedSafetyFinish === undefined ? [] : ['safetyFinish']),
    ...(failedAnswer === undefined ? [] : ['terminalFailure']), 'timeout', 'usage', ...(warmCampaign ? ['warmCampaign'] : [])]);
assert([null, 'reported', 'zero', 'absent'].includes(selection.usage));
assert([null, 'headers', 'body', 'call'].includes(selection.timeout));
assert(selection.usage === null || selection.timeout === null);
const usageMode = selection.usage ?? undefined, timeoutMode = selection.timeout ?? undefined;
const unknown = directUnknown || timeoutMode !== undefined || interruption !== undefined;
if (interruption !== undefined) assert.equal(usageMode, undefined);
const enteredCancel = interruption === 'entered-cancel';
if (failedAnswer !== undefined) assert(selectedSafetyFinish !== undefined || selection.provider === undefined);
if (directCompleteRefusal) assert([429, 503].includes(httpStatus));
if (directHttp) assert.deepEqual(selection, {directHttp: true, directResponseLoss,
  ...(selection.provider === undefined ? {} : {provider: selection.provider}),
  ...(directCompleteRefusal ? {directCompleteRefusal} : {}),
  httpStatus: directCompleteRefusal ? httpStatus : 200, timeout: null,
  usage: directUnknown || directCompleteRefusal ? null : 'reported'});
const providerName = mixed || external ? 'openai' : selection.provider ?? 'openai';
const routeFixtures = {
  openai: {officialHost: 'api.openai.com', credentialReference: 'OPENAI_API_KEY',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', requestPath: '/v1/chat/completions',
    resolvedModelId: 'fixture-chat', path: '_internal/openai-chat.mjs', version: '4.0.91',
    exportName: 'createOpenAI', apiMode: 'chat_completions', options: {store: false, strictJsonSchema: true}},
  responses: {officialHost: 'api.openai.com', credentialReference: 'OPENAI_API_KEY',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', requestPath: '/v1/responses',
    resolvedModelId: 'gpt-4.1-mini', path: '_internal/openai-responses.mjs', version: '4.0.91',
    exportName: 'createOpenAI', apiMode: 'responses', options: {store: false, strictJsonSchema: true}},
  anthropic: {officialHost: 'api.anthropic.com', credentialReference: 'ANTHROPIC_API_KEY',
    credentialHeader: 'x-api-key', credentialPrefix: '', requestPath: '/v1/messages',
    resolvedModelId: 'claude-sonnet-4-6', path: '_internal/anthropic-messages.mjs', version: '4.0.107',
    exportName: 'createAnthropic', apiMode: 'messages', options: {structuredOutputMode: 'outputFormat'}},
  google: {officialHost: 'generativelanguage.googleapis.com', credentialReference: 'GOOGLE_GENERATIVE_AI_API_KEY',
    credentialHeader: 'x-goog-api-key', credentialPrefix: '',
    requestPath: '/v1beta/models/gemini-2.5-flash:generateContent', resolvedModelId: 'gemini-2.5-flash',
    path: '_internal/google-generate-content.mjs', version: '4.0.124', exportName: 'createGoogle',
    apiMode: 'generate_content', options: {structuredOutputs: true}},
  mistral: {officialHost: 'api.mistral.ai', credentialReference: 'MISTRAL_API_KEY',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', requestPath: '/v1/chat/completions',
    resolvedModelId: 'mistral-small-2603', path: '_internal/mistral-chat.mjs', version: '4.0.89',
    exportName: 'createMistral', apiMode: 'chat_completions', options: {strictJsonSchema: true}},
};
const route = (name: keyof typeof routeFixtures, providerId: string, index: number) => ({...routeFixtures[name], name: name === 'responses' ? 'openai' : name, providerId, index,
  selector: name === 'anthropic' && mixed ? 'fixture-messages' : 'fixture-chat'});
const routes = [route(providerName, 'models/http', 0)];
if (mixed) routes.push(route('anthropic', 'models/messages', 1));
const selectedRoute = routes[0];
if (adoptedRegistered) {
  assert(sourceSha);
  assert(['registered-project', 'registered-anthropic', 'registered-google', 'registered-mixed', 'registered-mistral',
    'registered-openai-responses', 'registered-external', 'registered-external-double', 'cold'].includes(phase) ||
    failedAnswer !== undefined || credentialMismatch || startupRefusal || warmCampaign);
}
const deniedAlias = 'fixture-unsupported';
const {credentialReference} = selectedRoute;
const routesByHost = new Map(routes.map(original => [original.officialHost, original]));
const fixtureCredential = 'actql-synthetic-project-credential';
const credentialValue = (original: ModelRoute) => mixed ? fixtureCredential + '-' + original.name : fixtureCredential;
const independentAdapter = '@actql-acceptance/external-openai-adapter';
let externalDuplicateSource: URL | undefined;
function frozenPackageImages(value: object) {
  for (const member of Object.values(value)) {
    if (member !== null && typeof member === 'object') frozenPackageImages(member);
  }
  return Object.freeze(value);
}
const originals = [];
if (!directHttp) {
  const adapterModule = external ? import.meta.resolve(independentAdapter) : providerModule;
  if (external) assert.equal(realpathSync(fileURLToPath(adapterModule!)), resolve(modules, independentAdapter, 'index.mjs'));
  const packageImages = external ? frozenPackageImages(JSON.parse(await readFile('external-package-images.fixture.json', 'utf8'))) : undefined;
  const adapterManifest = JSON.parse(await readFile(new URL('package.json', adapterModule!), 'utf8'));
  assert.equal(adapterManifest.name, external ? independentAdapter : '@actql/provider-ai-sdk');
  const adapterPackage = {packageName: adapterManifest.name, version: adapterManifest.version};
  for (const original of routes) {
    const packageName = '@ai-sdk/' + original.name;
    const sdkEntry = createRequire(new URL(adapterModule!)).resolve(packageName);
    assert.equal(sdkEntry, realpathSync(sdkEntry));
    assert(sdkEntry.startsWith(modules + '/') && sdkEntry.endsWith('/' + packageName + '/dist/index.js'));
    const image = async (path: string, file: string | URL) => Object.freeze({path,
      cid: 'sha256:' + createHash('sha256').update(await readFile(file)).digest('hex')});
    const {version, exportName, apiMode, options} = original;
    const path = externalDuplicate ? 'second-fetch.mjs' : external ? 'index.mjs' : original.path;
    if (externalDuplicate) externalDuplicateSource = new URL(path, adapterModule!);
    const exact = Object.freeze({modelId: changedRoute ? 'fixture-changed-model' : original.resolvedModelId,
      selector: original.selector, apiMode, endpoint: 'https://' + original.officialHost + original.requestPath,
      structuredCapability: Object.freeze({operation: 'structured_generate', adapter: 'supported', model: 'supported'}),
      providerOptions: Object.freeze(options),
      credential: Object.freeze({
        reference: phase === 'registered-credential-reference' ? 'ACTQL_TEST_UNAPPROVED_MODEL_KEY' : original.credentialReference,
        header: phase === 'registered-credential-header' ? 'x-api-key' : original.credentialHeader,
      }),
    });
    const unsupported = capabilities ? [Object.freeze({...exact, selector: deniedAlias, modelId: 'fixture-model-without-json',
      structuredCapability: Object.freeze({...exact.structuredCapability, model: 'unsupported'})})] : [];
    originals.push(Object.freeze({
      adapter: Object.freeze({...await image(path, new URL(path, adapterModule!)), ...adapterPackage}),
      lock: Object.freeze({...await image('npm-shrinkwrap.json', new URL('npm-shrinkwrap.json', adapterModule!)), ...adapterPackage}),
      ...(packageImages === undefined ? {} : {packageImages}),
      sdk: Object.freeze({...await image('dist/index.js', sdkEntry), packageName, version, exportName}),
      providerId: original.providerId, defaultSelector: original.selector,
      routes: Object.freeze([exact, ...unsupported]),
    }));
  }
}
const modelSdkRegistrations = Object.freeze(originals) as unknown as readonly Registration[];
const maxCalls = directHttp || usageMode === 'reported' || mixed || failedAnswer !== undefined || interruption !== undefined ? 1n : 2n;
const taskCount = capabilities ? 2 : !directHttp && !missingKey && usageMode === undefined && !unknown &&
  outcomeFailure === undefined ? 2 : 1;
const phaseTimeoutMs = enteredCancel ? 8000 : timeoutMode === 'call' ? 2000 : 1000;
const transportTimeouts = {
  connectMs: phaseTimeoutMs, headersMs: timeoutMode === 'headers' ? 30 : phaseTimeoutMs,
  bodyMs: timeoutMode === 'body' ? 30 : phaseTimeoutMs,
  callMs: timeoutMode === 'call' ? 500 : phaseTimeoutMs,
};

if (fresh) {
  await assert.rejects(access('.state'), {code: 'ENOENT'});
  const put = (path: string, value: string | Buffer, mode = 0o600) => writeFile(path, value, {flag: 'wx', mode});
  await put('case-profile.fixture.json', JSON.stringify(selection));
  await put('actql.config.json', JSON.stringify({version: 'actql-config/0.1', model_tasks: './model-tasks.json'}));
  await put('model-tasks.json', JSON.stringify({version: 'actql-model-tasks/0.1',
    tasks: {'model-task:first': './first.json', 'model-task:second': './second.json'},
    providers: Object.fromEntries(routes.map(original => [original.providerId,
      {type: original.name, api_key_env: original.credentialReference}])),
    default_provider: 'models/http'}));
  for (const [path, task] of [
    ['first.json', {task: 'model-task:first', instructions: 'Return the exact boolean.',
      ...(mixed ? {model: {provider: selectedRoute.providerId, name: selectedRoute.selector}} : {}),
      input: {text: 'string'}, output: {answer: 'boolean'}, limits: {
        max_items: 2, max_output_tokens: responsesOverLimit ? 101 : 100}}],
    ['second.json', {task: 'model-task:second', instructions: 'Return the exact label.',
      ...(mixed ? {model: {provider: routes[1].providerId, name: routes[1].selector}}
        : capabilities ? {model: {provider: selectedRoute.providerId, name: deniedAlias}} : {}),
      input: {quantity: 'number'}, output: {label: 'string'}, limits: {max_items: 2, max_output_tokens: 100}}],
  ] as const) await put(path, JSON.stringify(task));
  const keys = generateKeyPairSync('ed25519');
  await put('operator-private.fixture', keys.privateKey.export({type: 'pkcs8', format: 'pem'}));
  await put('operator-public.fixture', keys.publicKey.export({type: 'spki', format: 'pem'}));
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'provider.key', '-out', 'provider.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', directHttp ? 'subjectAltName=DNS:localhost,IP:127.0.0.1'
      : 'subjectAltName=' + routes.map(original => 'DNS:' + original.officialHost).join(',')],
  {stdio: 'ignore'});
} else await access('.state');
for (const original of routes) {
  assert.equal(process.env[original.credentialReference], undefined, 'Do not inherit an operator credential');
}

const certificate = await readFile('provider.crt', 'utf8');
setDefaultCACertificates([...getCACertificates('default'), certificate]);
let calls = 0, egressChecks = 0, projectTlsConnects = 0, unexpectedProjectConnection = false;
let peerTcpAccepts = 0, peerTlsHandshakes = 0, peerSocketCloses = 0, modelCredentialReads = 0;
let originalDirectResponseCid;
let directDnsStarted = 0, directDnsCompleted = 0, directDnsOriginal: number | undefined, peerServerName = null;
const directDnsObserver = directHttp ? createHook({
  init(id, type) {
    if (type !== 'GETADDRINFOREQWRAP') return;
    directDnsStarted++;
    if (directDnsStarted === 1) directDnsOriginal = id;
  },
  after(id) {
    if (id === directDnsOriginal) directDnsCompleted++;
  },
}).enable() : undefined;
let pulse: ReturnType<typeof setInterval> | undefined, continuousWrites = 0, responseClosedBeforeFirstClose = false, finishContinuousResponse: (() => void) | undefined;
let completedHttpFailures = 0;
const continuousResponseClosed = fresh && timeoutMode === 'call'
  ? new Promise<void>(resolve => {finishContinuousResponse = resolve;}) : undefined;
const enteredRequest = Promise.withResolvers<void>(), interruptedResponse = Promise.withResolvers<void>();
const cancelTraceStart = performance.now();
function recordEnteredCancellation(stage: string) {
  if (fresh && enteredCancel) {
    // Fixed stage names and monotonic offsets survive a red in the raw child
    // log. The original Run, credentials and peer payload stay in the fixture.
    process.stderr.write(JSON.stringify({enteredCancellationStage: stage,
      elapsedMs: Math.round(performance.now() - cancelTraceStart)}) + '\n');
  }
}
async function awaitPeer(pending: Promise<unknown>, issue: string) {
  let deadline;
  try {
    await Promise.race([pending, new Promise((_, reject) => {
      deadline = setTimeout(() => reject(Error(issue)), 5000);
    })]);
  } finally {clearTimeout(deadline);}
}
let resourceCutBeforeSend: ReturnType<typeof readConfirmedModelResourceCut> | undefined;
const schemas: unknown[] = [], dispatchedProviders = new Set(), connectedHosts = new Set();
const receivedBodies: {index: number; provider: string; cid: string}[] = [];
const server = createServer({cert: certificate, key: await readFile('provider.key')}, async (request, response) => {
  calls++;
  if (directHttp) resourceCutBeforeSend = readConfirmedModelResourceCut();
  assert.equal(missingKey, false, 'Missing project credential must never use the fixture transport');
  diagnostic.request(request);
  assert.equal(fresh, true, 'A Saved read must never contact the provider');
  const original = mixed ? routesByHost.get(request.headers.host!) : selectedRoute;
  assert(original !== undefined, 'The request must belong to one selected Provider');
  const {officialHost, credentialHeader, credentialPrefix, requestPath, resolvedModelId} = original;
  const anthropic = original.name === 'anthropic', google = original.name === 'google';
  const index = mixed ? original.index : calls - 1;
  if (mixed) assert.equal(dispatchedProviders.has(original.providerId), false, 'One dispatch per original Provider');
  dispatchedProviders.add(original.providerId);
  assert.equal(request.url, requestPath);
  if (directHttp) {
    assert.equal(request.method, 'POST');
    assert.equal(request.headers.host, directPeerHost + ':' + (server.address() as AddressInfo).port);
    assert.equal((request.socket as tls.TLSSocket & {servername?: string}).servername || null, directResponseLoss ? null : directPeerHost);
    if (anthropic) assert.equal(request.headers['anthropic-version'], '2023-06-01');
    if (anthropic || google) assert.equal(request.headers.authorization, undefined);
  } else {
    assert.equal(request.headers.host, officialHost);
    assert.equal((request.socket as tls.TLSSocket & {servername?: string}).servername, officialHost);
  }
  assert(request.headers[credentialHeader] === credentialPrefix + credentialValue(original),
    'Unexpected synthetic credential');
  assert.equal(request.socket.remoteAddress, '127.0.0.1');
  let wire = '';
  for await (const chunk of request) {wire += chunk; assert(wire.length <= 32768);}
  const body = JSON.parse(wire);
  if (!google) assert.equal(body.model, resolvedModelId);
  assert.notEqual(body.stream, true);
  let schema, promptText;
  if (anthropic) {
    assert.equal(body.output_config.format.type, 'json_schema');
    assert.equal(body.output_config.format.schema.properties[index === 0 ? 'answer' : 'label'].type,
      index === 0 ? 'boolean' : 'string');
    assert.equal(body.tools, undefined);
    assert.deepEqual(body.system, [{type: 'text', text: index === 0 ? 'Return the exact boolean.' : 'Return the exact label.'}]);
    schema = body.output_config.format.schema;
    promptText = body.messages[0].content[0].text;
  } else if (google) {
    assert.equal(body.generationConfig.responseMimeType, 'application/json');
    assert.equal(body.generationConfig.responseJsonSchema.properties.answer.type, 'boolean');
    assert.equal(body.tools, undefined);
    assert.deepEqual(body.systemInstruction, {parts: [{text: 'Return the exact boolean.'}]});
    schema = body.generationConfig.responseJsonSchema;
    promptText = body.contents[0].parts[0].text;
  } else if (mistral) {
    assert.equal(body.response_format.type, 'json_schema');
    assert.equal(body.response_format.json_schema.strict, true);
    assert.equal(body.tools, undefined);
    assert.deepEqual(body.messages[0], {role: 'system', content: 'Return the exact boolean.'});
    schema = body.response_format.json_schema.schema;
    assert.equal(schema.properties.answer.type, 'boolean');
    assert.equal(body.messages[1].content.length, 1);
    assert.equal(body.messages[1].content[0].type, 'text');
    promptText = body.messages[1].content[0].text;
  } else if (responses) {
    assert.equal(body.store, false);
    assert.equal(body.temperature, 0.25);
    assert.equal(body.top_p, 0.5);
    assert.equal(body.max_output_tokens, 100);
    assert.equal(body.tools, undefined);
    assert.equal(body.previous_response_id, undefined);
    assert.equal(body.text.format.type, 'json_schema');
    assert.equal(body.text.format.strict, true);
    schema = body.text.format.schema;
    assert.equal(schema.properties.answer.type, 'boolean');
    promptText = body.input[1].content[0].text;
    assert.deepEqual(body.input, [{role: 'system', content: 'Return the exact boolean.'},
      {role: 'user', content: [{type: 'input_text', text: promptText}]}]);
  } else {
    assert.equal(body.store, false, 'The selected SDK options must reach the actual request');
    schema = body.response_format.json_schema.schema;
    promptText = body.messages[1].content;
  }
  schemas.push(schema);
  const input = JSON.parse(promptText);
  assert.deepEqual(input, index === 0 ? {text: 'first'} : {quantity: 7});
  const value = index === 0 ? {answer: true} : {label: 'exact-label'};
  if (interruption !== undefined) {
    response.once('close', () => {
      recordEnteredCancellation('peer_closed');
      interruptedResponse.resolve();
    });
    enteredRequest.resolve();
    if (!enteredCancel) request.socket.destroy();
    return;
  }
  if (timeoutMode === 'headers') return; // Actual request received; no response headers.
  if (directResponseLoss) {
    response.destroy();
    return;
  }
  response.setHeader('content-type', 'application/json');
  response.setHeader('x-request-id', 'installed-' + calls);

  const endSuccessfulResponse = (responseWire: string) => {
    if (adoptedRegistered) {
      receivedBodies.push({index, provider: original.providerId,
        cid: 'sha256:' + createHash('sha256').update(responseWire).digest('hex')});
    }
    if (directHttp) originalDirectResponseCid = 'sha256:' + createHash('sha256').update(responseWire).digest('hex');
    response.end(responseWire);
  };

  if (responses) {
    endSuccessfulResponse(JSON.stringify({id: 'installed-' + calls, model: resolvedModelId, status: 'completed',
      output: [{type: 'message', id: 'message-' + calls, role: 'assistant',
        content: [{type: 'output_text', text: JSON.stringify(value), annotations: []}]}],
      usage: {input_tokens: 2, output_tokens: 3, total_tokens: 5}}));
    return;
  }
  if (httpFailure !== undefined) {
    response.once('finish', () => {completedHttpFailures++;});
    response.statusCode = httpStatus;
    if (directCompleteRefusal) {
      response.setHeader('content-type', 'text/plain');
      originalDirectResponseCid = 'sha256:' + createHash('sha256').update(directProviderRefusalBody).digest('hex');
      response.end(directProviderRefusalBody);
      return;
    }
    response.end(httpFailure === 'rate_limit' ? '{"error":{"code":"rate_limit"}}'
      : '{"error":{"message":"authored provider refusal","type":"fixture_error","code":"fixture_error"}}');
    return;
  }
  if (timeoutMode === 'body') {response.write('{'); return;} // Partial original, no EOF.
  if (timeoutMode === 'call') {
    // Stay far below the original 128-chunk/64KiB profile. Continuous data
    // prevents the 2000ms idle-body timeout from being this case's cause.
    response.write('{'); continuousWrites++;
    pulse = setInterval(() => {response.write(' '); continuousWrites++;}, 25);
    response.once('close', () => {clearInterval(pulse); finishContinuousResponse!();});
    return;
  }

  if (google && selectedSafetyFinish !== undefined) {
    const original = {modelVersion: 'fixture-google-reported-model', responseId: 'installed-' + calls};
    if (selectedSafetyFinish === 'BLOCKLIST') {
      response.end(JSON.stringify({...original, promptFeedback: {blockReason: selectedSafetyFinish}}));
    } else {
      response.end(JSON.stringify({...original, candidates: [{index: 0, finishReason: selectedSafetyFinish}],
        usageMetadata: {promptTokenCount: 0, candidatesTokenCount: 0, totalTokenCount: 0}}));
    }
    return;
  }
  if (google) {
    const responseWire = JSON.stringify({modelVersion: resolvedModelId, responseId: 'installed-' + calls,
      candidates: [{index: 0, finishReason: 'STOP',
      content: {role: 'model', parts: [{text: JSON.stringify(value)}]}}],
    usageMetadata: {promptTokenCount: 2, candidatesTokenCount: 2, thoughtsTokenCount: 1, totalTokenCount: 5}});
    endSuccessfulResponse(responseWire);
    return;
  }
  if (selection.answerFault === 'malformed') {
    response.end('{"not-a-provider-envelope":true}');
    return;
  }
  if (selection.answerFault === 'type-invalid') {
    response.end(JSON.stringify({id: 'installed-' + calls, model: resolvedModelId,
      choices: [{index: 0, message: {role: 'assistant', content: '{"answer":123}'}, finish_reason: 'stop'}],
      usage: {prompt_tokens: 2, completion_tokens: 3}}));
    return;
  }
  if (failedAnswer !== undefined) {
    const message = failedAnswer === 'truncated' ? {role: 'assistant', content: JSON.stringify(value)}
      : {role: 'assistant', content: null, refusal: failedAnswer === 'refusal' ? 'Controlled refusal' : null};
    const finishReason = selectedSafetyFinish ?? (failedAnswer === 'truncated' ? 'length' : 'stop');
    const usage = failedAnswer === 'refusal' ? {prompt_tokens: 0} : {prompt_tokens: 5, completion_tokens: 7};
    response.end(JSON.stringify({id: 'installed-' + calls, model: 'fixture-reported-model',
      choices: [{index: 0, message, finish_reason: finishReason}], usage}));
    return;
  }
  const responseWire = JSON.stringify(anthropic ? {id: 'installed-' + calls, type: 'message', role: 'assistant',
    model: resolvedModelId, content: [{type: 'text', text: JSON.stringify(value)}], stop_reason: 'end_turn',
    usage: {input_tokens: 2, output_tokens: 3}} : {id: 'installed-' + calls, object: 'chat.completion', created: 1,
    model: resolvedModelId, choices: [{index: 0,
      message: {role: 'assistant', content: JSON.stringify(value)}, finish_reason: 'stop'}],
    ...(usageMode === 'absent' ? {} : {usage: usageMode === 'zero'
      ? {prompt_tokens: 0, completion_tokens: 0, total_tokens: 0}
      : {prompt_tokens: 2, completion_tokens: 3, total_tokens: 5}})});
  endSuccessfulResponse(responseWire);
});
let externalTcp = 0;
if (externalDuplicate) server.on('connection', () => {externalTcp++;});
if (directHttp || startupRefusal) {
  server.on('connection', socket => {
    peerTcpAccepts++;
    socket.once('close', () => {peerSocketCloses++;});
  });
  server.on('secureConnection', socket => {
    peerTlsHandshakes++;
    peerServerName = socket.servername || null;
  });
}
const port = fresh ? 0 : Number(await readFile('endpoint.fixture', 'utf8'));
await new Promise<void>(resolve => server.listen(port as number, '127.0.0.1', resolve));
if (fresh) await writeFile('endpoint.fixture', String((server.address() as AddressInfo).port), {flag: 'wx', mode: 0o600});
const authorization = {
  observe: (event: string, detail: Record<string, unknown>) => diagnostic.dispatchFailure(event, detail),
  hostKey: {keyId: 'fixture-host', privateKey: await readFile('operator-private.fixture', 'utf8')},
  reviewers: [{keyId: 'fixture-reviewer', reviewerId: 'fixture-reviewer', principalId: userInfo().username,
    publicKey: await readFile('operator-public.fixture', 'utf8')}],
  accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1', account_id: 'installed-fixture',
    entries: [{entry_id: 'fixture-only', outcome: 'allow', principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {all: true}, exclusions: []}]}),
};
const providerOptions = {
  generation: {temperature: 0, topP: 1, maxOutputTokens: 100},
  transportTimeouts,
  budget: {maxCalls, maxRows: 2, maxTokens: 1000n, maxCostUnits: 100000n,
    maxDurationMs: BigInt(phaseTimeoutMs)},
  observeEgress: () => {
    egressChecks++;
    return {classification: 'public', region: 'global', providerRetention: true, trainingUse: false};
  }};
const fixtureHandling = {schema: 'actql.contract/0.1', id: 'registered-sdk-fixture-policy',
  version: '1', kind: 'request_data_handling',
  body: {accepted_classifications: ['public'], allowed_regions: ['global'],
    retention: 'provider_contract', training_use: 'forbidden'},
  cid: 'sha256:45514e22d8ea4714fb2d6a4bfac3a963f51fd8ef0b5c5e12229f053b9f8955aa'};
function configureDirectProvider({createHttpChatProvider}: Pick<typeof import('../../packages/local-node/index.d.ts'), 'createHttpChatProvider'>) {
  const data = '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}';
  const original = (wire: string) => Object.freeze({wire, cid: 'sha256:' + createHash('sha256').update(wire).digest('hex')});
  const rawPolicies = Object.fromEntries(['retention', 'metadata', 'clock'].map(role =>
    [role, original(JSON.stringify({name: 'direct-http-fixture-' + role, version: 'actql-installed-local-policy/0.1'}))])) as
    Record<'retention' | 'metadata' | 'clock', ReturnType<typeof original>>;
  const apiMode = providerName === 'anthropic' ? 'anthropic-messages'
    : providerName === 'google' ? 'gemini-generate-content' : 'chat-completions';
  return createHttpChatProvider({...providerOptions, providerId: 'models/http', apiMode,
    modelId: selectedRoute.resolvedModelId, modelSelector: selectedRoute.selector, credentialEnvironment: credentialReference,
    endpoint: 'https://' + directPeerHost + ':' + (server.address() as AddressInfo).port + selectedRoute.requestPath,
    dataHandlingContractWire: JSON.stringify(fixtureHandling), rawPolicies: {...rawPolicies, data: original(data)}});
}
const dataHandlingContractWire = JSON.stringify(fixtureHandling);
const responsesSampling = Object.freeze({temperature: 0.25, topP: 0.5});
let bindingProjections = 0;
async function registerSdkProviders(runtime: unknown, context: RegisteringContext) {
  for (const original of routes) assert.equal(context.registeredSdkSelected(original.providerId), true);
  const provider: typeof import('../../packages/provider-ai-sdk/index.d.ts') = await import(providerModule!);
  assert.deepEqual(Object.keys(provider).sort(), ['createRegisteredSdkProvider', 'createRegisteredSdkProviders']);
  if (!mixed) {
    const register = provider.createRegisteredSdkProvider({...providerOptions, providerId: selectedRoute.providerId,
      ...(responses ? {modelGeneration: Object.freeze([Object.freeze({selector: selectedRoute.selector,
        ...responsesSampling, maxOutputTokens: 80, taskMaxOutputTokens: 100})])} : {}),
      dataHandlingContractWire});
    if (!bindingRefusal) return register(runtime, context);
    // Supply one invalid DATA projection to the ordinary funded constructor.
    // The selected, preloaded registration and capability stay untouched.
    return register(runtime, {...context, prepareBindingOriginals(project: BindingProjection) {
      return context.prepareBindingOriginals(() => {
        const [revision, contract, wire] = project();
        const configuration = JSON.parse(wire);
        bindingProjections++;
        if (phase === 'registered-foreign-model') {
          const route = configuration.structured_routes[selectedRoute.selector];
          assert.equal(route.model_id, selectedRoute.resolvedModelId);
          route.model_id = 'foreign-fixture-model';
        } else {
          assert(Object.hasOwn(configuration, 'structured_routes'));
          delete configuration.structured_routes;
        }
        return [revision, contract, JSON.stringify(configuration)];
      });
    }});
  }
  const options = Object.freeze(routes.map(original => Object.freeze({...providerOptions, providerId: original.providerId,
    dataHandlingContractWire})));
  return provider.createRegisteredSdkProviders(options)(runtime, context);
}
const program = (task: string, field: string, value: unknown, type: string) => ({version: 'actql/0.1', id: 'installed-' + field,
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'string', nullable: false}, [field]: {type, nullable: false}},
      rows: [{id: 'original-' + field, [field]: value}]}, as: 'input'},
    {assert_rows: {unique_by: ['id']}, as: 'unique'},
    {infer: {contract: task, key: 'id', input: {[field]: {field}}}, as: 'inferred'}],
    results: {answer: {from: 'inferred', fields: ['id', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'answer'}}}});
const textContract = {type: 'string', nullable: false};
async function checkResult(run: Run, expected: object, index: number, resultName = 'answer') {
  const result = await run.result(resultName);
  const rows = await result.all();
  assert.deepEqual(rows, [expected]);
  const description = await result.describe();
  assert.deepEqual(description.ref, run.ref);
  assert.equal(description.resultName, resultName);
  assert.deepEqual(description.columns, [
    {name: 'id', contract: textContract},
    {name: 'outcome', contract: textContract},
    {name: 'value', contract: {type: 'object', nullable: true, additional_properties: false,
      fields: index === 0 ? {answer: {type: 'boolean', nullable: false}} : {label: textContract}}},
  ]);
  return {ref: description.ref, resultName: description.resultName, columns: description.columns, rows};
}
const mixedCases: {stage: string; input: Parameters<typeof program>; row: object}[] = [
  {stage: 'first', input: ['model-task:first', 'text', 'first', 'string'],
    row: {id: 'original-text', outcome: 'ok', value: {answer: true}}},
  {stage: 'second', input: ['model-task:second', 'quantity', 7, 'number'],
    row: {id: 'original-quantity', outcome: 'ok', value: {label: 'exact-label'}}},
];
function mixedProgram() {
  return {version: 'actql/0.1', id: 'installed-two-providers', stages: mixedCases.map(({stage, input}) =>
    ({...program(...input).stages[0], id: stage})), results: Object.fromEntries(mixedCases.map(({stage}) =>
    [stage, {from: {stage, result: 'answer'}}]))};
}
async function checkMixedResults(run: Run) {
  for (const [index, {stage, row}] of mixedCases.entries()) await checkResult(run, row, index, stage);
}
// New explicit usage-aware local callback contract. This small authored Sink
// persists only the bounded seven-field projection; it is not the old five-part
// evidence Sink, an independent Model issuer or physical-cleanup observation.
let originalRef: RunRef | undefined, usageReceipt, originalRawArtifactCid, originalTerminalStatus;
let directResult, directResultRefusal, directPeerClosedBeforeFirstClose;
async function checkUnpublishedDirectResult(run: Run, state: Awaited<ReturnType<Run['status']>>) {
  assert.equal(state.result_available, false);
  await assert.rejects(async () => (await run.result('answer')).all(), error => {
    assert.equal((error as ModelIssue).code, 'ResultAccessDenied');
    directResultRefusal = (error as ModelIssue).code;
    return true;
  });
}
let usageCaptures = 0, usageAuthorizations = 0, checkedWithoutPhysicalWork = false;
const policy = {kind: 'data_policy',
  wire: '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}',
  cid: 'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563'};
const inferEvidence = usageMode === undefined ? undefined : {
  kind: 'usage', target: 'inferred', destination: 'local:installed-usage', maxBytes: 4096,
  authorizeCapture(binding: UsageAuthorization) {
    usageAuthorizations++;
    assert.equal(binding.kind, 'usage'); assert.equal(binding.target, 'inferred');
    assert.equal(binding.destination, 'local:installed-usage');
    assert.deepEqual(binding.policy, policy);
    assert.deepEqual(binding.subject, {runDefinitionCid: originalRef!.runDefinitionCid,
      authorityScopeCid: originalRef!.authorityScopeCid});
    return true;
  },
  sink: {
    async capture(binding: UsageCapture) {
      usageCaptures++;
      assert.deepEqual(Object.keys(binding.wires), ['usage']);
      const wire = binding.wires.usage;
      assert.equal(typeof wire, 'string'); assert(Buffer.byteLength(wire) <= 4096);
      const value = JSON.parse(wire);
      assert.deepEqual(Object.keys(value), ['input_tokens', 'invocation_evidence_cid', 'model_call_slot_cid',
        'model_task_contract_cid', 'observation_origin', 'output_tokens', 'raw_response_artifact_cid']);
      assert.equal(value.input_tokens, usageMode === 'absent' ? null : usageMode === 'zero' ? 0 : 2);
      assert.equal(value.output_tokens, usageMode === 'absent' ? null : usageMode === 'zero' ? 0 : 3);
      assert.equal(value.observation_origin, 'reported');
      assert.equal(value.model_call_slot_cid, binding.original.modelCallSlotCid);
      for (const cid of [value.invocation_evidence_cid, value.model_call_slot_cid,
        value.model_task_contract_cid, binding.original.captureBundleCid, binding.attemptCid]) {
        assert.match(cid, /^sha256:[0-9a-f]{64}$/);
      }
      assert(value.raw_response_artifact_cid === null || /^sha256:[0-9a-f]{64}$/.test(value.raw_response_artifact_cid));
      if (directHttp) {
        assert.match(value.raw_response_artifact_cid, /^sha256:[0-9a-f]{64}$/u);
        originalRawArtifactCid = value.raw_response_artifact_cid;
      }
      assert.equal(wire.includes(fixtureCredential), false);
      await writeFile('usage-original.json', wire, {flag: 'wx', mode: 0o600});
      return {status: 'complete'};
    },
    async record(receipt: UsageReceipt) {
      assert.equal(receipt.manifest.kind, 'usage'); assert.equal(receipt.manifest.status, 'complete');
      assert.equal(receipt.manifest.items.length, 1);
      assert.equal(receipt.manifest.items[0].status, 'complete');
      const wire = JSON.stringify(receipt);
      assert(Buffer.byteLength(wire) <= 4096);
      await writeFile('usage-receipt.json', wire, {flag: 'wx', mode: 0o600});
      usageReceipt = receipt;
    },
  },
};
const modelTransport = directHttp ? configureDirectProvider(await import(providerModule!)) : registerSdkProviders;
const openOptions = {stateDir: '.state', installation: adoptedRegistered
  ? {llm: {transport: modelTransport}, modelSdkRegistrations}
  : {llm: {transport: modelTransport}, authorization, observation: work.connection,
  ...(directHttp ? {} : {modelSdkRegistrations}),
  ...(inferEvidence === undefined ? {} : {inferEvidence, resultDataPolicy: policy})}} as unknown as OpenOptions;
if (adoptedRegistered && fresh) {
  const taskRoutes = warmCampaign ? [selectedRoute, selectedRoute] : routes;
  const tasks = await Promise.all(taskRoutes.map(async (route, index) => {
    const expected = await readFile(index === 0 ? 'first.json' : 'second.json', 'utf8');
    const document = JSON.parse(expected);
    const registered = modelSdkRegistrations[route.index];
    assert(registered.providerId === route.providerId && registered.routes.length === 1);
    return {task: document.task, provider: route.providerId, selector: route.selector,
      providerKind: route.name, credential: route.credentialReference, endpoint: registered.routes[0].endpoint,
      apiMode: route.apiMode, ...(route.apiMode === 'responses' ? {sampling: responsesSampling} : {}),
      adapterCid: registered.adapter.cid, sdk: {packageName: registered.sdk.packageName,
        version: registered.sdk.version, lockCid: registered.lock.cid},
      instructions: document.instructions, input: document.input, output: document.output};
  }));
  const provisionPlan = resolve('registered-project.fixture.json');
  await writeFile(provisionPlan, JSON.stringify({tasks, resultNames: mixed ? mixedCases.map(item => item.stage) : ['answer'],
    handling: fixtureHandling}), {mode: 0o600, flag: 'wx'});
  execFileSync(process.execPath, [adoptedProvisioner!, resolve(adoptedState), resolve('provider.crt'), sourceSha!, provisionPlan],
    {timeout: 30000, stdio: 'pipe'});
}

if (startupRefusal) {
  const logicalJournal = () => {
    const original = new DatabaseSync(resolve(adoptedState, 'state/client.sqlite3'), {readOnly: true});
    try {
      return original.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        ORDER BY namespace, record_key`).all();
    } finally {original.close();}
  };
  const tooLate = phase === 'registered-too-late';
  try {
    if (tooLate) {
      // Seal the real package selections with the verified original callback.
      const initial = await open({...openOptions, stateDir: adoptedState});
      await initial.close();
    }
    const original = modelSdkRegistrations[0];
    const sdk = tooLate ? Object.freeze({...original.sdk, path: 'dist/internal/index.js',
      cid: 'sha256:' + createHash('sha256').update(await readFile(
        createRequire(new URL(providerModule!)).resolve('@ai-sdk/openai/internal'))).digest('hex')})
      : Object.freeze({...original.sdk, cid: 'sha256:' + '0'.repeat(64)});
    assert.notEqual(sdk.cid, original.sdk.cid);
    const displaced = Object.freeze([Object.freeze({...original, sdk})]) as readonly Registration[];
    const rejectedState = tooLate ? '.state' : '.rejected-state';
    const rejected = tooLate ? 'InitialControlSdkImageUnavailable' : 'InvalidInstalledModelSdkInstallation';
    const originalRecords = logicalJournal();
    assert(originalRecords.length > 0);
    const initialRegisterHooks = registerHooks;
    let registrations = 0;
    await assert.rejects(open({stateDir: rejectedState, installation: {modelSdkRegistrations: displaced,
      llm: {transport() {registrations++; return [];}}}}), {code: rejected});
    assert.equal(registrations, 0);
    assert.equal(registerHooks, initialRegisterHooks);
    await assert.rejects(access(rejectedState), {code: 'ENOENT'});
    assert.deepEqual(logicalJournal(), originalRecords);
    if (!tooLate) {
      const client = await open({stateDir: adoptedState});
      await client.close();
      await assertPublicationOwnerAvailable();
    }
    assert.equal(observeOwnScopedStateFds([resolve(adoptedState)]).scopedStateFd0, true);
    assert.deepEqual([calls, peerTcpAccepts, peerTlsHandshakes], [0, 0, 0]);
    console.log(JSON.stringify({phase, rejected, startupRefused: true, registrations, calls,
      peerTcpAccepts, peerTlsHandshakes,
      adoptedStateIntact: true, rejectedStateAbsent: true, aliveScopedFD0: true,
      ...(!tooLate ? {defaultOpened: true, firstCloseReturned: true} : {})}));
  } finally {
    server.closeAllConnections();
    await new Promise<void>((finished, failed) => server.close(error => error ? failed(error) : finished()));
  }
  process.exit(0);
}

async function checkRegisteredProgram(client: Client, selected: Parameters<Client['check']>[0]) {
  const previousIo = [calls, projectTlsConnects];
  const checked = await client.check(selected, {kind: 'program', scope: 'bound_input'});
  assert.equal((checked as {report: {verdict: string}}).report.verdict, 'verified', JSON.stringify(checked));
  assert.deepEqual([calls, projectTlsConnects], previousIo);
}

async function approveRegisteredWork(client: Client, run: Run, count: number) {
  const keyId = 'registered-model-reviewer-key', reviewerId = 'registered-model-reviewer';
  const key = await readFile(resolve('.state/source', keyId + '.pem'));
  const seen = new Set<string>();
  const signal = AbortSignal.timeout(15000);
  for (let index = 0; index < count; index++) {
    let waiting = await run.wait({signal});
    while (waiting.status === 'waiting_checkpoint' && seen.has(waiting.checkpoint!.id)) {
      await waitFor(10, undefined, {signal});
      waiting = await run.status();
    }
    if (waiting.status !== 'waiting_checkpoint') waiting = await run.wait({signal});
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    const id = waiting.checkpoint!.id;
    assert(!seen.has(id));
    seen.add(id);
    const {items} = await client.checkpoints({checkpointId: id});
    assert.equal(items.length, 1);
    const [checkpoint] = items;
    assert.equal(checkpoint.kind, 'model_invocation');
    assert.equal(checkpoint.checkpointCid, waiting.checkpoint!.checkpoint_cid);
    assert(checkpoint.subject.kind === 'run_unit');
    assert.equal(checkpoint.subject.runDefinitionCid, run.ref.runDefinitionCid);
    if (index === 0) {
      const previousIo = [calls, projectTlsConnects];
      const wrong = generateKeyPairSync('ed25519').privateKey;
      const refusal = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {keyId, reviewerId, sign: bytes => sign(null, bytes, wrong)}});
      assert.deepEqual(refusal.results.map(item => [item.status, item.status === 'invalid' ? item.reason : undefined]),
        [['invalid', 'ResolutionAuthenticationFailed']]);
      assert.deepEqual([calls, projectTlsConnects], previousIo);
      assert.equal((await run.status()).status, 'waiting_checkpoint');
    }
    const approval = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
      {signer: {keyId, reviewerId, sign: bytes => sign(null, bytes, key)}});
    assert.deepEqual(approval.results.map(item => item.status), ['committed']);
    assert.equal(approval.signed.length, 1);
    const signed = JSON.parse(approval.signed[0].resolutionWire);
    assert.deepEqual([signed.checkpoint_id, signed.checkpoint_cid, signed.run_definition_cid, signed.run_id],
      [id, checkpoint.checkpointCid, run.ref.runDefinitionCid, checkpoint.subject.runId]);
  }
  return run.wait({until: 'terminal', signal});
}

async function startupModelJournalCounts() {
  const counts = {modelScopes: 0, modelAttempts: 0};
  await assertNoLegacyModelDatabases();
  try { await access(modelJournalPath); }
  catch (error) {
    if ((error as ModelIssue | undefined)?.code === 'ENOENT') return counts;
    throw error;
  }
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  try {
    const countRecords = journal.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
    counts.modelScopes = countRecords.get('client_model_call_scopes')!.n as number;
    counts.modelAttempts = countRecords.get('client_model_call_originals')!.n as number;
    return counts;
  } finally {journal.close();}
}
if (credentialMismatch || responsesOverLimit || bindingRefusal) {
  const env = process.env, connect = tls.connect;
  let credentialReads = 0, tlsAttempts = 0, peerConnections = 0;
  const rejected = phase === 'registered-missing-routes' ? 'InvalidInstalledModelSdkInstallation'
    : credentialMismatch ? 'RegisteredSdkCredentialMismatch' : 'MoonBitHostFailure';
  let bindingIssue;
  if (!credentialMismatch) await mkdir('.state', {mode: 0o700});
  server.on('connection', () => {peerConnections++;});
  process.env = new Proxy(env, {get(target, name, receiver) {
    if (name === 'OPENAI_API_KEY' || name === 'ACTQL_TEST_UNAPPROVED_MODEL_KEY') credentialReads++;
    return Reflect.get(target, name, receiver);
  }});
  tls.connect = () => {
    tlsAttempts++;
    throw Error('ExpectedPreparationRefusalReachedTls');
  };
  try {
    const opening = await open(openOptions).then((client: Client) => ({client}), (error: ModelIssue) => ({error}));
    if ('client' in opening) {
      await opening.client.close();
      assert.fail('Expected Host preparation to reject before returning a client');
    }
    assert.equal(opening.error?.code, rejected);
    if (phase === 'registered-foreign-model') {
      // StructuredModelCapabilityIssue::ForeignConfiguration from the pinned
      // Common JS runtime. The Host has no public client at this boundary.
      assert.equal(opening.error.cause?.$tag, 1);
      bindingIssue = 'ForeignConfiguration';
    }
    assert.equal(credentialReads, 0);
    assert.equal(tlsAttempts, 0);
    assert.equal(peerConnections, 0);
    assert.equal(calls, 0);
  } finally {
    process.env = env;
    tls.connect = connect;
    server.closeAllConnections();
    await new Promise<void>(resolve => server.close(resolve as (error?: Error) => void));
  }
  if (adoptedRegistered) await access(modelJournalPath);
  const journal = await startupModelJournalCounts();
  assert.deepEqual(journal, {modelScopes: 0, modelAttempts: 0});
  const aliveScopedFD0 = observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0;
  const modelStarts = work.snapshot().modelCallStarts;
  assert.equal(aliveScopedFD0, true);
  assert.equal(modelStarts, 0);
  assert.equal(usageCaptures, 0);
  if (bindingRefusal) {
    assert.equal(bindingProjections, 1);
    assert.equal(egressChecks, 0);
    assert.equal(usageAuthorizations, 0);
    await assertPublicationOwnerAvailable();
  }
  console.log(JSON.stringify({phase, rejected, credentialReads, tlsAttempts, peerConnections, calls,
    modelStarts, ...journal, aliveScopedFD0, usageCaptures,
    ...(bindingRefusal ? {pid: process.pid, bindingProjections, egressChecks, usageAuthorizations,
      ...(bindingIssue === undefined ? {} : {bindingIssue})} : {})}));
  process.exit(0);
}
let client: Client | undefined, primary, failed = false;
const originalEnv = process.env;
let externalCredentialReads = 0, trackedCredentialReads = 0, duplicateObservation, externalTerminal;
let cancellation, unknownControl;
let deniedRef, capabilityIssue, changedIssue, changedReason, historicalSavedAfterChange;
let missingBinding, savedAdmissionBefore, savedEgressChecks;
function readSelectedModelJournal(ref: RunRef, expected: 'saved' | 'refused' | 'unknown' | 'failed') {
  if (expected === 'unknown' || expected === 'failed') {
    const {journal: {scopeCid, slotCid, attemptCid, state}, providerBindingCid, settledAt, settlementEvidence, stoppedEvidence}
      = readCombinedModelJournal(ref, expected === 'unknown' ? 'EnteredUnknown' : 'SavedFailure', expected === 'unknown');
    for (const cid of [scopeCid, slotCid, attemptCid, providerBindingCid]) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    const identity = {scopeCid, slotCid, attemptCid, providerBindingCid, state};
    if (expected === 'unknown') return {...identity, settled: false, evidence: stoppedEvidence};
    assert(settlementEvidence);
    assert.deepEqual(Object.keys(settlementEvidence).sort(), ['model_attempt_accounting', 'model_attempt_outcome',
      'model_call_attempt', 'model_capture_bundle', 'model_dispatch_authority', 'model_slot_capture']);
    for (const {cid, holdingCid} of Object.values(settlementEvidence)) {
      assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
      assert.match(holdingCid, /^sha256:[0-9a-f]{64}$/u);
    }
    return {...identity, settled: true, settledAt, evidence: settlementEvidence};
  }
  if (expected === 'refused') return readCombinedModelRefusal(ref);
  const {providerBindingCid, journal: {attemptCid}, entrySha256, settlementSha256}
    = readCombinedModelJournal(ref, 'SavedSuccess');
  return {providerBindingCid, savedAttempts: 1, attemptCid, entrySha256, settlementSha256};
}
let deniedModel = false, capabilityCredentialReads = 0, deniedCredentialReads = 0;
let externalResultIssue;
async function checkExternalRejectedRun(run: Run, status: Awaited<ReturnType<Run['status']>>) {
  assert.equal(status.status, 'failed');
  externalTerminal = status.status;
  await assert.rejects(async () => (await run.result('answer')).all(), error => {
    externalResultIssue = (error as ModelIssue).code;
    return typeof externalResultIssue === 'string' && /^[A-Za-z0-9_]+$/.test(externalResultIssue);
  });
  const adapter = await import(externalDuplicateSource as unknown as string);
  duplicateObservation = adapter.observedFetches();
  assert.deepEqual(duplicateObservation, fresh
    ? {attempts: 2, additionalIssue: 'SdkAdditionalRequestRefused'}
    : {attempts: 0, additionalIssue: undefined});
}
const firstClose: {attempted: boolean;returned: boolean;calls: number;error?: {name?: string;code?: string}} = {attempted: false, returned: false, calls: 0}, cleanup = [];
let close;
const connectTls = tls.connect;
const expectedSends = fresh && !missingKey && !externalDuplicate ? capabilities ? 1 : taskCount : 0;
try {
  if (externalDuplicate || capabilities || interruption !== undefined || httpFailure !== undefined) process.env = new Proxy(originalEnv, {get(target, name, receiver) {
    if (name === credentialReference) {
      if (externalDuplicate) externalCredentialReads++;
      if (capabilities) capabilityCredentialReads++;
      if (interruption !== undefined || httpFailure !== undefined) trackedCredentialReads++;
      if (deniedModel) deniedCredentialReads++;
    }
    return Reflect.get(target, name, receiver);
  }});
  if (directHttp) {
    process.env = new Proxy(originalEnv, {get(target, name, receiver) {
      if (name === credentialReference) modelCredentialReads++;
      return Reflect.get(target, name, receiver);
    }});
  }
  // Keep the original hostname, certificate verification and installed HTTPS
  // transport while routing the fixture's only physical connections locally.
  if (!directHttp) tls.connect = ((options: tls.ConnectionOptions, ...args: unknown[]) => {
    const host = options?.host;
    if (projectTlsConnects >= expectedSends || !routesByHost.has(host!) ||
        mixed && connectedHosts.has(host!) || options.servername !== host || Number(options.port) !== 443 ||
        options.socket !== undefined || options.rejectUnauthorized === false) {
      unexpectedProjectConnection = true;
      throw new Error('Unexpected registered TLS connection');
    }
    connectedHosts.add(host!);
    projectTlsConnects++;
    return (connectTls as (...args: unknown[]) => tls.TLSSocket).call(tls, {...options, host: '127.0.0.1', port: (server.address() as AddressInfo).port}, ...args);
  }) as typeof tls.connect;
  if (retainedUnbound) {
    originalRef = JSON.parse(await readFile('run-0.json', 'utf8'));
    await assertPublicationOwnerAvailable();
    savedAdmissionBefore = readSelectedModelJournal(originalRef!, 'saved');
  }
  client = await open(openOptions);
  if (retainedUnbound) missingBinding = omitFixtureCombinedModelInput(originalRef!);
  if (fresh && !missingKey) {
    for (const original of routes) process.env[original.credentialReference] = credentialValue(original);
  }
  if (fresh && mixed) {
    const submissionRef = client.newSubmission({nonce: 'installed-two-providers'});
    await writeFile('submission-0.json', JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
    const selectedProgram = mixedProgram();
    if (adoptedRegistered) await checkRegisteredProgram(client, selectedProgram);
    const run = await client.start(selectedProgram, {submissionRef});
    await writeFile('run-0.json', JSON.stringify(run.ref), {flag: 'wx', mode: 0o600});
    originalRef = run.ref;
    const waited = adoptedRegistered ? await approveRegisteredWork(client, run, routes.length) : await run.wait();
    await diagnostic.terminal(0, waited);
    assert.equal(waited.status, 'succeeded');
    await checkMixedResults(run);
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission.ref, run.ref);
    assert.equal(calls, 2);
    assert.deepEqual([...dispatchedProviders].sort(), routes.map(original => original.providerId).sort());
    assert.notDeepEqual(schemas[0], schemas[1]);
  } else if (changedRoute || retainedUnbound) {
    const ref = JSON.parse(await readFile('run-0.json', 'utf8'));
    const submissionRef = JSON.parse(await readFile('submission-0.json', 'utf8'));
    originalRef = ref;
    const readOriginal = async () => {
      const lookup = await client!.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, ref);
      await checkResult(await client!.attach(ref),
        {id: 'original-text', outcome: 'ok', value: {answer: true}}, 0);
    };
    if (retainedUnbound) {
      await readOriginal();
      savedEgressChecks = egressChecks;
      assert.equal(savedEgressChecks, 0);
    }
    const expectedReason = retainedUnbound ? 'model_provider_selection_unavailable' : 'model_provider_selection';
    const expectedCode = retainedUnbound ? 'SubmissionRefused' : 'SubmissionConflict';
    await assert.rejects(client.start(program('model-task:first', 'text', 'first', 'string'), {submissionRef}),
      error => {
        changedIssue = (error as ModelIssue).code;
        const attempt = getSubmissionAttempt(error) as (Extract<NonNullable<ReturnType<SdkEntry['getSubmissionAttempt']>>, {kind: 'refused'}> & {submissionRef?: Parameters<Client['lookupSubmission']>[0]}) | undefined;
        changedReason = attempt?.reason;
        if (retainedUnbound) {
          assert.deepEqual(attempt?.submissionRef, submissionRef);
          assert.equal(attempt!.kind, 'refused');
          assert.equal(attempt!.guarantee, 'attempt_uncommitted_unconsumed');
        }
        return changedIssue === expectedCode && changedReason === expectedReason;
      });
    if (changedRoute) await readOriginal();
    historicalSavedAfterChange = true;
    assert.equal(calls, 0);
  } else if (fresh) {
    const cases: [number, Parameters<typeof program>, {id: string;outcome: string;value: object|null}][] = [
      [0, ['model-task:first', 'text', 'first', 'string'], {id: 'original-text', outcome: 'ok', value: {answer: true}}],
      [1, ['model-task:second', 'quantity', 7, 'number'], {id: 'original-quantity', outcome: 'ok', value: {label: 'exact-label'}}],
    ];
    cases.length = taskCount;
    if (outcomeFailure !== undefined) cases[0][2] = {id: 'original-text', outcome: 'failed:' + outcomeFailure, value: null};
    for (const [index, args, expected] of cases) {
      const selectedProgram = program(...args);
      if (adoptedRegistered) await checkRegisteredProgram(client, selectedProgram);
      if (directHttp) {
        const checked: Awaited<ReturnType<Client['check']>> = await client.check(selectedProgram, {kind: 'program', scope: 'bound_input'});
        assert.equal((checked as {report: {verdict: string}}).report.verdict, 'verified');
        assert.deepEqual([modelCredentialReads, directDnsStarted, directDnsCompleted, peerTcpAccepts, peerTlsHandshakes, calls],
          [0, 0, 0, 0, 0, 0]);
        checkedWithoutPhysicalWork = true;
      }
      const submissionRef = client.newSubmission({nonce: 'installed-' + index});
      await writeFile('submission-' + index + '.json', JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
      const denied = capabilities && index === 1;
      deniedModel = denied;
      const run: Run = await client.start(selectedProgram, {submissionRef});
      await writeFile('run-' + index + '.json', JSON.stringify(run.ref), {flag: 'wx', mode: 0o600});
      if (denied) deniedRef = run.ref;
      else originalRef = run.ref;
      const wait = (): ReturnType<Run['wait']> => interruption === undefined ? run.wait() : run.wait({signal: AbortSignal.timeout(15000)});
      const waited = (adoptedRegistered ? await approveRegisteredWork(client, run, 1) : enteredCancel ? await observeEnteredCancellation({
        awaitEntry: () => awaitPeer(enteredRequest.promise, 'OriginalEnteredRequestUnavailable'),
        wait,
        record: recordEnteredCancellation,
        async cancel() {
          const before = await run.status();
          recordEnteredCancellation('status_observed');
          const cancelRef = {...run.ref, cancelId: 'entered-fixture-cancel', expectedRevision: before.control!.revision};
          const accepted = await run.cancel({cancelId: cancelRef.cancelId, expectedRevision: cancelRef.expectedRevision,
            attemptId: 'original-entered-fixture-cancel'});
          assert.equal(accepted.kind, 'accepted');
          cancellation = accepted.cancellation;
          assert.equal(cancellation.kind, 'accepted');
          assert.deepEqual(cancellation.cancelRef, cancelRef);
          recordEnteredCancellation('cancel_accepted');
          assert.deepEqual(await run.lookupCancellation(cancelRef), {kind: 'found', cancellation});
          recordEnteredCancellation('receipt_confirmed');
          await writeFile('entered-cancellation.json', JSON.stringify(cancellation), {flag: 'wx', mode: 0o600});
        },
      }) : await wait()) as Awaited<ReturnType<Run['wait']>>;
      await diagnostic.terminal(index, waited);
      originalTerminalStatus = waited.status;
      assert.equal(waited.status, missingKey || externalDuplicate || denied ? 'failed'
        : unknown ? 'needs_reconciliation' : 'succeeded');
      if (externalDuplicate) await checkExternalRejectedRun(run, waited);
      else if (denied) {
        const recorded = JSON.parse(await readFile('normal-diagnostic-before-assert.json', 'utf8'));
        assert.equal(recorded.dispatchFailures.length, 1);
        capabilityIssue = recorded.dispatchFailures[0].capabilityRefusal;
        assert.equal(capabilityIssue, 'InstalledModelStructuredModelUnsupported');
        assert.equal(work.forOriginal(deniedRef!).modelCallStarts, 0);
        assert.equal(deniedCredentialReads, 0);
        await assert.rejects(async () => (await run.result('answer')).all(), {code: 'ResultAccessDenied'});
      } else if (missingKey) {
        const recorded = JSON.parse(await readFile('normal-diagnostic-before-assert.json', 'utf8'));
        assert.equal(recorded.dispatchFailures.length, 1);
        assert.equal(recorded.dispatchFailures[0].credentialRefusal, 'ModelProjectCredentialUnavailable');
      } else if (!unknown) {
        const observed = await checkResult(run, expected, index);
        if (directHttp) directResult = observed;
      } else {
        const current = await run.status();
        assert.equal(current.status, 'needs_reconciliation');
        assert.equal(current.control!.cancellation_requested, enteredCancel);
        if (directUnknown) {
          for (let attempt = 0; peerSocketCloses === 0 && attempt < 100; attempt++) await waitFor(10);
          assert.equal(peerSocketCloses, 1);
          directPeerClosedBeforeFirstClose = true;
          await checkUnpublishedDirectResult(run, current);
        }
        if (interruption !== undefined) {
          await awaitPeer(interruptedResponse.promise, 'OriginalInterruptedPeerCloseNotObserved');
          responseClosedBeforeFirstClose = true;
          unknownControl = current.control;
          assert(Object.values(current.result_availability).every((result: {state: string}) => result.state !== 'available'));
        }
        if (timeoutMode === 'call') {
          let closeGuard;
          try {
            await Promise.race([continuousResponseClosed, new Promise((_, reject) => {
              closeGuard = setTimeout(() => reject(Error('WholeCallPeerCloseNotObserved')), 1000);
            })]);
          } finally {clearTimeout(closeGuard);}
          assert(continuousWrites >= 2 && continuousWrites < 128);
          // Observe the peer close before the fixture invokes public close or
          // closes its own server. This is not a native/remote operation ACK.
          responseClosedBeforeFirstClose = true;
        }
      }
      const lookup = await client!.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission.ref, run.ref);
    }
    assert.equal(calls, expectedSends);
    if (taskCount === 2 && !capabilities) assert.notDeepEqual(schemas[0], schemas[1]);
    if (!adoptedRegistered && usageMode !== undefined && !externalDuplicate) {
      // The optional copy must have actually completed, not merely a successful
      // Model Run or a provider spy reporting authored usage.
      assert.equal(usageCaptures, 1); assert.equal(usageAuthorizations, 1);
      assert(usageReceipt !== undefined);
      assert.deepEqual(JSON.parse(await readFile('usage-receipt.json', 'utf8')), usageReceipt);
      const captured = JSON.parse(await readFile('usage-original.json', 'utf8'));
      assert.equal(captured.observation_origin, 'reported');
      assert.match(captured.raw_response_artifact_cid, /^sha256:[0-9a-f]{64}$/u);
    }
  } else {
    const ref = JSON.parse(await readFile('run-0.json', 'utf8'));
    const run = await client.attach(ref);
    if (trackOriginal || adoptedRegistered) originalRef = ref;
    if (externalDuplicate) await checkExternalRejectedRun(run, await run.status());
    else if (mixed) {
      await checkMixedResults(run);
      assert.equal((await run.status()).status, 'succeeded');
    } else if (!unknown) {
      // The original Saved Result precedes this process's first status read.
      const expected = outcomeFailure !== undefined ? {outcome: 'failed:' + outcomeFailure, value: null}
        : {outcome: 'ok', value: {answer: true}};
      const observed = await checkResult(run, {id: 'original-text', ...expected}, 0);
      if (directHttp) directResult = observed;
      originalTerminalStatus = (await run.status()).status;
      assert.equal(originalTerminalStatus, 'succeeded');
    } else {
      // Observe the same entered original without replaying its physical Call.
      const current = await run.status();
      originalTerminalStatus = current.status;
      assert.equal(current.status, 'needs_reconciliation');
      assert.equal(current.control!.cancellation_requested, enteredCancel);
      if (directUnknown) await checkUnpublishedDirectResult(run, current);
      if (interruption !== undefined) {
        unknownControl = current.control;
        assert(Object.values(current.result_availability).every((result: {state: string}) => result.state !== 'available'));
        if (enteredCancel) {
          cancellation = JSON.parse(await readFile('entered-cancellation.json', 'utf8'));
          assert.deepEqual(await run.lookupCancellation(cancellation.cancelRef), {kind: 'found', cancellation});
        }
      }
    }
    const submissionRef = JSON.parse(await readFile('submission-0.json', 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready'); assert.deepEqual(lookup.admission.ref, ref);
    if (warmCampaign) {
      const secondRef = JSON.parse(await readFile('run-1.json', 'utf8'));
      const second = await client.attach(secondRef);
      await checkResult(second, {id: 'original-quantity', outcome: 'ok', value: {label: 'exact-label'}}, 1);
      assert.equal((await second.status()).status, 'succeeded');
      const secondSubmission = JSON.parse(await readFile('submission-1.json', 'utf8'));
      const secondLookup = await client.lookupSubmission(secondSubmission);
      assert.equal(secondLookup.kind, 'ready'); assert.deepEqual(secondLookup.admission.ref, secondRef);
    }
    if (capabilities) {
      deniedRef = JSON.parse(await readFile('run-1.json', 'utf8'));
      const denied = await client.attach(deniedRef);
      assert.equal((await denied.status()).status, 'failed');
      await assert.rejects(async () => (await denied.result('answer')).all(), {code: 'ResultAccessDenied'});
    }
    assert.equal(calls, 0); assert.equal(egressChecks, 0);
    assert.equal(usageCaptures, 0); assert.equal(usageAuthorizations, 0);
  }
} catch (cause) {failed = true;primary = cause;}
finally {
  if (client !== undefined) {
    firstClose.attempted = true;firstClose.calls++;
    recordEnteredCancellation('first_close_started');
    try {
      await client.close();firstClose.returned = true;
      recordEnteredCancellation('first_close_returned');
    }
    catch (cause) {
      recordEnteredCancellation('first_close_failed');
      firstClose.error = {name: (cause as ModelIssue | undefined)?.name, code: (cause as ModelIssue | undefined)?.code};
      if (!failed) {failed = true;primary = cause;}
    }
  }
  if (directHttp || externalDuplicate || capabilities || interruption !== undefined || httpFailure !== undefined) process.env = originalEnv;
  for (const original of routes) delete process.env[original.credentialReference];
  tls.connect = connectTls;
  if (directHttp && fresh && firstClose.returned && !failed) {
    for (let attempt = 0; peerSocketCloses === 0 && attempt < 100; attempt++) await waitFor(10);
    if (peerSocketCloses !== 1) {failed = true; primary = Error('DirectModelPeerRetirementNotObserved');}
  }
  clearInterval(pulse);
  try {server.closeAllConnections(); await new Promise<void>(resolve => server.close(resolve as (error?: Error) => void));}
  catch (cause) {cleanup.push({name: (cause as ModelIssue | undefined)?.name, code: (cause as ModelIssue | undefined)?.code});if (!failed) {failed = true;primary = cause;}}
  directDnsObserver?.disable();
  try {close = observeOwnScopedStateFds([resolve('.state')]);}
  catch (cause) {cleanup.push({name: (cause as ModelIssue | undefined)?.name, code: (cause as ModelIssue | undefined)?.code});if (!failed) {failed = true;primary = cause;}}
  const recorded = await diagnostic.finish(firstClose, close, cleanup);
  if (!recorded.complete && !failed) {failed = true;primary = Error('NormalProviderDiagnosticIncomplete');}
  if (missingKey && !failed) assert.equal((recorded.value.work as {modelCallStarts?: number}).modelCallStarts, 0);
}
if (failed) throw primary;
assert.equal(unexpectedProjectConnection, false);
assert.equal(projectTlsConnects, directHttp ? 0 : expectedSends);
if (directHttp) {
  const resolved = fresh && !directResponseLoss ? 1 : 0;
  assert.deepEqual([directDnsStarted, directDnsCompleted, peerServerName],
    [resolved, resolved, resolved === 1 ? directPeerHost : null]);
}
if (trackOriginal) {
  const observed = work.forOriginal(originalRef!);
  assert.equal(observed.complete, true);
  assert.equal(observed.modelCallStarts, fresh && !externalDuplicate ? routes.length : 0);
  assert.equal(observed.totals.modelCallStarts, observed.modelCallStarts);
  if (directHttp) {
    assert.equal(observed.sourceAcquisitionStarts, 0);
    assert.equal(observed.totals.sourceAcquisitionStarts, 0);
  }
}
if (externalDuplicate) {
  assert.equal(externalCredentialReads, 0);
  assert.equal(externalTcp, 0);
  assert.equal(usageCaptures, 0);
  assert.equal(usageAuthorizations, 0);
  await assert.rejects(access('usage-original.json'), {code: 'ENOENT'});
}
assert.equal(close!.aliveAfterClose, true); assert.equal(close!.scopedStateFd0, true);
await assertPublicationOwnerAvailable();
if (assertLegacyModelOpens !== undefined) {
  assertLegacyModelOpens();
  await assertNoLegacyModelDatabases();
}
const combined = directHttp ? readCombinedModelJournal(originalRef!, directUnknown ? 'EnteredUnknown' : directCompleteRefusal ? 'SavedFailure' : 'SavedSuccess')
  : undefined;
const directJournal = combined?.journal;
let directRaw, directRawAbsent;
if (directJournal !== undefined) {
  if (fresh) assert.deepEqual([resourceCutBeforeSend?.runId, resourceCutBeforeSend?.scopeCid],
    [directJournal.runId, directJournal.scopeCid]);
  else assert.equal(resourceCutBeforeSend, undefined);
  const root = realpathSync('.state');
  directRaw = await closedModelRawEvidence({
    publication: resolve(root, 'publication'), keyPath: resolve(root, 'checkpoints/private-evidence.key'),
    storeAuthorityCid: combined!.storeAuthorityCid, definitionCid: originalRef!.runDefinitionCid,
    ...directJournal, expectMissing: directResponseLoss,
  } as unknown as RawEvidenceInput);
  if (directResponseLoss) {
    assert.equal(directRaw, undefined);
    directRawAbsent = true;
  } else {
    assert.equal(directRaw!.transportEof, true);
    assert.equal(directRaw!.httpStatus, httpStatus);
    if (fresh) {
      assert.equal(directRaw!.contentCid, originalDirectResponseCid);
      if (!directCompleteRefusal) assert.equal(directRaw!.descriptorCid, originalRawArtifactCid);
    }
  }
}
if (directJournal !== undefined) assert.equal(observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0, true);
const capabilityJournal = capabilities ? {supported: readSelectedModelJournal(originalRef!, 'saved'),
  ...(deniedRef === undefined ? {} : {refused: readSelectedModelJournal(deniedRef, 'refused')})} : undefined;
if (retainedUnbound) {
  assert.deepEqual(capabilityJournal!.supported, savedAdmissionBefore);
  verifyFixtureCombinedModelInputStillAbsent(originalRef!, missingBinding!);
}
const unknownJournal = interruption === undefined ? undefined : readSelectedModelJournal(originalRef!, 'unknown');
if (interruption !== undefined) {
  assert.equal(trackedCredentialReads, fresh ? 1 : 0);
  assert.equal(usageAuthorizations, 0);
  assert.equal(usageCaptures, 0);
}
const failureJournal = httpFailure === undefined || directHttp ? undefined : readSelectedModelJournal(originalRef!, 'failed');
if (httpFailure !== undefined && !directHttp) {
  assert.equal(trackedCredentialReads, fresh ? 1 : 0);
  assert.equal(completedHttpFailures, fresh ? 1 : 0);
}
if (directCompleteRefusal) {
  assert.equal(usageAuthorizations, 0);
  assert.equal(usageCaptures, 0);
  await assert.rejects(access('usage-receipt.json'), {code: 'ENOENT'});
}
const evidenceObserver = adoptedRegistered
  ? (await import('./adopted-registered-model-evidence.fixture.mjs')).adoptedRegisteredEvidence
  : undefined;
const warmOriginals = adoptedRegistered && warmCampaign ? await Promise.all([0, 1].map(async index => {
  const ref: RunRef = JSON.parse(await readFile('run-' + index + '.json', 'utf8'));
  const [entry, ...remaining] = evidenceObserver!(resolve('.state'), ref.runDefinitionCid);
  assert(entry !== undefined && remaining.length === 0 && 'contentCid' in entry);
  if (fresh) {
    const response = receivedBodies.find(value => value.index === index);
    assert.deepEqual([entry.providerId, entry.contentCid], [response?.provider, response?.cid]);
  }
  return {runDefinitionCid: ref.runDefinitionCid, evidence: entry};
})) : undefined;
const registeredEvidence = evidenceObserver === undefined || warmCampaign ? undefined
  : evidenceObserver(resolve('.state'), originalRef!.runDefinitionCid, failedAnswer !== undefined);
if (warmOriginals !== undefined) {
  if (fresh) await writeFile('warm-originals.json', JSON.stringify(warmOriginals), {flag: 'wx', mode: 0o600});
  else assert.deepEqual(warmOriginals, JSON.parse(await readFile('warm-originals.json', 'utf8')));
}
if (registeredEvidence !== undefined) {
  assert.equal(registeredEvidence.length, externalDuplicate ? 0 : routes.length);
  if (fresh) {
    if (failedAnswer === undefined) {
      const originalBodies = registeredEvidence.map(value => {
        assert('contentCid' in value);
        return [value.providerId, value.contentCid] as const;
      });
      assert.deepEqual(new Map(originalBodies), new Map(receivedBodies.map(({provider, cid}) => [provider, cid])));
    }
    await writeFile('registered-evidence.json', JSON.stringify(registeredEvidence), {flag: 'wx', mode: 0o600});
  } else {
    assert.deepEqual(registeredEvidence, JSON.parse(await readFile('registered-evidence.json', 'utf8')));
  }
}
console.log(JSON.stringify({phase, calls, firstCloseReturned: true, aliveScopedFD0: true,
  ...(directHttp ? {} : {registeredSdk: true, projectTlsConnects, projectCredential: true}),
  ...(capabilities ? {capabilityRoutes: [selectedRoute.selector, deniedAlias], capabilityCredentialReads,
    deniedCredentialReads, capabilityJournal,
    ...(capabilityIssue === undefined ? {} : {capabilityIssue}),
    ...(deniedRef === undefined ? {} : {deniedRunDefinitionCid: deniedRef.runDefinitionCid,
      deniedModelStarts: work.forOriginal(deniedRef).modelCallStarts}),
    ...(changedIssue === undefined ? {} : {changedIssue, changedReason, historicalSavedAfterChange})} : {}),
  ...(retainedUnbound ? {missingBindingEvidence: missingBinding!, savedEgressChecks} : {}),
  ...(mixed ? {mixedProviders: routes.map(original => original.providerId),
    dispatchedProviders: [...dispatchedProviders].sort()} : {}),
  ...(warmOriginals === undefined ? {} : {warmOriginals}),
  ...(registeredEvidence === undefined ? {} : {registeredEvidence, originalModelStarts: fresh ? registeredEvidence.length : 0,
    originalRunDefinitionCid: originalRef!.runDefinitionCid}),
  ...(trackOriginal ? {originalModelStarts: work.forOriginal(originalRef!).modelCallStarts,
    originalRunDefinitionCid: originalRef!.runDefinitionCid} : {}),
  ...(directHttp ? {directHttp, peerTcpAccepts, peerTlsHandshakes, peerSocketCloses, modelCredentialReads,
    directDnsStarted, directDnsCompleted, peerServerName, originalTerminalStatus, directJournal, directDependencyClosure,
    ...(directRaw === undefined ? {} : {directRaw}),
    ...(directRawAbsent === undefined ? {} : {directRawAbsent}),
    ...(directResult === undefined ? {} : {directResult}),
    ...(directResultRefusal === undefined ? {} : {directResultRefusal}),
    ...(directPeerClosedBeforeFirstClose === undefined ? {} : {directPeerClosedBeforeFirstClose}),
    ...(directCompleteRefusal ? {usageCaptures} : {}),
    originalAuthorityScopeCid: originalRef!.authorityScopeCid,
    ...(fresh ? {checkedWithoutPhysicalWork} : {}),
    ...(originalRawArtifactCid === undefined ? {} : {originalRawArtifactCid})} : {}),
  ...(usageMode === 'reported' || failedAnswer !== undefined ? {maxCalls: Number(maxCalls)} : {}),
  ...(external ? {externalAdapterCid: modelSdkRegistrations[0].adapter.cid,
    externalLockCid: modelSdkRegistrations[0].lock.cid} : {}),
  ...(outcomeFailure === undefined ? {} : {terminalFailure: outcomeFailure}),
  ...(httpFailure === undefined ? {} : {pid: process.pid, httpStatus, failureJournal,
    completedHttpFailures, failureCredentialReads: trackedCredentialReads}),
  ...(externalDuplicate ? {externalTerminal, externalResultIssue, externalTcp, externalCredentialReads,
    interceptedFetches: duplicateObservation!.attempts, additionalIssue: duplicateObservation!.additionalIssue,
    usageCaptures, usageAuthorizations} : {}),
  ...(changedRoute || retainedUnbound ? {egressChecks} : phase === 'cold' ? {egressChecks,
    ...(externalDuplicate ? {originalFailureObserved: true}
      : !unknown ? {originalSavedFirst: true} : {originalUnknown: true, zeroResend: true})}
    : {tasks: taskCount, requests: externalDuplicate ? 0 : capabilities ? 1 : taskCount, ...(missingKey ? {credentialRefused: true} : {}),
      ...(usageMode === undefined ? {} : {usageMode, usageCaptures})}),
  ...(interruption === undefined ? {} : {pid: process.pid, interruption, interruptionCredentialReads: trackedCredentialReads, unknownJournal, unknownControl,
    ...(fresh ? {responseClosedBeforeFirstClose} : {}), ...(cancellation === undefined ? {} : {cancellation})}),
  ...(timeoutMode === undefined ? {} : {timeoutMode, preserveOriginalState: true}),
  ...(timeoutMode === 'call' && fresh ? {continuousWrites, responseClosedBeforeFirstClose} : {}),
  node: process.versions.node, platform: process.platform, arch: process.arch}));
