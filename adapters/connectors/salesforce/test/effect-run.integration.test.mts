import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import * as generatedMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {withFixtureConnector} from '../../../host-common/connector-manifest.fixture.mjs';
import {fundedClientPreparation} from '../../../host-node/funded-client-preparation.fixture.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson} from '../../../host-common/publication-contract-control.fixture.mjs';

type PreparationRuntime = Parameters<typeof fundedClientPreparation>[1]['moon'];
type SchemaField = {nullable: boolean; type: string};
type GeneratedMapping = {body: string; declared: {catalog: string; source_views: readonly string[];
  contracts: readonly string[]; manifest_entry: string}};
type EffectFixtureOptions = {splitSource?: boolean; splitEffectSource?: string; writeKind?: string;
  memberIds?: readonly string[]; target?: string; mappingRef?: string; sourceIds?: readonly string[];
  continueMembers?: readonly string[]; generated?: GeneratedMapping; labels?: readonly (string | null)[]};
const moon = generatedMoon as typeof generatedMoon & PreparationRuntime;
const fixture = new URL('../../../../packages/sdk/fixtures/', import.meta.url);

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;

const hashWithoutSelf = (value: Record<string, unknown>, selfKey: string) => {
  const body = {...value};
  delete body[selfKey];
  return `sha256:${createHash('sha256').update(JSON.stringify(body))
    .digest('hex')}`;
};

const canonicalHashWithoutSelf = (value: Record<string, unknown>, selfKey: string) => {
  const body = {...value};
  delete body[selfKey];
  return `sha256:${createHash('sha256').update(canonicalJson(body))
    .digest('hex')}`;
};

const canonicalHash = (value: unknown) => `sha256:${createHash('sha256')
  .update(canonicalJson(value)).digest('hex')}`;

async function effectFixture({splitSource = false,
  splitEffectSource = 'consumer', writeKind = 'create',
  memberIds = ['save'], target = 'connector://crm/account',
  mappingRef = 'mapping:crm.account.v1', sourceIds,
  continueMembers = [], generated, labels}: EffectFixtureOptions = {}) {
  const [documentBody, environmentBody] = await Promise.all([
    readFile(new URL('values.json', fixture), 'utf8'),
    readFile(new URL('values.environment.json', fixture), 'utf8'),
  ]);
  const targetSchema = {
    additional_properties: false,
    fields: {
      Id: {nullable: false, type: sourceIds || writeKind === 'create' ?
        'string' : 'number'},
      Name: {nullable: true, type: sourceIds ? 'string' : 'number'},
    } as Record<string, SchemaField>,
    nullable: false,
    type: 'object',
  };
  if (writeKind === 'create' && sourceIds) {
    targetSchema.fields.External_Key__c = {nullable: false,
      type: 'string'};
  }
  const mapping = {
    connector_manifest_cid: cid('a'),
    conversions: [],
    mapping_contract_cid: '',
    mapping_ref: mappingRef,
    minimum_approval: 'none',
    permission_rules: [{
      effect_kind: writeKind, permissions: ['scope:' + writeKind],
      selector_class: writeKind === 'create' ? 'none' :
        writeKind === 'upsert' ? 'key' : 'id',
      write_fields: writeKind === 'create' && sourceIds ?
        ['Name', 'External_Key__c'] : ['Name'],
    }],
    primary_identity: 'Id',
    required_fields: writeKind === 'create' && sourceIds ?
      ['External_Key__c'] : [],
    required_permissions: [],
    resource_identity_cid: cid('b'),
    row_mapping: writeKind === 'create' && sourceIds ? {
      Name: {field: 'id', null_behavior: 'reject'},
      External_Key__c: {field: 'id', null_behavior: 'reject'},
    } : {Name: {field: 'id', null_behavior: 'reject'}},
    schema: 'actql.mapping_contract/0.1',
    target_ref: target,
    target_schema: targetSchema,
    target_schema_identity: `sha256:${createHash('sha256')
      .update(canonicalJson(targetSchema)).digest('hex')}`,
    version: 'salesforce-v1',
    writable_fields: writeKind === 'create' && sourceIds ?
      ['Name', 'External_Key__c'] : ['Name'],
  };
  mapping.mapping_contract_cid = writeKind === 'create' && sourceIds
    ? canonicalHashWithoutSelf(mapping, 'mapping_contract_cid')
    : hashWithoutSelf(mapping, 'mapping_contract_cid');
  const environmentDocument = JSON.parse(environmentBody);
  if (generated === undefined) {
    mapping.connector_manifest_cid = withFixtureConnector(environmentDocument,
      mapping.target_ref);
    mapping.mapping_contract_cid = canonicalHashWithoutSelf(mapping,
      'mapping_contract_cid');
  } else {
    // A Site-generated execution Mapping with its declaration's Catalog and
    // manifest entry; no hand-written Mapping.
    Object.assign(mapping, JSON.parse(generated.body));
    for (const key of Object.keys(mapping)) {
      if (!(key in JSON.parse(generated.body))) delete (mapping as Record<string, unknown>)[key];
    }
    const byBody = (texts: readonly string[]) => texts.map(text => JSON.parse(text)).sort(
      (a, b) => canonicalHash(a) < canonicalHash(b) ? -1 : 1);
    environmentDocument.connector_catalogs = [
      JSON.parse(generated.declared.catalog)];
    environmentDocument.source_views = byBody(
      generated.declared.source_views);
    environmentDocument.contract_registry = byBody(
      generated.declared.contracts);
    environmentDocument.connector_manifest = {version: 'actql-connectors/0.1',
      connectors: [JSON.parse(generated.declared.manifest_entry)]};
  }
  environmentDocument.mapping_contracts = [mapping];
  environmentDocument.evidence_bundle_cid = canonicalHashWithoutSelf(
    environmentDocument, 'evidence_bundle_cid');
  const environment = moon.clientProgramCheckEnvironment(
    canonicalJson(environmentDocument),
    environmentDocument.evidence_bundle_cid,
    false, false, true, false, false, false, false,
  );
  assert.ok(environment);
  const document = JSON.parse(documentBody);
  if (sourceIds) {
    document.stages[0].steps[0].values.schema.id.type = 'string';
    document.stages[0].steps[0].values.rows = sourceIds.map(id => ({id}));
  }
  if (labels) {
    // A nullable label beside each id: some rows carry null.
    document.stages[0].steps[0].values.schema.label = {type: 'string',
      nullable: true};
    document.stages[0].steps[0].values.rows = sourceIds!.map((id, index) =>
      ({id, label: labels[index]}));
    document.stages[0].results.rows.fields = ['id', 'label'];
  }
  const write = writeKind === 'create'
    ? {target, mapping: mapping.mapping_ref,
      from: {result: 'rows'}}
    : {target, mapping: mapping.mapping_ref,
      from: {result: 'rows'},
      [writeKind === 'upsert' ? 'key' : 'id']: 'id',
      set: {Name: {field: 'id'}}};
  const effects = Object.fromEntries(memberIds.map(id =>
    [id, {[writeKind]: continueMembers.includes(id)
      ? {...write, on_item_failure: 'continue'} : write}]));
  document.stages[0].effects = effects;
  if (splitSource) {
    delete document.stages[0].effects;
    document.stages.push({
      id: 'middle',
      inputs: {rows: {result: {stage: 'source', result: 'rows'}}},
      steps: [
        // An ordinary source-free producer/import chain feeding terminal Effects.
        {select: ['id'], as: 'projected'},
        {from: 'projected', take: 2, as: 'selected'},
      ],
      results: {
        rows: {from: 'selected', fields: ['id']},
        early: {from: 'projected', fields: ['id']},
      },
    }, {
      id: 'consumer',
      inputs: {rows: {result: {stage: 'middle', result: 'rows'}}},
      steps: [{take: 2, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects,
    });
    document.results.answer.from.stage = 'consumer';
    if (splitEffectSource !== 'consumer') {
      document.stages.pop();
      document.results.answer.from.stage = 'middle';
      document.stages[1].effects = Object.fromEntries(memberIds.map(id =>
        [id, {[writeKind]: {
          ...write,
          from: {result: splitEffectSource === 'early' ? 'early' : 'rows'},
        }}]));
    }
  }
  return {document: JSON.stringify(document), environment,
    environmentWire: canonicalJson(environmentDocument),
    mappingCid: mapping.mapping_contract_cid};
}

test('three independent acquired roots retain their checked inventory through Effect compilation',
  async t => {
    const terminal = await effectFixture({splitSource: true,
      writeKind: 'create', memberIds: ['save', 'save_again'],
      sourceIds: ['001000000000001', '001000000000002']});
    const terminalOutcome = moon.clientProgramPrepareEffectComputationWithParameters(
      terminal.document, 'json', terminal.environment, undefined, []);
    const supported = moon.clientProgramEffectPreparationReady(terminalOutcome);
    assert.ok(supported, moon.clientProgramEffectPreparationIssueCode(terminalOutcome));
    // The shared source-free DAG compiler now supports this terminal shape.
    // Compilation alone is not a claim that its public publication is closed.
    checked(moon.clientProgramCompileLocalEffects(supported));
    const acquired = await effectFixture({splitSource: true,
      writeKind: 'update', memberIds: ['save', 'save_again']});
    const program = JSON.parse(acquired.document);
    // The checked acquired prefix may feed multiple Local Units. Their number
    // is not an unsupported-shape witness for the current compiler.
    program.stages[0].inputs = {remote: {connector: 'crm/main', resource: 'r'}};
    program.stages[0].steps = [{select: ['id'], as: 'selected'}];
    const environmentDocument = JSON.parse(acquired.environmentWire);
    const sourceEnvironment = JSON.parse(await readFile(new URL(
      '../../../host-node/fixtures/query-amount-environment.json', import.meta.url), 'utf8'));
    for (const name of ['schema_snapshots', 'connector_capabilities',
      'connector_catalogs', 'source_views', 'contract_registry']) {
      environmentDocument[name] = [...environmentDocument[name], ...sourceEnvironment[name]]
        .sort((left, right) => canonicalHash(left) < canonicalHash(right) ? -1 : 1);
    }
    withFixtureConnector(environmentDocument, 'connector://crm/main/r#v');
    environmentDocument.evidence_bundle_cid = canonicalHashWithoutSelf(
      environmentDocument, 'evidence_bundle_cid');
    const environment = moon.clientProgramCheckEnvironment(canonicalJson(environmentDocument),
      environmentDocument.evidence_bundle_cid, false, false, true, false, false, false, false);
    assert.ok(environment);
    const preparation = await fundedClientPreparation(t, {moon, environment, allowEffects: true, http: true});
    assert.equal(typeof preparation.prepareRequest, 'function');
    const prepare = preparation.prepare;
    const acquiredPrepared = await prepare({kind: 'aql',
      input: {text: JSON.stringify(program), format: 'json'},
      parameters: null});
    checked(moon.clientProgramCompileLocalEffects(acquiredPrepared));
    // Three acquired roots are now supported. Keep each root in a public
    // Result so the real compiler must retain the full checked inventory.
    for (const id of ['source_b', 'source_c']) {
      const source = structuredClone(program.stages[0]);
      source.id = id;
      program.stages.splice(1, 0, source);
      program.results[id] = {from: {stage: id, result: 'rows'}};
    }
    const threeRoots = await prepare({kind: 'aql',
      input: {text: JSON.stringify(program), format: 'json'}, parameters: null});
    checked(moon.clientProgramCompileLocalEffects(threeRoots));
    // Runtime publication is covered by the existing required ordinary
    // three-Source approval/Result/cold-Saved consumer. This real compiler
    // case grants no I/O authority and no longer invents a count refusal.
  });
