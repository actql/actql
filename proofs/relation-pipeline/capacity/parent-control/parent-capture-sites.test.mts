import test from 'node:test';
import assert from 'node:assert/strict';
import {inspectParentCaptureCode} from './parent-capture-sites.mjs';
import {referenceResultMap} from './parent-reference-sites.mjs';
type Op = string | {call: string; code?: undefined; label?: undefined} |
  {code: string; call?: undefined; label?: undefined} | {label: string; call?: undefined; code?: undefined};
type Slot = 'parent' | 'state' | 'used' | 'cancelled' | 'terminal' | 'reclaimed' | 'cleanupIndex' |
  'sequence' | 'inputs' | 'execution' | 'measurement' | 'numeric' | 'family' | 'count' | 'maxValueBytes' | 'reclaimedPrefix';
type Field = readonly [number,Slot | 'startNext',number];

const parent='_M0FP45actql5actql10connectors5local42bounded__relation__chain__execution__state';
const owner='_M0FP45actql5actql10connectors5local54managed__provider__execution__with__child__work__issue';
const roles=['startNext','advance','cancel','stopped','cleanup','childWorkIssue'];
// Independent reviewed fixture: do not import the checker's expected layouts.
const fields: readonly (readonly Field[])[]=[[[0,'used',8],[8,'family',8],[16,'numeric',8],[24,'maxValueBytes',4],[32,'measurement',8],[40,'execution',8],[48,'state',8],[56,'sequence',8],[64,'count',4]],
 [[8,'startNext',8],[16,'reclaimedPrefix',4],[24,'terminal',8],[32,'cancelled',8],[40,'used',8],[48,'execution',8],[56,'inputs',8],[64,'state',8],[72,'sequence',8],[80,'count',4]],
 [[8,'terminal',8],[16,'cancelled',8],[24,'state',8]],[[8,'terminal',8]],
 [[8,'cleanupIndex',8],[16,'reclaimed',8],[24,'terminal',8],[32,'state',8]],[[8,'state',8]]];
const sizes=[72,88,32,16,40,16],registers=['rbx','r12','rbx','r13','r14','r15'];
const slots: Record<Slot,string>={parent:'0x90',state:'0x50',used:'0x60',cancelled:'0x68',terminal:'0x70',reclaimed:'0x78',cleanupIndex:'0x80',sequence:'0x8',inputs:'0x10',execution:'0x18',measurement:'0x20',numeric:'0x30',family:'0x38',count:'0x3c',maxValueBytes:'0x24',reclaimedPrefix:'0x84'};
const symbols=new Map<string,number>([['moonbit_malloc',0x7000],['moonbit_incref',0x7100],['moonbit_decref',0x7200],[owner,0x8000],['actql_proof_current_chain_start',0x8100],[referenceResultMap,0x8200],[parent+'C99',0xa000],...roles.slice(1).map((r,k)=>[parent+'C'+(k+1),0x9000+k*0x100] as const)]);
const nm=[...symbols].map(([n,a])=>a.toString(16)+' T '+n).join('\n');
const ops: Op[]=[];
for(const [k,role] of roles.entries()) {
 const base=registers[k];ops.push('movabs rdi,0x'+sizes[k].toString(16),{call:'moonbit_malloc'},'mov '+base+',rax','mov r10d,0x40000100','mov DWORD PTR ['+base+'-0x4],r10d');
 if(k)ops.push({code:parent+'C'+k},'mov QWORD PTR ['+base+'],r10');
 for(const [at,name,width] of fields[k]) {
  if(name==='startNext')ops.push('mov QWORD PTR ['+base+'+0x'+at.toString(16)+'],rbx');
  else ops.push('mov '+(width===8?'rax,QWORD':'eax,DWORD')+' PTR [rbp-'+slots[name]+']','mov '+(width===8?'QWORD':'DWORD')+' PTR ['+base+(at?'+0x'+at.toString(16):'')+'],'+(width===8?'rax':'eax'));
 }
}
ops.push('mov rdi,r12','mov rsi,rbx','mov rdx,r13','mov rcx,r14','mov r8,r15',{call:owner},'mov QWORD PTR [rbp-0x90],rax');
for(const register of ['r12','rbx','r13','r14','r15'])ops.push('mov rdi,'+register,{call:'moonbit_decref'});
for(const [k,role] of ['cleanupIndex','sequence','inputs','execution','measurement','numeric','family','count','maxValueBytes','reclaimedPrefix'].entries()) {
 const wide=k<7;ops.push('mov '+(wide?'rax,QWORD':'eax,DWORD')+' PTR [rbp-'+slots[role as Slot]+']','mov '+(wide?'QWORD':'DWORD')+' PTR [rsp'+(k?'+0x'+(k*8).toString(16):'')+'],'+(wide?'rax':'eax'));
}
for(const [k,role] of ['parent','state','used','cancelled','terminal','reclaimed'].entries())ops.push('mov '+['rdi','rsi','rdx','rcx','r8','r9'][k]+',QWORD PTR [rbp-'+slots[role as Slot]+']');
ops.push({call:'actql_proof_current_chain_start'},'ret');
function assembly(instructions: readonly Op[],object: boolean) {
 let at=object?0x100:0x1000,text=at.toString(16)+' <'+parent+'>:\n';
 const labels=new Map<string,number>();let next=at;
 for(const op of instructions) {if((op as Exclude<Op,string>).label)labels.set((op as {label: string}).label,next);else next+=(op as Exclude<Op,string>).call?5:(op as Exclude<Op,string>).code?7:10;}
 for(let op of instructions) {
  if((op as Exclude<Op,string>).label)continue;
  if(typeof op==='string')op=op.replace(/@(\w+)/g,(_,label)=>labels.get(label)!.toString(16));
  if((op as Exclude<Op,string>).call){text+=at.toString(16)+': call '+(object?at:symbols.get((op as {call: string}).call)!).toString(16)+'\n';if(object)text+=(at+1).toString(16)+': R_X86_64_PLT32 '+(op as {call: string}).call+'-0x4\n';at+=5;}
  else if((op as Exclude<Op,string>).code){text+=at.toString(16)+': lea r10,[rip'+(object?'+0x0':'+0x'+(symbols.get((op as {code: string}).code)!-at-7).toString(16))+']\n';if(object)text+=(at+3).toString(16)+': R_X86_64_PC32 '+(op as {code: string}).code+'-0x4\n';at+=7;}
  else {text+=at.toString(16)+': '+op+'\n';at+=10;}
 }
 return text;
}
function observation() {
 const roots: Record<string,string | null>=Object.fromEntries(Object.keys(slots).map((r,k)=>[r,String(100+k)]));roots.numeric=null;
 const ids: Record<string,string | null>={...roots,startNext:'200'};
 const blocks=fields.map((fs,k)=>({id:String(200+k),requestedBytes:sizes[k]+8,captures:fs.filter(([,r,w])=>w===8).map(([offset,r])=>({offset,id:ids[r]}))}));
 return {roots,environments:[blocks[0]],callbacks:blocks.slice(1)};
}
const check=(objectOps=ops,linkedOps=objectOps,start=observation(),table=nm)=>inspectParentCaptureCode(start,table,assembly(objectOps,true),assembly(linkedOps,false));
test('six object and linked construction allocations bind each capture to its observer role',()=>{
 const r=check();assert.equal(r.captureRolesEstablished,true);assert.equal(r.completePhysicalLifetimeUpper,false);
 assert.deepEqual(r.points.map(p=>p.requestedBytes),[80,96,40,24,48,24]);
 assert.deepEqual(r.points[1].fields!.filter(([,r])=>['terminal','cancelled'].includes(r)),[[24,'terminal',8],[32,'cancelled',8]]);
});
test('same identity set cannot hide reordered callback or environment captures',()=>{
 for(const choose of [(s: ReturnType<typeof observation>)=>s.callbacks[0].captures,
   (s: ReturnType<typeof observation>)=>s.environments[0].captures]) {
  const s=observation(),a=choose(s),before=a.map(c=>c.id).toSorted();[a[1].id,a[2].id]=[a[2].id,a[1].id];
  assert.deepEqual(a.map(c=>c.id).toSorted(),before);assert.throws(()=>check(ops,ops,s),/offset\/role identity differs/);
 }
 const s=observation();delete s.roots.family;assert.throws(()=>check(ops,ops,s),/Missing observed/);
});
test('same-width pointer and scalar field source substitutions reject in actual instructions',()=>{
 for(const [from,to] of [['mov rax,QWORD PTR [rbp-0x70]','mov rax,QWORD PTR [rbp-0x68]'],['mov eax,DWORD PTR [rbp-0x24]','mov eax,DWORD PTR [rbp-0x3c]']]) {
  const copy=[...ops],k=copy.indexOf(from);copy[k]=to;assert.throws(()=>check(copy),/store source role differs/);
 }
});
test('partial, missing, repeated and redirected allocation stores reject',()=>{
 for(const mutate of [(a: Op[])=>a[a.indexOf('mov QWORD PTR [rbx+0x8],rax')]='mov DWORD PTR [rbx+0x8],eax',
  (a: Op[])=>a.splice(a.indexOf('mov QWORD PTR [rbx+0x8],rax'),1),
  (a: Op[])=>a.splice(a.indexOf('mov QWORD PTR [rbx+0x8],rax'),0,'mov QWORD PTR [rbx+0x8],rax'),
  (a: Op[])=>a[a.indexOf('mov QWORD PTR [rbx+0x8],rax')]='mov QWORD PTR [rdi+0x8],rax',
  (a: Op[])=>a[a.indexOf('movabs rdi,0x48')]='movabs rdi,0x40']) {
  const copy=[...ops];mutate(copy);assert.throws(()=>check(copy));
 }
});
test('callback handoff order and object/linked code identity must agree',()=>{
 const copy=[...ops];copy[copy.indexOf('mov rdi,r12')]='mov rdi,rbx';assert.throws(()=>check(copy),/handoff role differs/);
 const changed=ops.map(op=>(op as Exclude<Op,string>).code===parent+'C1'?{code:parent+'C2'}:op);assert.throws(()=>check(ops,changed),/correspondence differs/);
});
test('unknown calls, frame writes and entering branches cannot disappear from the scope',()=>{
 for(const op of ['mov QWORD PTR [rbp-0x50],rax','jmp 140',{call:owner}]) {
  const copy=[...ops];copy.splice(8,0,op);assert.throws(()=>check(copy));
 }
});
test('observer stack overwrites, missing arguments and width changes reject',()=>{
 for(const mutate of [(a: Op[])=>a.splice(a.indexOf('mov QWORD PTR [rsp],rax'),0,'mov QWORD PTR [rsp],rax'),
  (a: Op[])=>a.splice(a.indexOf('mov QWORD PTR [rsp+0x30],rax'),1),
  (a: Op[])=>a[a.indexOf('mov DWORD PTR [rsp+0x38],eax')]='mov QWORD PTR [rsp+0x38],rax']) {
  const copy=[...ops];mutate(copy);assert.throws(()=>check(copy),/observer/);
 }
});
test('indexed headers and uniquely resolved linked code addresses remain mandatory',()=>{
 const changed=[...ops];changed[changed.indexOf('mov r10d,0x40000100')]='mov r10d,0x0';assert.throws(()=>check(changed),/header/);
 assert.throws(()=>check(ops,ops,observation(),nm+'\n9000 T alias'),/aliased linked capture code/);
});

test('partial register copies cannot preserve full pointer or allocation aliases',()=>{
 for(const op of ['mov eax,edi','mov r12d,eax','mov ebx,eax','mov ax,di']) {
  const copy=[...ops];copy.splice(7,0,op);assert.throws(()=>check(copy),/Partial|register|alias/);
 }
});

test('parent return and caller retirement cannot be replaced before observation',()=>{
 const changed=[...ops];changed[changed.indexOf('mov QWORD PTR [rbp-0x90],rax')]='mov QWORD PTR [rbp-0x90],rbx';
 assert.throws(()=>check(changed),/handoff return/);
 const bad=ops.map(op=>(op as Exclude<Op,string>).call==='moonbit_decref'?{call:'moonbit_incref'}:op);assert.throws(()=>check(bad),/Unknown call after/);
});

// The same existing cleanup mapper precedes the new direct Ok observer. Its
// parent box and four retained captures remain independently bound below.
function resultOps(): Op[] {
 const boundary=ops.findLastIndex(op=>op==='mov rax,QWORD PTR [rbp-0x80]');
 const prefix=[...ops.slice(0,boundary),
  'movabs rdi,0x8',{call:'moonbit_malloc'},'mov rbx,rax','mov r10d,0x40000101','mov DWORD PTR [rbx-0x4],r10d',
  'mov rax,QWORD PTR [rbp-0x90]','mov QWORD PTR [rbx],rax',
  ...['0x80','0x78','0x70'].flatMap(slot=>['mov rdi,QWORD PTR [rbp-'+slot+']',{call:'moonbit_incref'}]),
  'movabs rdi,0x28',{call:'moonbit_malloc'},'mov r12,rax','mov r10d,0x40000200','mov DWORD PTR [r12-0x4],r10d',
  {code:parent+'C99'},'mov QWORD PTR [r12],r10',
  ...['0x80','0x78','0x70','0x50'].flatMap((slot,k)=>['mov rax,QWORD PTR [rbp-'+slot+']','mov QWORD PTR [r12+0x'+((k+1)*8).toString(16)+'],rax']),
  'mov rdi,rbx','mov rsi,r12',{call:referenceResultMap},'mov r13,rax',
  'mov rdi,rbx',{call:'moonbit_decref'},'mov rdi,r12',{call:'moonbit_decref'},
  'mov edi,DWORD PTR [r13-0x4]','and edi,0xff','cmp edi,0x1','je @ok','jmp @error',
  {label:'ok'},'mov rdi,QWORD PTR [r13+0x0]','mov rbx,QWORD PTR [rdi]','mov r12,QWORD PTR [rdi+0x8]',
  'mov rdi,r12',{call:'moonbit_incref'},'mov rdi,rbx',{call:'moonbit_incref'},'jmp @observe',
  {label:'error'},...['0x80','0x78','0x70','0x68','0x60'].flatMap(slot=>['mov rdi,QWORD PTR [rbp-'+slot+']',{call:'moonbit_decref'}]),
  'jmp @returned',{label:'observe'}];
 const tail=ops.slice(boundary,-1).map(op=>op==='mov rdi,QWORD PTR [rbp-0x90]'?'mov rdi,rbx':op==='mov rsi,QWORD PTR [rbp-0x50]'?'mov rsi,r12':op);
 return [...prefix,...tail,{label:'returned'},'nop','mov rax,r13','ret'];
}
test('direct Result observer preserves original capture roles through the cleanup mapper',()=>{
 const result=check(resultOps());assert.equal(result.captureRolesEstablished,true);
 assert.deepEqual(result.points.map(p=>p.requestedBytes),[80,96,40,24,48,24]);
 assert.equal(result.completePhysicalLifetimeUpper,false);
});
test('Result capture mapper rejects substituted originals and hidden operations',()=>{
 for(const [from,to] of [['mov QWORD PTR [rbx],rax','mov QWORD PTR [rbx],r12'],
  ['mov rax,QWORD PTR [rbp-0x50]','mov rax,QWORD PTR [rbp-0x60]'],
  ['mov rdi,rbx','mov rdi,r12'],['movabs rdi,0x8','movabs rdi,0x10']]) {
  const code=resultOps(),at=code.findLastIndex(op=>op===from);assert(at>=0);code[at]=to;
  assert.throws(()=>check(code));
 }
 const code=resultOps();code.splice(code.findIndex(op=>(op as Exclude<Op,string>).call===referenceResultMap),0,'mov QWORD PTR [rbp-0x60],rax');
 assert.throws(()=>check(code));
});
test('Result capture observer rejects wrong tags, failure entry, partial aliases and changed return',()=>{
 for(const [from,to] of [['and edi,0xff','and edi,0x1'],['je @ok','je @error'],
  ['jmp @returned','jmp @observe'],['mov rdi,rbx','mov edi,ebx'],['mov rax,r13','mov rax,rbx']]) {
  const code=resultOps(),at=code.findLastIndex(op=>op===from);assert(at>=0);code[at]=to;
  assert.throws(()=>check(code));
 }
 const code=resultOps();code.splice(code.findIndex(op=>(op as Exclude<Op,string>).label==='returned'),0,'xchg rax,r13');assert.throws(()=>check(code));
});

test('Result cleanup mapper requires matching object and linked callback identity',()=>{
 const code=resultOps(),changed=code.map(op=>(op as Exclude<Op,string>).code===parent+'C99'?{code:parent+'C1'}:op);
 assert.throws(()=>check(code,changed),/correspondence differs/);
 const missing=nm.split('\n').filter(line=>!line.endsWith(' '+parent+'C99')).join('\n');
 assert.throws(()=>check(code,code,observation(),missing),/cleanup Result callback/);
});
