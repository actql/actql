import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {TestContext} from 'node:test';
import {configureModelTask} from '../../../../scripts/native-cli-model-scenario.mjs';
import {inspectNativeLocalSourceFixture} from '../../../../scripts/test-native-local-source-result.mjs';
import {configuration, configureAcquiredInferSource, instructions, cid}
  from '../../../../scripts/fixtures/installed-acquired-infer-fixture.mjs';
import type {FixtureEnvironment} from '../../../../scripts/fixtures/source-multi-infer-evidence.mjs';
import {packedInferHttpPeer} from '../../../../scripts/fixtures/packed-infer-http-peer.mjs';
import {writeAdoptedModelAuthorization} from '../../../../scripts/fixtures/adopted-model-authorization.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';

const selector = 'packed-acquired-risk-model';
type SalesforceQueryEnvironment = Awaited<ReturnType<typeof inspectNativeLocalSourceFixture>>['environment'] &
  FixtureEnvironment;
type SalesforceQueryModelSource = ReturnType<typeof configureAcquiredInferSource<SalesforceQueryEnvironment>>;

export async function salesforceQueryModelEnvironment(): Promise<SalesforceQueryModelSource> {
  const {environment} = await inspectNativeLocalSourceFixture();
  // This fixture owns its public DuckDB rows and uses the existing acquired
  // Model declaration and effective policy for that exact View.
  const original = JSON.parse(JSON.stringify(environment)) as SalesforceQueryEnvironment;
  return configureAcquiredInferSource(original, original.host_policy_profile);
}

export async function prepareSalesforceQueryModel(t: TestContext, root: string, source: string,
  acquired: SalesforceQueryModelSource,
  runtimeSha256: string, principal: string, connection: string) {
  const tlsRoot = join(root, 'model-tls');
  await mkdir(tlsRoot, {mode: 0o700});
  const tls = await fixtureCertificates(tlsRoot);
  const inputs: string[] = [];
  const peer = packedInferHttpPeer(tls, text => {
    inputs.push(text);
    return {id: 'query-risk', risk: 'high'};
  }, {model: selector, instructions});
  const listening = once(peer.server, 'listening');
  peer.server.listen(0, '127.0.0.1');
  await listening;
  t.after(() => {
    const closed = once(peer.server, 'close');
    peer.server.close();
    peer.server.closeAllConnections();
    return closed;
  });
  const address = peer.server.address();
  assert(address && typeof address === 'object');
  const path = join(source, 'environment.json');
  const environment = JSON.parse(await readFile(path, 'utf8'));
  const {installation} = configuration(environment);
  const [task] = JSON.parse(installation.environmentWire).model_task_contracts;
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions}};
  const configured = await configureModelTask({project: source,
    endpoint: `https://127.0.0.1:${address.port}/v1/chat/completions`, certPath: tls.caPath,
    dataPolicy: canonicalJson(acquired.dataPolicy), runtimeSha256,
    selection: {prefix: 'model', taskId: task.task_id, model: selector, provider: task.connector_id,
      token: 'packed-infer-fixture-token', apiMode: 'chat-completions'},
    projectRegistry: false, itemCount: 1,
    executionLimits: {attempts: 1, requestBytes: 1000, tokens: 33, durationMs: 500},
    originalTask: {task: {...task, prompt_template_cid: cid(prompt), data_handling: {
      ...task.data_handling, allowed_regions: ['explicit-fixture-region']}},
    prompt: {...prompt, self_cid: cid(prompt)}},
  });
  const authorization = await writeAdoptedModelAuthorization(source, principal, connection);
  const {evidence_bundle_cid: _, ...body} = environment;
  body.model_task_contracts = [configured.task];
  const environmentCid = cid(body);
  await writeFile(path, canonicalJson({...body, evidence_bundle_cid: environmentCid}));
  return {configured, authorization, environmentCid, inputs, assertHealthy: peer.assertHealthy};
}
