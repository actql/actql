import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {machineCid} from './actql-spec-family.mjs';

type Catalog = {
  applicability: {
    actual_completions?: string;
    audit_work_limit?: number;
    mapping_conversions?: string;
    selector_classes?: string[];
    normalization_journal_limits?: object;
    effect_kind?: string;
    change_sources?: string[];
  };
  profile: string;
  rules: {id: string}[];
  version: string;
};
type CatalogSchema = {additionalProperties: boolean; required: string[]; properties: Record<string, unknown>};
type Fixture = {catalog_preimage: string; catalog_cid: string;
  journal_preimage: string; journal_cid: string; journal_wire: string};

// Independent canonical vectors: no product issuer is invoked to form them.
const catalogPreimage = "{\"applicability\":{\"actual_completions\":\"zero; nonempty-or-unconnected-completion-refuses\",\"audit_work_limit\":10000,\"change_sources\":[\"field\",\"scalar_literal\"],\"compatibility\":\"existing-catalogs-and-saved-original-recipe-bytes-unchanged\",\"computation\":\"existing-common-original-occurrence-normalization-audit; execution-requirements-retained\",\"effect_kind\":\"mapped_update\",\"mapping_conversions\":\"none\",\"parameter_origins\":[\"supplied\",\"default\"],\"proof\":\"same-original-CheckedProgram-complete-requirement-closure-and-static-update-Mapping-owners\",\"scope\":\"fresh-normalization-only; no-operation-support-Model-Effect-approval-resource-or-current-grant\",\"selector_classes\":[\"id\"],\"source_selection\":\"explicit-original-resolver-selection; no-Source-authority\"},\"profile\":\"actql-local-common-update-completion-free/0.1\",\"rules\":[],\"version\":\"actql-normalization-rule-catalog/0.1\"}";
const catalogCid = "sha256:1263116a02d125a0c66f2445a175075d4ec333e56f3d003d35e9d51065fecf8f";
const journalPreimage = "{\"entries\":[],\"rule_catalog_cid\":\"sha256:1263116a02d125a0c66f2445a175075d4ec333e56f3d003d35e9d51065fecf8f\",\"version\":\"actql-normalization-journal/0.1\"}";
const journalCid = "sha256:8b5172ca35db5cd4f35b8e6bbde52243d92b9e9027c2fc4568b8d66a5334ffb1";
const cid = (wire: string) => 'sha256:' + createHash('sha256').update(wire, 'utf8').digest('hex');
const load = <Value = unknown,>(suffix: string): Value => JSON.parse(readFileSync(new URL('../spec/contracts/actql-local-common-update-completion-free-' + suffix, import.meta.url), 'utf8'));

test('common update closed schema preserves zero-completion and separate execution obligations', () => {
  const schema = load<CatalogSchema>('catalog.schema.json'), expected = JSON.parse(catalogPreimage) as Catalog;
  assert.equal(schema.additionalProperties, false);
  assert.deepEqual(schema.required.toSorted(), Object.keys(expected).toSorted());
  for (const field of ['applicability', 'profile', 'version'] as const) {
    assert.deepEqual(schema.properties[field], {const: expected[field]});
  }
  assert.deepEqual(schema.properties.rules, {type: 'array', maxItems: 0});
  assert.equal(expected.applicability.actual_completions, 'zero; nonempty-or-unconnected-completion-refuses');
  assert.equal(expected.applicability.mapping_conversions, 'none');
  assert.deepEqual(expected.applicability.selector_classes, ['id']);
});

test('mapped file mutation catalogue keeps the original sole-view rule and its own journal identity', () => {
  const read = <Value,>(name: string): Value => JSON.parse(readFileSync(new URL('../spec/contracts/' + name, import.meta.url), 'utf8'));
  const file = read<Catalog>('actql-local-common-file-mutation-normalization-catalog.json');
  const update = read<Catalog>('actql-local-common-update-source-normalization-catalog.json');
  assert.deepEqual(file.rules, update.rules);
  assert.equal(file.applicability.effect_kind, 'mapped_update_or_delete; at-least-one-correlated-delete');
  assert.deepEqual(file.applicability.change_sources, ['update:field', 'update:scalar_literal', 'delete:none']);
  assert.deepEqual(file.applicability.normalization_journal_limits, update.applicability.normalization_journal_limits);
  const catalog = 'sha256:285121175723e4625c80ad55a9603140a83035d4ee2d4a38ff3ea581f61f8523';
  assert.equal(machineCid(file), catalog);
  const journal = JSON.stringify({entries: [], rule_catalog_cid: catalog, version: 'actql-normalization-journal/0.1'});
  assert.equal(cid(journal), 'sha256:7093ad10f844e6858a99c0c42325fcf987c80a1469a1b4732a1bf18f73242813');
});

test('one scalar UPSERT has a completion-free catalogue with its own journal identity', () => {
  const catalog = JSON.parse(readFileSync(new URL(
    '../spec/contracts/actql-local-common-scalar-upsert-completion-free-catalog.json', import.meta.url), 'utf8')) as Catalog;
  assert.deepEqual(catalog.rules, []);
  assert.equal(catalog.applicability.effect_kind, 'one_mapped_upsert');
  assert.deepEqual(catalog.applicability.selector_classes, ['key']);
  const expected = 'sha256:42c3c3cc795a5d9cb1ef016c559fb9d020bcea0e7a026577cba8db7a16dd9bc8';
  assert.equal(machineCid(catalog), expected);
  const journal = JSON.stringify({entries: [], rule_catalog_cid: expected, version: 'actql-normalization-journal/0.1'});
  assert.equal(cid(journal), 'sha256:ad46a56b18341ec26887633817704ff6f95506f6b7c8f7eedb888fb7915699f3');
});

test('ordered File mutation catalogue retains its own tuple profile identity', () => {
  const read = (name: string): Catalog => JSON.parse(readFileSync(new URL('../spec/contracts/' + name, import.meta.url), 'utf8'));
  const ordered = read('actql-local-common-ordered-file-mutation-normalization-catalog.json');
  const scalar = read('actql-local-common-file-mutation-normalization-catalog.json');
  assert.deepEqual(ordered.rules, scalar.rules);
  assert.deepEqual(ordered.applicability.selector_classes, ['match_tuple', 'key_tuple']);
  assert.equal(ordered.applicability.effect_kind, 'ordered_file_update_delete_or_upsert');
  assert.equal(ordered.applicability.audit_work_limit, scalar.applicability.audit_work_limit);
  assert.deepEqual(ordered.applicability.normalization_journal_limits, scalar.applicability.normalization_journal_limits);
  const expected = 'sha256:c223b3b669fb28ecb9d3e4f38d88642c93293d37623f775cc41aac79f4ba194b';
  assert.equal(machineCid(ordered), expected);
});

test('mapped CREATE binds the common Source normalization rules to its own catalogue', () => {
  const read = (name: string): Catalog => JSON.parse(readFileSync(new URL('../spec/contracts/' + name, import.meta.url), 'utf8'));
  const create = read('actql-local-common-mapped-create-normalization-catalog.json');
  const update = read('actql-local-common-update-source-normalization-catalog.json');
  assert.deepEqual(create.rules, update.rules);
  assert.deepEqual(create.applicability.selector_classes, ['none']);
  assert.deepEqual(create.applicability.change_sources, ['create:result_field']);
  assert.equal(machineCid(create), 'sha256:2075ece6d128a994a837014da3c1db57c183e0d8908eb17deff99bfab2c84837');
  const ordered = read('actql-local-common-ordered-mapped-create-normalization-catalog.json');
  assert.equal(create.applicability.effect_kind, 'one_mapped_create');
  assert.equal(ordered.applicability.effect_kind, 'ordered_multiple_mapped_creates');
  assert.equal(ordered.applicability.audit_work_limit, create.applicability.audit_work_limit);
  assert.deepEqual(ordered.rules, create.rules);
  assert.deepEqual(ordered.applicability.change_sources, create.applicability.change_sources);
  assert.deepEqual(ordered.applicability.selector_classes, create.applicability.selector_classes);
  assert.equal(machineCid(ordered), 'sha256:d91ad4e72decb8d8be495d80f4e8df949f7e6a9bb353bae5f1cb215e666b3ed3');
});

test('registered Commands retain the original Source rules with a distinct contract and Result proof', () => {
  const read = (name: string): Catalog => JSON.parse(readFileSync(new URL('../spec/contracts/' + name, import.meta.url), 'utf8'));
  const commands = read('actql-local-common-registered-command-normalization-catalog.json');
  const update = read('actql-local-common-update-source-normalization-catalog.json');
  assert.deepEqual(commands.rules, update.rules);
  assert.equal(commands.applicability.audit_work_limit, update.applicability.audit_work_limit);
  assert.deepEqual(commands.applicability.selector_classes, ['command:resource_ref_result_field']);
  assert.deepEqual(commands.applicability.change_sources, ['command:empty_input', 'command:result_field']);
  assert.equal(machineCid(commands), 'sha256:7baef0d1e8bdf7ee8e9cfe0840b9688bcbd547fca94f0394591841b2830becef');
});
