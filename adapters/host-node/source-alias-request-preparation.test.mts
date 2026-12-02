import assert from 'node:assert/strict';
import test from 'node:test';
import {sourceAliasPublication, sourceAliasPublicationOriginal} from './source-alias-publication.mjs';

type Alias = NonNullable<Parameters<typeof sourceAliasPublication>[2]>[number];
const cid = (digit: string) => 'sha256:' + digit.repeat(64);
const environment = Object.freeze({generation: cid('a')});
const alias = Object.freeze({name: 'records', sourceRef: 'connector://local/records#snapshot',
  sourceViewContractCid: cid('b'), schemaContractCid: cid('c')});
function fixture() {
  const admissions: {owner: unknown; wire: string}[] = [];
  const moon: Parameters<typeof sourceAliasPublication>[0] = {
    clientProgramCheckingEnvironmentCid: owner => (owner as typeof environment).generation,
    clientProgramPreparePublicSourceEnvironment(owner, wire) {
      const original = Object.freeze({});
      admissions.push({owner, wire}); return original;
    },
  };
  const install = (request: unknown) => {
    const entry = {...alias, request} as Alias;
    const publication = sourceAliasPublication(moon, environment, [entry]);
    return sourceAliasPublicationOriginal(moon, environment, publication)!;
  };
  return {admissions, install};
}

test('Source alias publication preserves explicit request DATA without filling omitted fields', () => {
  for (const request of [{}, {paths: null, glob: null}, {filter: {nested: {$param: 'business'}}}]) {
    const f = fixture(), original = f.install(request);
    assert.equal(f.admissions.length, 1);
    assert.equal(original.wire, f.admissions[0].wire);
    assert.deepEqual(JSON.parse(original.wire).aliases[0].request, request);
  }
});

test('Source alias publication refuses executable direct request slots before admission', () => {
  for (const request of [null, [], {x: {$param: 'p'}}, {x: {$binding: 1}},
    {get x() {return assert.fail('No request getter');}}]) {
    const f = fixture();
    assert.throws(() => f.install(request), /InvalidPublicSourcePublication/);
    assert.equal(f.admissions.length, 0);
  }
});
