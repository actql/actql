import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {parse} from 'acorn';
import {installLocalPreparationRegistry} from './local-preparation-registry.mjs';
import {installNodeContentRun} from './installed-content-run.mjs';
import {cleanupRequestInput} from '../local-node/request-preparation-adapter.mjs';

// Actual fixed Host registry constructor/callback and Request cleanup. Core
// original/retiring/consumed-return ports are explicit; no Run, Common runtime,
// physical ACK or public failure cause is manufactured by this component.
type LocatedNode = {type?: string; start: number; end: number;
  id?: {name?: string}; init?: {start: number; end: number; type?: string;
    callee?: {type?: string; name?: string}; arguments?: readonly {type?: string; name?: string}[]}};
type ContentRunOptions = Parameters<typeof installNodeContentRun>[0];
type ContentRunPlan = Parameters<ReturnType<typeof installNodeContentRun>['prepareRun']>[0]['plan'];
type RequestCleanupState = Parameters<typeof cleanupRequestInput>[0];
const host=readFileSync(new URL('./embedded-local.mjs',import.meta.url),'utf8'),nodes: LocatedNode[]=[];
const walk=(n: unknown)=>{if(!n||typeof n!=='object')return;nodes.push(n as LocatedNode);
  for(const v of Object.values(n)){if(Array.isArray(v))v.forEach(walk);else if(v&&typeof v==='object')walk(v);}};
walk(parse(host,{ecmaVersion:'latest',sourceType:'module'}));
const registries = nodes.filter(node => node.type === 'VariableDeclarator' &&
  node.id?.name === 'localPreparationCustody' && node.init?.type === 'CallExpression' &&
  node.init.callee?.type === 'Identifier' && node.init.callee.name === 'installLocalPreparationRegistry' &&
  node.init.arguments?.[3]?.type === 'Identifier' &&
  node.init.arguments?.[3]?.name === 'releaseRequestDomainAliases');
assert.equal(registries.length, 1);
const [initial] = registries;
const cuts=nodes.filter(n=>n.type==='FunctionDeclaration'&&['releaseRequestModelAliases','releaseRequestDomainAliases'].includes(n.id?.name ?? ''));
const retire=nodes.find(n=>n.type==='FunctionDeclaration'&&n.id?.name==='retireSourceManagedInitialPreparation');
assert(initial?.init&&retire&&cuts.length===2);
const initializer = initial.init, retirement = retire;
function fixture(phase: 'current' | 'retainer'){
  const prepared={},other={},inputHolder={},handler={},parent={},calls: string[]=[],earlyContentPlans=new WeakMap<object, object>();
  const primary=new Error('same pre-record '+phase),settlement=new Error('same consumed handler settlement');
  let allowed=false,retiring=false,returned=false,handlerReturns=0,requestReturns=0;
  type RequestState = {context: {runtime: typeof moon}; parent?: object; holder?: object; prepared?: object; contentPreparation?: unknown};
  const moon={clientProgramSerializationOccurrences:()=>[{}],clientProgramComposedInferOccurrences:()=>({$tag:1,_0:[]}),
    clientProgramAcquisitionCount:()=>0,clientProgramPreparationBorrowSibling:()=>assert.fail('No dispatch/second borrow'),
    clientProgramPreparationBorrowRead(h: unknown){assert.equal(h,handler);assert.equal(returned,false);return prepared;},
    clientProgramPreparationBorrowRetirementStarted:(h: unknown)=>(h===handler||h===inputHolder)&&retiring,
    clientProgramPreparationBorrowReturn(h: unknown){
      assert.equal(earlyContentPlans.has(prepared),false,'Cut original early Plan BEFORE any consumed return');
      if(h===handler){assert.equal(returned,false);returned=true;handlerReturns++;throw settlement;}
      assert.equal(h,inputHolder);requestReturns++;return{$tag:1,_0:false};},
    clientProgramAbortRequestPreparation(p: unknown){assert.equal(p,parent);calls.push('abort');
      if(!allowed)return{$tag:0,_0:primary};retiring=true;return{$tag:1,_0:undefined};}};
  const state: RequestState = {context:{runtime:moon},parent,holder:inputHolder,prepared};
  const inferSelections=new WeakMap(),earlyMockInferPlans=new WeakMap();
  const releaseRequestDomainAliases=Function('inferSelections','earlyMockInferPlans','earlyContentPlans',
    cuts.map(n=>host.slice(n.start,n.end)).join('\n')+'\nreturn releaseRequestDomainAliases;')(
    inferSelections,earlyMockInferPlans,earlyContentPlans);
  const preparation={canRetireManagedPreparation:()=>true,borrowManagedPreparation:()=>handler,
    retireManagedComputeRun(p: unknown){assert.equal(p,prepared);calls.push('no-adopted-Run');return undefined;}};
  const prepareSubmit={kindOf:()=> 'effect_free',retireOriginal(p: unknown){assert.equal(p,prepared);calls.push('retire-original');}};
  const ports={installLocalPreparationRegistry,preparation,prepareSubmit,moon,
    runtimeIsOk:(v: {$tag: unknown})=>v.$tag===1,runtimeField:(v: Record<string, unknown>,n: number)=>v['_'+n],releaseRequestDomainAliases,
    releaseRequestModelAliases:(): void=>assert.fail('The pre-record original uses the fixed domain cut')};
  // Keep the old Model-only fallback meaningful: no Model alias exists here.
  ports.releaseRequestModelAliases=()=>{};
  const registry=Function(...Object.keys(ports),'return '+host.slice(initializer.start,initializer.end)+';')(...Object.values(ports));
  const request=registry.capture({kind:'program',input:{original:true}});
  registry.adopt(prepared,request);registry.finishHandler(request);
  const originals={installation:{retireInitialPreparation:registry.retireRetiringOriginal}};
  const retireInitial=Function('assertSourceManagedHostPreparation','clientOperationError',
    host.slice(retirement.start,retirement.end)+'\nreturn retireSourceManagedInitialPreparation;')(
    (actual: unknown)=>assert.equal(actual,originals),(code: string)=>Object.assign(new Error(code),{code}));
  // This pre-record fixture supplies only the ports reached before either refusal.
  const contentOptions={moon,preparedRunRequired:true,registry:'{}',values:'{}',
    assertRunCurrent(){if(phase==='current')throw primary;},retainPreparation(){assert.equal(phase,'retainer');throw primary;},
    prepareSerializationManagedRun:()=>assert.fail('No accepted Content record or constructed Run'),
    core:{contentGenerationControl:{workspaceCapacity:()=>({})},publicationControl:{checkClientCompiledRunOwner(){}}}};
  const content=installNodeContentRun(contentOptions as unknown as ContentRunOptions);
  const plan={kind:'serialization',serializationGraph:{task:0,step:0},compiled:{},runDefinition:{}};
  earlyContentPlans.set(prepared,plan);earlyContentPlans.set(other,{});
  assert.throws(()=>content.prepareRun({preparedProgram:prepared,plan:plan as unknown as ContentRunPlan,request:{}}),e=>e===primary);
  assert.equal(state.contentPreparation,undefined);
  return{state,earlyContentPlans,prepared,other,calls,primary,settlement,
    cleanup:()=>cleanupRequestInput(state as unknown as RequestCleanupState,p=>retireInitial(originals,p)),
    allow(){allowed=true;},counts:()=>({handlerReturns,requestReturns})};
}
for(const phase of ['current','retainer'] as const)test(`pre-record Content ${phase} refusal cuts SAME early Plan only after Request Abort/registry fence before consumed return`,()=>{
  const f=fixture(phase);
  assert.throws(f.cleanup,e=>(e as Error).cause===f.primary);assert(f.earlyContentPlans.has(f.prepared));
  assert.deepEqual(f.counts(),{handlerReturns:0,requestReturns:0});
  f.allow();assert.throws(f.cleanup,e=>e===f.settlement);
  assert.equal(f.earlyContentPlans.has(f.prepared),false);assert(f.earlyContentPlans.has(f.other));
  assert.deepEqual(f.counts(),{handlerReturns:1,requestReturns:0});
  f.cleanup();assert.deepEqual(f.counts(),{handlerReturns:1,requestReturns:1});
  assert.equal(f.state.parent,undefined);assert.equal(f.calls.filter(x=>x==='no-adopted-Run').length,1);
});
