import assert from 'node:assert/strict';
import test from 'node:test';
import {fixtureHttpCredential} from '../host-common/fixtures/credential-http.fixture.mjs';
import {createInstalledCredentialSourceReader} from './fixtures/installed-source-reader.fixture.mjs';

// Actual generic reader; explicit Site, grant, binding and charge ports. These
// tests establish owner sequencing, not native quantities or installed authority.
function fixture({undeclared=false, foreign=false, pendingClose=false, denyCurrent=false,
  changedGrant=false, badClose=false, responseHeaders = undefined as unknown,
  method = 'GET', body = undefined as unknown, headers = undefined as unknown}={}) {
  const root=Object.freeze({grant:{},scope:Object.freeze({operation:'records'})});
  const form=Object.freeze({grant:{},scope:Object.freeze({operation:'form'})});
  const response=Object.freeze({accepted:true,statusCode:200,body:Buffer.from('{}')});
  const charge={}, events: string[]=[];let sends=0, bindings=0, allowClose=!pendingClose, formChecks=0;
  const parent=Object.freeze({credential:Object.freeze({...fixtureHttpCredential}),close(){events.push('root-close');return 'closed';}});
  const child=Object.freeze({credential:Object.freeze({...fixtureHttpCredential}),close:badClose?undefined:function(){
    events.push('child-close');return allowClose?'closed':'pending';},retire(){events.push('child-retire');return true;}});
  type Current = {assertCurrent(): unknown; observeCurrent(): unknown};
  let childCurrent: Current | undefined;
  const site={};
  const originalSite=Object.freeze({site,referenceCurrent(){return true;},
    authorizationPurpose(value: unknown){assert.ok(value===root||value===form);return {kind:'read',resource:value===root?'records':'form'};},
    bindRunAcquisition(value: unknown,current: Current){assert.equal(value,root);current.assertCurrent();return parent;},
    readChildCredential(){assert.fail('A separately bound child must not use shared-root credentials');},
    bindReadResourceChild(actual: unknown,original: unknown,current: Current){assert.equal(actual,parent);assert.equal(original,form);
      current.assertCurrent();childCurrent=current;bindings++;return child;},
    readResourceChildCredential(actual: unknown,bound: unknown,original: unknown){assert.equal(actual,parent);assert.equal(bound,child);assert.equal(original,form);
      return foreign?parent.credential:child.credential;},
    async callResource(input: {grant: unknown; currentBeforeSend(): Promise<void>;
      responseCustody: {retain(value: typeof response): unknown}}){assert.equal(this,site);assert.equal(input.grant,form.grant);
      await input.currentBeforeSend();sends++;input.responseCustody.retain(response);return response;},
  });
  type ChildPlan = {operation: string; prepare(): unknown};
  type ReadContext = {readChild(plan: ChildPlan): Promise<unknown>; consumeObservation(): Promise<unknown>};
  const verifyCurrent=async()=>{formChecks++;if(denyCurrent)throw new Error('FormDenied');};
  const factory=createInstalledCredentialSourceReader({capacity:{},originalSite,assertCurrent(){},
    resourceChildren:Object.freeze(undeclared?['other']:['form']),maxResponses:2,maxResponseBytes:128,
    prepareReadSequence(){return Object.freeze({async read(context: ReadContext){for(let i=0;i<2;i++){
      const authorization=Object.freeze({...form,useId:`form-${i}`});
      await context.readChild({operation:'form',prepare(){return Object.freeze({original:{},originalAuthorization:form,
        authorization,verifyCurrent:changedGrant&&i===1?async()=>{}:verifyCurrent,
        request:Object.freeze({method,path:'/form',responseHeaders,body,headers}),project(value: unknown){assert.equal(value,response);}});}});
      await context.consumeObservation();
    }},retire(){events.push('protocol-retire');return true;}});},
  });
  const reader=factory.prepare(Object.freeze({originalAuthorization:root,columns:['id'],verifyRead(){},
    authorizationFor(){return {...root,useId:'root'};},
    authorizeReadChild(_operation: string,_index: number,_occurrence: unknown,supplied: unknown){return supplied;},
    chargePage(body: unknown){assert.equal(body,response.body);events.push('charge');return charge;},
    consumeObservation(value: unknown){assert.equal(value,charge);},consumePage(){assert.fail('No metadata rows');},
  }));
  return {factory,reader,events,allowClose(){allowClose=true;},counts:()=>({sends,bindings,formChecks}),
    observeChild:()=>childCurrent!.observeCurrent()};
}

test('resource child is bound once under the same reader and joins its own close and retirement',async()=>{
  const f=fixture({pendingClose:true});assert.deepEqual(await f.reader.read(),{pages:2,rowCount:0});
  assert.equal(f.counts().bindings,1);assert.equal(f.counts().sends,2);assert.ok(f.counts().formChecks>=4);
  f.reader.requestStop();assert.equal(f.reader.observe().cleanupConfirmed,false);
  assert.equal(f.reader.observe().transportClosed,false);assert.equal(f.factory.retire(),false);
  f.allowClose();f.reader.requestStop();assert.equal(f.reader.observe().cleanupConfirmed,true);
  assert.equal(f.factory.retire(),true);assert.ok(f.events.includes('child-retire'));
});
test('undeclared or foreign resource child credentials refuse before physical send',async()=>{
  for(const options of [{undeclared:true},{foreign:true}]){
    const f=fixture(options);await assert.rejects(f.reader.read(),{code:'ForeignInstalledSourceReadResourceChild'});
    assert.equal(f.counts().sends,0);f.reader.requestStop();assert.equal(f.reader.observe().cleanupConfirmed,true);
    assert.equal(f.factory.retire(),true);
  }
});

test('managed reader refuses an invalid response header declaration before binding its child', async () => {
  const f = fixture({responseHeaders: ['set-cookie']});
  await assert.rejects(f.reader.read(), {code: 'InvalidHttpResponseHeaderNames'});
  assert.deepEqual(f.counts(), {sends: 0, bindings: 0, formChecks: 0});
  f.reader.requestStop();
  assert.equal(f.reader.observe().cleanupConfirmed, true);
  assert.equal(f.factory.retire(), true);
});

test('managed reader preserves draft method and body refusals before binding its child', async () => {
  const cases = [
    {method: 'TRACE', body: null, code: 'InvalidHttpRequestMethod'},
    {method: 'GET', body: '', code: 'InvalidHttpRequestBody'},
    {method: 'PUT', body: undefined, code: 'InvalidHttpRequestBody'},
    {method: 'POST', body: null, code: 'InvalidHttpRequestBody'},
    {method: 'POST', body: undefined, code: 'InvalidInstalledSourcePageRequest'},
  ];
  for (const {method, body, code} of cases) {
    const f = fixture({method, body});
    await assert.rejects(f.reader.read(), {code}, method);
    assert.deepEqual(f.counts(), {sends: 0, bindings: 0, formChecks: 0});
    f.reader.requestStop();
    assert.equal(f.reader.observe().cleanupConfirmed, true);
    assert.equal(f.factory.retire(), true);
  }
});

test('managed reader refuses bad request headers without reading values for rejected names', async () => {
  const unreadValue = (name: string) => Object.defineProperty([name, ''], 1, {
    get() {assert.fail('read the value of a rejected header');},
  });
  const tooMany = Object.defineProperty(new Array(17), 0, {
    get() {assert.fail('read a header in a list above the bound');},
  });
  const cases = [
    {headers: [unreadValue('authorization'), ['invalid']], code: 'ReservedHttpRequestHeader'},
    {headers: [unreadValue('X-Trace')], code: 'InvalidHttpRequestHeaders'},
    {headers: [['x-trace', 'first'], unreadValue('x-trace')], code: 'InvalidHttpRequestHeaders'},
    {headers: [['accept', 'leading ']], code: 'InvalidHttpRequestHeaders'},
    {headers: tooMany, code: 'InvalidHttpRequestHeaders'},
  ];
  for (const {headers, code} of cases) {
    const f = fixture({headers});
    await assert.rejects(f.reader.read(), {code});
    assert.deepEqual(f.counts(), {sends: 0, bindings: 0, formChecks: 0});
    f.reader.requestStop();
    assert.equal(f.reader.observe().cleanupConfirmed, true);
    assert.equal(f.factory.retire(), true);
  }
});

test('original Form current failure and callback replacement cannot send another request',async()=>{
  const denied=fixture({denyCurrent:true});await assert.rejects(denied.reader.read(),/FormDenied/);
  assert.equal(denied.counts().sends,0);denied.reader.requestStop();assert.equal(denied.factory.retire(),true);
  const changed=fixture({changedGrant:true});await assert.rejects(changed.reader.read(),{code:'ForeignInstalledSourceReadResourceChild'});
  assert.equal(changed.counts().sends,1);changed.reader.requestStop();assert.equal(changed.factory.retire(),true);
});
test('returned resource child with no close method cannot supply cleanup acknowledgement',async()=>{
  const f=fixture({badClose:true});await assert.rejects(f.reader.read(),{code:'InstalledSourceReaderMethodUnavailable'});
  assert.equal(f.counts().sends,0);f.reader.requestStop();assert.equal(f.reader.observe().cleanupConfirmed,false);
  assert.equal(f.factory.retire(),false);
});
