// Provider response/configuration DATA and independent row/wire expectations.
// The existing family TLS/process/conformance helpers own the physical fixture.
import assert from 'node:assert/strict';
import {join} from 'node:path';

type Request = {method: string; target: string};
type TransportObservation = {authorized: boolean; headers: Readonly<Record<string, unknown>>};
type FamilyConfiguration = {
  accountConfigurationWire: string;
  paths: {project: string; credentialJournal: string; state: string};
  resourceHttps: {origin: string; caPath: string};
  keys: {credentialAuthority: {privateKeyPath: string}};
  scenario: {id: string};
};

const cursor='next e\u0301+東京';
const users=[
  {object:'user',id:'person-one',name:'e\u0301',type:'person',person:{email:'first@example.invalid'}},
  {object:'user',id:'bot-two',name:'東京',type:'bot',bot:{},person:{email:'not-a-bot-email@example.invalid'}},
  {object:'user',id:'partial-three'},
];
// The declared candidate key is id. With no authored/inherited order, Result
// publication uses that key, independently of provider page arrival order.
const rows=[{id:'bot-two',name:'東京',type:'bot',email:null},
  {id:'partial-three',name:null,type:null,email:null},
  {id:'person-one',name:'e\u0301',type:'person',email:'first@example.invalid'}];

export function notionUsersProgram(connectorId: string){
  return {version:'actql/0.1',id:'notion-users-read',stages:[{id:'read',
    inputs:{users:{connector:connectorId,resource:'users'}},
    steps:[{select:['id','name','type','email'],as:'selected'}],
    results:{rows:{from:'selected',fields:['id','name','type','email']}}}],
    results:{rows:{from:{stage:'read',result:'rows'}}}};
}

export function notionUsersProvider(pageSizes: readonly [number, number] = [2, 1]){
  const targets = [`/v1/users?page_size=${pageSizes[0]}`,
    `/v1/users?page_size=${pageSizes[1]}&start_cursor=next%20e%CC%81%2B%E6%9D%B1%E4%BA%AC`];
  const requests: Request[]=[];
  return Object.freeze({
    targets: Object.freeze([...targets]),
    handle({method,target}: Request){
      assert.equal(method,'GET');assert.equal(target,targets[requests.length]);
      requests.push({method,target});const second=requests.length===2;
      return {statusCode:200,body:JSON.stringify({object:'list',type:'user',user:{},
        results:second?[users[2]]:users.slice(0,2),has_more:!second,next_cursor:second?null:cursor})};
    },
    requests(){return requests.map(value=>({...value}));},
    assertRequests(transport: readonly TransportObservation[]){
      assert.deepEqual(requests,targets.map(target=>({method:'GET',target})));
      assert.equal(transport.length,2);
      for(const original of transport){
        assert.equal(original.authorized,true);
        assert.equal(original.headers['notion-version'],'2026-03-11');
      }
    },
    assertRows(actual: unknown){assert.deepEqual(actual,rows);},
  });
}

export function notionUsersConfiguration(family: FamilyConfiguration,{connectorId}: {connectorId: string}){
  assert.equal(typeof family.accountConfigurationWire,'string');assert(family.accountConfigurationWire.length>0);
  const siteProfilePath=join(family.paths.project,'notion-site.json');
  const sourceProfilePath=join(family.paths.project,'notion-source.json');
  return Object.freeze({files:{
    'notion-site.json':{version:'actql-installed-notion-site/0.1',apiOrigin:family.resourceHttps.origin,
      caPath:family.resourceHttps.caPath,credentialAuthorityId:'notion-fixture-authority',credentialKeyId:'notion-fixture-key',
      credentialPrivateKeyPath:family.keys.credentialAuthority.privateKeyPath,environment:'test',
      journalRoot:family.paths.credentialJournal,namespaceId:family.scenario.id,siteGeneration:0,siteKey:'notion-users'},
    'notion-source.json':{version:'actql-installed-notion-source/0.1',connectorId,siteProfilePath,
      accountConfigurationWire:family.accountConfigurationWire,
      limits:{maxResponseBytes:8192,maxTotalResponseBytes:24576,maxNodes:512,maxDepth:16,maxRows:3,
        maxPages:4,maxRequests:4,perPage:2,maxCursorBytes:128,maxIdentityBytes:128,maxTargetBytes:1024,
        maxValueNodes:100,maxValueTextBytes:4096,maxRowsWireBytes:8192,maxRowsWireNodes:200,maxRowsWireDepth:8,
        maxDeclarationBytes:4096,maxDeclarationNodes:1000,maxSecretBytes:128,maxCaBytes:16384}},
    },installation:{directory:family.paths.state,sourceProfilePath,
      authorization:{accountConfiguration:family.accountConfigurationWire}}});
}
