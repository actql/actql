// Refresh only enumerated current admission fixtures, never retained history.
// Dependency roles and authored Source/Model/permission bodies stay unchanged.
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {machineCid} from './actql-spec-family.mjs';
import {canonicalText} from './check-canonical-json.mjs';
const definitions = [
  {
    "path": "src/client_local_host/resident_source_query_regression_wbtest.mbt",
    "original_cid": "sha256:bb4d718af122fa06dfd6d01e174434102b505902b1f74afc026d3390ea8d23d5"
  },
  {
    "path": "src/client_local_host/preparation_request_source_input_wbtest.mbt",
    "original_cid": "sha256:aeb50e7260b47a2a152ee593bac2956835f53570c6c5fc68b5caf39c1da3959e"
  },
  {
    "path": "src/run_publication_host/client_effect_program_test.mbt",
    "original_cid": "sha256:7d396c299e58a85fec0efdfecd0801c94a4cded4b29215a75291428a32aee0aa"
  },
  {
    "path": "src/run_publication_host/client_composed_effect_fixture_wbtest.mbt",
    "original_cid": "sha256:7d396c299e58a85fec0efdfecd0801c94a4cded4b29215a75291428a32aee0aa"
  },
  {
    "path": "src/run_publication_host/client_effect_source_request_binding_wbtest.mbt",
    "original_cid": "sha256:7d396c299e58a85fec0efdfecd0801c94a4cded4b29215a75291428a32aee0aa"
  },
  {
    "path": "src/run_publication_host/client_effect_local_update_source_normalization_wbtest.mbt",
    "original_cid": "sha256:d7e6eed46662620a0f19f0d85e7408d1a94980fa885a0da7ed080638b57dfe14"
  },
  {
    "path": "src/run_publication_host/client_query_time_wbtest.mbt",
    "original_cid": "sha256:9882e5f1412beaf650b0fdaf55035b198b7b87e8e9e3c3a0f07730953b0a72ed"
  },
  {
    "path": "src/run_publication_host/client_local_normalization_wbtest.mbt",
    "original_cid": "sha256:9882e5f1412beaf650b0fdaf55035b198b7b87e8e9e3c3a0f07730953b0a72ed"
  },
  {
    "path": "src/run_publication_host/client_local_source_catalog_profile_wbtest.mbt",
    "original_cid": "sha256:4ea01561b9ac9815baaf04a81cff8260c8a47c56f19828b5889cf45ec1436e78"
  },
  {
    "path": "src/run_publication_host/client_multi_source_wbtest.mbt",
    "original_cid": "sha256:8dddb2a590629efb451ee5c579798da0ec64a674980601b49a97ff6a79140505"
  },
  {
    "path": "src/platform_native/remote_standard_host/retained_task_input_wbtest.mbt",
    "original_cid": "sha256:806cd2ad9e32c71ac2a5879c896385a55d9ce388e7b782cb79209d93e556c771"
  },
  {
    "path": "src/platform_native/remote_resident_host/effect_consumer_context_native_wbtest.mbt",
    "original_cid": "sha256:7d396c299e58a85fec0efdfecd0801c94a4cded4b29215a75291428a32aee0aa"
  },
  {
    "path": "src/platform_native/remote_resident_host/effect_source_fixture_wbtest.mbt",
    "original_cid": "sha256:4ea01561b9ac9815baaf04a81cff8260c8a47c56f19828b5889cf45ec1436e78"
  },
  {
    "path": "adapters/host-node/fixtures/two-source/left.environment.json",
    "original_cid": "sha256:3ecf64039ce7b3a8a2136c60d17ee43e26c144be72cffdfcbe6cf4f0da3c0033"
  },
  {
    "path": "adapters/host-node/fixtures/two-source/right.environment.json",
    "original_cid": "sha256:c89ae8aa91fba72c411ea94353fee78d840e9d312c287a08d61e1fed0eef0004"
  },
  {
    "path": "adapters/host-node/fixtures/two-source/two-source.environment.json",
    "original_cid": "sha256:8dddb2a590629efb451ee5c579798da0ec64a674980601b49a97ff6a79140505"
  },
  {
    "path": "adapters/host-node/fixtures/query-amount-environment.json",
    "original_cid": "sha256:568fd3a3c1f9fcca36ebe0e5471efa2dc09c6d07ef75f7d54833f82426aa1447"
  },
  {
    "path": "scripts/fixtures/native-local-cli/source-environment.json",
    "original_cid": "sha256:4ea01561b9ac9815baaf04a81cff8260c8a47c56f19828b5889cf45ec1436e78",
    "canonical": true
  },
  {
    "path": "src/platform_native/remote_resident_source_compute_tests/effect_completion_free_wbtest.mbt",
    "original_cid": "sha256:afebeb63f2e0e48434bf005f65ab0af8a0c2704f0afb5a8c70df72e91b26e86e"
  },
  {
    "path": "src/client_local_host/preparation_request_capture_body_js_wbtest.mbt",
    "original_cid": "sha256:d6acdad2ae70ca27e13b5a4217ef8a1dec724ad75ac2ca03417152dad1468fee"
  },
  {
    "path": "src/connectors_builtin_node/client_request_capture_plan_wbtest.mbt",
    "original_cid": "sha256:40c45acbf81bdf192d79b7e8f65a5731ba6065b1d4b8cc7b4cab89ab4ac85c60"
  },
];
const consumers = [
  "src/client_local_host/unfiltered_join_requirement_wbtest.mbt",
  "src/client_local_host/captured_tasks_wbtest.mbt",
  "src/client_local_host/client_local_normalization_union_request_js_wbtest.mbt",
  "src/client_local_host/closed_carrier_capacity_wbtest.mbt",
  "src/client_local_host/installed_effect_content_wbtest.mbt",
  "src/client_local_host/installed_effect_operation_borrow_js_wbtest.mbt",
  "src/client_local_host/installed_effect_operation_demand_wbtest.mbt",
  "src/client_local_host/installed_effect_operation_parent_js_wbtest.mbt",
  "src/client_local_host/installed_managed_run_wbtest.mbt",
  "src/client_local_host/installed_source_read_wbtest.mbt",
  "src/client_local_host/managed_output_funding_wbtest.mbt",
  "src/client_local_host/preparation_request_document_js_wbtest.mbt",
  "src/client_local_host/preparation_request_effect_body_js_wbtest.mbt",
  "src/client_local_host/preparation_request_intent_js_wbtest.mbt",
  "src/client_local_host/preparation_request_native_computation_js_wbtest.mbt",
  "src/client_local_host/preparation_request_native_document_js_wbtest.mbt",
  "src/client_local_host/preparation_request_policy_check_js_wbtest.mbt",
  "src/client_local_host/set_output_expression_whole_plan_wbtest.mbt",
  "src/client_local_host/three_source_capture_capacity_js_wbtest.mbt",
  "src/client_local_host/whole_serialization_capture_wbtest.mbt",
  "src/client_local_host/single_source_free_capacity_wbtest.mbt",
  "src/client_local_host/installed_effect_managed_run_wbtest.mbt",
  "src/run_publication_host/client_effect_program_test.mbt",
  "src/run_publication_host/client_composed_effect_fixture_wbtest.mbt",
  "src/run_publication_host/client_local_group_normalization_wbtest.mbt",
  "src/run_publication_host/client_effect_source_request_binding_wbtest.mbt",
  "src/run_publication_host/client_document_catalog_wbtest.mbt",
  "src/run_publication_host/client_effect_local_update_source_normalization_wbtest.mbt",
  "src/run_publication_host/client_local_assertion_normalization_wbtest.mbt",
  "src/run_publication_host/client_query_time_wbtest.mbt",
  "src/run_publication_host/client_local_dedupe_normalization_wbtest.mbt",
  "src/run_publication_host/client_local_normalization_wbtest.mbt",
  "src/run_publication_host/client_source_dispatch_wbtest.mbt",
  "src/run_publication_host/client_local_source_catalog_profile_wbtest.mbt",
  "src/run_publication_host/client_resident_source_wbtest.mbt",
  "src/run_publication_host/client_multi_source_wbtest.mbt",
  "src/platform_native/remote_standard_host/retained_task_input_wbtest.mbt",
  "src/platform_native/remote_resident_host/effect_consumer_context_native_wbtest.mbt",
  "src/platform_native/remote_resident_host/effect_source_fixture_wbtest.mbt",
  "adapters/host-node/fixtures/two-source/left.environment.json",
  "adapters/host-node/fixtures/two-source/right.environment.json",
  "adapters/host-node/fixtures/two-source/two-source.environment.json",
  "adapters/host-node/fixtures/query-amount-environment.json",
  "scripts/fixtures/native-local-cli/source-environment.json",
  "src/platform_native/remote_resident_source_compute_tests/effect_completion_free_wbtest.mbt",
  "src/client_local_host/preparation_request_capture_body_js_wbtest.mbt",
  "src/connectors_builtin_node/client_request_capture_plan_wbtest.mbt",
  "scripts/legacy-task-run-material-fixtures.test.mts"
];
const oldProcess = 'sha256:cdaab753fd3c01709fbd9ae32022a8462bc8200edf1e9c93d533a293989f8a3b';
const oldReceipt = 'sha256:db7ce19477afd82a8488a9f64fd75697c850eaaccdc738995483cc138a06361a';
const processCid = machineCid(JSON.parse(readFileSync('spec/contracts/actql-query-process-evidence.json', 'utf8')));
const originalProcess = 'sha256:89c0591d1701b7d3de74749e555d02f9ccf43fe8abfb69fc6d904654a54161cf';
const originalReceipt = 'sha256:359725157c8d5d9b883eaf58bdf1772c6864b5c6a1845470d6e183bc8aaf2807';
// Also accept the exact pre-Bytes identities in the same two roles.
const previousProcess = 'sha256:2e9959187141ac09be2f4684ac2d0dc7a2819059c6764b1a527b48e0cee6a08d';
const previousReceipt = 'sha256:dcf4b1e2c8a078d96f9160a75a9f8279047e7448ea39b3b882588e18b9ab0929';
const pins = new Map([
  [oldProcess, processCid], [previousProcess, processCid], [processCid, processCid],
  [originalProcess, processCid],
  [oldReceipt, processCid], [previousReceipt, processCid], [originalReceipt, processCid],
]);
const namedBindings = [{
  "owner": "src/run_publication_host/client_local_normalization_wbtest.mbt",
  "name": "local_normalization_environment_wire",
  "consumers": [
    "src/run_publication_host/client_composed_infer_wbtest.mbt",
    "src/run_publication_host/client_effect_normalization_wbtest.mbt",
    "src/run_publication_host/client_effect_run_materials_wbtest.mbt",
    "src/run_publication_host/client_effect_serialized_infer_wbtest.mbt",
    "src/run_publication_host/client_serialization_effect_branch_wbtest.mbt",
    "src/run_publication_host/client_serialization_retained_task_wbtest.mbt",
    "src/run_publication_host/client_serialization_whole_captured_input_wbtest.mbt",
    "src/run_publication_host/client_local_assertion_normalization_wbtest.mbt",
    "src/run_publication_host/client_local_dedupe_normalization_wbtest.mbt",
    "src/run_publication_host/client_local_group_normalization_wbtest.mbt"
  ]
}, {
  owner: 'src/run_publication_host/client_effect_source_request_binding_wbtest.mbt',
  name: 'bound_effect_source_environment',
  consumers: [
    'client_effect_source_request_binding_wbtest.mbt',
    'client_effect_combined_source_unit_wbtest.mbt',
    'client_effect_mixed_direct_invocation_wbtest.mbt',
    'client_effect_model_mixed_sources_wbtest.mbt',
    'client_effect_saved_model_imports_wbtest.mbt',
    'client_source_acquisition_wbtest.mbt',
  ].map(name => 'src/run_publication_host/' + name),
}, {
  owner: 'src/run_publication_host/client_effect_local_update_source_normalization_wbtest.mbt',
  name: 'local_update_source_environment',
  consumers: [
    'src/run_publication_host/client_effect_local_update_source_normalization_wbtest.mbt',
    'src/run_publication_host/client_source_preparation_input_wbtest.mbt',
  ],
}, {
  owner: 'src/client_local_host/preparation_request_source_input_wbtest.mbt',
  name: 'funded_request_source_environment_wire',
  consumers: ['src/client_local_host/preparation_request_source_input_wbtest.mbt'],
}, {
  owner: 'src/platform_native/remote_resident_host/effect_source_fixture_wbtest.mbt',
  name: 'resident_effect_source_environment',
  consumers: ['effect_source_wbtest.mbt', 'source_dispatch_wbtest.mbt', 'effect_source_dispatch_wbtest.mbt']
    .map(name => 'src/platform_native/remote_resident_host/' + name),
}, {
  owner: 'src/client_local_host/resident_source_query_regression_wbtest.mbt',
  name: 'source_query_original_environment',
  consumers: ['src/client_local_host/single_installed_capture_wbtest.mbt'],
  selectorConsumers: ['src/client_local_host/original_serialization_prefix_wbtest.mbt'],
}];
for (const binding of namedBindings) for (const path of [binding.owner, ...binding.consumers, ...(binding.selectorConsumers ?? [])]) {
  if (!consumers.includes(path)) consumers.push(path);
}
const texts = new Map(consumers.map(path => [path, readFileSync(path, 'utf8')]));
// Retained compatibility preimages are independent fixtures. Refreshing the
// current admission owner must not rewrite their wires or expected identities.
const retainedFixtures = [{
  path: 'src/run_publication_host/client_local_normalization_wbtest.mbt',
  name: 'Local Environment fixture preserves original identity and member-order refusals',
}];
const retainedBlocks = new Map<string, {slot: string; body: string}>();
for (const [index, fixture] of retainedFixtures.entries()) {
  const text = texts.get(fixture.path)!;
  const marker = `///|\ntest "${fixture.name}" {`;
  assert.equal(text.split(marker).length, 2, 'unique retained compatibility fixture');
  const start = text.indexOf(marker), end = text.indexOf('\n///|', start + marker.length);
  assert(end > start, 'bounded retained compatibility fixture');
  const slot = `// Retained compatibility fixture ${index}; restored verbatim below.`;
  assert(!text.includes(slot), 'retained fixture placeholder collision');
  retainedBlocks.set(fixture.path, {slot, body: text.slice(start, end)});
  texts.set(fixture.path, text.slice(0, start) + slot + text.slice(end));
}
type QueryEnvironment = {evidence_bundle_cid: string; version: string;
  host_policy_profile: {text_time_evaluation?: unknown};
  connector_capabilities: {capability_contract_cids: string[]}[]};
const replacements = new Map<string, string>();
function refresh(environment: QueryEnvironment, original: string) {
  const {evidence_bundle_cid: before, ...body} = environment;
  assert.equal(machineCid(body), before, 'complete original environment preimage');
  // The same authored two-Source environment serves both this Core fixture
  // and its public JSON publication. Keep the current Host policy identical;
  // a historical CID must never select two different current bodies.
  if (original === 'sha256:8dddb2a590629efb451ee5c579798da0ec64a674980601b49a97ff6a79140505' ||
      original === 'sha256:806cd2ad9e32c71ac2a5879c896385a55d9ce388e7b782cb79209d93e556c771') {
    const policy = (JSON.parse(readFileSync('spec/local-check-environment.json', 'utf8')) as Pick<QueryEnvironment, 'host_policy_profile'>)
      .host_policy_profile.text_time_evaluation;
    if (body.host_policy_profile.text_time_evaluation === undefined) {
      body.host_policy_profile.text_time_evaluation = policy;
    } else assert.deepEqual(body.host_policy_profile.text_time_evaluation, policy);
  }
  for (const capability of body.connector_capabilities) {
    const contracts = capability.capability_contract_cids.map(pin => {
      assert(pins.has(pin), 'review unrecognized query capability instead of guessing its role');
      return pins.get(pin)!;
    });
    // The admitted member requires its current CIDs in strict lexical order.
    capability.capability_contract_cids = [...new Set(contracts)].sort();
  }
  body.connector_capabilities.sort((a,b) => machineCid(a) < machineCid(b) ? -1 : machineCid(a) > machineCid(b) ? 1 : 0);
  const after = machineCid(body);
  for (const key of [before, original]) {
    assert(!replacements.has(key) || replacements.get(key) === after, 'one original environment cannot select different current bodies');
    replacements.set(key, after);
  }
  return {...body, evidence_bundle_cid: after};
}
for (const {path, original_cid, canonical} of definitions) {
  const text = texts.get(path)!;
  if (path.endsWith('.json')) {
    const environment = refresh(JSON.parse(text), original_cid);
    texts.set(path, canonical ? canonicalText(environment) : JSON.stringify(environment, null, 2) + '\n');
  } else {
    let count = 0;
    const updated = text.replace(/#\|(\{[^\n]+)/g, (line: string, wire: string) => {
      let body: QueryEnvironment;
      try { body = JSON.parse(wire); } catch { return line; }
      if (body.version !== 'actql-check-environment/0.1') return line;
      count++;
      return '#|' + canonicalText(refresh(body, original_cid));
    });
    assert.equal(count, 1, path + ': exact current environment');
    texts.set(path, updated);
  }
}
// A caller's expected CID belongs to the exact named environment argument,
// even when it predates the previous capability-only fixture refresh.
for (const binding of namedBindings) {
  const owner = texts.get(binding.owner)!;
  const wire = owner.match(new RegExp('let ' + binding.name + ' : String =\\s*\\n\\s*#\\|([^\\n]+)'))?.[1];
  assert(wire, binding.owner + ': named environment owner');
  const cid = (JSON.parse(wire) as Pick<QueryEnvironment, 'evidence_bundle_cid'>).evidence_bundle_cid;
  for (const path of binding.consumers) {
    let text = texts.get(path)!;
    const pattern = new RegExp('((?:@publication_host\\.)?admit_client_check_environment\\(\\s*' + binding.name + ',\\s*")([^"]+)(")', 'g');
    const matches = [...text.matchAll(pattern)];
    assert(matches.length > 0, path + ': exact environment argument');
    text = text.replace(pattern, (_, prefix: string, _prior: string, suffix: string) => prefix + cid + suffix);
    texts.set(path, text);
  }
  for (const path of binding.selectorConsumers ?? []) {
    let text = texts.get(path)!;
    assert(text.includes(binding.name), path + ': original source environment selector');
    const pattern = /else if source \{\s*"(sha256:[a-f0-9]{64})"/g;
    const matches = [...text.matchAll(pattern)];
    assert.equal(matches.length, 1, path + ': original source CID selector');
    text = text.replaceAll(matches[0][1], cid);
    texts.set(path, text);
  }
}
for (const [path, original] of texts) {
  let text = original;
  if (path === 'scripts/legacy-task-run-material-fixtures.test.mts') {
    const current = (JSON.parse(texts.get('adapters/host-node/fixtures/two-source/two-source.environment.json')!) as Pick<QueryEnvironment, 'evidence_bundle_cid'>).evidence_bundle_cid;
    text = text.replace(/const currentCid = '[^']+';/, `const currentCid = '${current}';`);
  } else for (const [before, after] of replacements) text = text.replaceAll(before, after);
  const retained = retainedBlocks.get(path);
  if (retained) {
    assert.equal(text.split(retained.slot).length, 2, 'retained fixture remains separate');
    text = text.replace(retained.slot, retained.body);
  }
  if (process.argv.includes('--write')) writeFileSync(path, text);
  else assert.equal(readFileSync(path, 'utf8'), text, path + ': stale current query admission fixture');
}
console.log(`${definitions.length} current query environments and ${consumers.length} bounded consumers verified; no execution permission issued.`);
