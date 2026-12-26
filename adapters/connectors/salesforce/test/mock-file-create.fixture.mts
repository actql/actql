import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {projectTemplateFiles} from '../../../../packages/native-cli/lib/project-template.mjs';
import {multipleTargetMockProjectFiles} from '../../../host-node/fixtures/mock-multiple-targets.fixture.mjs';

export function fileCreateMockProject({fromSource = false, fromModel = false} = {}) {
  const rows = [fromModel ? {group: 'low', value: 'stable usage'} : {group: 'inserted', value: null}];
  const sourceBacked = fromSource || fromModel;
  const answersFile = 'mock/churn-risk.v1.answers.yaml';
  const text = {nullable: false, type: 'string'};
  const nullable = {nullable: true, type: 'string'};
  const mapping = 'mapping:salesforce/Account/create-' + createHash('sha256').update(JSON.stringify({
    key: null, kind: 'create', resource: 'Account',
    row_mapping: {group: {field: 'group', null_behavior: 'reject'}, value: {field: 'value', null_behavior: 'write_null'}},
    target_schema: {additional_properties: false, fields: {group: text, id: text, value: nullable},
      nullable: false, type: 'object'}, write_fields: ['group', 'value'],
  })).digest('hex').slice(0, 16) + '.v1';
  const files: Record<string, string> = {...multipleTargetMockProjectFiles()};
  delete files['multiple-targets.program.json'];
  const catalog = JSON.parse(files['mock/catalog.json']);
  const {views, writes} = catalog.connections.salesforce;
  views[0].schema.value.nullable = true;
  Object.assign(writes[0], {operation: 'create', permission: 'salesforce:record:create',
    writable_fields: ['group', 'value'], write_null_fields: ['value']});
  if (sourceBacked) {
    const contacts = views.find((view: {resource: string}) => view.resource === 'Contact');
    assert(contacts);
    contacts.schema.value.nullable = true;
    const source = JSON.parse(files['mock/data.json']);
    const contact = source.salesforce.Contact.rows.find((row: {id: string}) => row.id === 'c1');
    assert(contact);
    contact.group = 'inserted';
    contact.value = null;
    files['mock/data.json'] = JSON.stringify(source, null, 2) + '\n';
  }
  files['mock/catalog.json'] = JSON.stringify(catalog);
  if (fromModel) {
    const model = projectTemplateFiles('churn-risk-mock');
    const project = JSON.parse(files['actql.config.json']);
    project.mock.answers = JSON.parse(model['actql.config.json']).mock.answers;
    files['actql.config.json'] = JSON.stringify(project);
    for (const name of ['model-tasks.json', 'model-tasks/churn-risk.v1.yaml', answersFile]) files[name] = model[name];
  }
  const programFile = 'file-create.program.json';
  const input = sourceBacked ? {
    inputs: {contacts: {connector: 'salesforce', resource: 'Contact'}},
    from: 'contacts',
    steps: [
      {filter: {eq: [{field: 'id'}, {literal: 'c1'}]}},
      ...(fromModel ? [
        {assert_rows: {unique_by: ['id']}},
        {infer: {contract: 'model-task:churn-risk.v1', key: 'id', on_non_success: 'fail',
          input: {notes: {field: 'group'}, active_users: {cast: {target: {type: 'int64'}, value: {literal: '17'}}},
            trend: {literal: 'declining'}}}, as: 'assessment'},
        {filter: "outcome = 'ok' AND value.level = 'low'"},
        {derive: {proposal_group: {property: {value: {field: 'value'}, name: 'level'}},
          proposal_value: {property: {value: {field: 'value'}, name: 'reason'}}}},
        {select: [{group: 'proposal_group'}, {value: 'proposal_value'}], as: 'proposals'},
      ] : [{select: ['group', 'value'], as: 'proposals'}]),
    ],
  } : {inputs: {}, steps: [{values: {schema: {group: text, value: nullable}, rows}, as: 'proposals'}]};
  files[programFile] = JSON.stringify({
    version: 'actql/0.1', id: fromModel ? 'fixture.mock-inferred-file-create' : 'fixture.mock-file-create', stages: [{
      id: 'apply', ...input,
      results: {rows: {from: 'proposals', fields: ['group', 'value']}},
      effects: {create_account: {create: {target: 'connector://salesforce/Account', mapping,
        from: {result: 'rows'}}}},
    }], results: {main: {from: {stage: 'apply', result: 'rows'}}},
  });
  const before = files['mock/data.json'];
  const after = {state: 'present', value: rows[0]};
  const contentCid = 'sha256:' + createHash('sha256').update(JSON.stringify({
    value: after, version: 'actql-effect-content-row/0.1',
  })).digest('hex');

  function assertCreatedFile(bytes: string) {
    const accounts: readonly Readonly<{id?: string}>[] = JSON.parse(bytes).salesforce.Account.rows;
    const inserted = accounts.at(-1);
    assert.match(inserted?.id ?? '', /^[0-9a-f]{64}$/u);
    assert.equal(accounts.length, 3);
    assert.equal(new Set(accounts.map(row => row.id)).size, 3);
    const anchor = '"value": "keep-account"\n        }';
    assert.equal(before.split(anchor).length, 2);
    const added = JSON.stringify({group: rows[0].group, id: inserted!.id, value: rows[0].value});
    assert.equal(bytes, before.replace(anchor, anchor + ',' + added),
      'CREATE must add exactly one row and preserve every original byte');
  }
  return {files, programFile, before, rows, resultName: 'main', assertCreatedFile,
    model: fromModel ? {rows: 1, answersFile} : undefined,
    changes: [{kind: 'create' as const, resource: 'Account', id: {content_cid: contentCid, occurrence: 0}, after}]};
}
