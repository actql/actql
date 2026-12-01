import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import test from 'node:test';
import {parse} from 'acorn';
import type {AnyNode, AssignmentExpression, ConditionalExpression, FunctionDeclaration, Identifier, Property, VariableDeclarator} from 'acorn';

type OpenValues = (runtime: object,publisher: object,account: object,options?: object) => object;
type JournalView = {
  assertCurrent?(): void;
  close(): {pending: boolean};
  openRequestJournal?(directory: string, options: object): object;
  openValuesJournal?: OpenValues;
  closeValuesJournal?(): Promise<{pending: boolean}>;
  admitRootFormat?(root: string): object;
};
type Preparation = {
  prepareHostJournal(): Promise<JournalView>;
  openRequestJournal(directory: string, options: object): object;
  openValuesJournal: OpenValues;
  admitRootFormat(root: string): object;
};

const source=readFileSync(new URL('./embedded-local.mjs',import.meta.url),'utf8');
const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'}),nodes: AnyNode[]=[];
function collect(node: unknown){
  if(node===null||typeof node!=='object')return;nodes.push(node as AnyNode);
  for(const value of Object.values(node)){
    if(Array.isArray(value))value.forEach(collect);
    else if(value!==null&&typeof value==='object')collect(value);
  }
}
collect(ast);
const method=(name: string)=>{
  const found=nodes.filter((node): node is Property=>node.type==='Property'&&node.method&&(node.key as Identifier).name===name);
  assert.equal(found.length,1);return source.slice(found[0].start,found[0].end);
};
const acquire = nodes.find((node): node is FunctionDeclaration =>
  node.type==='FunctionDeclaration' && node.id?.name==='openSelectedHostJournal');
assert(acquire);
const make=compileFunction(`
  let hostJournal,hostJournalClose,hostJournalOpen,hostJournalOwnership,hostJournalFlight;
  let hostJournalOpenValuesPublisher,valuesPublisherFlight,valuesPublisher;
  let hostJournalAdmitRootFormat,hostJournalOpenValues,hostJournalOpenValuesState,hostJournalCloseValues,closeSelectedValuesJournal;
  let hostJournalOpenAttempted=false;
  ${source.slice(acquire.start,acquire.end)}
  const record={};return {${method('prepareHostJournal')},${method('openRequestJournal')},
    ${method('admitRootFormat')},${method('openValuesJournal')}};`,
  ['originals','prepareHostJournalInstallation','assertInitialControlHostPreparation','clientOperationError',
    'moon','resultPublication']) as
  (original: object, prepare: (original: object) => JournalView,
    assertCurrent: (original: object) => void, error: (code: string) => Error,
    runtime: object, resultPublication?: {assertCurrent(): void}) => Preparation;
const failure=(code: string)=>Object.assign(new Error(code),{code});
function fixture(view: JournalView,resultPublication?: {assertCurrent(): void}){
  const original=Object.freeze({}),runtime=Object.freeze({}),observed: string[]=[];
  const preparation=make(original,value=>{assert.strictEqual(value,original);return view;},
    value=>{assert.strictEqual(value,original);observed.push('current');},failure,runtime,resultPublication);
  return {preparation,observed,runtime};
}

// The actual Host factory/consumer statements with explicit stopping facility
// ports. These counters do not supply native SQLite capacity or an issuer.
test('selected Journal uses the captured original factory and receiver exactly once',async()=>{
  let calls=0,replacements=0;
  const journal={},options={},view={assertCurrent(){},close(){return {pending:false};},
    openRequestJournal(directory: string,actual: object){assert.strictEqual(this,view);
      assert.equal(directory,'/original/requests');assert.strictEqual(actual,options);calls++;return journal;}};
  const f=fixture(view);await f.preparation.prepareHostJournal();
  view.openRequestJournal=()=>{replacements++;return {};};
  assert.strictEqual(f.preparation.openRequestJournal('/original/requests',options),journal);
  assert.throws(()=>f.preparation.openRequestJournal('/original/requests',options),
    {code:'HostJournalPreparationUnavailable'});
  assert.equal(calls,1);assert.equal(replacements,0);
});

test('failed selected Journal construction retains its attempt without fallback or replacement',async()=>{
  let calls=0;const original=new Error('OriginalPartialNativeOpen');
  const f=fixture({assertCurrent(){},close(){return {pending:false};},
    openRequestJournal(){calls++;throw original;}});
  assert.throws(()=>f.preparation.openRequestJournal('/original/requests',{}),
    {code:'HostJournalPreparationUnavailable'});
  await f.preparation.prepareHostJournal();
  assert.throws(()=>f.preparation.openRequestJournal('/original/requests',{}),error=>error===original);
  assert.throws(()=>f.preparation.openRequestJournal('/original/requests',{}),
    {code:'HostJournalPreparationUnavailable'});
  assert.equal(calls,1);
});

test('ordinary canonical Journal uses the same one-attempt slot and exact Publisher receiver', async () => {
  const publisher={},account={},options={},partial=new Error('CanonicalNativeOpenUnknown');
  let oldOpens=0,valuesOpens=0,currentPublisher=0;
  const view: JournalView={assertCurrent(){},close(){return {pending:false};},
    openRequestJournal(){oldOpens++;return {};},
    async closeValuesJournal(){return {pending:false};},
    openValuesJournal(runtime, selectedPublisher, selectedAccount, selectedOptions){
      assert.strictEqual(this,view);
      assert.strictEqual(runtime,fixtureView.runtime);
      assert.strictEqual(selectedPublisher,publisher);
      assert.strictEqual(selectedAccount,account);
      assert.strictEqual(selectedOptions,options);
      valuesOpens++;
      throw partial;
    }};
  const fixtureView=fixture(view,{assertCurrent(){currentPublisher++;}});
  await fixtureView.preparation.prepareHostJournal();
  view.openValuesJournal=()=>assert.fail('Cannot replace the captured ordinary constructor');
  assert.throws(()=>fixtureView.preparation.openValuesJournal({},publisher,account),
    {code:'HostJournalPreparationUnavailable'});
  assert.equal(currentPublisher,0);
  assert.throws(()=>fixtureView.preparation.openValuesJournal(fixtureView.runtime,publisher,account,options),
    error=>error===partial);
  assert.throws(()=>fixtureView.preparation.openRequestJournal('/original/requests',{}),
    {code:'HostJournalPreparationUnavailable'});
  assert.throws(()=>fixtureView.preparation.openValuesJournal(fixtureView.runtime,publisher,account),
    {code:'HostJournalPreparationUnavailable'});
  assert.equal(currentPublisher,1);
  assert.equal(oldOpens,0);
  assert.equal(valuesOpens,1);
});

test('actual selected Host assignment awaits its original opening flight without an unselected fallback',async()=>{
  const assignments=nodes.filter((node): node is AssignmentExpression=>node.type==='AssignmentExpression'&&(node.left as Identifier).name==='journal'&&
    node.right.type==='ConditionalExpression');
  assert.equal(assignments.length,1);
  const invoke=compileFunction(`return (async()=>{let journal;${source.slice(assignments[0].start,assignments[0].end)};return journal;})();`,
    ['preparation','openClientRequestJournal','journalDirectory','journalOptions','publicationOwnership']) as
    (preparation: object | undefined, open: (directory: string, options: object, owner: object) => object,
      directory: string, options: object, owner: object) => Promise<unknown>;
  const options={},journal={},owner={};let selected=0,ordinary=0;
  const open=(directory: string,actual: object,ownership: object)=>{assert.equal(directory,'/original/requests');
    assert.strictEqual(actual,options);assert.strictEqual(ownership,owner);ordinary++;return journal;};
  let release: () => void;
  const preparation={openRequestJournal(directory: string,actual: object){assert.strictEqual(this,preparation);
    assert.equal(directory,'/original/requests');assert.strictEqual(actual,options);selected++;
    return new Promise(resolve=>{release=()=>resolve(journal);});}};
  let returned=false;
  const pending=invoke(preparation,open,'/original/requests',options,owner).then(value=>{returned=true;return value;});
  assert.equal(returned,false);
  assert.equal(selected,1);assert.equal(ordinary,0);
  release!();
  assert.strictEqual(await pending,journal);
  assert.strictEqual(await invoke(undefined,open,'/original/requests',options,owner),journal);
  assert.equal(ordinary,1);
  await assert.rejects(invoke({},open,'/original/requests',options,owner),TypeError);
  assert.equal(ordinary,1);
});

test('selected Host retains its original root-format receiver before later current checks',async()=>{
  const result={},failure=new Error('OriginalRootFormatPending');let calls=0,replaced=0;
  const view: JournalView={close(){return {pending:false};},admitRootFormat(root: string){
    assert.strictEqual(this,view);assert.equal(root,'/original');calls++;throw failure;
  },assertCurrent(){view.admitRootFormat=()=>{replaced++;return result;};}};
  const f=fixture(view);await f.preparation.prepareHostJournal();
  assert.throws(()=>f.preparation.admitRootFormat('/original'),error=>error===failure);
  assert.equal(calls,1);assert.equal(replaced,0);
});

test('missing selected root-format port refuses without an unselected fallback',async()=>{
  const f=fixture({assertCurrent(){},close(){return {pending:false};}});
  await f.preparation.prepareHostJournal();
  assert.throws(()=>f.preparation.admitRootFormat('/original'),
    {code:'HostJournalPreparationUnavailable'});
});

test('actual root-format choice awaits the selected original and preserves the unprepared path',async()=>{
  const choices=nodes.filter((node): node is VariableDeclarator & {init: ConditionalExpression}=>
    node.type==='VariableDeclarator'&&(node.id as Identifier).name==='rootCreation'&&
    node.init?.type==='ConditionalExpression'&&node.init.alternate.type==='AwaitExpression'&&
    source.slice(node.init.alternate.start,node.init.alternate.end)==='await preparation.admitRootFormat(root)');
  assert.equal(choices.length,1);
  const invoke=compileFunction(`return (async()=>(${source.slice(choices[0].init.start,choices[0].init.end)}))();`,
    ['preparation','admitHostRootFormat','root']) as
    (preparation: object | undefined, ordinary: (root: string) => object, root: string) => Promise<unknown>;
  let selected=0,ordinary=0,release: () => void,done=false;
  const ordinaryResult={},selectedResult={};
  const old=(root: string)=>{assert.equal(root,'/original');ordinary++;return ordinaryResult;};
  const preparation={admitRootFormat(root: string){assert.strictEqual(this,preparation);
    assert.equal(root,'/original');selected++;return new Promise<object>(resolve=>{release=()=>resolve(selectedResult);});}};
  const flight=invoke(preparation,old,'/original').then(result=>{done=true;return result;});
  assert.equal(selected,1);assert.equal(ordinary,0);assert.equal(done,false);
  release!();assert.strictEqual(await flight,selectedResult);assert.equal(done,true);
  assert.strictEqual(await invoke(undefined,old,'/original'),ordinaryResult);assert.equal(ordinary,1);
  await assert.rejects(invoke({},old,'/original'),TypeError);
  assert.equal(ordinary,1);
});
