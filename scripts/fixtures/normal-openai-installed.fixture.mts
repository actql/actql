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
import {isAbsolute, relative, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import tls, {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {observeOwnScopedStateFds} from './conformance.mjs';
import {installedDirectDependencyClosure, directProviderRefusalBody} from './direct-model-physical.fixture.mjs';
import {closedModelRawEvidence, normalProviderDiagnostics, observeEnteredCancellation} from './normal-provider-diagnostics.fixture.mjs';
import {assertNoLegacyModelDatabases, modelJournalPath, observeLegacyModelDatabaseOpens, readCombinedModelJournal, assertSingleModelAdmission, readConfirmedModelResourceCut,
  failedProviderObservation, omitFixtureCombinedModelInput, verifyFixtureCombinedModelInputStillAbsent}
  from './model-resource-cut.fixture.mjs';

async function assertPublicationOwnerAvailable() {
  const reopened = await open({stateDir: adoptedState});
  await reopened.close();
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
type RegisteringContext = {registeredSdkSelected(id: string): boolean};
const [phase, adoptedProvisioner, sourceSha] = process.argv.slice(2);
const adoptedRegistered = adoptedProvisioner !== undefined;
assert.ok(adoptedRegistered && sourceSha, 'Select a Native-adopted registered Model');
assert(['warm', 'cold', 'missing-key', 'project-key', 'rate-limit', 'usage-reported', 'usage-zero', 'usage-absent',
  'timeout-headers', 'timeout-body', 'timeout-call', 'registered-project', 'registered-too-late', 'registered-invalid',
  'registered-foreign-model', 'registered-missing-routes', 'registered-capabilities', 'changed-route', 'retained-unbound',
  'registered-openai-responses-over-limit', 'registered-response-loss', 'registered-entered-cancel',
  'registered-credential-reference', 'registered-credential-header', 'registered-anthropic',
  'registered-google', 'registered-mixed', 'registered-mistral', 'registered-openai-responses',
  'registered-external', 'registered-external-double', 'registered-length', 'registered-refusal',
  'registered-malformed-complete', 'registered-type-invalid', 'registered-http-401', 'registered-http-503',
  'registered-openai-filter', 'registered-google-recitation', 'registered-google-blocklist'].includes(phase));
const changedRoute = phase === 'changed-route';
const retainedUnbound = phase === 'retained-unbound';
const fresh = phase !== 'cold' && !changedRoute && !retainedUnbound;
const savedSelection = fresh ? undefined : JSON.parse(await readFile('case-profile.fixture.json', 'utf8'));
const directHttp = !fresh && savedSelection.directHttp === true;
assert.equal(directHttp, false, 'Use the adopted direct Model fixture for direct HTTP');
const directResponseLoss = fresh ? phase.startsWith('direct-') && phase.endsWith('-response-loss') : savedSelection.directResponseLoss === true;
const directCompleteRefusal = fresh ? phase.startsWith('direct-') &&
  (phase.endsWith('-complete-refusal') || phase.endsWith('-rate-limit')) : savedSelection.directCompleteRefusal === true;
const directUnknown = directResponseLoss;
assert(!directUnknown || directHttp);
const directPeerHost = directResponseLoss ? '127.0.0.1' : 'localhost';
const missingKey = fresh ? phase === 'missing-key' : savedSelection.missingKey === true;
const credentialMismatch = phase.startsWith('registered-credential-');
const startupRefusal = phase === 'registered-invalid' || phase === 'registered-too-late';
const warmCampaign = fresh ? phase === 'warm' : savedSelection.warmCampaign === true;
const adoptedState = phase === 'registered-too-late' ? '.initial-state' : '.state';
const foreignBindingRefusal = phase === 'registered-foreign-model';
const missingRoutesRefusal = phase === 'registered-missing-routes';
const bindingRefusal = foreignBindingRefusal || missingRoutesRefusal;
const responsesOverLimit = fresh ? phase === 'registered-openai-responses-over-limit' : savedSelection.responsesOverLimit === true;
const modules = resolve(realpathSync(process.cwd()), 'node_modules');
assert.equal(realpathSync(modules), modules, 'The fresh node_modules must not redirect to another installation');
const providerPackage = directHttp ? '@actql/local-node' : '@actql/provider-ai-sdk';
const publicModules = new Map(['@actql/node', '@actql/sdk', providerPackage, '@actql/local-node/observation']
  .map(name => [name, import.meta.resolve(name)]));
const standaloneProviderPackages = ['@actql/provider-ai-sdk', 'ai', '@ai-sdk/openai'];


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
const {getSubmissionAttempt, getSubmissionOutcome}: Pick<SdkEntry,'getSubmissionAttempt' | 'getSubmissionOutcome'> = await import(publicModules.get('@actql/sdk')!);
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
  ...(missingKey ? {missingKey: true} : {}),
  ...(warmCampaign ? {warmCampaign: true} : {}),
  ...(responsesOverLimit ? {responsesOverLimit: true} : {}),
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
const registeredHttpFailure = httpFailure === undefined || directHttp ? undefined : {
  status: httpStatus, responseBody: httpStatus === 429 ? '{"error":{"code":"rate_limit"}}'
    : '{"error":{"message":"authored provider refusal","type":"fixture_error","code":"fixture_error"}}',
};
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
// Adopted runs below require the original closed Journal attempts and Raw
// responses. The Node observer belongs to the old execution path.
const diagnostic = normalProviderDiagnostics({phase, ...(adoptedRegistered ? {} : {work}), write: writeFile});
assert.deepEqual(Object.keys(selection).sort(),
  [...(selectedAnswerFault === undefined ? [] : ['answerFault']), ...(capabilities ? ['capabilities'] : []),
    ...(directCompleteRefusal ? ['directCompleteRefusal'] : []),
    ...(directHttp ? ['directHttp', 'directResponseLoss'] : []), ...(externalDuplicate ? ['externalDuplicate'] : []), 'httpStatus',
    ...(interruption === undefined ? [] : ['interruption']), ...(missingKey ? ['missingKey'] : []),
    ...(selection.provider === undefined ? [] : ['provider']), ...(responsesOverLimit ? ['responsesOverLimit'] : []),
    ...(selectedSafetyFinish === undefined ? [] : ['safetyFinish']),
    ...(failedAnswer === undefined ? [] : ['terminalFailure']), 'timeout', 'usage', ...(warmCampaign ? ['warmCampaign'] : [])]);
assert([null, 'reported', 'zero', 'absent'].includes(selection.usage));
assert([null, 'headers', 'body', 'call'].includes(selection.timeout));
assert(selection.usage === null || selection.timeout === null);
const usageMode = selection.usage ?? undefined, timeoutMode = selection.timeout ?? undefined;
const registeredUnknown = timeoutMode !== undefined || interruption !== undefined;
const unknown = directUnknown || registeredUnknown;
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
      structuredCapability: Object.freeze({operation: 'structured_generate', adapter: 'supported',
        model: changedRoute ? 'unsupported' : 'supported'}),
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
    ['second.json', responsesOverLimit ? {task: 'model-task:second', instructions: 'Return the exact boolean.',
      input: {text: 'string'}, output: {answer: 'boolean'}, limits: {max_items: 2, max_output_tokens: 100}}
      : {task: 'model-task:second', instructions: 'Return the exact label.',
      ...(mixed ? {model: {provider: routes[1].providerId, name: routes[1].selector}}
        : capabilities ? {model: {provider: selectedRoute.providerId, name: deniedAlias}} : {}),
      input: {quantity: 'number'}, output: {label: 'string'}, limits: {max_items: 2, max_output_tokens: 100}}],
  ] as const) await put(path, JSON.stringify(task));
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
let calls = 0, projectTlsConnects = 0, unexpectedProjectConnection = false;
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
    response.end(registeredHttpFailure!.responseBody);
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
if (directHttp || startupRefusal || responsesOverLimit) {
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
const providerOptions = {
  generation: {temperature: 0, topP: 1, maxOutputTokens: 100},
  transportTimeouts,
  budget: {maxCalls, maxRows: 2, maxTokens: 1000n, maxCostUnits: 100000n,
    maxDurationMs: BigInt(phaseTimeoutMs)}};
const fixtureHandling = {schema: 'actql.contract/0.1', id: 'registered-sdk-fixture-policy',
  version: '1', kind: 'request_data_handling',
  body: {accepted_classifications: ['public'], allowed_regions: ['global'],
    retention: 'provider_contract', training_use: 'forbidden'},
  cid: 'sha256:45514e22d8ea4714fb2d6a4bfac3a963f51fd8ef0b5c5e12229f053b9f8955aa'};
const dataHandlingContractWire = JSON.stringify(fixtureHandling);
const responsesSampling = Object.freeze({temperature: 0.25, topP: 0.5});
let registrationCalls = 0;
async function registerSdkProviders(runtime: unknown, context: RegisteringContext) {
  registrationCalls++;
  for (const original of routes) assert.equal(context.registeredSdkSelected(original.providerId), true);
  const provider: typeof import('../../packages/provider-ai-sdk/index.d.ts') = await import(providerModule!);
  assert.deepEqual(Object.keys(provider).sort(), ['createRegisteredSdkProvider', 'createRegisteredSdkProviders']);
  if (!mixed) {
    const register = provider.createRegisteredSdkProvider({...providerOptions, providerId: selectedRoute.providerId,
      ...(responses ? {modelGeneration: Object.freeze([Object.freeze({selector: selectedRoute.selector,
        ...responsesSampling, maxOutputTokens: 80, taskMaxOutputTokens: 100})])} : {}),
      dataHandlingContractWire});
    return register(runtime, context);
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
let originalRef: RunRef | undefined, originalTerminalStatus;
let credentialTerminal: ReturnType<typeof checkMissingKeyTerminal> | undefined;

function checkMissingKeyTerminal(state: Awaited<ReturnType<Run['status']>>) {
  assert.equal(state.status, 'failed');
  assert.equal(state.terminal_error?.code, 'ACTQL_E_CREDENTIAL_UNAVAILABLE');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.deepEqual([calls, projectTlsConnects], [0, 0]);
  return {status: state.status, code: state.terminal_error.code,
    physicalStop: state.control.physical_stop, resultAvailable: state.result_available};
}
let directResult, directResultRefusal, directPeerClosedBeforeFirstClose;
async function checkUnpublishedDirectResult(run: Run, state: Awaited<ReturnType<Run['status']>>) {
  assert.equal(state.result_available, false);
  await assert.rejects(async () => (await run.result('answer')).all(), error => {
    assert.equal((error as ModelIssue).code, 'ResultAccessDenied');
    directResultRefusal = (error as ModelIssue).code;
    return true;
  });
}
const usageCaptures = 0, usageAuthorizations = 0;
let checkedWithoutPhysicalWork = false;
let capabilityPhysicalStarts = 0;
const capabilityCheckAuthorization = {observe(event: string) {
  if (event === 'physical_start_reserved') capabilityPhysicalStarts++;
}};
const openOptions = {stateDir: '.state',
  installation: {llm: {transport: registerSdkProviders}, modelSdkRegistrations,
    ...(capabilities ? {authorization: capabilityCheckAuthorization} :
      fresh && registeredUnknown ? {authorization: {observe: diagnostic.observeWait}} : {})}} satisfies OpenOptions;
if (adoptedRegistered && fresh) {
  const taskRoutes = warmCampaign || capabilities || responsesOverLimit ? [selectedRoute, selectedRoute] : routes;
  const tasks = await Promise.all(taskRoutes.map(async (route, index) => {
    const expected = await readFile(index === 0 ? 'first.json' : 'second.json', 'utf8');
    const document = JSON.parse(expected);
    const registered = modelSdkRegistrations[route.index];
    assert.deepEqual(registered.routes.map(item => item.selector),
      capabilities ? [route.selector, deniedAlias] : [route.selector]);
    const selector = document.model?.name ?? route.selector;
    const selected = registered.routes.find(candidate => candidate.selector === selector);
    assert.equal(registered.providerId, document.model?.provider ?? route.providerId);
    assert(selected);
    return {task: document.task, provider: registered.providerId, selector,
      providerKind: route.name, credential: route.credentialReference, endpoint: selected.endpoint,
      apiMode: route.apiMode, ...(route.apiMode === 'responses' ? {sampling: responsesSampling} : {}),
      maxOutputTokens: document.limits.max_output_tokens,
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
  return checked;
}

async function checkRegisteredCapability(client: Client, selected: Parameters<Client['check']>[0], available: boolean) {
  const journal = new DatabaseSync(modelJournalPath, {readOnly: true});
  const runHeads = journal.prepare(`SELECT record_key, revision FROM actql_records
    WHERE namespace = 'client_runs' ORDER BY record_key`);
  const counts = () => ({physicalStarts: capabilityPhysicalStarts, credentialReads: capabilityCredentialReads,
    tlsConnects: projectTlsConnects, calls, registrations: registrationCalls});
  try {
    const before = runHeads.all();
    const previousIo = counts();
    const previousModel = await startupModelJournalCounts();
    const checked = await checkRegisteredProgram(client, selected);
    assert(checked.outcome === 'completed' && 'report' in checked);
    assert.deepEqual(checked.report.runnable, available
      ? {verdict: 'yes', reasons: []}
      : {verdict: 'no', reasons: [{code: 'implementation_limit'}]});
    assert.deepEqual(runHeads.all(), before);
    assert.deepEqual(await startupModelJournalCounts(), previousModel);
    assert.deepEqual(counts(), previousIo);
    return {verdict: checked.report.verdict, runnable: checked.report.runnable,
      addedRuns: 0, physicalStarts: 0, credentialReads: 0, tlsConnects: 0, calls: 0, registrations: 0};
  } finally {journal.close();}
}

let registeredCapabilityCheck: Awaited<ReturnType<typeof checkRegisteredCapability>> | undefined;
let unsupportedCapabilityCheck: Awaited<ReturnType<typeof checkRegisteredCapability>> | undefined;

async function approveRegisteredWork(client: Client, run: Run, count: number,
  observeEntry?: (signal: AbortSignal) => ReturnType<Run['wait']>) {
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
    // The signed resolution can drive the original Work before its reply.
    // Observe the actual provider entry while that resolution is in flight.
    const [approval, entered] = await Promise.all([
      client.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {keyId, reviewerId, sign: bytes => sign(null, bytes, key)}}),
      index === count - 1 ? observeEntry?.(signal) : undefined,
    ]);
    assert.deepEqual(approval.results.map(item => item.status), ['committed']);
    assert.equal(approval.signed.length, 1);
    const signed = JSON.parse(approval.signed[0].resolutionWire);
    assert.deepEqual([signed.checkpoint_id, signed.checkpoint_cid, signed.run_definition_cid, signed.run_id],
      [id, checkpoint.checkpointCid, run.ref.runDefinitionCid, checkpoint.subject.runId]);
    if (entered !== undefined) return entered;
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
if (credentialMismatch || bindingRefusal) {
  const env = process.env, connect = tls.connect;
  let credentialReads = 0, tlsAttempts = 0, peerConnections = 0;
  const rejected = bindingRefusal ? 'InvalidInstalledModelSdkInstallation'
    : 'RegisteredSdkCredentialMismatch';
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
    // The installed SDK has one route table. A selector cannot name both
    // the original model and a different one. Keep the adopted input intact.
    const options = bindingRefusal ? {
      ...openOptions,
      installation: {
        ...openOptions.installation,
        modelSdkRegistrations: Object.freeze(modelSdkRegistrations.map(original => {
          const routes = missingRoutesRefusal ? [] : [
            ...original.routes, Object.freeze({...original.routes[0], modelId: 'foreign-fixture-model'}),
          ];
          return Object.freeze({...original, routes: Object.freeze(routes)});
        })),
      },
    } : openOptions;
    const opening = await open(options).then((client: Client) => ({client}), (error: ModelIssue) => ({error}));
    if ('client' in opening) {
      await opening.client.close();
      assert.fail('Expected Host preparation to reject before returning a client');
    }
    assert.equal(opening.error?.code, rejected);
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
    assert.equal(registrationCalls, 0);
    assert.equal(usageAuthorizations, 0);
    await assertPublicationOwnerAvailable();
  }
  console.log(JSON.stringify({phase, rejected, credentialReads, tlsAttempts, peerConnections, calls,
    modelStarts, ...journal, aliveScopedFD0, usageCaptures,
    ...(bindingRefusal ? {pid: process.pid, usageAuthorizations, registrationCalls} : {})}));
  process.exit(0);
}
let client: Client | undefined, primary, failed = false;
const originalEnv = process.env;
let externalCredentialReads = 0, trackedCredentialReads = 0, duplicateObservation, externalTerminal;
let cancellation, unknownControl;
let deniedSubmission, replayedSubmissionRef, changedIssue, changedReason, historicalSavedAfterChange;
let missingBinding, savedAdmissionBefore: {providerBindingCid: string} | undefined;
const enteredBefore = retainedUnbound || registeredUnknown || responsesOverLimit ? await startupModelJournalCounts() : undefined;
const registeredBinding = capabilities || registeredUnknown
  ? (await import('./adopted-registered-model-evidence.fixture.mjs')).adoptedProviderBinding : undefined;
function readSelectedModelJournal(ref: RunRef, expected: 'saved' | 'unknown') {
  assert(registeredBinding);
  const binding = (scope: Uint8Array, slot: string) => (retainedUnbound ? savedAdmissionBefore?.providerBindingCid : undefined) ??
    registeredBinding(resolve('.state'), ref.runDefinitionCid, scope, slot);
  if (expected === 'unknown') {
    const {journal: {scopeCid, slotCid, attemptCid, state}, providerBindingCid, stoppedEvidence} =
      readCombinedModelJournal(ref, 'EnteredUnknown', true, binding);
    for (const cid of [scopeCid, slotCid, attemptCid, providerBindingCid]) assert.match(cid, /^sha256:[0-9a-f]{64}$/u);
    return {scopeCid, slotCid, attemptCid, providerBindingCid, state, settled: false, evidence: stoppedEvidence};
  }
  const {providerBindingCid, journal: {attemptCid}, entrySha256, settlementSha256}
    = readCombinedModelJournal(ref, 'SavedSuccess', false, binding);
  return {providerBindingCid, savedAttempts: 1, attemptCid, entrySha256, settlementSha256};
}
let refusedWork;
let deniedModel = responsesOverLimit, capabilityCredentialReads = 0, deniedCredentialReads = 0;
let externalResultIssue;
async function checkExternalRejectedRun(run: Run, status: Awaited<ReturnType<Run['status']>>) {
  assert.equal(status.status, 'failed');
  assert.equal(status.result_available, false);
  assert.equal(status.control?.physical_stop, 'confirmed');
  assert.equal(status.terminal_error?.code, 'ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE');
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
  if (externalDuplicate || capabilities || responsesOverLimit || registeredUnknown || httpFailure !== undefined) process.env = new Proxy(originalEnv, {get(target, name, receiver) {
    if (name === credentialReference) {
      if (externalDuplicate) externalCredentialReads++;
      if (capabilities) capabilityCredentialReads++;
      if (registeredUnknown || httpFailure !== undefined) trackedCredentialReads++;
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
  if (changedRoute || retainedUnbound) {
    originalRef = JSON.parse(await readFile('run-0.json', 'utf8'));
    await assertPublicationOwnerAvailable();
    savedAdmissionBefore = readSelectedModelJournal(originalRef!, 'saved');
  }
  client = await open(openOptions);
  if (responsesOverLimit) {
    // Keep one adopted Host open across both Tasks. Only the first declaration
    // exceeds the selected Responses route's independent 100-token ceiling.
    if (fresh) {
      const submissionRef = client.newSubmission({nonce: 'responses-over-limit'});
      await assert.rejects(client.run(program('model-task:first', 'text', 'first', 'string'), {submissionRef}), error => {
        assert.equal((error as ModelIssue).code, 'SubmissionPreparationFailed');
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'preparation_failed');
        assert.deepEqual(outcome.submissionRef, submissionRef);
        assert.equal(outcome.problem.code, 'ClientProgramInvalidInput');
        assert(!Object.hasOwn(outcome, 'admission'));
        deniedSubmission = outcome;
        return true;
      });
      assert(deniedSubmission);
      await writeFile('limit-refusal.json', JSON.stringify(deniedSubmission), {flag: 'wx', mode: 0o600});
    }
    const expected = deniedSubmission ?? JSON.parse(await readFile('limit-refusal.json', 'utf8'));
    const found = await client.lookupSubmission(expected.submissionRef);
    assert.equal(found.kind, 'preparation_failed');
    assert.deepEqual(found.submissionRef, expected.submissionRef);
    assert.equal(found.intentCid, expected.intentCid);
    assert.deepEqual(found.problem, expected.problem);
    assert(!Object.hasOwn(found, 'admission'));
    deniedSubmission = found;
    const counts = await startupModelJournalCounts();
    // On cold lookup the other Task already owns one scope and one attempt.
    assert.deepEqual(counts, {modelScopes: fresh ? 0 : 1, modelAttempts: fresh ? 0 : 1});
    refusedWork = {modelStarts: work.snapshot().modelCallStarts, credentialReads: deniedCredentialReads, tlsAttempts: projectTlsConnects,
      peerConnections: peerTcpAccepts, calls, modelScopes: counts.modelScopes - enteredBefore!.modelScopes,
      modelAttempts: counts.modelAttempts - enteredBefore!.modelAttempts, usageCaptures};
    assert.deepEqual(refusedWork, {modelStarts: 0, credentialReads: 0, tlsAttempts: 0, peerConnections: 0, calls: 0,
      modelScopes: 0, modelAttempts: 0, usageCaptures: 0});
    assert.equal(unexpectedProjectConnection, false);
    deniedModel = false;
  }
  if (retainedUnbound) missingBinding = omitFixtureCombinedModelInput(originalRef!);
  if (fresh && !missingKey) {
    for (const original of routes) process.env[original.credentialReference] = credentialValue(original);
  }
  if (fresh && mixed) {
    const submissionRef = client.newSubmission({nonce: 'installed-two-providers'});
    await writeFile('submission-0.json', JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
    const selectedProgram = mixedProgram();
    if (adoptedRegistered) await checkRegisteredProgram(client, selectedProgram);
    const run = await client.run(selectedProgram, {submissionRef});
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
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual(lookup.admission.ref, ref);
      await checkResult(await client!.attach(ref),
        {id: 'original-text', outcome: 'ok', value: {answer: true}}, 0);
      return lookup;
    };
    const selected = program('model-task:first', 'text', 'first', 'string');
    const baseline = retainedUnbound ? await readOriginal() : undefined;
    const replay = await client.run(selected, {submissionRef});
    assert.deepEqual(replay.ref, ref);
    replayedSubmissionRef = submissionRef;
    await checkResult(replay, {id: 'original-text', outcome: 'ok', value: {answer: true}}, 0);
    if (changedRoute) {
      // Only a new submission selects the replacement route.
      const next = client.newSubmission({nonce: 'changed-provider'});
      assert.notDeepEqual(next, submissionRef);
      deniedModel = true;
      await assert.rejects(client.run(selected, {submissionRef: next}), error => {
        changedIssue = (error as ModelIssue).code;
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'preparation_failed');
        assert.deepEqual(outcome.submissionRef, next);
        changedReason = outcome.problem.code;
        deniedSubmission = outcome;
        return changedIssue === 'SubmissionPreparationFailed' && changedReason === 'InstalledModelStructuredModelUnsupported';
      });
      const refusal = await client.lookupSubmission(next);
      assert.equal(refusal.kind, 'preparation_failed');
      assert.deepEqual(refusal.submissionRef, next);
      assert.deepEqual(refusal.problem, deniedSubmission!.problem);
      assert.equal(refusal.intentCid, deniedSubmission!.intentCid);
      await readOriginal();
    } else {
      // A published Run needs no new execution. Its original intent still binds the ref.
      assert(baseline);
      const before = await replay.status();
      assert.equal(before.status, 'succeeded');
      assert.equal(before.control?.physical_stop, 'confirmed');
      const other = program('model-task:first', 'text', 'different', 'string');
      await assert.rejects(client.run(other, {submissionRef}), error => {
        changedIssue = (error as ModelIssue).code;
        const attempt = getSubmissionAttempt(error);
        assert.equal(attempt?.kind, 'conflict');
        assert('submissionRef' in attempt);
        changedReason = attempt.reason;
        assert.deepEqual(attempt.submissionRef, submissionRef);
        assert.notEqual(attempt.intentCid, baseline.intentCid);
        return changedIssue === 'SubmissionConflict' && changedReason === 'intent';
      });
      assert.deepEqual(await readOriginal(), baseline);
      assert.deepEqual((await replay.status()).control, before.control);
      assert.deepEqual([unexpectedProjectConnection, peerTcpAccepts], [false, 0]);
    }
    historicalSavedAfterChange = true;
    assert.equal(calls, 0);
  } else if (fresh) {
    const cases: [number, Parameters<typeof program>, {id: string;outcome: string;value: object|null}][] = [
      [0, [responsesOverLimit ? 'model-task:second' : 'model-task:first', 'text', 'first', 'string'], {id: 'original-text', outcome: 'ok', value: {answer: true}}],
      [1, ['model-task:second', 'quantity', 7, 'number'], {id: 'original-quantity', outcome: 'ok', value: {label: 'exact-label'}}],
    ];
    cases.length = taskCount;
    if (outcomeFailure !== undefined) cases[0][2] = {id: 'original-text', outcome: 'failed:' + outcomeFailure, value: null};
    for (const [index, args, expected] of cases) {
      const selectedProgram = program(...args);
      if (capabilities) {
        if (index === 0) registeredCapabilityCheck = await checkRegisteredCapability(client, selectedProgram, true);
        else unsupportedCapabilityCheck = await checkRegisteredCapability(client, selectedProgram, false);
      } else if (adoptedRegistered) await checkRegisteredProgram(client, selectedProgram);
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
      if (denied) {
        await assert.rejects(client.run(selectedProgram, {submissionRef}), error => {
          assert.equal((error as ModelIssue).code, 'SubmissionPreparationFailed');
          const outcome = getSubmissionOutcome(error);
          assert.equal(outcome?.kind, 'preparation_failed');
          assert.deepEqual(outcome.submissionRef, submissionRef);
          assert.equal(outcome.problem.code, 'InstalledModelStructuredModelUnsupported');
          assert(!Object.hasOwn(outcome, 'admission'));
          deniedSubmission = outcome;
          return true;
        });
        assert(deniedSubmission);
        await writeFile('unsupported.json', JSON.stringify(deniedSubmission), {flag: 'wx', mode: 0o600});
        continue;
      }
      const run: Run = await client.run(selectedProgram, {submissionRef});
      await writeFile('run-' + index + '.json', JSON.stringify(run.ref), {flag: 'wx', mode: 0o600});
      originalRef = run.ref;
      // A second provider request is refused during preparation, before a review can exist.
      const waited: Awaited<ReturnType<Run['wait']>> = externalDuplicate
        ? await run.wait({signal: AbortSignal.timeout(15000)})
        : await approveRegisteredWork(client, run, 1, enteredCancel ? signal => observeEnteredCancellation({
        awaitEntry: () => awaitPeer(enteredRequest.promise, 'OriginalEnteredRequestUnavailable'),
        wait: () => run.wait({until: 'terminal', signal}),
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
      }) : undefined);
      await diagnostic.terminal(index, waited);
      originalTerminalStatus = waited.status;
      assert.equal(waited.status, missingKey || externalDuplicate ? 'failed'
        : unknown ? 'needs_reconciliation' : 'succeeded');
      if (externalDuplicate) await checkExternalRejectedRun(run, waited);
      else if (missingKey) {
        credentialTerminal = checkMissingKeyTerminal(waited);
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
        }
        if (registeredUnknown) {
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
  } else {
    const ref = JSON.parse(await readFile('run-0.json', 'utf8'));
    const run = await client.attach(ref);
    if (trackOriginal || adoptedRegistered) originalRef = ref;
    if (missingKey) {
      assert.deepEqual(run.ref, ref);
      credentialTerminal = checkMissingKeyTerminal(await run.status());
    } else if (externalDuplicate) await checkExternalRejectedRun(run, await run.status());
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
      if (registeredUnknown) {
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
    if (missingKey) assert.deepEqual(lookup.submissionRef, submissionRef);
    if (warmCampaign) {
      const secondRef = JSON.parse(await readFile('run-1.json', 'utf8'));
      const second = await client.attach(secondRef);
      await checkResult(second, {id: 'original-quantity', outcome: 'ok', value: {label: 'exact-label'}}, 1);
      assert.equal((await second.status()).status, 'succeeded');
      const secondSubmission = JSON.parse(await readFile('submission-1.json', 'utf8'));
      const secondLookup = await client.lookupSubmission(secondSubmission);
      assert.equal(secondLookup.kind, 'ready'); assert.deepEqual(secondLookup.admission.ref, secondRef);
    }
    assert.equal(calls, 0);
    assert.equal(usageCaptures, 0); assert.equal(usageAuthorizations, 0);
  }
  if (capabilities && (fresh || phase === 'cold')) {
    const ref = JSON.parse(await readFile('submission-1.json', 'utf8'));
    const expected = deniedSubmission ?? JSON.parse(await readFile('unsupported.json', 'utf8'));
    const found = await client.lookupSubmission(ref);
    assert.equal(found.kind, 'preparation_failed');
    assert.deepEqual(found.submissionRef, ref);
    assert.deepEqual(found.submissionRef, expected.submissionRef);
    assert.equal(found.intentCid, expected.intentCid);
    assert.deepEqual(found.problem, expected.problem);
    assert(!Object.hasOwn(found, 'admission'));
    deniedSubmission = found;
    assert.equal(deniedCredentialReads, 0);
  }
} catch (cause) {failed = true;primary = cause;}
finally {
  const observationBeforeClose = failed && fresh && timeoutMode !== undefined && originalRef &&
    (primary as ModelIssue | undefined)?.code === 'RunStateObservationUnavailable'
    ? failedProviderObservation(originalRef) : undefined;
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
  if (capabilities && phase === 'cold' && firstClose.returned && !failed) {
    try {
      const previousRegistrations = registrationCalls;
      const unregistered = await open({stateDir: adoptedState, installation: {
        authorization: capabilityCheckAuthorization,
      }});
      try {
        const selected = program('model-task:first', 'text', 'first', 'string');
        registeredCapabilityCheck = await checkRegisteredCapability(unregistered, selected, false);
      }
      finally {await unregistered.close();}
      assert.equal(registrationCalls, previousRegistrations);
    } catch (cause) {failed = true;primary = cause;}
  }
  if (directHttp || externalDuplicate || capabilities || responsesOverLimit || registeredUnknown || httpFailure !== undefined) process.env = originalEnv;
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
  const observation = failed && fresh && timeoutMode !== undefined && originalRef
    ? failedProviderObservation(originalRef, () => readSelectedModelJournal(originalRef!, 'unknown')) : undefined;
  const recorded = await diagnostic.finish(firstClose, close, cleanup, observation, observationBeforeClose);
  if (!recorded.complete && !failed) {failed = true;primary = Error('NormalProviderDiagnosticIncomplete');}
  const observedWork = recorded.value.work;
  if (missingKey && !failed && observedWork !== undefined) {
    assert('modelCallStarts' in observedWork);
    assert.equal(observedWork.modelCallStarts, 0);
  }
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
if (missingKey) assert.deepEqual(firstClose, {attempted: true, returned: true, calls: 1});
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
    }
  }
}
if (directJournal !== undefined) assert.equal(observeOwnScopedStateFds([resolve('.state')]).scopedStateFd0, true);
if (deniedSubmission) assertSingleModelAdmission(originalRef!, 'SavedSuccess');
const capabilityJournal = capabilities ? {supported: readSelectedModelJournal(originalRef!, 'saved')} : undefined;
if (changedRoute || retainedUnbound) assert.deepEqual(capabilityJournal!.supported, savedAdmissionBefore);
let replayStarts;
if (retainedUnbound) {
  replayStarts = assertSingleModelAdmission(originalRef!, 'SavedSuccess') - enteredBefore!.modelAttempts;
  assert.equal(replayStarts, 0);
  verifyFixtureCombinedModelInputStillAbsent(originalRef!, missingBinding!);
}
const enteredAfter = registeredUnknown ? assertSingleModelAdmission(originalRef!, 'EnteredUnknown') : undefined;
const unknownJournal = registeredUnknown ? readSelectedModelJournal(originalRef!, 'unknown') : undefined;
if (registeredUnknown) {
  assert.deepEqual(enteredBefore, {modelScopes: fresh ? 0 : 1, modelAttempts: fresh ? 0 : 1});
  assert.equal(trackedCredentialReads, fresh ? 1 : 0);
  assert.equal(usageAuthorizations, 0);
  assert.equal(usageCaptures, 0);
}
if (httpFailure !== undefined && !directHttp) {
  assert.equal(trackedCredentialReads, fresh ? 1 : 0);
  assert.equal(completedHttpFailures, fresh ? 1 : 0);
}
if (directCompleteRefusal) {
  assert.equal(usageAuthorizations, 0);
  assert.equal(usageCaptures, 0);
  await assert.rejects(access('usage-receipt.json'), {code: 'ENOENT'});
}
// An entered call has no settled response. Its original and four holdings are checked above.
const evidenceObserver = adoptedRegistered && !missingKey && !registeredUnknown
  ? (await import('./adopted-registered-model-evidence.fixture.mjs')).adoptedRegisteredEvidence
  : undefined;
const warmOriginals = adoptedRegistered && warmCampaign ? await Promise.all([0, 1].map(async index => {
  const ref: RunRef = JSON.parse(await readFile('run-' + index + '.json', 'utf8'));
  const [entry, ...remaining] = evidenceObserver!(resolve('.state'), ref.runDefinitionCid);
  assert(entry !== undefined && remaining.length === 0 && entry.state === 'SavedSuccess');
  if (fresh) {
    const response = receivedBodies.find(value => value.index === index);
    assert.equal(entry.providerId, response?.provider);
  }
  return {runDefinitionCid: ref.runDefinitionCid, evidence: entry};
})) : undefined;
const registeredEvidence = evidenceObserver === undefined || warmCampaign ? undefined
  : evidenceObserver(resolve('.state'), originalRef!.runDefinitionCid, registeredHttpFailure ?? (failedAnswer !== undefined));
if (warmOriginals !== undefined) {
  if (fresh) await writeFile('warm-originals.json', JSON.stringify(warmOriginals), {flag: 'wx', mode: 0o600});
  else assert.deepEqual(warmOriginals, JSON.parse(await readFile('warm-originals.json', 'utf8')));
}
if (registeredEvidence !== undefined) {
  assert.equal(registeredEvidence.length, externalDuplicate ? 0 : routes.length);
  if (fresh) {
    if (outcomeFailure === undefined) {
      assert(registeredEvidence.every(value => value.state === 'SavedSuccess'));
      assert.deepEqual(registeredEvidence.map(value => value.providerId).sort(),
        receivedBodies.map(({provider}) => provider).sort());
    }
    await writeFile('registered-evidence.json', JSON.stringify(registeredEvidence), {flag: 'wx', mode: 0o600});
  } else {
    assert.deepEqual(registeredEvidence, JSON.parse(await readFile('registered-evidence.json', 'utf8')));
  }
}
const registeredHttpEvidence = registeredEvidence?.[0];
if (registeredHttpFailure !== undefined) {
  assert(registeredHttpEvidence && 'failureJournal' in registeredHttpEvidence && registeredHttpEvidence.failureJournal);
}
const failureJournal = registeredHttpEvidence && 'failureJournal' in registeredHttpEvidence
  ? registeredHttpEvidence.failureJournal : undefined;
console.log(JSON.stringify({phase, calls, firstCloseReturned: true, aliveScopedFD0: true,
  ...(directHttp ? {} : {registeredSdk: true, projectTlsConnects, projectCredential: true}),
  ...(missingKey ? {credentialRefused: true, credentialTerminal, originalRunDefinitionCid: originalRef!.runDefinitionCid} : {}),
  ...(responsesOverLimit ? {deniedSubmission, refusedWork} : {}),
  ...(capabilities ? {capabilityRoutes: [selectedRoute.selector, deniedAlias], capabilityCredentialReads,
    deniedCredentialReads, capabilityJournal,
    ...(registeredCapabilityCheck === undefined ? {} : {registeredCapabilityCheck}),
    ...(unsupportedCapabilityCheck === undefined ? {} : {unsupportedCapabilityCheck}),
    ...(deniedSubmission === undefined ? {} : {deniedSubmission}),
    ...(changedRoute || retainedUnbound ? {replayedSubmissionRef} : {}),
    ...(changedIssue === undefined ? {} : {changedIssue, changedReason, historicalSavedAfterChange})} : {}),
  ...(retainedUnbound ? {missingBindingEvidence: missingBinding!} : {}),
  ...(mixed ? {mixedProviders: routes.map(original => original.providerId),
    dispatchedProviders: [...dispatchedProviders].sort()} : {}),
  ...(warmOriginals === undefined ? {} : {warmOriginals}),
  ...(registeredEvidence === undefined ? {} : {
    ...(registeredHttpFailure === undefined ? {registeredEvidence} : {}),
    originalModelStarts: fresh ? registeredEvidence.length : replayStarts ?? 0, originalRunDefinitionCid: originalRef!.runDefinitionCid,
  }),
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
    ...(fresh ? {checkedWithoutPhysicalWork} : {})} : {}),
  ...(usageMode === 'reported' || failedAnswer !== undefined ? {maxCalls: Number(maxCalls)} : {}),
  ...(external ? {externalAdapterCid: modelSdkRegistrations[0].adapter.cid,
    externalLockCid: modelSdkRegistrations[0].lock.cid} : {}),
  ...(outcomeFailure === undefined ? {} : {terminalFailure: outcomeFailure}),
  ...(httpFailure === undefined ? {} : {pid: process.pid, httpStatus, failureJournal,
    completedHttpFailures, failureCredentialReads: trackedCredentialReads}),
  ...(externalDuplicate ? {externalTerminal, externalResultIssue, externalTcp, externalCredentialReads,
    interceptedFetches: duplicateObservation!.attempts, additionalIssue: duplicateObservation!.additionalIssue,
    usageCaptures, usageAuthorizations} : {}),
  ...(changedRoute || retainedUnbound ? {} : phase === 'cold'
    ? missingKey ? {} : externalDuplicate ? {originalFailureObserved: true}
      : !unknown ? {originalSavedFirst: true} : {originalUnknown: true, zeroResend: true}
    : {tasks: taskCount, requests: externalDuplicate ? 0 : capabilities ? 1 : taskCount,
      ...(usageMode === undefined ? {} : {usageMode, usageCaptures})}),
  ...(registeredUnknown ? {pid: process.pid, interruption, interruptionCredentialReads: trackedCredentialReads,
    originalRunDefinitionCid: originalRef!.runDefinitionCid, originalModelStarts: enteredAfter! - enteredBefore!.modelAttempts,
    unknownJournal, unknownControl,
    ...(fresh ? {responseClosedBeforeFirstClose} : {}), ...(cancellation === undefined ? {} : {cancellation})} : {}),
  ...(timeoutMode === undefined ? {} : {timeoutMode, preserveOriginalState: true}),
  ...(timeoutMode === 'call' && fresh ? {continuousWrites} : {}),
  node: process.versions.node, platform: process.platform, arch: process.arch}));
