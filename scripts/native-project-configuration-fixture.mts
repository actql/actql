// Only populate the invocation's existing owned namespace. These files are
// reader test inputs, never installed project configuration or Run authority.
import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, symlinkSync, writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {dirname, join} from 'node:path';
import {projectTemplateFiles} from '../packages/native-cli/lib/project-template.mjs';
import {canonicalJson} from './fixtures/configuration-wire.mjs';
import {nativeDependentModelOutputPolicy} from './fixtures/native-dependent-model-run.mjs';
import {mixedDeleteUpdateMockProject, threeWriteMockProject,
  sameResourceMixedMockProject, secondTargetDecisionMockProject} from '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs';
import {fileCreateMockProject} from '../adapters/connectors/salesforce/test/mock-file-create.fixture.mjs';
import {files as nullableMockFiles} from '../adapters/host-node/fixtures/mock-nullable-update.fixture.mjs';

type MockConnection = {
  views: Record<string, unknown>[];
  query_aliases: {name: string; resource: string}[];
  data: {resource: string; primary_identity: string; items_path: string[]; key_path: string[]}[];
  writes: Record<string, unknown>[];
};

type DealReviewData = {
  drive: {files: {rows: {id: string; content_utf8: string}[]}};
};

// Same authored churn-risk Project and exact correlated DELETE from the
// installed Model/DELETE oracle. No answer, target row or grant is synthesized.
export function nativeModelLeadingDeleteFiles() {
  const files: Record<string, string> = {...projectTemplateFiles('churn-risk-mock')};
  const catalog = JSON.parse(files['mock/catalog.json']) as {connections: Record<string, MockConnection>};
  const account = catalog.connections.salesforce;
  const [original] = account.writes;
  const {writable_fields, ...write} = original;
  assert.deepEqual(writable_fields, ['Churn_Risk__c', 'Risk_Reason__c']);
  account.writes = [{...write, operation: 'delete', permission: 'salesforce:record:delete'}];
  files['mock/catalog.json'] = JSON.stringify(catalog, null, 2) + '\n';
  const program = files['churn-risk.aql'].split('|> RESULT updates\n');
  assert.equal(program.length, 2);
  files['churn-risk.aql'] = program[0] +
    "|> WHERE id = '001Acme'\n|> SELECT id\n|> RESULT updates\n|> EFFECT DELETE salesforce.Account ID id;\n";
  return files;
}

// Each dependent occurrence uses the original policy selected at adoption.
export function nativeOrderedMockModelDeleteFixture(modelCount: 2 | 3 = 2) {
  const files = nativeModelLeadingDeleteFiles();
  const firstTask = 'model-task:churn-risk.v1';
  const secondTask = 'model-task:churn-confirm.v1';
  const config = JSON.parse(files['actql.config.json']);
  const registry = JSON.parse(files['model-tasks.json']);
  config.mock.answers[secondTask] = './mock/churn-confirm.v1.answers.yaml';
  registry.tasks[secondTask] = './model-tasks/churn-confirm.v1.yaml';
  const wire = (value: unknown) => JSON.stringify(value, null, 2) + '\n';
  // Identities of the same MoonBit-normalized authored Tasks and the shared
  // installed typed-answer profile and binding.
  const mockOriginal = {
    profile: 'sha256:edadf04e63295c8f8212755301ed48e1ee7b060ec91b4d2519dbc512d5905ff7',
    binding: 'sha256:83ee4689dc8e2955091645d7d2e07dc821ce93fe453dac76ac4a81e37b8decbe',
    outputSchema: 'sha256:c7e6dd2e3b269a94de71231ced9f3654ae5cc25e71f2f68ef05abae1f7d53005',
  };
  const outputPolicyFile = 'mock/upstream-model-outputs.json';
  config.mock.upstream_model_outputs = './' + outputPolicyFile;
  const first = {...mockOriginal,
    task: 'sha256:a2e6d0fb65739f1a0a9fe6b26c1017e6350e28067d22d170c0bddb1ef0bcb450'};
  const second = {...mockOriginal,
    task: 'sha256:cb49368fde554c3c86e777fdbcd8dafe0ac7fd55915da24d6b0504751880c062'};
  const {version, ...receiver} = nativeDependentModelOutputPolicy(first, second, {
    producer: {stage: 1, step: 1}, receiver: {stage: 2, step: 1},
  });
  if (modelCount === 2) {
    files[outputPolicyFile] = wire({version, ...receiver});
  } else {
    const {version, ...final} = nativeDependentModelOutputPolicy(second, second, {
      producer: {stage: 2, step: 1}, receiver: {stage: 3, step: 1},
    });
    files[outputPolicyFile] = wire({version, receivers: [
      {...receiver, receiving_stage: 2, receiving_step: 1},
      {...final, receiving_stage: 3, receiving_step: 1},
    ]});
  }
  files['actql.config.json'] = wire(config);
  files['model-tasks.json'] = wire(registry);
  files['model-tasks/churn-confirm.v1.yaml'] =
    files['model-tasks/churn-risk.v1.yaml'].replace(firstTask, secondTask);
  files['mock/churn-confirm.v1.answers.yaml'] =
    files['mock/churn-risk.v1.answers.yaml'].replace(firstTask, secondTask);
  const {connections} = JSON.parse(files['mock/catalog.json']) as {connections: Record<string, MockConnection>};
  const target = 'connector://salesforce/Account';
  const [view] = connections.salesforce.views;
  const request = {key: null, kind: 'delete', resource: 'Account', row_mapping: {}, write_fields: [],
    target_schema: {type: 'object', nullable: false, additional_properties: false, fields: view.schema}};
  const mapping = 'mapping:salesforce/Account/delete-' +
    createHash('sha256').update(canonicalJson(request)).digest('hex').slice(0, 16) + '.v1';
  const producer = (stage: string) => ({result: {stage, result: 'rows'}});
  const model = (id: string, task: string, previous: string) => ({
    id, inputs: {rows: producer(previous)}, steps: [
      {assert_rows: {unique_by: ['id']}},
      {infer: {contract: task, key: 'id', on_non_success: 'fail',
        input: {notes: {literal: 'Original controlled review'},
          active_users: {cast: {target: {type: 'int64'}, value: {literal: '17'}}}, trend: {literal: 'declining'}}}, as: 'assessment'},
      {filter: "outcome = 'ok'"},
      {select: ['id'], as: 'selected'},
    ], results: {rows: {from: 'selected', fields: ['id']}},
  });
  const finalStage = modelCount === 2 ? 'confirm' : 'final';
  const models = [model('review', firstTask, 'source')];
  if (modelCount === 3) models.push(model('confirm', secondTask, 'review'));
  const programFile = 'ordered-mock-model-effect.json';
  files[programFile] = wire({version: 'actql/0.1', id: 'ordered-mock-model-effect', stages: [
    {id: 'source', inputs: {accounts: {connector: 'salesforce', resource: 'Account'}}, steps: [
      {filter: "id = '001Acme'"}, {select: ['id'], as: 'selected'},
    ], results: {rows: {from: 'selected', fields: ['id']}}},
    ...models,
    {...model(finalStage, secondTask, modelCount === 2 ? 'review' : 'confirm'), effects: {remove: {delete: {
      target, mapping, from: {result: 'rows'}, id: 'id',
    }}}},
  ], results: {updates: {from: {stage: finalStage, result: 'rows'}}}});
  const before = files['mock/data.json'];
  const after = JSON.parse(before);
  const rows = after.salesforce.Account.rows as {id: string}[];
  after.salesforce.Account.rows = rows.filter(row => row.id !== '001Acme');
  assert.equal(after.salesforce.Account.rows.length, rows.length - 1);
  return {files, programFile, before, after,
    resultName: 'updates', rows: [{id: '001Acme'}]};
}

export function nativeProjectConfigurationFixture(namespace: string) {
  const root = join(namespace, 'project-configuration');
  mkdirSync(root, {mode: 0o700});
  const directory = (name: string) => {
    const path = join(root, name);
    mkdirSync(path, {mode: 0o700});
    return path;
  };
  const write = (directory: string, name: string, body: string | Buffer) => writeFileSync(join(directory, name), body,
    {mode: 0o600, flag: 'wx'});
  write(namespace, 'native-file-task-boundary.json',
    readFileSync(new URL('./fixtures/native-file-task-boundary.json', import.meta.url)));
  const configuration = (state?: string) => JSON.stringify({version: 'actql-config/0.1',
    ...(state === undefined ? {} : {state_dir: state})});
  write(root, 'actql.config.json', configuration());
  for (const [name, state] of [['parent', '.parent-state'], ['nearer', '.nearer-state']]) {
    const path = directory(name);
    mkdirSync(join(path, 'child'), {mode: 0o700});
    write(path, 'actql.config.json', configuration(state));
  }
  for (const name of ['malformed', 'symlink', 'oversize', 'invalid-utf8', 'directory']) {
    const path = directory(name);
    mkdirSync(join(path, 'child'), {mode: 0o700});
    if (name === 'symlink') symlinkSync('../actql.config.json', join(path, 'actql.config.json'));
    else if (name === 'directory') mkdirSync(join(path, 'actql.config.json'), {mode: 0o700});
    else write(path, 'actql.config.json', name === 'malformed' ? '{' : name === 'oversize'
      ? Buffer.alloc(65537, 0x20) : Buffer.from([0xc3, 0x28]));
  }
  // Independent declaration wires match the existing Common source-free
  // project contract; nonempty and malformed files must remain refusals.
  const connectors = '{"version":"actql-connectors/0.1","connections":{}}';
  const models = '{"version":"actql-model-tasks/0.1","tasks":{},"providers":{}}';
  for (const name of ['plain', 'connector', 'model', 'provider', 'default-provider',
    'bad-connectors', 'bad-model', 'duplicate-connectors']) {
    const path = directory(name);
    if (name === 'plain') mkdirSync(join(path, 'nested'), {mode: 0o700});
    write(path, 'connectors.json', name === 'connector'
      ? '{"version":"actql-connectors/0.1","connections":{"salesforce":{"connector":"salesforce"}}}'
      : name === 'bad-connectors' ? '{}' : name === 'duplicate-connectors'
        ? '{"version":"actql-connectors/0.1","connections":{"x":{},"x":{}},"connections":{}}'
        : connectors);
    write(path, 'model-tasks.json', name === 'model'
      ? '{"version":"actql-model-tasks/0.1","tasks":{"t":"task.yaml"},"providers":{}}'
      : name === 'provider'
        ? '{"version":"actql-model-tasks/0.1","tasks":{},"providers":{"p":{"type":"openai"}}}'
        : name === 'default-provider'
          ? '{"version":"actql-model-tasks/0.1","tasks":{},"providers":{},"default_provider":"p"}'
          : name === 'bad-model' ? '{}' : models);
  }
  for (const name of ['missing-bindings', 'symlink-bindings', 'oversize-bindings',
    'invalid-utf8-bindings', 'directory-bindings']) {
    const path = directory(name);
    if (name === 'missing-bindings') continue;
    if (name === 'symlink-bindings') symlinkSync('../plain/connectors.json', join(path, 'connectors.json'));
    else if (name === 'directory-bindings') mkdirSync(join(path, 'connectors.json'), {mode: 0o700});
    else write(path, 'connectors.json', name === 'oversize-bindings'
      ? Buffer.alloc(65537, 0x20) : Buffer.from([0xc3, 0x28]));
  }
  // Exact public authored inputs, not an old business-state fixture.
  const pluralProjects = ['deal-review-plural', 'deal-review-overlapping-writes', 'deal-review-nested-writes'];
  for (const name of ['deal-review', ...pluralProjects, 'deal-review-missing', 'deal-review-wrong-task', 'deal-review-nested-registry', 'deal-review-wrong-answer', 'deal-review-missing-task', 'deal-review-approval', 'churn-risk']) {
    const path = directory(name);
    const files = {...projectTemplateFiles(name === 'churn-risk' ? 'churn-risk-mock' : 'deal-review-mock')};
    if (pluralProjects.includes(name)) {
      // These inputs are the fixed deal-review template documents above.
      const catalog = JSON.parse(files['mock/catalog.json']) as {connections: Record<string, MockConnection>};
      const connectors = JSON.parse(files['connectors.json']) as {connections: Record<string, {connector: string}>};
      const data = JSON.parse(files['mock/data.json']) as {crossover?: unknown};
      const {views: [view], writes: [writeTarget]} = catalog.connections.salesforce;
      connectors.connections.outreach = {connector: 'salesforce'};
      catalog.connections.outreach = {views: [], query_aliases: [], data: [], writes: []};
      data.crossover = {
        directory: {key: ['contact_key'], rows: [
          {contact_key: 'C-1', status: 'Qualified', visits: 4, summary: null},
        ]},
        inbox: {key: ['lead_key'], rows: [
          {lead_key: 'L-1', status: 'New', visits: 12, summary: 'Unread'},
        ]},
        controls: {key: ['audit_key'], rows: [
          {audit_key: 'A-1', status: 'Keep', visits: 0, summary: null},
        ]},
      };
      for (const [name, resource, key, collection, writable] of [
        ['salesforce', 'Contacts', 'contact_key', 'directory', true],
        ['outreach', 'Leads', 'lead_key', 'inbox', true],
        ['outreach', 'Control', 'audit_key', 'controls', false],
      ] as const) {
        const connection = catalog.connections[name];
        connection.views.push({...view, resource, schema: {
          [key]: {type: 'string', nullable: false},
          status: {type: 'string', nullable: false},
          visits: {type: 'int64', nullable: false},
          summary: {type: 'string', nullable: true},
        }, facts: {relation_keys: {candidate_keys: [[key]]}}});
        connection.query_aliases.push({name: name + '.' + resource.toLowerCase(), resource});
        connection.data.push({resource, primary_identity: key,
          items_path: ['crossover', collection, 'rows'], key_path: ['crossover', collection, 'key']});
        if (writable) connection.writes.push({...writeTarget, resource, primary_identity: key,
          writable_fields: ['status'], aliases: [name + '.' + resource]});
      }
      // Independent declarations exercise exact and prefix overlap across
      // connections before either target opens the shared data file.
      if (name !== 'deal-review-plural') {
        const leads = catalog.connections.outreach.data.find(binding => binding.resource === 'Leads')!;
        leads.items_path = name === 'deal-review-overlapping-writes'
          ? ['crossover', 'directory', 'rows'] : ['crossover', 'directory', 'rows', 'nested'];
      }
      files['connectors.json'] = JSON.stringify(connectors) + '\n';
      files['mock/catalog.json'] = JSON.stringify(catalog) + '\n';
      files['mock/data.json'] = JSON.stringify(data) + '\n';
    }
    for (const [originalPath, original] of Object.entries(files)) {
      // Cold approval selects the original write implementation metadata only.
      // Missing Model registry/Task/answers and payload prove those are not replayed.
      if (name === 'deal-review-approval' && !['actql.config.json', 'connectors.json',
        'mock/catalog.json'].includes(originalPath)) continue;
      if (name === 'deal-review-missing' && originalPath === 'mock/data.json') continue;
      if (name === 'deal-review-missing-task' && originalPath === 'model-tasks/deal-review.v1.yaml') {
        // Reach the actual missing-file Reader boundary, with its owned Root
        // present. An absent parent instead tests Root construction refusal.
        mkdirSync(dirname(join(path, originalPath)), {recursive: true, mode: 0o700});
        continue;
      }
      let relative = originalPath;
      let body = name === 'deal-review-wrong-task' && relative === 'model-tasks/deal-review.v1.yaml'
        ? original.replace('task: model-task:deal-review.v1', 'task: model-task:foreign.v1') : original;
      if (name === 'deal-review-wrong-answer' && relative === 'mock/deal-review.v1.answers.yaml') {
        body = original.replace('changed: true', 'changed: "not-a-boolean"');
      }
      if (name === 'deal-review-nested-registry') {
        // A distinct locator-only case, never retagged as the exact template.
        if (relative === 'actql.config.json') body = original.replace('./model-tasks.json', './registry/model-tasks.json');
        if (relative === 'model-tasks.json') {
          relative = 'registry/model-tasks.json';
          body = original.replace('./model-tasks/deal-review.v1.yaml', '../model-tasks/deal-review.v1.yaml');
        }
      }
      mkdirSync(dirname(join(path, relative)), {recursive: true, mode: 0o700});
      write(path, relative, body);
    }
  }
  for (const [name, readSide] of [['typed-file-effect', true], ['write-only-file-effect', false]] as const) {
    const path = directory(name);
    const base = projectTemplateFiles('deal-review-mock');
    const connectors = JSON.parse(base['connectors.json']) as {connections: Record<string, unknown>};
    const catalog = JSON.parse(base['mock/catalog.json']) as {connections: Record<string, MockConnection>};
    if (readSide) {
      const id = {type: 'string', nullable: false};
      catalog.connections.drive = {
        views: [{resource: 'files', resource_kind: 'record', data_classification: 'internal',
          schema: {id, note: id}, facts: {relation_keys: {candidate_keys: [['id']]}}}],
        query_aliases: [{name: 'drive.files', resource: 'files'}],
        data: [{resource: 'files', primary_identity: 'id',
          items_path: ['drive', 'files', 'rows'], key_path: ['drive', 'files', 'key']}],
        writes: [],
      };
    } else {
      delete connectors.connections.drive;
      delete catalog.connections.drive;
    }
    mkdirSync(join(path, 'mock'), {mode: 0o700});
    write(path, 'connectors.json', JSON.stringify(connectors));
    write(path, 'mock/catalog.json', JSON.stringify(catalog));
    write(path, 'model-tasks.json', models);
  }
  const sharedProject = threeWriteMockProject(), sharedFile: Readonly<Record<string, string>> = sharedProject.files;
  const modelFixture = projectTemplateFiles('deal-review-mock');
  const sharedFileRegistryModes = ['empty-models', 'unselected-model', 'foreign-answer'] as const;
  for (const mode of sharedFileRegistryModes) {
    const path = directory(`shared-file-${mode}`);
    mkdirSync(join(path, 'mock'), {mode: 0o700});
    for (const file of ['connectors.json', 'mock/catalog.json']) write(path, file, sharedFile[file]);
    const configuration = JSON.parse(sharedFile['actql.config.json']);
    if (mode === 'foreign-answer') {
      configuration.mock.answers = {'model-task:unknown.v1': './mock/unknown.answers.yaml'};
    }
    write(path, 'actql.config.json', JSON.stringify(configuration));
    write(path, 'model-tasks.json', mode === 'empty-models' ? sharedFile['model-tasks.json'] : modelFixture['model-tasks.json']);
    write(path, sharedProject.programFile, sharedFile[sharedProject.programFile]);
    write(path, 'mock/data.json', sharedFile['mock/data.json']);
  }
  for (const [name, project] of [
    ['model-leading-delete', {files: nativeModelLeadingDeleteFiles()}],
    ['shared-file-mixed-delete-update', mixedDeleteUpdateMockProject()],
    ['same-resource-mixed-delete-update', sameResourceMixedMockProject()],
    ['second-target-decision', secondTargetDecisionMockProject()],
  ] as const) {
    const projectRoot = directory(name);
    for (const [file, contents] of Object.entries(project.files)) {
      mkdirSync(dirname(join(projectRoot, file)), {recursive: true, mode: 0o700});
      write(projectRoot, file, contents);
    }
  }
  const create = directory('source-free-create');
  for (const [file, contents] of Object.entries(fileCreateMockProject().files)) {
    mkdirSync(dirname(join(create, file)), {recursive: true, mode: 0o700});
    write(create, file, contents);
  }
  const nullable = directory('nullable-mock');
  for (const [file, contents] of Object.entries(nullableMockFiles)) {
    mkdirSync(dirname(join(nullable, file)), {recursive: true, mode: 0o700});
    write(nullable, file, contents);
  }
  // Independent oracle for the SAME public File-facts consumer. The missing
  // payload case still supplies only its original locator/catalogue metadata.
  const missing = join(root, 'deal-review-missing');
  const scope = JSON.stringify({catalog: readFileSync(join(missing, 'mock/catalog.json'), 'utf8'),
    connection: 'drive', connector: 'drive', dataPath: join(missing, 'mock/data.json')});
  const scopeCid = 'sha256:' + createHash('sha256').update(scope).digest('hex');
  // The issuer case projects this public document in memory. Keep the missing
  // payload locator absent, and derive its oracle from the independent ASCII
  // canonical identity preimage rather than the Native issuer's output.
  const resource = JSON.stringify({collection: 'files', identity: 'file-acme-notes', scope: scopeCid});
  const data = JSON.parse(projectTemplateFiles('deal-review-mock')['mock/data.json']) as DealReviewData;
  const contentDigests = Object.fromEntries(data.drive.files.rows.map(row => [row.id,
    'sha256:' + createHash('sha256').update(Buffer.from(row.content_utf8, 'utf8')).digest('hex')]));
  return {ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT: root,
    ACTQL_TEST_NATIVE_CONTENT_DIGESTS: JSON.stringify(contentDigests),
    ACTQL_TEST_NATIVE_QUERY_CONTRACT: readFileSync(new URL('../spec/contracts/actql-query-acquisition.json', import.meta.url), 'utf8'),
    ACTQL_TEST_NATIVE_EVIDENCE_CONTRACT: readFileSync(new URL('../spec/contracts/actql-query-process-evidence.json', import.meta.url), 'utf8'),
    ACTQL_TEST_NATIVE_MOCK_DRIVE_SCOPE_CID: scopeCid,
    ACTQL_TEST_NATIVE_MOCK_FILE_DATA: projectTemplateFiles('deal-review-mock')['mock/data.json'],
    ACTQL_TEST_NATIVE_MOCK_FIRST_RESOURCE_CID: 'sha256:' + createHash('sha256').update(resource).digest('hex')};
}

// Every compiler-selected case retains a fresh Store. Later component cases
// require their original earlier ports too; the original Source-closure/Effect
// cases keep their separate selections. Ambient flags cannot retarget a case.
export function nativeProjectContentCaseFixture(namespace: string, index: number, projectRoot: string) {
  assert(Number.isInteger(index) && index >= 0 && index <= 19,
    'An exact original Native Content case index is required');
  // The three authored Lookup cases extend the original captured-page inputs.
  // Existing cases 13..15 moved to 16..18 and retain every original role.
  const lookupCompletion = index >= 13 && index <= 15;
  // The appended whole-Source Unit case uses the existing Source-artifact
  // inputs, including their original raw file, in its own fresh Store.
  const sourceUnitEvidence = index === 19;
  const originalIndex = sourceUnitEvidence ? 8 : index === 0 || lookupCompletion ? 11 :
    index >= 16 ? index - 4 : index - 1;
  const selected = (first: number, last = 11) => originalIndex >= first && originalIndex <= last;
  const raw = selected(2) ? readFileSync(join(projectRoot, 'deal-review/mock/data.json')) : undefined;
  const store = join(namespace, 'content-store');
  mkdirSync(store, {mode: 0o700});
  return {ACTQL_TEST_NATIVE_METADATA_REMAINDER: index === 0 ? '1' : undefined,
    ACTQL_TEST_NATIVE_CONTENT_LOOKUPS: originalIndex === 0 ? '1' : '2',
    ACTQL_TEST_NATIVE_LOOKUP_COMPLETION: lookupCompletion ? '1' : undefined,
    ACTQL_TEST_NATIVE_LOOKUP_DEPENDENCIES: index === 14 || index === 15 ? '1' : undefined,
    ACTQL_TEST_NATIVE_LOOKUP_CLOSURE: index === 15 ? '1' : undefined,
    ACTQL_TEST_NATIVE_SOURCE_UNIT_EVIDENCE: sourceUnitEvidence ? '1' : undefined,
    ACTQL_TEST_NATIVE_RAW_SNAPSHOT: selected(2) ? '1' : undefined,
    // The actual authored input file, independently of any capture/Store output.
    ACTQL_TEST_NATIVE_RAW_SNAPSHOT_CID: raw === undefined ? undefined :
      'sha256:' + createHash('sha256').update(raw).digest('hex'),
    ACTQL_TEST_NATIVE_RAW_SNAPSHOT_BYTES: raw === undefined ? undefined : String(raw.length),
    ACTQL_TEST_NATIVE_BATCH_PLAN: selected(3) ? '1' : undefined,
    ACTQL_TEST_NATIVE_ACTIVATION: selected(4) ? '1' : undefined,
    ACTQL_TEST_NATIVE_RAW_STORE: selected(5) ? '1' : undefined,
    ACTQL_TEST_NATIVE_RAW_STORE_REFUSAL: originalIndex === 6 || originalIndex === 10 ? '1' : undefined,
    ACTQL_TEST_NATIVE_LEFT_IDENTITY: selected(7) ? '1' : undefined,
    ACTQL_TEST_NATIVE_SOURCE_ARTIFACTS: selected(8) ? '1' : undefined,
    ACTQL_TEST_NATIVE_ATTEMPT_USAGE: selected(9) ? '1' : undefined,
    ACTQL_TEST_NATIVE_MODEL_SOURCE_CLOSURE: selected(8) || originalIndex === 13 ? '1' : undefined,
    ACTQL_TEST_NATIVE_CAPTURED_PAGE: originalIndex === 11 ? '1' : undefined,
    ACTQL_TEST_NATIVE_EFFECT_PLAN_ONLY: originalIndex === 14 ? '1' : undefined,
    ACTQL_TEST_NATIVE_STORE_ROOT: store};
}
