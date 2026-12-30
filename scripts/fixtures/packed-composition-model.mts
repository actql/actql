import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {nativeDependentModelOutputPolicy} from './native-dependent-model-run.mjs';
import {compositionModelTask, siteApprovalProgram, siteReceiverTask} from './composed-infer-effect-input.mjs';
import {canonicalJson, contentCid} from './configuration-wire.mjs';
import {graphResultDataPolicy} from './graph-infer-effect-input.mjs';
import {nativeFiniteGraphConstructionCapacity} from './native-finite-run-policy.mjs';

export const compositionModelSelector = 'composition-risk-model';
export const compositionModelCredential = 'composition-model-fixture';
export const compositionModelInstructions = 'Classify the score.';
export const compositionModelPath = '/v1/chat/completions';

export async function preparePackedCompositionModel({
  project, principal, origin, certPath, runtimeSha256, sourceDataPolicy, twice = false, inlineSource = false,
}: {
  project: string; principal: string; origin: string; certPath: string; runtimeSha256: string; sourceDataPolicy?: string; twice?: boolean; inlineSource?: boolean;
}) {
  const environmentPath = join(project, 'environment.json');
  const [environment, run] = await Promise.all([
    readFile(environmentPath, 'utf8').then(JSON.parse),
    readFile(join(project, 'run-installation.json'), 'utf8').then(JSON.parse),
  ]);
  const resultPolicy = run.native.run.source_free;
  if (sourceDataPolicy === undefined) {
    assert.equal(resultPolicy.result_policy_cid, graphResultDataPolicy.cid);
    assert.equal(canonicalJson(JSON.parse(resultPolicy.result_policy_wire)), graphResultDataPolicy.wire);
    assert.deepEqual(environment.source_views, []);
    Object.assign(environment.host_policy_profile.capacity, nativeFiniteGraphConstructionCapacity);
  }
  Object.assign(environment.host_policy_profile.capacity, {
    max_model_input_tokens_per_item: 1000,
    max_model_request_bytes_per_item: 1000,
    max_model_total_duration_ms: 1000,
  });
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions: compositionModelInstructions}};
  const promptCid = contentCid(prompt);
  const authored = compositionModelTask(promptCid);
  const task = {...authored, data_handling: {...authored.data_handling, allowed_regions: ['explicit-fixture-region']}};
  const configure = (prefix: string, taskId: string) => configureModelTask({project, runtimeSha256, projectRegistry: false, itemCount: 2,
    endpoint: origin + compositionModelPath, certPath,
    selection: {prefix, taskId, provider: task.connector_id, apiMode: 'chat-completions',
      model: compositionModelSelector, token: compositionModelCredential},
    executionLimits: {attempts: 2, requestBytes: 1000, tokens: 33, durationMs: 500},
    originalTask: {task, prompt: {...prompt, self_cid: promptCid}},
    dataPolicy: sourceDataPolicy ?? graphResultDataPolicy.wire,
  });
  const models = [await configure('model', task.task_id)];
  if (twice) {
    const receiver = await configure('receiver', siteReceiverTask);
    models.push(receiver);
    const [first, second] = models.map(({task, installation, binding}) => ({
      task: task.contract_cid, profile: installation.response_profile_cid, binding, outputSchema: task.output_schema_cid,
    }));
    const {stages} = siteApprovalProgram('mapping:fixture', true, inlineSource);
    const position = (id: string) => {
      const stage = stages.findIndex(item => item.id === id);
      assert(stage >= 0);
      return {stage, step: stages[stage].steps.findIndex(item => 'infer' in item)};
    };
    const upstream = nativeDependentModelOutputPolicy(first, second, {
      producer: position('first_pass'), receiver: position('classify'),
    });
    const path = join(project, receiver.installation.run_policy_file);
    const policy = JSON.parse(await readFile(path, 'utf8'));
    await writeFile(path, canonicalJson({...policy, upstream_model_outputs: upstream}));
  }
  delete environment.evidence_bundle_cid;
  environment.model_task_contracts = models.map(model => model.task);
  const environmentCid = contentCid(environment);
  await writeFile(environmentPath, canonicalJson({...environment, evidence_bundle_cid: environmentCid}));
  const authorization = await writeAdoptedModelAuthorization(project, principal, 'cli');
  return {models, authorization, environmentCid};
}
