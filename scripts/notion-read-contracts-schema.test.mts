import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {checkNotionReadDeclarationSchema,notionReadDeclarationSchema,notionReadDeclarationsSchema,notionPublicConnectionSchema, type NotionReadProtocol} from './notion-read-contracts-schema.mjs';
import {project} from './generate-client-publication-wire.mjs';
import {structuralWireValidator} from './templates/structural-wire-validator.mjs';
import {verifyIdentity} from './check-canonical-json.mjs';
import {createHash} from 'node:crypto';

type Clause = {oneOf: unknown[]};
type NotionDatabase = {
  $defs: {value_contract: Clause};
  oneOf: [unknown, {properties: {read_contracts?: unknown}; additionalProperties: boolean}];
};
type TestProtocol = NotionReadProtocol & {
  schemas: {
    notion_database_read_declaration: NotionDatabase;
    notion_database_read_declarations: {additionalProperties?: unknown; propertyNames: {minLength: number}};
    notion_public_connection: {
      additionalProperties: boolean;
      properties: {credentials: {required: string[]; properties: {integration_token: Clause}}};
    };
    notion_database_read_snapshot: {
      required: string[];
      additionalProperties: boolean;
      properties: {system_columns?: unknown};
    };
  };
};
type SourceSpan = {source: string; sourceCid: string};
type DatabaseEntry = SourceSpan & {alias: string};
type DatabaseSpan = SourceSpan & {entries: DatabaseEntry[]};
type ConnectionVector = SourceSpan & {
  credentialKind: string;
  credentialReference: string;
  databases: DatabaseSpan | null;
};
type IdentityVector = {
  name: string;
  declaration: {read_contracts: {s: {contract: {enum: string[]}}[]}};
  bodyCid: string;
  canonicalPreimage: string;
};
type Json = null | boolean | number | string | Json[] | {[key: string]: Json};
type SnapshotBody = Record<string, Json> & {
  schema_wire: string;
  schema_cid: string;
  system_columns: boolean;
  declaration_source: string;
  database_response: string;
  selected_data_source_response: string;
};
type SnapshotVector = {body: SnapshotBody; wire: string; source_cid: string};
const read = <T,>(path: string): T => JSON.parse(readFileSync(path, 'utf8')) as T;
const protocol=read<TestProtocol>('spec/contracts/actql-protocol-schemas.json');
const declaration={id:'db',data_source_id:'source',read_contracts:{'n%3Ax':[
  {column:'amount',projection:'value',contract:{type:'decimal',nullable:false,precision:20,scale:2}},
]}};

test('public Notion connection is closed and keeps credential references separate from admitted databases',()=>{
  const {$defs,...schema}=notionPublicConnectionSchema(protocol);
  const schemas = {connection: project(schema), value_contract: project($defs.value_contract)};
  const validate = structuralWireValidator({schemas, extended: true});
  const vectors=read<{vectors: ConnectionVector[]}>('spec/contracts/fixtures/notion-public-connection-vectors.json').vectors;
  for(const vector of vectors)assert.equal(validate(JSON.parse(vector.source), schemas.connection),true);
  const original={connector:'notion',databases:{tasks:declaration},credentials:{integration_token:{env:'NOTION_TOKEN'}}};
  for(const value of [{...original,connector:'Notion'},{...original,extra:true},{...original,databases:null},
    {...original,credentials:{}},{...original,credentials:{integration_token:'inline-secret'}},
    {...original,credentials:{integration_token:{env:'N',path:'key'}}},
    {...original,credentials:{integration_token:{env:''}}},
    {...original,credentials:{integration_token:{env:'N\u0000X'}}},
    {...original,credentials:{integration_token:{env:'N'},other:{env:'OTHER'}}},
    {...original,databases:{tasks:'db',unused:{id:'db2',marker:null}}}]){
    assert.equal(validate(value, schemas.connection),false);
  }
  for(const mutate of [(p: TestProtocol)=>p.schemas.notion_public_connection.additionalProperties=true,
    (p: TestProtocol)=>p.schemas.notion_public_connection.properties.credentials.required=[],
    (p: TestProtocol)=>p.schemas.notion_public_connection.properties.credentials.properties.integration_token.oneOf.pop(),
    (p: TestProtocol)=>p.schema_cids.notion_public_connection='sha256:'+'0'.repeat(64)]){
    const changed=structuredClone(protocol);mutate(changed);assert.throws(()=>checkNotionReadDeclarationSchema(changed));
  }
});

test('independent public connection SOURCE vectors preserve reference spelling and nested declaration spans',()=>{
  const vectors=read<{vectors: ConnectionVector[]}>('spec/contracts/fixtures/notion-public-connection-vectors.json').vectors;
  const hash=(text: string)=>'sha256:'+createHash('sha256').update(text,'utf8').digest('hex');
  for(const vector of vectors){
    assert.equal(hash(vector.source),vector.sourceCid);
    const connection=JSON.parse(vector.source);
    assert.equal(connection.credentials.integration_token[vector.credentialKind],vector.credentialReference);
    assert.equal(Object.hasOwn(connection,'databases'),vector.databases!==null);
    if(vector.databases!==null){
      assert.equal(hash(vector.databases.source),vector.databases.sourceCid);
      assert.deepEqual(JSON.parse(vector.databases.source),connection.databases);
      assert(vector.source.includes(vector.databases.source));
      for(const entry of vector.databases.entries){
        assert.equal(hash(entry.source),entry.sourceCid);
        assert.deepEqual(JSON.parse(entry.source),connection.databases[entry.alias]);
        assert(vector.databases.source.includes(entry.source));
      }
    }
    assert.notEqual(hash(vector.source+' '),vector.sourceCid);
  }
});

test('public database map reuses complete declaration grammar and rejects an invalid unused alias',()=>{
  const schema=notionReadDeclarationsSchema(protocol);
  const {$schema,$defs,...declarationSchema}=notionReadDeclarationSchema(protocol);
  assert.deepEqual(schema.additionalProperties,declarationSchema);
  assert.deepEqual(schema.$defs,$defs);
  assert.deepEqual(schema.propertyNames,{type:'string',minLength:1});
  const { $defs:mapDefinitions, ...mapBody }=schema;
  assert.deepEqual(mapDefinitions,$defs);
  const schemas = {aliases: project(mapBody), value_contract: project($defs.value_contract)};
  const validate = structuralWireValidator({schemas, extended: true});
  for(const value of [{},{tasks:'db',accounts:declaration},{'é':'db','é':'db2'}])assert.equal(validate(value, schemas.aliases),true);
  for(const value of [null,[], 'db',{'':'db'},{tasks:'db',unused:null},
    {tasks:'db',unused:{id:'db2',read_contracts:{p:[{column:'x',projection:'value',contract:{type:'bad',nullable:false}}]}}}]){
    assert.equal(validate(value, schemas.aliases),false);
  }
  for(const change of [(p: TestProtocol)=>delete p.schemas.notion_database_read_declarations.additionalProperties,
    (p: TestProtocol)=>p.schemas.notion_database_read_declarations.propertyNames.minLength=0,
    (p: TestProtocol)=>p.schema_cids.notion_database_read_declarations='sha256:'+'0'.repeat(64)]){
    const changed=structuredClone(protocol);change(changed);assert.throws(()=>checkNotionReadDeclarationSchema(changed));
  }
});

test('independent alias source vectors keep every original value span and spelling',()=>{
  const vectors=read<{vectors: DatabaseSpan[]}>('spec/contracts/fixtures/notion-read-declarations-vectors.json').vectors;
  const hash=(text: string)=>'sha256:'+createHash('sha256').update(text,'utf8').digest('hex');
  for(const vector of vectors){
    assert.equal(hash(vector.source),vector.sourceCid);
    const map=JSON.parse(vector.source);
    assert.deepEqual(Object.keys(map),vector.entries.map(x=>x.alias));
    for(const entry of vector.entries){
      assert.equal(hash(entry.source),entry.sourceCid);
      assert.deepEqual(JSON.parse(entry.source),map[entry.alias]);
      assert(vector.source.includes(entry.source));
      assert.notEqual(hash(entry.source+' '),entry.sourceCid);
    }
  }
  assert.notEqual(vectors[2].entries[0].alias,vectors[2].entries[1].alias);
  assert.notEqual(vectors[1].sourceCid,hash(JSON.stringify(JSON.parse(vectors[1].source))));
});

test('Notion structural declaration reuses the complete checked owner and registered pin',()=>{
  checkNotionReadDeclarationSchema(protocol);
  const schema=notionReadDeclarationSchema(protocol);
  assert.deepEqual(schema.$defs,protocol.schemas.canonical_value_contract.$defs);
  assert.deepEqual(schema.oneOf[1].properties.read_contracts.additionalProperties.items.properties.contract,
    {$ref:'#/$defs/value_contract'});
  for(const change of [(p: TestProtocol)=>delete p.schemas.notion_database_read_declaration.oneOf[1].properties.read_contracts,
    (p: TestProtocol)=>p.schemas.notion_database_read_declaration.oneOf[1].additionalProperties=true,
    (p: TestProtocol)=>p.schemas.notion_database_read_declaration.$defs.value_contract.oneOf.pop(),
    (p: TestProtocol)=>p.schema_cids.notion_database_read_declaration='sha256:'+'0'.repeat(64)]){
    const changed=structuredClone(protocol);change(changed);
    assert.throws(()=>checkNotionReadDeclarationSchema(changed));
  }
});

test('existing generated structural reader checks closed configuration without minting original evidence',()=>{
  const {$defs,...body}=protocol.schemas.notion_database_read_declaration;
  const schemas = {notion: project(body), value_contract: project($defs.value_contract)};
  const validate = structuralWireValidator({schemas, extended: true});
  for(const original of ['db',{id:'db'},{id:'db',unique:'key',marker:'marker'},declaration,
    {id:'db',read_contracts:{}},
    {id:'db',read_contracts:{date:[{column:'start',projection:'start',contract:{type:'date',nullable:false}},
      {column:'end',projection:'end',contract:{type:'date',nullable:true}}]}},
    {id:'db',read_contracts:{state:[{column:'state',projection:'value',contract:{type:'string',nullable:false,enum:[]}}]}}]){
    assert.equal(validate(original, schemas.notion),true);
  }
  for(const original of ['',null,{}, {id:'db',data_source_id:null},{id:'db',extra:true},
    {id:'db',read_contracts:null}, {id:'db',read_contracts:{'':[]}},
    {id:'db',read_contracts:{n:[]}},
    {id:'db',read_contracts:{n:[...declaration.read_contracts['n%3Ax'],...declaration.read_contracts['n%3Ax'],...declaration.read_contracts['n%3Ax']]}},
    {id:'db',read_contracts:{n:[{column:'x',projection:'first',contract:{type:'string',nullable:false}}]}},
    {id:'db',read_contracts:{n:[{column:'x',projection:'value',contract:{type:'decimal',nullable:false,precision:0,scale:0}}]}},
    {id:'db',read_contracts:{n:[{column:'x',projection:'value',contract:{type:'string',nullable:false,enum:null}}]}},
    {id:'db',read_contracts:{n:[{column:'x',projection:'value',contract:{type:'string',nullable:false},grant:true}]}}]){
    assert.equal(validate(original, schemas.notion),false,JSON.stringify(original));
  }
  // Matching role, property kind, complete schema, selected occurrence and
  // actual installation/configuration originals are Common/Host obligations.
});

test('independent declaration preimages preserve old absence and exact checked-contract vector identity',()=>{
  const vectors=read<{values: IdentityVector[]}>('portability/corpus/notion-read-declaration-identities.json');
  for(const item of vectors.values)verifyIdentity(item.declaration,item.bodyCid,item.canonicalPreimage);
  assert.equal(vectors.values[0].canonicalPreimage,'"db"');
  assert.equal(vectors.values[1].canonicalPreimage,'{"id":"db","marker":"marker","unique":"key"}');
  const original=vectors.values.find(x=>x.name==='ordered-text-constraints');
  assert(original);
  for(const enumeration of [['low','medium'],['medium','low','low'],[]]){
    const changed=structuredClone(original.declaration);
    changed.read_contracts.s[0].contract.enum=enumeration;
    assert.throws(()=>verifyIdentity(changed,original.bodyCid,original.canonicalPreimage));
  }
});

test('saved Notion read snapshot pins a closed representation without admitting its embedded originals',()=>{
  checkNotionReadDeclarationSchema(protocol);
  const schema=protocol.schemas.notion_database_read_snapshot;
  assert.deepEqual(schema.required,['database_response','declaration_source','schema_cid','schema_wire',
    'selected_data_source_response','system_columns','version']);
  assert.equal(schema.additionalProperties,false);
  const schemas = {snapshot: project(schema)};
  const validate = structuralWireValidator({schemas, extended: true});
  const vectors=read<{vectors: SnapshotVector[]}>('spec/contracts/fixtures/notion-read-snapshot-vectors.json').vectors;
  for(const original of vectors){
    assert.equal(validate(original.body, schemas.snapshot),true);
    for(const changed of [{...original.body,extra:true},{...original.body,system_columns:null},
      {...original.body,version:'other'},{...original.body,schema_cid:'sha256:'+'A'.repeat(64)}]){
      assert.equal(validate(changed, schemas.snapshot),false);
    }
    for(const key of schema.required){const changed={...original.body};delete changed[key];assert.equal(validate(changed, schemas.snapshot),false);}
  }
  for(const alter of [(p: TestProtocol)=>delete p.schemas.notion_database_read_snapshot.properties.system_columns,
    (p: TestProtocol)=>p.schemas.notion_database_read_snapshot.additionalProperties=true,
    (p: TestProtocol)=>p.schema_cids.notion_database_read_snapshot='sha256:'+'0'.repeat(64)]){
    const changed=structuredClone(protocol);alter(changed);assert.throws(()=>checkNotionReadDeclarationSchema(changed));
  }
});

test('independent saved snapshot vectors preserve exact original text and complete checked schema facts',()=>{
  const vectors=read<{vectors: SnapshotVector[]}>('spec/contracts/fixtures/notion-read-snapshot-vectors.json').vectors;
  const canonical=(value: Json): string=>value&&typeof value==='object'?(Array.isArray(value)?'['+value.map(canonical).join(',')+']':
    '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+canonical(value[k])).join(',')+'}'):JSON.stringify(value);
  const hash=(text: string)=>'sha256:'+createHash('sha256').update(text,'utf8').digest('hex');
  for(const item of vectors){
    assert.equal(canonical(item.body),item.wire);assert.equal(hash(item.wire),item.source_cid);
    assert.equal(hash(item.body.schema_wire),item.body.schema_cid);
    const checked=JSON.parse(item.body.schema_wire);assert.equal(checked.additional_properties,false);
    assert.equal(Object.keys(checked.fields).length,item.body.system_columns?8:0);
    assert(item.body.database_response.includes('9007199254740993.25'));
    assert(item.body.database_response.includes('e\u0301😀'));assert(item.body.declaration_source.includes('\r\n'));
    for(const key of ['declaration_source','database_response','selected_data_source_response'] as const){
      assert.notEqual(hash(canonical({...item.body,[key]:item.body[key]+' '})),item.source_cid);
    }
    assert.notEqual(hash(canonical({...item.body,system_columns:!item.body.system_columns})),item.source_cid);
  }
});
