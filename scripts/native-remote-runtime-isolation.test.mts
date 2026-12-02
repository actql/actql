import './native-remote-runtime-timing.test.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync,mkdtempSync,mkdirSync,writeFileSync,rmSync,existsSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,delimiter} from 'node:path';
import {runInNewContext} from 'node:vm';
import {fileURLToPath} from 'node:url';
import {parse as parseYaml} from 'yaml';
import {nativeQueryCoverage,runNativeQueryTests,readNativeQuerySources,selectNativeQueryTests} from './native-query-coverage.mjs';
import {nativeQuerySourceFixture} from './fixtures/native-query-source-fixture.mjs';
import test from 'node:test';
import {parse} from 'acorn';
import type {CallExpression, Literal, Node, ObjectExpression, Property, VariableDeclarator} from 'acorn';

const repository=new URL('../',import.meta.url);
const source=readFileSync(new URL('./test-native-remote-runtime.mjs',import.meta.url),'utf8');
type CoveredNode = CallExpression | VariableDeclarator;
function nodes<Type extends CoveredNode['type']>(value: unknown, type: Type,
  result: Extract<CoveredNode, {type: Type}>[] = []) {
  if(value&&typeof value==='object') {
    if('type' in value && value.type===type) result.push(value as Extract<CoveredNode, {type: Type}>);
    for(const child of Object.values(value)) {
      if(Array.isArray(child))for(const item of child)nodes(item,type,result);
      else if(child&&typeof child==='object')nodes(child,type,result);
    }
  }
  return result;
}
function callee(call: CallExpression) {
  return call.callee.type==='Identifier' ? call.callee.name : undefined;
}
function property(object: ObjectExpression, name: string) {
  return object.properties.find((item): item is Property=>item.type==='Property'&&item.key.type==='Identifier'&&item.key.name===name);
}
const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'});
const value=(node: Node|null|undefined)=>node?.type==='Literal'?(node as Literal).value:undefined;
type Family = 'native' | 'native-macos';
type Step = {name: string; id?: string; run: string; env?: NodeJS.ProcessEnv};
type Job = {steps: Step[]; needs: string[]};
type Expected = {name: string; id?: string; commandSha256: string; env?: NodeJS.ProcessEnv; job?: string};
type Background = {name: string; steps: (Step & {timeoutMinutes: number})[]};
test('remote Native outputs and tool homes remain private for all five stripped entrances and unstripped Query',()=>{
  const calls=nodes(ast,'CallExpression').filter(call=>{
    const argument=call.arguments[0];
    return ['execFileSync','spawn'].includes(callee(call)??'')&&argument?.type==='Identifier'&&argument.name==='moon';
  });
  const native=calls.filter(call=>call.arguments[1]?.type==='ArrayExpression'&&call.arguments[1].elements.some(x=>value(x)==='native'));
  assert.equal(native.length,5);
  for(const call of native) {
    const args=call.arguments[1], options=call.arguments[2];
    assert(args.type==='ArrayExpression'&&options.type==='ObjectExpression');
    assert(args.elements.some(x=>x?.type==='SpreadElement'&&x.argument.type==='Identifier'&&x.argument.name==='nativeTargetArguments'));
    assert(args.elements.some(x=>value(x)==='--strip'));
    const env=property(options,'env')?.value;
    assert(env?.type==='CallExpression');assert.equal(callee(env),'nativeEnvironment');
  }
  const query=nodes(ast,'CallExpression').filter(call=>callee(call)==='runNativeQueryTests');assert.equal(query.length,1);
  const options=query[0].arguments[2];
  assert(options.type==='ObjectExpression');
  const directory=property(options,'targetDirectory')?.value;
  assert(directory&&source.slice(directory.start,directory.end)==="join(root, 'native-query-build')");
  assert(source.includes("copyNativePreparationTools(process.env.MOON_HOME, nativeMoonHome"));
  assert(source.includes("join(root, 'native-strip-build')"));
  assert(source.includes("join(root, 'compiler-tool')"));
});

test('macOS scheduling retains exact platform steps in two slots and every original Linux counterpart',()=>{
  const original: {macosLinuxCounterparts: Expected[]; jobs: Record<Family, Expected[]>}=JSON.parse(
    readFileSync(new URL('./fixtures/ci-native-obligations.json',import.meta.url),'utf8'));
  const after: Record<Family, Background[]>=JSON.parse(
    readFileSync(new URL('./ci-native-background-groups.json',import.meta.url),'utf8'));
  assert.equal(after['native-macos'].length,2);
  const workflow: {jobs: Record<string, Job>}=parseYaml(readFileSync(new URL('../.github/workflows/ci.yml',import.meta.url),'utf8'));
  const counterparts=original.macosLinuxCounterparts;
  assert.equal(counterparts.length,5);
  const moved=new Set(counterparts.map(step=>step.name));
  assert.equal(moved.size,5);
  const cases: Record<Family, Step[]>={native:[],'native-macos':[]};
  for(const family of ['native','native-macos'] as const) {
    const actual=cases[family]=[...workflow.jobs[family+'-workloads'].steps,
      ...workflow.jobs[family==='native'?'native-http':'native-http-macos'].steps,
      ...after[family].flatMap(group=>group.steps)].filter(step=>/^(?:Test |Verify registered)/u.test(step.name));
    const expectedSteps=original.jobs[family].filter(step=>family!=='native-macos'||!moved.has(step.name));
    assert.deepEqual(actual.map(step=>step.name).sort(),expectedSteps.map(step=>step.name).sort());
    for(const expected of expectedSteps) {
      const found=actual.filter(step=>step.name===expected.name);assert.equal(found.length,1);
      assert.equal(createHash('sha256').update(found[0].run).digest('hex'),expected.commandSha256);
      const environment={...found[0].env};
      if(family==='native'&&found[0].id==='native-http') {
        const release=workflow.jobs['native-http'].steps.find(step=>
          step.run?.includes('node scripts/native-core-source-release.mjs'));
        assert(release?.env);
        assert.equal(environment.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION,
          release.env.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION);
        delete environment.ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION;
      }
      assert.deepEqual(environment,expected.env);
    }
  }
  // U2's explicit platform transfer retains the complete original Linux
  // invocation, not a deleted obligation or a guessed equivalent command.
  for(const expected of counterparts) {
    assert.equal(expected.job,'native-workloads');
    assert(original.jobs['native-macos'].some(step=>step.name===expected.name));
    assert.equal(cases['native-macos'].filter(step=>step.name===expected.name).length,0);
    const found=cases.native.filter(step=>step.id===expected.id&&step.name===expected.name);
    assert.equal(found.length,1);
    const originalLinux=original.jobs.native.find(step=>step.name===expected.name);
    assert(originalLinux);
    assert.equal(createHash('sha256').update(found[0].run).digest('hex'),originalLinux.commandSha256);
    assert.deepEqual(found[0].env??{},originalLinux.env);
  }
  assert(after.native.find(group=>group.name==='runtime')?.steps.some(step=>step.id==='native-remote'));
  const http=after['native-macos'].find(group=>group.steps.some(step=>step.id==='native-http'));
  const controls=after['native-macos'].find(group=>group.steps.some(step=>step.id==='native-http-controls'));
  assert(http&&controls);
  assert.notEqual(http.name,controls.name);
  assert.deepEqual(controls.steps.map(step=>step.id),['native-source','native-cancel','native-http-controls']);
  assert.equal(http.steps.find(step=>step.id==='native-http')?.timeoutMinutes,115);
  assert.equal(controls.steps.at(-1)?.timeoutMinutes,115);
  assert.deepEqual(workflow.jobs['native-http'].needs,['select-targets']);
  assert.deepEqual(workflow.jobs['native-macos-workloads'].needs,['select-targets']);
  assert.equal(workflow.jobs['native-macos-workloads'].steps.find(step=>step.id==='native-background-start')?.run,
    'node scripts/ci-native-background-groups.mjs start native-macos');
});

test('all overlapping portable consumers select their existing verified original before importing its returned URL',()=>{
  for(const path of ['test-native-http-client.mjs','test-native-remote-runtime.mjs','test-native-runtime-bundle-cli.mjs']) {
    const body=readFileSync(new URL(path,import.meta.url),'utf8');
    const tree=parse(body,{ecmaVersion:'latest',sourceType:'module'});
    const core=nodes(tree,'CallExpression').filter(call=>callee(call)==='prepareNativeResidentPortableCore');
    assert.equal(core.length,1);
    const options=core[0].arguments[1];assert(options.type==='ObjectExpression');
    const callback=property(options,'prepare')?.value;assert(callback);
    const builds=nodes(callback,'CallExpression').filter(call=>callee(call)==='execFileSync');assert.equal(builds.length,1);
    const args=builds[0].arguments[1];assert(args.type==='ArrayExpression');
    assert.deepEqual(args.elements.slice(0,5).map(value),
      ['build','--target','js','--release','src/connectors_builtin_node']);
    const selected=nodes(tree,'VariableDeclarator').filter(node=>node.id.type==='Identifier'&&node.id.name==='portableCorePath');
    assert.equal(selected.length,1);
    const initializer=selected[0].init;assert(initializer?.type==='CallExpression');
    if(callee(initializer)==='timedRemotePhase') {
      const run=initializer.arguments[1];assert(run.type==='ArrowFunctionExpression');
      assert.equal(run.body,core[0]);
    } else assert.equal(initializer,core[0]);
    assert(body.includes('await import(pathToFileURL(portableCorePath).href)'));
  }
});

test('remote compiler environment changes only the private tool home and PATH while preserving original runtime inputs',()=>{
  const declaration=nodes(ast,'VariableDeclarator').filter(node=>node.id.type==='Identifier'&&node.id.name==='nativeEnvironment');
  assert.equal(declaration.length,1);
  const initializer=declaration[0].init;assert(initializer);
  const home='/owned/remote/compiler-tool';
  const select: (env: NodeJS.ProcessEnv)=>NodeJS.ProcessEnv=runInNewContext('('+source.slice(initializer.start,initializer.end)+')',
    {nativeMoonHome:home,join,delimiter});
  const original=Object.freeze({MOON_HOME:'/original/tool',PATH:'/original/bin',ACTQL_TEST_NATIVE_SQLITE_LIBRARY:'/original/sqlite',
    ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY:'same body',ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE:'same signature',
    ACTQL_TEST_NATIVE_VALUES_HTTPS_KEY:'/original/key'});
  assert.deepEqual(JSON.parse(JSON.stringify(select(original))),{...original,MOON_HOME:home,PATH:join(home,'bin')+delimiter+original.PATH});
  assert.equal(original.MOON_HOME,'/original/tool');
});

test('private Query output forwards the complete original default-profile selection and retains required-case refusal',async t=>{
  const root=mkdtempSync(join(tmpdir(),'actql-remote-query-output-'));t.after(()=>rmSync(root,{recursive:true,force:true}));
  const cwd=join(root,'source');
  for(const [path,text] of Object.entries(nativeQuerySourceFixture())) {
    const destination=join(cwd,path);mkdirSync(join(destination,'..'),{recursive:true});writeFileSync(destination,text);
  }
  const moon=join(root,'moon.mjs'),commands=join(root,'commands.jsonl'),targetDirectory=join(root,'native-query-build');
  writeFileSync(moon,'#!'+process.execPath+'\n'+
    'import {appendFileSync} from "node:fs";\n'+
    'appendFileSync(process.env.FIXTURE_COMMANDS,JSON.stringify(process.argv.slice(2))+"\\n");\n'+
    'const n=Number(process.env.FIXTURE_EXPECTED)-(process.env.FIXTURE_SHORT?1:0);console.log("Total tests: "+n+", passed: "+n+", failed: 0.");\n',{mode:0o700});
  const env: NodeJS.ProcessEnv={...process.env,...Object.fromEntries(nativeQueryCoverage.requiredEnvironment['remote-runtime'].map(name=>[name,'1'])),FIXTURE_COMMANDS:commands};
  const selected=selectNativeQueryTests('remote-runtime',readNativeQuerySources(cwd),env);
  env.FIXTURE_EXPECTED=String(selected.expected);
  await assert.rejects(()=>runNativeQueryTests(moon,'remote-runtime',{cwd,env,targetDirectory:'relative'}));
  assert.equal(existsSync(commands),false);
  await runNativeQueryTests(moon,'remote-runtime',{cwd,env,targetDirectory});
  const observed: string[][]=readFileSync(commands,'utf8').trim().split('\n').map(line=>JSON.parse(line));
  assert.equal(observed.length,2);
  const command=observed[1];
  assert.deepEqual(command,['test',...selected.paths,'--target','native','--target-dir',targetDirectory]);
  assert.deepEqual(observed[0],[...command,'--build-only']);
  assert(!command.includes('--strip')&&!command.includes('--release'));
  await assert.rejects(()=>runNativeQueryTests(moon,'remote-runtime',{cwd,env:{...env,FIXTURE_SHORT:'1'},targetDirectory}),/coverage mismatch/u);
});
