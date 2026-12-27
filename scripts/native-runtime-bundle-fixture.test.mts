import './native-preparation-originals.test.mjs';
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {execFileSync as executeChild,spawn as spawnChild, type SpawnSyncOptions} from 'node:child_process';
import {once} from 'node:events';
import {runInNewContext} from 'node:vm';
import {createHash} from 'node:crypto';
import {existsSync,lstatSync,mkdirSync,mkdtempSync,readFileSync,realpathSync,rmSync,symlinkSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {prepareNativeRuntimeBundle, prepareNativeRuntimeBundleLibraries} from './native-runtime-bundle-fixture.mjs';
import * as selectedEntries from './native-runtime-bundle-fixture.mjs';
import {prepareNativeResidentPortableRuntime, verifyNativeResidentPortablePreparation} from './native-resident-portable-preparation.mjs';
import * as portablePreparation from './native-resident-portable-preparation.mjs';
import {installationFiles} from './moonbit-installation.mjs';
import {parse, type ArrowFunctionExpression, type ArrayExpression, type CallExpression,
  type Identifier, type Literal, type UnaryExpression} from 'acorn';
import {nativePreparationOpenSSL} from './native-preparation-lanes.mjs';
import {nativePreparationTimer, parseNativePreparationOptions, prepareNativeFixture}
  from './prepare-native-runtime-bundle-fixture.mjs';

type CommandOptions = SpawnSyncOptions;
type CommandReceipt = {command: string; args: readonly string[]; options?: CommandOptions};
type ProducerCall = readonly [string, readonly string[]];
type ProcessRootObservation = {root: string; agentRoot: string; directory: boolean; device: string; inode: string};
type PhaseRecord = {event?: string; phase?: string; outcome?: string; [field: string]: unknown};
type TimingRecord = {path: string; body: {status?: string; [field: string]: unknown}; options?: {flag?: string; mode?: string | number}};
type BuildCall = {name: string; path: string; seconds?: number};
type BuildOptions = {preparation?: string | null; moonHome?: string; seconds?: number; tlsJobs?: number; tlsArchive?: string};

function portablePreparationFixture(t: TestContext) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), 'actql-portable-preparation-')));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const put = (path: string, bytes: string | Uint8Array) => {mkdirSync(join(root, path, '..'), {recursive: true}); writeFileSync(join(root, path), bytes);};
  put('.gitignore', '_build/\nnode_modules/\n.tools/\npackages/*/dist/\n');
  put('src/original.mbt', 'original checked source');
  put('adapters/host-node/ordinary-node-resource-runtime.cjs', 'module.exports = {};');
  put('scripts/original.cjs', 'module.exports = {};');
  put('spec/original.json', '{}');
  put('packages/fixture/package.json', '{"name":"@actql/fixture"}');
  mkdirSync(join(root, 'node_modules/@actql'), {recursive: true});
  symlinkSync(join(root, 'packages/fixture'), join(root, 'node_modules/@actql/fixture'), 'dir');
  put('node_modules/dependency/index.js', 'original build dependency');
  put('node_modules/dependency/empty', '');
  for (const path of [...installationFiles, 'installed.json']) put('.tools/' + path, 'original tool ' + path);
  put('.tools/lib/core/original.mbt', 'original standard library');
  for (const args of [['init', '-q'], ['add', '.'], ['-c', 'user.name=Fixture', '-c',
    'user.email=fixture@example.invalid', 'commit', '-qm', 'test: retain original fixture']]) {
    executeChild('git', args, {cwd: root, stdio: 'pipe'});
  }
  const env = {...process.env, MOON_HOME: join(root, '.tools')};
  const sources = ['client_values_host_abi', 'platform_node/sqlite_scope', 'remote_coordinator_abi'];
  const moduleBuild = '_build/js/release/build/actql/actql';
  const coreArtifact = join(root, moduleBuild, 'client_values_host_abi/client_values_host_abi.js');
  const coreOutput = sources.map(owner => JSON.stringify({$message_type: 'artifact',
    package: 'actql/actql/' + owner, target_backend: 'js',
    path: join(root, moduleBuild, owner, owner.split('/').at(-1) + '.js')})).join('\n') + '\n';
  const artifacts = sources.map(path => join(moduleBuild, path, path.split('/').at(-1) + '.js'));
  const calls: CommandReceipt[] = [];
  const execute = (command: string, args: readonly string[], options: CommandOptions) => {
    calls.push({command, args, options});
    for (const path of artifacts) put(path, 'original generated software ' + path);
    return command === join(env.MOON_HOME, 'bin/moon') ? coreOutput : '';
  };
  mkdirSync(join(root, '_build'), {recursive: true});
  const receipt = join(root, '_build/portable.json');
  const prepare = (options = {}) => prepareNativeResidentPortableRuntime(root, receipt, {env, execute, ...options});
  const verify = () => verifyNativeResidentPortablePreparation(root, receipt, {env});
  return {root, env, receipt, artifacts, calls, put, prepare, verify, coreArtifact, coreOutput};
}

test('Native portable preparation builds once and verifies original software before each consumer', t => {
  const f = portablePreparationFixture(t);
  f.prepare(); f.verify(); f.prepare(); f.verify();
  assert.deepEqual(f.calls.map(({command, args}) => ({command, args})), [
    {command: join(f.env.MOON_HOME, 'bin/moon'), args: ['build', '--target', 'js', '--release',
      'src/client_values_host_abi', 'src/platform_node/sqlite_scope', 'src/remote_coordinator_abi', '--output-json']},
  ]);
  for (const call of f.calls) {
    assert.equal(call.options!.cwd, f.root);
    assert.equal(call.options!.env, f.env);
  }
  assert.deepEqual(f.calls[0].options!.stdio, ['ignore', 'pipe', 'inherit']);
  assert.equal(f.calls[0].options!.encoding, 'utf8');
  for (const stage of ['platform_node/sqlite_scope/sqlite_scope.js',
    'remote_coordinator_abi/remote_coordinator_abi.js']) {
    assert.deepEqual(readFileSync(join(f.root, '_build/js/release/build', stage)),
      readFileSync(join(dirname(dirname(f.coreArtifact)), stage)));
  }
  const original = readFileSync(f.receipt);
  f.verify();
  assert(readFileSync(f.receipt).equals(original));
  const bounded = portablePreparationFixture(t);
  bounded.prepare({jobs:1});
  const [core] = bounded.calls;
  assert.equal(core.args[core.args.indexOf('-j')+1],'1');
  const env={...bounded.env,ACTQL_TEST_NATIVE_PORTABLE_PREPARATION_JOBS:'1'};
  verifyNativeResidentPortablePreparation(bounded.root,bounded.receipt,{env});
  bounded.prepare({jobs:1});
  assert.equal(bounded.calls.length,1,'The selected construction command executes only once');
  assert.throws(bounded.verify,/Foreign portable preparation/u);
  assert.throws(()=>verifyNativeResidentPortablePreparation(bounded.root,bounded.receipt,
    {env:{...env,ACTQL_TEST_NATIVE_PORTABLE_PREPARATION_JOBS:'2'}}));
  for(const jobs of [0,2,'1'])assert.throws(()=>bounded.prepare({jobs}));
  const bytes=readFileSync(bounded.receipt),body=JSON.parse(bytes.toString('utf8'));
  const nested=body.identity.commands[0][1];
  nested.splice(nested.indexOf('-j'),2);
  writeFileSync(bounded.receipt,JSON.stringify(body));
  assert.throws(()=>verifyNativeResidentPortablePreparation(bounded.root,bounded.receipt,{env}));
  writeFileSync(bounded.receipt,bytes);
  verifyNativeResidentPortablePreparation(bounded.root,bounded.receipt,{env});
  assert.equal(bounded.calls.length,1,'Foreign modes cannot rebuild original software');
});

test('Native portable preparation refuses changed source, dependencies, tools, flags and artifacts', t => {
  const f = portablePreparationFixture(t); f.prepare();
  for (const [path, bytes] of [['src/original.mbt', 'changed source'],
    ['node_modules/dependency/index.js', 'changed dependency'],
    ['node_modules/dependency/empty', 'no longer empty'],
    ['.tools/bin/moonc', 'changed compiler'], [f.artifacts[0], 'corrupt output']]) {
    const original = readFileSync(join(f.root, path));
    f.put(path, bytes);
    assert.throws(f.verify, undefined as never, path);
    assert.throws(f.prepare, undefined as never, path);
    f.put(path, original);
  }
  assert.throws(() => verifyNativeResidentPortablePreparation(f.root, f.receipt,
    {env: {...f.env, MOON_CC: '/different/compiler'}}), /Foreign portable preparation/u);
  f.put('node_modules/dependency/new.js', 'new dependency');
  assert.throws(f.verify, /inventory changed/u);
  rmSync(join(f.root, 'node_modules/dependency/new.js'));
  f.verify();
  assert.equal(f.calls.length, 1, 'A refusal must not rebuild or repair the selected outputs');
});

test('Native portable preparation rejects foreign receipts and never seals a failed producer', t => {
  const first = portablePreparationFixture(t), other = portablePreparationFixture(t);
  first.prepare();
  assert.throws(() => verifyNativeResidentPortablePreparation(other.root, first.receipt, {env: other.env}),
    /Foreign portable preparation/u);
  const original = new Error('Original portable producer failure');
  assert.throws(() => prepareNativeResidentPortableRuntime(other.root, other.receipt,
    {env: other.env, jobs:1, execute: () => {throw original;}}), error => error === original);
  assert.equal(existsSync(other.receipt), false);
  assert.throws(other.verify, /ENOENT/u);
});

test('Native portable preparation consumer verifies originals before imports without another build', t => {
  const f = portablePreparationFixture(t); f.prepare();
  const source = readFileSync(new URL('./test-native-resident-site.mjs', import.meta.url), 'utf8');
  const begin = source.indexOf('  const httpLibrary = '), end = source.indexOf('  const moonModule = ', begin);
  assert(begin >= 0 && end > begin);
  const calls: string[] = [];
  const invoke = () => runInNewContext(source.slice(begin, end) + '\nportableCorePath;', {
    process: {env: {ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION: f.receipt}, execPath: process.execPath},
    repository: f.root, root: '/owned/case', join, moon: join(f.env.MOON_HOME, 'bin/moon'), retainedConsumerMode: false,
    timedResidentPreparation: (_phase: string, operation: () => unknown) => operation(),
    prepareNativeResidentHttpLibrary: () => calls.push('http'),
    prepareNativeResidentSite: () => calls.push('resident'),
    prepareNativeRuntimeBundle: () => calls.push('bundle'),
    prepareNativeRuntimeBundleLibraries: () => calls.push('components'),
    prepareNativeResidentPortableCore: (root: string, {preparation}: {preparation: string}) => {
      calls.push('verify');
      return portablePreparation.prepareNativeResidentPortableCore(root, {env: f.env, preparation});
    },
    execFileSync: () => {throw new Error('Unexpected duplicate portable build');},
  });
  assert.equal(invoke(), f.coreArtifact);
  assert.deepEqual(calls, ['http', 'resident', 'verify', 'bundle', 'components']);
  assert.equal(f.calls.length, 1);
  calls.length = 0;
  f.put(f.artifacts[0], 'corrupt software');
  assert.throws(invoke);
  assert.deepEqual(calls, ['http', 'resident', 'verify']);
});

test('Native Effect portable preparation verifies the coordinator before any runtime import', t => {
  const f = portablePreparationFixture(t); f.prepare();
  const source = readFileSync(new URL('./test-native-resident-site.mjs', import.meta.url), 'utf8');
  const modeStart = source.indexOf('const retainedPlacedBranchMode = ');
  const modeEnd = source.indexOf('const retainedCoordinatorReconstruction =', modeStart);
  assert(modeStart >= 0 && modeEnd > modeStart);
  const retainedConsumerMode = runInNewContext(source.slice(modeStart, modeEnd) + 'retainedConsumerMode;', {
    retainedChainMode: false, process: {argv: ['node', 'resident', '--effect-computation-only'], env: {}},
  });
  assert.equal(retainedConsumerMode, true);
  const begin = source.indexOf('  const httpLibrary = '), end = source.indexOf('  const moonModule = ', begin);
  const calls: string[] = [];
  const invoke = () => runInNewContext(source.slice(begin, end), {
    process: {env: {ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION: f.receipt}, execPath: process.execPath},
    repository: f.root, root: '/owned/effect', join, moon: join(f.env.MOON_HOME, 'bin/moon'), retainedConsumerMode,
    timedResidentPreparation: (_phase: string, operation: () => unknown) => operation(),
    prepareNativeResidentHttpLibrary: () => calls.push('http'),
    prepareNativeResidentSite: () => calls.push('resident'),
    prepareNativeRuntimeBundle: () => calls.push('bundle'),
    prepareNativeRuntimeBundleLibraries: () => calls.push('components'),
    prepareNativeResidentPortableCore: (root: string, {preparation}: {preparation: string}) => {
      calls.push('verify');
      return portablePreparation.prepareNativeResidentPortableCore(root, {env: f.env, preparation});
    },
    execFileSync: () => {throw new Error('Unexpected duplicate Effect portable build');},
  });
  invoke();
  assert.deepEqual(calls, ['http', 'resident', 'verify', 'bundle', 'components']);
  calls.length = 0;
  rmSync(join(f.root, '_build/js/release/build/remote_coordinator_abi/remote_coordinator_abi.js'));
  assert.throws(invoke, /ENOENT/u, 'Missing coordinator must refuse before reaching the runtime imports');
  assert.deepEqual(calls, ['http', 'resident', 'verify']);
});

function remoteAgentLaunchSource() {
  const source=readFileSync(new URL('./test-native-remote-runtime.mjs',import.meta.url),'utf8');
  const tree=parse(source,{ecmaVersion:'latest',sourceType:'module'});
  const launches=tree.body.filter(node=>node.type==='TryStatement').flatMap(node=>node.block.body)
    .flatMap(node => {
      if (node.type !== 'IfStatement' || node.consequent.type !== 'ExpressionStatement') return [];
      const expression = node.consequent.expression;
      if (expression.type !== 'AwaitExpression' || expression.argument.type !== 'CallExpression') return [];
      const timed = expression.argument;
      if ((timed.callee as Identifier).name !== 'timedRemoteAsyncPhase' ||
          (timed.arguments[0] as Literal).value !== 'agent') return [];
      return [{launch: node, timed}];
    });
  assert.equal(launches.length,1);
  const {launch, timed} = launches[0]!;
  const loopback = (timed.arguments[1] as ArrowFunctionExpression).body as CallExpression;
  assert.equal((loopback.callee as Identifier).name, 'testBundleReports');
  const call = (loopback.arguments[3] as ArrowFunctionExpression).body as CallExpression;
  assert.equal((launch.test as UnaryExpression).operator,'!');assert.equal(((launch.test as UnaryExpression).argument as Identifier).name,'valuesHttpsOnly');
  assert.equal((call.callee as Identifier).name,'spawn');assert.equal((call.arguments[0] as Identifier).name,'moon');
  assert.equal(((call.arguments[1] as ArrayExpression).elements[1] as Literal).value,'src/platform_native/remote_agent/native_test');
  return source.slice(launch.start,launch.end);
}

async function assertRemoteAgentOriginalRoot(t: TestContext, foreignParent: boolean) {
  const root=realpathSync(mkdtempSync(join(tmpdir(),'actql-agent-root-handoff-')));
  t.after(()=>rmSync(root,{recursive:true,force:true}));
  const agentRoot=join(root,'agent'),foreignRoot=join(root,'foreign');
  mkdirSync(agentRoot);mkdirSync(foreignRoot);
  const parent={...process.env};
  if(foreignParent)parent.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT=foreignRoot;
  else delete parent.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT;
  let observation!: ProcessRootObservation;
  await runInNewContext('(async () => {' + remoteAgentLaunchSource() + '})()', {
    valuesHttpsOnly:false,moon:'original-selected-moon',repositoryRoot:root,
    root, join, valuesTls: {peer: 'original-peer'},
    testBundleReports: (directory: string, store: string, tls: {peer: string}, run: (origin: string) => unknown) => {
      assert.equal(directory,root);
      assert.equal(store,agentRoot);
      assert.equal(tls.peer,'original-peer');
      return run('https://127.0.0.1:1234');
    },
    timedRemoteAsyncPhase:(phase: string, operation: () => unknown)=>{assert.equal(phase,'agent');return operation();},
    nativeTargetArguments:['--target-dir',join(root,'native-strip-build')],
    nativeEnvironment:(environment: NodeJS.ProcessEnv)=>({...environment,MOON_HOME:join(root,'compiler-tool')}),
    process:{env:parent},agentRoot,sqliteLibrary:'original-sqlite',cryptoLibrary:'original-crypto',
    targetTriple:'original-target',keys:{publicKey:{export:()=> 'original-public-key'}},
    bundle:{body:'original-body',cid:'original-cid'},signature:'original-signature',
    spawn:(command: string, args: readonly string[], options: CommandOptions) =>{
      assert.equal(command,'original-selected-moon');
      assert.deepEqual(Array.from(args),['test','src/platform_native/remote_agent/native_test','--target','native','--strip','--target-dir',join(root,'native-strip-build')]);
      assert.equal(options.env!.MOON_HOME,join(root,'compiler-tool'));
      assert.equal(options.env!.ACTQL_TEST_NATIVE_BUNDLE_REPORT_URL,'https://127.0.0.1:1234');
      assert.equal(options.env!.ACTQL_TEST_NATIVE_HTTP_CA,join(root,'ca.crt'));
      assert.equal(options.env!.ACTQL_TEST_NATIVE_HTTP_CERT,join(root,'coordinator.crt'));
      assert.equal(options.env!.ACTQL_TEST_NATIVE_HTTP_KEY,join(root,'coordinator.key'));
      assert.equal(options.env!.ACTQL_TEST_NATIVE_SQLITE_LIBRARY,'original-sqlite');
      assert.equal(options.env!.ACTQL_TEST_NATIVE_CRYPTO_LIBRARY,'original-crypto');
      assert.equal(options.env!.ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_BODY,'original-body');
      assert.equal(options.env!.ACTQL_TEST_NATIVE_REMOTE_RUNTIME_BUNDLE_CID,'original-cid');
      assert.equal(options.env!.ACTQL_TEST_NATIVE_REMOTE_RUNTIME_SIGNATURE,'original-signature');
      // Execute the exact caller environment in a real child. This is a
      // directory/FD handoff probe, not a successful Native Store or CLI.
      const output=executeChild(process.execPath,['-e',String.raw`
        const fs=require('node:fs');
        const root=process.env.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT;
        if(typeof root!=='string')throw Error('Original Bundle fixture root unavailable');
        const fd=fs.openSync(root,'r');
        const stat=fs.fstatSync(fd);
        fs.closeSync(fd);
        console.log(JSON.stringify({root,directory:stat.isDirectory(),device:String(stat.dev),inode:String(stat.ino),
          agentRoot:process.env.ACTQL_TEST_NATIVE_REMOTE_AGENT_ROOT}));
      `],{...options,stdio:'pipe',encoding:'utf8',timeout:5000});
      observation=JSON.parse(output);
    },
  });
  assert.equal(observation.root,agentRoot);
  assert.equal(observation.agentRoot,agentRoot);
  assert.equal(observation.directory,true);
  assert.equal(observation.device,String(lstatSync(agentRoot).dev));
  assert.equal(observation.inode,String(lstatSync(agentRoot).ino));
  assert.equal(parent.ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_ROOT,foreignParent?foreignRoot:undefined);
}

test('Remote Agent Bundle custody receives its original root when the parent omits it',t=>{
  return assertRemoteAgentOriginalRoot(t,false);
});

test('Remote Agent Bundle custody replaces a foreign inherited fixture root',t=>{
  return assertRemoteAgentOriginalRoot(t,true);
});

function residentLaunchSource() {
  const source=readFileSync(new URL('./test-native-resident-site.mjs',import.meta.url),'utf8');
  const declaration=/^[ \t]*(const siteProcessEnvironment = .*;)$/mu.exec(source)?.[1];
  assert(declaration, 'Resident uses the explicit original process environment');
  const start=source.indexOf('  const startSite = '),end=source.indexOf('  const waitFor = ',start);
  assert(start>=0 && end>start);
  const install=source.indexOf('for (const bundleRoot of [runtimeRoot, placedRuntimeRoot])');
  const installed=source.indexOf('  const [registry, values, fragment]',install);
  assert(install>=0 && installed>install);
  const inspect=source.indexOf("    const inspection = execFileSync(executable, [...common, 'output-reports']");
  const retried=source.indexOf('    invalidAck = undefined;',inspect);
  assert(inspect>=0 && retried>inspect);
  return {declaration,startSite:source.slice(start,end),install:source.slice(install,installed),
    reportControls:source.slice(inspect,retried)};
}

function assertSelectedChildEnvironment(value: NodeJS.ProcessEnv) {
  assert.equal(value.PATH,'/usr/bin:/bin');assert.equal(value.LANG,'C');
  assert.equal(value.ACTQL_PRODUCER_ONLY,undefined);
  assert(!Object.keys(value).some(name=>name.startsWith('LD_') || name==='GLIBC_TUNABLES'));
}

test('Resident original process launch does not inherit the Python producer loader environment',async t=>{
  const f=fixture(t,'linux');
  const parent={PATH:'/original-python-tools',LANG:'producer-language',
    LD_LIBRARY_PATH:'/hosted/python/lib',ACTQL_PRODUCER_ONLY:'original-producer'};
  const running=new Set(),source=residentLaunchSource(),calls: CommandReceipt[] = [];
  const start=runInNewContext(source.declaration+'\n'+source.startSite+'\nstartSite;',{
    residentPhase: (phase: string) => assert.equal(phase,'site-start'),
    root:f.root,common:['--publication-root','original-publication','--journal','original-journal',
      '--runtime-root','original-bundle-root','--engine-root','original-engine-root',
      '--site-key','original-site','--site-generation','1',
      '--poll-url','original-poll','--observation-url','original-observation'],
    runtimeRoot: 'original-bundle-root', engineRoot: 'original-engine-root',
    executable:'original-Resident',receiver:{origin:'https://receiver.invalid'},
    gateway:{origin:'https://gateway.invalid'},siteKey:'original-site',join,once,running,
    spawn:(command: string, args: readonly string[], options: CommandOptions) =>{
      calls.push({command,args});
      if(options.env)assert.deepEqual(Object.keys(options.env).sort(),['LANG','PATH']);
      // The real OS child observes the ORIGINAL caller options; no Native
      // Runtime or authority is supplied by this explicit process port.
      return spawnChild(process.execPath,['-e',
        'console.log(JSON.stringify({kind:"environment",value:process.env}))'],
        {...options,env:options.env??parent});
    },
  });
  const original=start();
  const closed=once(original.child,'close');
  await original.exited;await closed;
  assert.equal(original.child.exitCode,0,original.stderr());
  assert.equal(original.child.signalCode,null);
  assert.equal(original.child.stdout.readableEnded,true);
  assert.equal(original.child.stderr.readableEnded,true);
  assert.equal(running.size,0);
  assert.equal(calls[0].command,'original-Resident');
  assert.equal(calls[0].args[0],'run');
  assert.equal(calls[0].args[calls[0].args.indexOf('--engine-root') + 1], 'original-engine-root');
  assertSelectedChildEnvironment(original.lines[0].value);
  const controls: CommandReceipt[] = [],common=['--journal','original-journal','--http-library','original-library'];
  const context={assert,executable:'original-Resident',common,
    execFileSync:(command: string, args: readonly string[], options: CommandOptions) =>{
      const environment=JSON.parse(executeChild(process.execPath,
        ['-e','console.log(JSON.stringify(process.env))'],
        {...options,env:options.env??parent,stdio:'pipe',encoding:'utf8'}));
      assertSelectedChildEnvironment(environment);
      controls.push({command,args:Array.from(args)});
      // Explicit control output only selects the existing retry arguments.
      // No Native image, output ACK or physical resource is issued here.
      return JSON.stringify({kind:'output-report-state',state:'attention',
        reason:'authorization_denied',intent_cid:'original-report'});
    }};
  runInNewContext(source.declaration+'\n'+source.reportControls,context);
  assert.deepEqual(controls,[
    {command:'original-Resident',args:[...common,'output-reports']},
    {command:'original-Resident',args:[...common,'retry-output-report','--intent-cid','original-report']},
  ]);
  const primary=new Error('original control failure');
  assert.throws(()=>runInNewContext(source.declaration+'\n'+source.reportControls,
    {...context,execFileSync:()=>{throw primary;}}),error=>error===primary);
  assert.equal(parent.LD_LIBRARY_PATH,'/hosted/python/lib');
});

test('Resident maintenance commands retain the same explicit Site environment before slot validation',async t=>{
  const f=fixture(t,'linux'),source=residentLaunchSource(),running=new Set(),calls: CommandReceipt[] = [];
  const text=readFileSync(new URL('./test-native-resident-site.mjs',import.meta.url),'utf8');
  const before=text.indexOf('        const operate = async (operation, requestCid = ');
  const after=text.indexOf("        const mismatch = await operate('execute');",before);
  assert(before>=0 && after>before);
  const parent={PATH:'/producer-tools',LANG:'producer-language',
    LD_LIBRARY_PATH:'/hosted/python/lib',ACTQL_PRODUCER_ONLY:'producer'};
  const operate=runInNewContext(source.declaration+'\n'+text.slice(before,after)+'\noperate;',{
    root:f.root,siteControl:{identity:(value: unknown)=>{assert.equal(value,'original-dispatch');return 'original-request';}},
    dispatch:'original-dispatch',savedAttempt:'original-attempt',
    maintenanceExecutable:'original-maintenance',maintenanceCommon:['--journal','original-journal'],
    maintenanceSequence:0,running,once,join,assert,
    within:async (value: unknown)=>value,writeFile:async()=>{},
    spawn:(command: string, args: readonly string[], options: CommandOptions) =>{
      calls.push({command,args:Array.from(args)});
      return spawnChild(process.execPath,['-e',
        'console.log(JSON.stringify(process.env));process.exit(19)'],
      {...options,env:options.env??parent});
    },
  });
  for(const operation of ['execute','recover-release']) {
    const result=await operate(operation);
    assert.equal(result.code,19,'original child failure must remain failure');
    assert.equal(result.signal,null);
    assertSelectedChildEnvironment(JSON.parse(result.stdout));
    assert.equal(running.size,0);
  }
  assert.deepEqual(calls,[
    {command:'original-maintenance',args:['execute','--attempt','original-attempt',
      '--claimant','maintenance-must-not-execute','--journal','original-journal']},
    {command:'original-maintenance',args:['recover-release','--attempt','original-attempt',
      '--expect-dispatch','original-request','--journal','original-journal']},
  ]);
  assert.equal(parent.LD_LIBRARY_PATH,'/hosted/python/lib');
});

test('Resident bundle install and activation use the same explicit original child environment',t=>{
  const source=residentLaunchSource(),observed: {args: readonly string[]; environment: NodeJS.ProcessEnv}[] = [];
  const parent={PATH:'/producer-tools',LANG:'producer-language',LD_LIBRARY_PATH:'/hosted/python/lib'};
  runInNewContext(source.declaration+'\n'+source.install,{
    residentPhase: (phase: string) => assert(['bundle-activated','engine-contracts-enter'].includes(phase)),
    bundleTool:'original-installer',bundleCommon:['--sqlite-library','original-library'],
    runtimeRoot:'original-root',placedRuntimeRoot:'placed-root',
    envelope:{runtimeBundleCid:'original-bundle'},bundleInput:'original-input',
    execFileSync:(command: string, args: readonly string[], options: CommandOptions) =>{
      assert.equal(command,'original-installer');
      if(options.env)assert.deepEqual(Object.keys(options.env).sort(),['LANG','PATH']);
      const wire=executeChild(process.execPath,['-e','console.log(JSON.stringify(process.env))'],
        {...options,env:options.env??parent,stdio:'pipe',encoding:'utf8'});
      observed.push({args,environment:JSON.parse(wire)});
    },
  });
  assert.deepEqual(observed.map(call => Array.from(call.args).slice(0, 5)),
    ['original-root','placed-root'].flatMap(root => ['install','activate'].map(operation =>
      ['--store-root',root,'--sqlite-library','original-library',operation])));
  for(const call of observed)assertSelectedChildEnvironment(call.environment);
  assert.equal(parent.LD_LIBRARY_PATH,'/hosted/python/lib');
});

function fixture(t: TestContext, platform: string, entry = 'native_runtime_bundle', preparation = false) {
  const root=realpathSync(mkdtempSync(join(tmpdir(),'actql-bundle-producer-port-')));
  t.after(()=>rmSync(root,{recursive:true,force:true}));
  const tool=join(root,'tool');mkdirSync(tool);
  const compiler=join(tool,'cc'),sdk=join(tool,'SDK');
  writeFileSync(compiler,'selected compiler');mkdirSync(sdk);
  symlinkSync(compiler,join(tool,'compiler-alias'));
  symlinkSync(sdk,join(tool,'SDK-alias'));
  const source='a'.repeat(40),destination=join(root,preparation?entry:'selected');
  const executable=join(destination,`emission/native/release/build/actql/actql/cmd/${entry}/${entry}.exe`);
  const calls: ProducerCall[] = []; let originalFailure: Error | undefined, receiptEntry=entry;
  const execute=(command: string, args: readonly string[]) =>{
    calls.push([command,args]);
    if(command==='git')return args[0]==='rev-parse'?source+'\n':'';
    if(command==='xcrun')return join(tool,args[0]==='--find'?'compiler-alias':'SDK-alias')+'\n';
    if(command==='sh')return join(tool,'compiler-alias')+'\n';
    assert.equal(command,'python3');
    assert.equal(args[0],join(root,'scripts/produce-native-remote-scoped-runtime.py'));
    assert.equal(args[args.indexOf('--entry')+1],'src/cmd/'+entry);
    assert.equal(args[args.indexOf('--target')+1],platform==='darwin'?'darwin-arm64':'linux-x64');
    assert.equal(args[args.indexOf('--source')+1],source);
    assert.equal(args[args.indexOf('--clang')+1],compiler);
    assert.equal(args.includes('--sdk'),platform==='darwin');
    if(platform==='darwin')assert.equal(args[args.indexOf('--sdk')+1],sdk);
    if(originalFailure)throw originalFailure;
    const bytes=Buffer.from('explicit Source-only artifact port; never executable');
    mkdirSync(join(destination,'emission/native/release/build/actql/actql/cmd',entry),{recursive:true});
    writeFileSync(executable,bytes,{mode:0o700});
    writeFileSync(join(destination,'build.json'),JSON.stringify({source,entry:'src/cmd/'+receiptEntry,
      target:platform==='darwin'?'darwin-arm64':'linux-x64',plan_only:false,moon_build_exit:0,providers:1,
      executable:{path:executable,bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')}}));
    return '';
  };
  return {root,tool,destination,executable,calls,execute,fail(error: Error){originalFailure=error;},
    receiptEntry(value: string){receiptEntry=value;}};
}

test('the explicit Resident cold-build budget leaves the other preparation windows unchanged', async t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-serial-native-preparation-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const alias = join(root, 'prepare-native.mjs'), rejectedDestination = join(root, 'invalid');
  symlinkSync(fileURLToPath(new URL('./prepare-native-runtime-bundle-fixture.mjs', import.meta.url)), alias);
  assert.throws(() => executeChild(process.execPath, [alias, '--destination', rejectedDestination, '--lanes', '3'],
    {stdio: 'pipe', timeout: 5000}), error => (error as {status: number}).status === 1 && (error as {stderr: Buffer}).stderr.includes('ERR_ASSERTION'));
  assert.equal(existsSync(rejectedDestination), false);
  const options = (args: string[]) => parseNativePreparationOptions(['--destination', root, '--entries', 'all', ...args]);
  const original = options([]);
  assert.equal(original.seconds, 900);
  assert.equal(original.residentSeconds, 900);
  const selected = options(['--seconds', '900', '--resident-seconds', '1200']);
  assert.equal(selected.seconds, 900);
  assert.equal(selected.residentSeconds, 1200);
  for (const value of ['0', '-1', '1801', '1.5', 'NaN'])
    assert.throws(() => options(['--resident-seconds', value]));
  const parallelHttp = options(['--http-jobs', '2']);
  assert.equal(original.httpJobs, 1);
  assert.equal(parallelHttp.httpJobs, 2);
  for (const value of ['0', '3', '-1', '1.5', 'NaN'])
    assert.throws(() => options(['--http-jobs', value]));
  for (const [index, selectedOptions] of [original, selected, parallelHttp].entries()) {
    const calls: BuildCall[] = [], phases: PhaseRecord[] = [], timings: TimingRecord[] = [];
    const destination = join(root, 'preparation-' + index);
    const repository = '/owned/source', moonHome = '/selected/moon';
    const configuration = {...selectedOptions, repository, destination, moonHome,
      source: 'a'.repeat(40), target: 'darwin-arm64', clang: '/selected/clang', sdk: '/selected/sdk'};
    const githubEnv = join(root, 'env-' + index);
    let clock = 0;
    const timed = nativePreparationTimer(configuration, {
      now: () => clock++, env: {},
      record: (path, bytes, options) => timings.push({path, body: JSON.parse(bytes), options: options as TimingRecord['options']}),
      report: line => phases.push(JSON.parse(line.slice('ACTQL_NATIVE_CI_PHASE '.length))),
    });
    const prepare = (name: string, receipt: string) => (sourceRoot: string, path: string, options?: BuildOptions) => {
      assert.equal(sourceRoot, repository);
      assert.equal(options!.preparation, name === 'http' ? undefined : null);
      if (name !== 'http') assert.equal(options!.moonHome, moonHome);
      else {
        assert.equal(options!.tlsJobs, selectedOptions.httpJobs);
        assert.equal(options!.tlsArchive, join(destination, 'components/openssl-original.tar.gz'));
      }
      mkdirSync(path);
      const original = join(path, receipt);
      writeFileSync(original, name + '\n');
      calls.push({name, path, seconds: options!.seconds});
      return original;
    };
    const checkSource = () => {
      assert.equal(existsSync(join(destination, 'preparation.json')), false);
      assert.equal(existsSync(githubEnv), false);
      assert.equal(calls.at(-1)!.name, 'query');
    };
    await prepareNativeFixture(configuration, checkSource, {
      env: {GITHUB_ENV: githubEnv}, timed,
      bundle: prepare('bundle', 'build.json'), resident: prepare('resident', 'build.json'),
      // This synthetic callback only supplies the recorded file; its return is unused.
      libraries: prepare('components', 'bundle-components.json') as unknown as typeof prepareNativeRuntimeBundleLibraries,
      http: prepare('http', 'preparation.json'),
      portable: (sourceRoot, path) => {
        assert.equal(sourceRoot, repository);
        calls.push({name: 'portable', path});
      },
      query: (sourceRoot, path, options) => {
        assert.equal(sourceRoot, repository);
        assert.equal(options!.moonHome, moonHome);
        calls.push({name: 'query', path});
        return join(path, 'query-software.json');
      },
      parallel: () => assert.fail('Serial preparation must not start parallel lanes'),
    });
    assert.deepEqual(calls, [
      {name: 'bundle', path: join(destination, 'native_runtime_bundle'), seconds: 900},
      {name: 'resident', path: join(destination, 'native_remote_resident_site'), seconds: selectedOptions.residentSeconds},
      {name: 'components', path: join(destination, 'components'), seconds: 900},
      {name: 'http', path: join(destination, 'http'), seconds: 900},
      {name: 'portable', path: join(destination, 'portable-runtime.json')},
      {name: 'query', path: destination},
    ]);
    assert.equal(phases.length, 6);
    assert(phases.every(phase => phase.succeeded && phase.milliseconds === 1));
    assert.deepEqual(timings.map(item => item.path), [1, 2, 3, 4, 5, 6]
      .map(phase => join(destination, `phase-${phase}.timing.json`)));
    for (const [phase, item] of timings.entries()) {
      assert.deepEqual(item.body, {source: configuration.source, target: configuration.target, ...phases[phase]});
      assert.equal(item.options!.flag, 'wx');
      assert.equal(item.options!.mode, 0o600);
    }
    const ready = JSON.parse(readFileSync(join(destination, 'preparation.json'), 'utf8'));
    assert.equal(ready.source, configuration.source);
    assert.equal(ready.moon_home, moonHome);
    assert.deepEqual(Object.keys(ready.entries), ['native_runtime_bundle', 'native_remote_resident_site']);
    assert.equal(ready.http.path, join(destination, 'http/preparation.json'));
    assert.equal(ready.components.path, join(destination, 'components/bundle-components.json'));
    assert.deepEqual(readFileSync(githubEnv, 'utf8').trimEnd().split('\n'), [
      'ACTQL_TEST_NATIVE_RUNTIME_BUNDLE_PREPARATION=' + destination,
      'ACTQL_TEST_NATIVE_QUERY_PREPARATION=' + join(destination, 'query-software.json'),
      'ACTQL_TEST_NATIVE_PORTABLE_RUNTIME_PREPARATION=' + join(destination, 'portable-runtime.json'),
      'ACTQL_TEST_NATIVE_HTTP_COMPONENT_RECEIPT=' + join(destination, 'http/preparation.json'),
    ]);
  }

  const primary = new Error('original producer failure'), phases: PhaseRecord[] = [], timings: PhaseRecord[] = [];
  const timed = nativePreparationTimer({source: 'b'.repeat(40), target: 'linux-x64', destination: root}, {
    env: {}, now: () => 1,
    record: (_path, bytes) => timings.push(JSON.parse(bytes)),
    report: line => phases.push(JSON.parse(line.slice('ACTQL_NATIVE_CI_PHASE '.length))),
  });
  assert.throws(() => timed('failed-producer', () => {throw primary;}), error => error === primary);
  assert.equal(phases.length, 1);
  assert.equal(phases[0].succeeded, false);
  assert.equal(timings.length, 1);
  assert.equal(timings[0].succeeded, false);
  assert.equal(timings[0].source, 'b'.repeat(40));
});

test('parallel preparation publishes neither Ready nor environment before its result and source recheck', async t => {
  const root = mkdtempSync(join(tmpdir(), 'actql-parallel-native-preparation-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  for (const failure of [undefined, new Error('original parallel refusal')]) {
    const destination = join(root, failure ? 'refused' : 'ready');
    const githubEnv = join(root, failure ? 'refused-env' : 'ready-env');
    const ready = join(destination, 'preparation.json');
    const {promise, resolve, reject} = Promise.withResolvers<Awaited<ReturnType<
      NonNullable<NonNullable<Parameters<typeof prepareNativeFixture>[2]>['parallel']>>>>();
    const configuration = {...parseNativePreparationOptions(['--destination', destination, '--entries', 'all',
      '--lanes', '2']), repository: root, source: 'a'.repeat(40), target: 'darwin-arm64',
      moonHome: '/selected/moon', clang: '/selected/clang', sdk: '/selected/sdk'};
    let checks = 0;
    const pending = prepareNativeFixture(configuration, () => {
      assert.equal(existsSync(ready), false);
      assert.equal(existsSync(githubEnv), false);
      checks++;
    }, {env: {GITHUB_ENV: githubEnv}, parallel: selected => {
      assert.equal(selected.destination, destination);
      assert.equal(selected.source, configuration.source);
      return promise;
    }, query: () => assert.fail('The parallel owner already prepared Query')});
    assert.equal(existsSync(ready), false);
    assert.equal(existsSync(githubEnv), false);
    if (failure) {
      reject(failure);
      await assert.rejects(pending, error => error === failure);
      assert.equal(checks, 0);
      assert.equal(existsSync(ready), false);
      assert.equal(existsSync(githubEnv), false);
      continue;
    }
    const components = join(destination, 'components');
    mkdirSync(components);
    writeFileSync(join(components, 'bundle-components.json'), '{}');
    resolve({entries: {}, components, queryReceipt: join(destination, 'query-software.json'),
      portableReceipt: join(destination, 'portable-runtime.json')});
    await pending;
    assert.equal(checks, 1);
    assert(existsSync(ready));
    const env = readFileSync(githubEnv, 'utf8');
    assert(env.includes('ACTQL_TEST_NATIVE_QUERY_PREPARATION_JOBS=2\n'));
    assert(env.includes('ACTQL_TEST_NATIVE_PORTABLE_PREPARATION_JOBS=1\n'));
  }
});

test('timing diagnostic I/O never replaces the original producer outcome', () => {
  const primary = new Error('original producer failure'), messages: string[] = [];
  const timed = nativePreparationTimer({source: 'c'.repeat(40), target: 'linux-x64', destination: '/owned/preparation'}, {
    record: () => {throw Object.assign(new Error('diagnostic unavailable'), {code: 'EACCES'});},
    summarize: () => {throw new Error('summary unavailable');},
    now: () => 1, env: {GITHUB_STEP_SUMMARY: '/owned/summary'},
    report: line => messages.push(line),
  });
  assert.throws(() => timed('producer', () => {throw primary;}), error => error === primary);
  const value = {original: true};
  assert.equal(timed('producer', () => value), value);
  assert.equal(messages.filter(line => line.includes('timing diagnostic unavailable')).length, 2);
  assert.equal(messages.filter(line => line.includes('timing summary unavailable')).length, 2);
});

test('shared OpenSSL acquisition keeps target/profile boundaries and explicit original input',()=>{
  const select=(target: Parameters<typeof nativePreparationOpenSSL>[1], env: Parameters<typeof nativePreparationOpenSSL>[2])=>nativePreparationOpenSSL('/owned/components',target,env);
  assert.equal(select('darwin-arm64',{}),'/owned/components/openssl-original.tar.gz');
  assert.equal(select('linux-x64',{}),undefined);
  assert.equal(select('darwin-arm64',{ACTQL_TEST_NATIVE_CRYPTO_PROFILE:'homebrew26'}),undefined);
  for(const target of ['linux-x64','darwin-arm64'])
    assert.equal(select(target,{ACTQL_TEST_NATIVE_OPENSSL_SOURCE_ARCHIVE:'/original/archive'}),'/original/archive');
});

test('Resident HTTP receives the same retained bundle archive without a copied Crypto-local path',t=>{
  const f=fixture(t,'darwin'),components=join(f.root,'components');
  mkdirSync(components);
  const archive=join(components,'openssl-original.tar.gz');
  const bytes=Buffer.from('explicit Source-only original archive; never compiled');
  writeFileSync(archive,bytes,{mode:0o600});
  const [curlArchive,curlSignature,releaseKey]=['curl-original','curl-signature','release-key'].map(name=>{
    const path=join(f.root,name);writeFileSync(path,'explicit Source-only input');return path;
  });
  const original=lstatSync(archive,{bigint:true});
  const selected=nativePreparationOpenSSL(components,'darwin-arm64',{});
  const primary=new Error('original HTTP producer boundary'),destination=join(f.root,'http');
  let entries=0;
  const execute=(command: string, args: readonly string[]) =>{
    if(command!=='python3')return f.execute(command,args);
    entries++;
    assert.equal(args[0],join(f.root,'scripts/prepare-native-resident-http-component.py'));
    assert.equal(args[args.indexOf('--tls-archive')+1],archive);
    assert.equal(existsSync(join(components,'crypto-source','openssl-original.tar.gz')),false);
    assert.deepEqual(readFileSync(archive),bytes);
    throw primary;
  };
  const prepare=()=>selectedEntries.prepareNativeResidentHttpComponent(f.root,destination,
    {execute,platform:'darwin',arch:'arm64',tlsArchive:selected,
      curlArchive,curlSignature,releaseKey});
  assert.throws(prepare,error=>error===primary);
  assert.equal(entries,1);
  const after=lstatSync(archive,{bigint:true});
  for(const key of ['dev','ino','size','mode','mtimeNs','ctimeNs'] as const)assert.equal(after[key],original[key]);
  assert.equal(existsSync(join(destination,'preparation.json')),false);
  rmSync(archive);
  assert.throws(prepare,{code:'ENOENT'});
  assert.equal(entries,1,'Missing original must not enter a producer or select another archive');
});

test('the Resident build allowance retains its caller deadline and original timeout refusal',t=>{
  for(const timedOut of [false,true]){
    const f=fixture(t,'darwin','native_remote_resident_site');
    const original=Object.assign(new Error('original producer timeout'),{code:'ETIMEDOUT',signal:'SIGTERM'});
    if(timedOut)f.fail(original);
    const execute=(command: string, args: readonly string[], options: CommandOptions) =>{
      assert.equal(options.timeout,1230000);
      if(command==='python3')assert.equal(args[args.indexOf('--seconds')+1],'1200');
      return f.execute(command,args);
    };
    const prepare=()=>selectedEntries.prepareNativeResidentSite(f.root,f.destination,
      {execute,platform:'darwin',arch:'arm64',moonHome:f.tool,seconds:1200});
    if(timedOut){
      assert.throws(prepare,error=>error===original);
      assert.equal(existsSync(join(f.destination,'build.json')),false);
    }else assert.equal(prepare(),f.executable);
    assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
    assert(!f.calls.some(([command])=>command==='moon'));
  }
});

test('Resident consumers select their original producer entry and receipt on both actual platforms',t=>{
  for(const [platform,arch] of [['darwin','arm64'],['linux','x64']]){
    const f=fixture(t,platform,'native_remote_resident_site');
    assert.equal(selectedEntries.prepareNativeResidentSite(f.root,f.destination,
      {execute:f.execute,platform,arch,moonHome:f.tool}),f.executable);
    assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
    assert(!f.calls.some(([command])=>command==='moon'));
  }
});
test('Resident producer refusal propagates without selecting a raw executable',t=>{
  const f=fixture(t,'darwin','native_remote_resident_site');
  const original=Object.assign(new Error('original Resident producer refusal'),{status:9});
  f.fail(original);
  assert.throws(()=>selectedEntries.prepareNativeResidentSite(f.root,f.destination,
    {execute:f.execute,platform:'darwin',arch:'arm64',moonHome:f.tool}),error=>error===original);
  assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
});
test('Resident preparation rejects a valid bundle receipt for a different original entry',t=>{
  const f=fixture(t,'darwin','native_remote_resident_site');
  f.receiptEntry('native_runtime_bundle');
  assert.throws(()=>selectedEntries.prepareNativeResidentSite(f.root,f.destination,
    {execute:f.execute,platform:'darwin',arch:'arm64',moonHome:f.tool}),/Expected values to be strictly equal/u);
});

function httpFixture(t: TestContext,target: string) {
  const root=realpathSync(mkdtempSync(join(tmpdir(),'actql-resident-http-receipt-')));
  t.after(()=>rmSync(root,{recursive:true,force:true}));
  const path=join(root,'original-component'),bytes=Buffer.from('explicit receipt port; never loaded');
  writeFileSync(path,bytes);
  const metadata=lstatSync(path);
  const recipeBytes=readFileSync(new URL('./native-http-component-source.json',import.meta.url));
  const receipt={source:'b'.repeat(40),target,minimumMacOS:target==='darwin-arm64'?'11.0':null,
    recipe_sha256:createHash('sha256').update(recipeBytes).digest('hex'),
    upstream:JSON.parse(recipeBytes.toString('utf8')).upstream,loaded:0,initialized:0,installed_supplier:false,
    inputs:['component_tls_lifetime.c','component_tls_lifetime.h'].map(name=>{
      const relative='src/platform_native/http_client/'+name;
      const bytes=readFileSync(new URL('../'+relative,import.meta.url));
      return {path:'/original-producer/'+relative,bytes:bytes.length,
        sha256:createHash('sha256').update(bytes).digest('hex')};
    }),
    ownedOpenSSLReceipt:{path:join(root,'original-tls-receipt')} as {path: string} | null,
    library:{path,bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex'),
      dev:metadata.dev as number | string,ino:metadata.ino as number | string,mode:metadata.mode as number | string}};
  const receiptPath=join(root,'build.json');
  const save=()=>writeFileSync(receiptPath,JSON.stringify(receipt));
  save();return {path,receiptPath,receipt,save};
}

test('Resident HTTP selection retains an original owned component on each actual target',t=>{
  for(const [platform,arch,target] of [['darwin','arm64','darwin-arm64'],['linux','x64','linux-x64']]){
    const f=httpFixture(t,target);
    assert.equal(selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:f.receiptPath,platform,arch,
      execute:()=>{assert.equal(platform,'darwin');return '14.0';}}),f.path);
  }
});
test('Resident HTTP refuses stock, foreign, initialized or changed originals before loading',t=>{
  const changes: ((fixture: ReturnType<typeof httpFixture>) => void)[] = [f=>{f.receipt.ownedOpenSSLReceipt=null;},f=>{f.receipt.target='linux-x64';},
    f=>{f.receipt.initialized=1;},f=>{f.receipt.recipe_sha256='0'.repeat(64);},
    f=>{f.receipt.inputs[0].sha256='0'.repeat(64);},
    f=>{f.receipt.minimumMacOS='26.0';},
    f=>{writeFileSync(f.path,'changed component');}];
  for(const change of changes){
    const f=httpFixture(t,'darwin-arm64');change(f);f.save();
    assert.throws(()=>selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:f.receiptPath,
      platform:'darwin',arch:'arm64',execute:()=> '14.0'}));
  }
  assert.throws(()=>selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:'',
    platform:'darwin',arch:'arm64'}),/original owned HTTP component receipt/u);
});

test('Resident HTTP keeps the original macOS 26 component profile only on an actual compatible OS',t=>{
  const f=httpFixture(t,'darwin-arm64');f.receipt.minimumMacOS='26.0';f.save();
  assert.equal(selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:f.receiptPath,
    platform:'darwin',arch:'arm64',execute:()=> '26.0.1'}),f.path);
  assert.throws(()=>selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:f.receiptPath,
    platform:'darwin',arch:'arm64',execute:()=> '14.7.2'}),/exceeds this actual macOS/u);
});

test('Resident HTTP retains decimal original identities and refuses rounding or noncanonical values',t=>{
  const f=httpFixture(t,'darwin-arm64');
  for(const key of ['dev','ino','mode'] as const)f.receipt.library[key]=String(f.receipt.library[key]);
  f.save();
  const select=()=>selectedEntries.prepareNativeResidentHttpLibrary({receiptPath:f.receiptPath,
    platform:'darwin',arch:'arm64',execute:()=> '14.0'});
  assert.equal(select(),f.path);
  for(const identity of [2**60,'01','+1','1e3','-1','18446744073709551616']) {
    f.receipt.library.ino=identity;f.save();assert.throws(select);
  }
});

test('bundle consumers select the same existing producer for actual Darwin and explicit Linux entry recipes',t=>{
  for(const [platform,arch] of [['darwin','arm64'],['linux','x64']]){
    const f=fixture(t,platform);
    assert.equal(prepareNativeRuntimeBundle(f.root,f.destination,{execute:f.execute,platform,arch,moonHome:f.tool}),f.executable);
    assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
    assert(!f.calls.some(([command])=>command==='moon'));
  }
});
test('a selected bundle producer failure propagates without raw build or artifact fallback',t=>{
  const f=fixture(t,'darwin'),original=Object.assign(new Error('original selected producer refusal'),{status:7});
  f.fail(original);
  assert.throws(()=>prepareNativeRuntimeBundle(f.root,f.destination,{execute:f.execute,platform:'darwin',arch:'arm64',moonHome:f.tool}),error=>error===original);
  assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
  assert(!f.calls.some(([command])=>command==='moon'));
});
test('foreign platform selection refuses before a compiler or source query',t=>{
  const f=fixture(t,'darwin');
  assert.throws(()=>prepareNativeRuntimeBundle(f.root,f.destination,{execute:f.execute,platform:'linux',arch:'arm64',moonHome:f.tool}),/No selected bundle command recipe/u);
  assert.deepEqual(f.calls,[]);
});

test('verified preparation reuse and refusal never call another producer',t=>{
  const f=fixture(t,'darwin','native_runtime_bundle',true);
  prepareNativeRuntimeBundle(f.root,f.destination,{execute:f.execute,platform:'darwin',arch:'arm64',moonHome:f.tool});
  const item=(path: string)=>({path,bytes:readFileSync(path).length,
    sha256:createHash('sha256').update(readFileSync(path)).digest('hex')});
  const compiler=join(f.tool,'cc');
  writeFileSync(join(f.destination,'inputs.json'),JSON.stringify([item(compiler)]));
  writeFileSync(join(f.root,'preparation.json'),JSON.stringify({source:'a'.repeat(40),target:'darwin-arm64',
    clang:compiler,sdk:join(f.tool,'SDK'),moon_home:f.tool,
    entries:{native_runtime_bundle:item(join(f.destination,'build.json'))},components:{},http:null}));
  const execute=(command: string, args: readonly string[]) =>{assert.notEqual(command,'python3');return f.execute(command,args);};
  const reuse=()=>prepareNativeRuntimeBundle(f.root,f.destination,
    {execute,platform:'darwin',arch:'arm64',moonHome:f.tool,preparation:f.root});
  assert.equal(reuse(),f.executable);
  writeFileSync(compiler,'changed original compiler');
  assert.throws(reuse,/Original preparation input/u);
  assert.equal(f.calls.filter(([command])=>command==='python3').length,1);
});

test('bundle libraries use the original component producers and verify their original bytes',t=>{
  for (const scopedDiagnostic of [false, true]) for (const fault of [null, 'bytes', 'profile']) {
    const f=fixture(t,'darwin');
    const destination=join(f.root,'components');
    const execute=(command: string, args: readonly string[]) =>{
      if(command!=='python3')return f.execute(command,args);
      assert.equal(args[0],join(f.root,'scripts/prepare-native-runtime-bundle-components.py'));
      assert.equal(args[args.indexOf('--openssl-prefix')+1],f.tool);
      assert.equal(args[args.indexOf('--target')+1],'darwin-arm64');
      assert.equal(args.includes('--scoped-diagnostic'), scopedDiagnostic);
      const receipt: {source: string; target: string; providers: number; loaded: boolean; initialized: boolean; scoped_diagnostic?: true;
        sqlite?: {path: string; bytes: number; sha256: string}; crypto?: {path: string; bytes: number; sha256: string}} =
        {source:'a'.repeat(40),target:'darwin-arm64',providers:0,loaded:false,initialized:false};
      if (scopedDiagnostic !== (fault === 'profile')) receipt.scoped_diagnostic = true;
      for(const name of ['sqlite','crypto'] as const) {
        mkdirSync(join(destination,name),{recursive:true});
        const path=join(destination,name,'original.dylib'),bytes=Buffer.from('Source-only '+name+' bytes');
        writeFileSync(path,bytes);
        receipt[name]={path,bytes:bytes.length,sha256:fault==='bytes'?'0'.repeat(64):createHash('sha256').update(bytes).digest('hex')};
      }
      writeFileSync(join(destination,'bundle-components.json'),JSON.stringify(receipt));
      return '';
    };
    const prepare=()=>prepareNativeRuntimeBundleLibraries(f.root,destination,
      {execute,platform:'darwin',arch:'arm64',opensslPrefix:f.tool,darwinCryptoProfile:'homebrew26',preparation:null,scopedDiagnostic});
    if(fault)assert.throws(prepare,/Expected values to be strictly equal/u);
    else assert.deepEqual(prepare(),{sqliteLibrary:join(destination,'sqlite/original.dylib'),
      cryptoLibrary:join(destination,'crypto/original.dylib'),
      ...(scopedDiagnostic ? {sqliteArchive: join(destination, 'sqlite-original.zip')} : {})});
  }
});


test('shared Native portable module verifies the original prepared software and never rebuilds a refusal',t=>{
  const f=portablePreparationFixture(t);f.prepare();const calls: string[] = [];
  assert.equal(typeof portablePreparation.prepareNativeResidentPortableCore,'function');
  const module=()=>portablePreparation.prepareNativeResidentPortableCore(f.root,{env:f.env,preparation:f.receipt,
    prepare:()=>{calls.push('duplicate producer');return '';}});
  assert.equal(module(),f.coreArtifact);
  assert.deepEqual(calls,[]);
  f.put(f.artifacts[0],'changed original software');assert.throws(module);assert.deepEqual(calls,[]);
  const original=new Error('original standalone producer failure');
  assert.throws(()=>portablePreparation.prepareNativeResidentPortableCore(f.root,{env:f.env,preparation:null,
    prepare:()=>{throw original;}}),error=>error===original);
});

test('Native portable core uses the emitted workspace artifact for standalone preparation', t => {
  const f = portablePreparationFixture(t);
  f.prepare();
  const flatPath = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js';
  f.put(flatPath, 'unselected output');
  let builds = 0;
  const prepare = (output: string) => portablePreparation.prepareNativeResidentPortableCore(f.root, {
    preparation: null, prepare: () => {builds++; return output;},
  });
  assert.equal(prepare(f.coreOutput.split('\n')[0]), f.coreArtifact);
  assert.equal(builds, 1);
  assert.throws(() => prepare(''), /Missing MoonBit JS artifact/u);
  assert.equal(builds, 2);
});
