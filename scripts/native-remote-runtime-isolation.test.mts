import './native-remote-runtime-timing.test.mjs';
import assert from 'node:assert/strict';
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
type Background = {name: string; steps: (Step & {timeoutMinutes: number})[]};
test('remote Native outputs and tool homes remain private for the stripped commands and unstripped Query',()=>{
  const calls=nodes(ast,'CallExpression').filter(call=>{
    const argument=call.arguments[0];
    return ['execFileSync','spawn'].includes(callee(call)??'')&&argument?.type==='Identifier'&&argument.name==='moon';
  });
  const native=calls.filter(call=>call.arguments[1]?.type==='ArrayExpression'&&call.arguments[1].elements.some(x=>value(x)==='native'));
  assert.equal(native.length,6);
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

test('the Values destination selects both Native tools from the same private build',()=>{
  const start=source.indexOf('function nativeValuesDestinationTools(');
  const end=source.indexOf('\nasync function openNativeValuesDestination(',start);
  assert(start>=0&&end>start);
  const commands: string[][]=[];
  const select=runInNewContext('('+source.slice(start,end).trim()+')',{
    assert,moon:'/private/compiler-tool/bin/moon',repositoryRoot:'/checkout',
    valuesHttpsOnly:false,nativeTargetArguments:['--target-dir','/private/native-strip-build'],
    nativeEnvironment:(environment: NodeJS.ProcessEnv)=>environment,
    execFileSync:(file: string,args: string[])=>{
      assert.equal(file,'/private/compiler-tool/bin/moon');
      commands.push(args);
      return args[1].slice('src/'.length);
    },
    linkedMoonArtifact:(artifact: string,owner: string,target: string)=>{
      assert.equal(artifact,owner);
      assert.equal(target,'native');
      return '/private/native-strip-build/'+owner;
    },
    isAbsolute:(path: string)=>path.startsWith('/'),
  });
  assert.deepEqual(JSON.parse(JSON.stringify(select({}))),{
    executable:'/private/native-strip-build/cmd/native_direct_transfer_site',
    receiver:'/private/native-strip-build/cmd/native_remote_transfer_receive',
  });
  assert.deepEqual(JSON.parse(JSON.stringify(commands)),[
    'native_direct_transfer_site','native_remote_transfer_receive',
  ].map(name=>['build','src/cmd/'+name,'--target','native','--strip','--output-json',
    '--target-dir','/private/native-strip-build','--frozen','-j','2']));
  assert.throws(()=>select({ACTQL_TEST_NATIVE_VALUES_DIRECT_SITE_EXECUTABLE:'/original/direct'}),
    /Select both absolute Native destination executables/u);
  assert.deepEqual(JSON.parse(JSON.stringify(select({
    ACTQL_TEST_NATIVE_VALUES_DIRECT_SITE_EXECUTABLE:'/original/direct',
    ACTQL_TEST_NATIVE_VALUES_TRANSFER_RECEIVE_EXECUTABLE:'/original/receive',
  }))),{executable:'/original/direct',receiver:'/original/receive'});
  assert.equal(commands.length,2);
});

test('overlapping portable consumers verify their original Core or coordinator before import',()=>{
  for(const path of ['test-native-http-client.mjs','test-native-remote-runtime.mjs','test-native-runtime-bundle-cli.mjs']) {
    const body=readFileSync(new URL(path,import.meta.url),'utf8');
    const tree=parse(body,{ecmaVersion:'latest',sourceType:'module'});
    const core=nodes(tree,'CallExpression').filter(call=>callee(call)==='prepareNativeResidentPortableCore');
    assert.equal(core.length,1);
    const options=core[0].arguments[1];assert(options.type==='ObjectExpression');
    const callback=property(options,'prepare')?.value;assert(callback);
    const builds=nodes(callback,'CallExpression').filter(call=>callee(call)==='execFileSync');assert.equal(builds.length,1);
    const args=builds[0].arguments[1];
    const spread=args.type==='ArrayExpression'?args.elements[0]:undefined;
    const sharedArgs=spread?.type==='SpreadElement'?spread.argument:args;
    assert(sharedArgs.type==='Identifier');
    assert.equal(sharedArgs.name,'nativeResidentPortableCoreBuildArgs');
    if(path==='test-native-http-client.mjs') {
      const selected=nodes(tree,'VariableDeclarator').filter(node=>node.id.type==='Identifier'&&node.id.name==='portableCorePath');
      assert.equal(selected.length,1);
      assert.equal(selected[0].init,core[0]);
      assert(body.includes('await import(pathToFileURL(portableCorePath).href)'));
    } else {
      assert.equal(value(property(options,'coordinator')?.value),true);
      const coordinatorImport="await import(new URL('../_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js', import.meta.url).href)";
      assert(body.indexOf(coordinatorImport)>core[0].end,path+' must prepare the verified coordinator before import');
      assert(body.includes('const { coordinatorBundleFixturePrepare } = '+coordinatorImport),path);
      assert(body.includes('checked(coordinatorBundleFixturePrepare('),path);
    }
    assert(!body.includes('runtimeCore('));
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
