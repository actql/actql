import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {closeSync, existsSync, lstatSync, mkdirSync, openSync, readFileSync, renameSync, symlinkSync, writeFileSync, writeSync} from 'node:fs';
import {createRequire} from 'node:module';
import {constants as osConstants} from 'node:os';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {createHash} from 'node:crypto';
import {createOwnedScratch, type OwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {openLocalFileRoot} from './root-filesystem.mjs';
import {prepareLocalPayloadArea} from './root-payload-area.mjs';
import {closeRootFile, publishRootFile, writeRootFileBytes} from './root-filesystem-write.mjs';
import * as fileRuntime from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {prepareLocalPayloadReader} from './root-payload-reader.mjs';
import {prepareLocalFileWrite} from './root-file-writer.mjs';
import {prepareLocalStoredContentWrite} from './root-stored-content-writer.mjs';
import {assertStoreOwnerHeld} from '../../../store-local/fixtures/publication-owner-lock.fixture.mjs';
import {openCombinedWorkspaceContent} from '../../../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {consumeStoredContentOriginal, closeStoredContentReaders} from '../../../host-node/generated-content-holding.mjs';

const root=fileURLToPath(new URL('../../../../',import.meta.url));
const require=createRequire(import.meta.url);
type Metadata = Awaited<ReturnType<ReturnType<ReturnType<typeof openLocalFileRoot>['openReader']>['read']>>['metadata'];
type Reader = ReturnType<ReturnType<typeof openLocalFileRoot>['openReader']>;
type FileObservation = Parameters<Parameters<Reader['list']>[0]['onFile']>[0];
type WriteInput = Parameters<typeof prepareLocalStoredContentWrite>[0];
type StoredWrite = ReturnType<typeof prepareLocalStoredContentWrite>;
type ChunkHooks = {beforeChunk?(input: {chunk: Uint8Array; index: number; path: string}): unknown;
  afterRead?(input: {path: string}): unknown};
type CloseOutcome = {outcome: 'closed' | 'pending' | 'unknown'; errno: number};
type DirectoryLoan = {
  stat(name: string): number | {mode: number; device: bigint; inode: bigint; size: bigint};
  unlink(name: string): number;
  rmdir(name: string): number;
  sync(): number;
};
type CleanupFailure = Error & {code: string; cause: {code: string}; cleanupHandle: {
  status(): {pending: boolean}; retry(): {pending: boolean}}};
type NativeFilesystem = {
  openFileRoot(path: string): object;
  openFileDirectory(parent: unknown, component: string, maximum: number): object;
  openRootFile(parent: unknown, component: string): object;
  fileRootCurrent(original: unknown): unknown;
  fileRootStat(original: unknown): Metadata;
  fileRootNext(original: unknown): Buffer | null;
  fileRootRead(original: unknown, offset: number, length: number): Buffer;
  fileRootClose(original: unknown): CloseOutcome;
  openRootFileWriter(parent: unknown, temporary: string, name: string, maximum: number): object;
  withFileRootPublication(original: unknown, publish: (loan: unknown) => void): unknown;
  withFileRootWriter(original: unknown, bytes: Buffer, write: (loan: unknown) => void): unknown;
  withFileRootCleanup(original: unknown, cleanup: (loan: unknown) => number): unknown;
  withFileRootDirectory<T>(original: unknown, use: (loan: DirectoryLoan) => T): T;
  syncPayloadArea(original: unknown): unknown;
  withPayloadFilePublication(file: unknown, root: unknown, name: string, use: (loan: unknown) => string): unknown;
};
type FaultFilesystem = {operations: NativeFilesystem; attempts(): number; physicallyClosed(): number};

let scratch: OwnedScratch | undefined, native: NativeFilesystem, fault: FaultFilesystem;
const closed={outcome:'closed',errno:0};
test.before(async()=>{
  assert(['darwin','linux'].includes(process.platform));assert.equal(process.versions.node,'22.22.0');
  scratch=await createOwnedScratch({parent:join(root,'_build'),prefix:'local-files-native-',
    label:'Local descriptor-relative filesystem boundary',digests:()=>['original.node','fault.node']});
  const command=(file: string,args: string[])=>{
    const result=spawnSync(file,args,{encoding:'utf8',timeout:120000});
    assert.equal(result.error,undefined);assert.equal(result.signal,null);
    assert.equal(result.status,0,JSON.stringify({file,args,stdout:result.stdout,stderr:result.stderr}));
    return result.stdout.trim();
  };
  const darwin=process.platform==='darwin';
  const compiler=darwin?command('xcrun',['--find','clang']):'/usr/bin/gcc';
  const platformArgs=darwin?['-D_DARWIN_C_SOURCE','-isysroot',command('xcrun',['--show-sdk-path']),
    '-bundle','-undefined','dynamic_lookup']:['-D_GNU_SOURCE','-shared','-fPIC'];
  function build(source: string,name: string){
    const output=join(scratch!.path,name+'.node');
    command(compiler,['-std=c11','-Wall','-Wextra','-Werror','-O0','-g',
      ...platformArgs,'-DNAPI_VERSION=8','-DNODE_GYP_MODULE_NAME=actql_directory',
      '-I',resolve(dirname(process.execPath),'../include/node'),
      join(root,'adapters/host-node/native',source),'-o',output]);
    return require(output);
  }
  native=build(darwin?'directory-darwin.c':'local-files-linux.c','original');
  fault=build('fixtures/directory-close-fault.c','fault');
});
test.after(()=>{scratch?.passed();});
const directory=(name: string)=>{const path=join(scratch!.path,name);mkdirSync(path);return path;};

const writeRoot = (original: unknown, bytes: Buffer) =>
  writeRootFileBytes(fileRuntime, bytes, 65536, () => {}, (chunk, write) => native.withFileRootWriter(original, chunk, write));
const publishRoot = (original: unknown, replace: boolean) =>
  publishRootFile(fileRuntime, replace, publish => native.withFileRootPublication(original, publish));
const closeWriter = (original: unknown) =>
  closeRootFile(fileRuntime, cleanup => native.withFileRootCleanup(original, cleanup), () => native.fileRootClose(original));
const reclaimRoot = (root: unknown, name: string, device: bigint, inode: bigint, size: bigint) =>
  native.withFileRootDirectory(root, loan =>
    fileRuntime.clientReclaimNodeRootFile(loan as Parameters<typeof fileRuntime.clientReclaimNodeRootFile>[0], name,
      device as Parameters<typeof fileRuntime.clientReclaimNodeRootFile>[2],
      inode as Parameters<typeof fileRuntime.clientReclaimNodeRootFile>[3],
      size as Parameters<typeof fileRuntime.clientReclaimNodeRootFile>[4]));
const removeRootDirectory = (root: unknown, name: string, device: bigint, inode: bigint) =>
  native.withFileRootDirectory(root, loan => {
    let errno = 0;
    const physical = {
      stat: loan.stat.bind(loan),
      rmdir(component: string) { return errno = loan.rmdir(component); },
      sync: loan.sync.bind(loan),
    };
    const status = fileRuntime.clientRemoveNodeRootDirectory(physical as Parameters<typeof fileRuntime.clientRemoveNodeRootDirectory>[0], name,
      device as Parameters<typeof fileRuntime.clientRemoveNodeRootDirectory>[2],
      inode as Parameters<typeof fileRuntime.clientRemoveNodeRootDirectory>[3]);
    return {status, errno};
  });

// Actual Store/FD/native writer, with an explicit Run/Content selection fixture.
// These cases do not issue a Common Reference, Account decision or Effect claim.
async function storedWriteFixture(t: TestContext, name: string, bytes: Buffer, {beforeChunk, afterRead}: ChunkHooks = {}) {
  const path = directory(name);
  const digest = (value: string | Buffer) => 'sha256:' + createHash('sha256').update(value).digest('hex');
  const store = await openCombinedWorkspaceContent({directory: join(path, 'store'),
    capacityBytes: 1048576, maxObjectBytes: 262144,
    maxObjects: 8, maxContractNodes: 256, maxContractDepth: 32});
  const writer = store.createPreparedObjectWriter(bytes.length);
  await writer.append(bytes);
  const physical = await writer.seal(digest(bytes));
  const holding = {version:'actql-local-physical-holding/0.1',namespace:'content',
    holding_cid:digest(name+' holding'),manifest_cid:digest(name+' reference'),
    objects:[{cid:physical.cid,byte_count:bytes.length}]};
  await store.commitPhysicalHolding(holding,[physical.prepared]);
  const original = Object.freeze({holding,storeAuthorityCid:store.storeAuthorityCid});
  const binding = Object.freeze({}), readers: Parameters<typeof closeStoredContentReaders>[0] = new Set();
  let live = true, child: StoredWrite | undefined, chunks = 0;
  const content = Object.freeze({binding,current:()=>live});
  const select = (value: unknown) => live && value===binding ? original : undefined;
  const contentOwner = Object.freeze<WriteInput['contentOwner']>({storageForContent:select,
    storageCurrentForContent:(value,key)=>value===original && select(key)===original,
    async consumeContent(key,accept) {
      assert.strictEqual(select(key),original);
      const result = await consumeStoredContentOriginal({store,original,readers,accept:async chunk=>{
        await beforeChunk?.({chunk,index:chunks++,path});
        await accept(chunk);
      },assertCurrent(){assert.strictEqual(select(key),original);}});
      await afterRead?.({path});
      return result;
    }});
  t.after(async()=>{
    if(child!==undefined)assert.equal((await child.close()).pending,false);
    assert.equal(await closeStoredContentReaders(readers),true);
    await store.close();
  });
  return {path,store,readers,content,contentOwner,
    retire(){live=false;},
    prepare(options: Partial<WriteInput> = {}) {
      child=prepareLocalStoredContentWrite({moon: fileRuntime, native,rootPath:path,path:'result',
        temporaryName:'.stage',maxBytes:bytes.length,contentOwner,content,
        assertCurrent(){},...options});
      return child;
    }};
}

test('actual Local stored Content writes original Store pieces before publishing only the verified whole',async t=>{
  const bytes=Buffer.alloc(131073,0x61);bytes[65536]=0;bytes[131072]=0xff;
  let pieces=0;
  const f=await storedWriteFixture(t,'stored-content-original',bytes,{
    beforeChunk({chunk,path}) {
      pieces++;assert(chunk.length<=65536);assert.equal(existsSync(join(path,'result')),false);
    },afterRead({path}) {assert.equal(existsSync(join(path,'result')),false);}});
  const child=f.prepare();
  assert.equal(existsSync(join(f.path,'.stage')),false,'factory acquires no target FD');
  assert.deepEqual(await child.execute(),{path:'result',bytes:bytes.length});
  assert.equal(pieces,3);assert.deepEqual(readFileSync(join(f.path,'result')),bytes);
  assert.equal(f.readers.size,0);assert.equal((await child.close()).pending,false);
});

test('actual Local stored Content refuses retired or foreign original before file acquisition',async t=>{
  const f=await storedWriteFixture(t,'stored-content-foreign',Buffer.from('private bytes'));
  const child=f.prepare({content:{...f.content,binding:{...f.content.binding}}});
  await assert.rejects(child.execute(),{code:'OriginalEffectContentUnavailable'});
  assert.equal(existsSync(join(f.path,'.stage')),false);
  assert.equal(existsSync(join(f.path,'result')),false);
  assert.equal((await child.close()).pending,false);
  assert.throws(()=>child.execute(),{code:'LocalFileWriteAlreadyAttempted'});
});

test('actual Local stored Content close stays pending during original read and never publishes its prefix',async t=>{
  let enter: () => void,release: () => void;
  const entered=new Promise<void>(resolve=>{enter=resolve;}),barrier=new Promise<void>(resolve=>{release=resolve;});
  const f=await storedWriteFixture(t,'stored-content-stopping',Buffer.alloc(131073,0x62),{
    async beforeChunk(){enter!();await barrier;}});
  const child=f.prepare(),flight=child.execute();
  const outcome=flight.then(()=>({ok:true}),error=>({error}));
  await entered;
  assert.equal((await child.close()).pending,true);
  assert.equal(await closeStoredContentReaders(f.readers),false);
  assert.equal(f.readers.size,1);
  release!();
  assert.equal(((await outcome) as {error?: CleanupFailure}).error?.code,'LocalFileWriteClosing');
  assert.equal(f.readers.size,0);
  assert.equal(existsSync(join(f.path,'result')),false);
  assert.equal((await child.close()).pending,false);
  assert.equal(existsSync(join(f.path,'.stage')),false);
});

test('actual Local write child defers acquisition, streams exact bytes and closes every original FD',()=>{
  const path=directory('writer-child');mkdirSync(join(path,'nested'));let checks=0;
  const bytes=Buffer.from('exact e\u0301\n');
  const child=prepareLocalFileWrite({moon: fileRuntime, native,rootPath:path,path:'nested/result.txt',
    temporaryName:'.stage',maxBytes:bytes.length,assertCurrent(){checks++;}});
  assert.deepEqual(child.status(),{pending:true});assert.equal(checks,0,'no covered I/O at factory time');
  child.start();child.write(bytes.subarray(0,3));child.write(bytes.subarray(3));
  assert.deepEqual(child.publish(),{path:'nested/result.txt',bytes:bytes.length});
  assert.deepEqual(readFileSync(join(path,'nested/result.txt')),bytes);
  assert.equal(child.close().pending,false);assert.equal(child.status().pending,false);
  assert.throws(()=>child.write(bytes),{code:'LocalFileWriteClosing'});
  assert.throws(()=>child.start(),{code:'LocalFileWriteAlreadyAttempted'});
});

test('actual Local write child keeps acquired cleanup before current refusal and never retries publish',()=>{
  const path=directory('writer-child-current');let checks=0;
  const stopped=Object.assign(new Error('current retired'),{code:'TestCurrentRetired'});
  const child=prepareLocalFileWrite({moon: fileRuntime, native,rootPath:path,path:'result',temporaryName:'.stage',
    maxBytes:8,assertCurrent(){if(++checks===5)throw stopped;}});
  assert.throws(()=>child.start(),error=>error===stopped);
  assert.equal(child.close().pending,false);assert.equal(existsSync(join(path,'.stage')),false);
  let publishes=0;
  const observedNative={...native,withFileRootPublication(...args: Parameters<NativeFilesystem['withFileRootPublication']>){publishes++;return native.withFileRootPublication(...args);}};
  const pending=prepareLocalFileWrite({moon: fileRuntime, native:observedNative,rootPath:path,path:'result',temporaryName:'.again',
    maxBytes:8,assertCurrent(){}});
  pending.start();pending.write(Buffer.from('one'));writeFileSync(join(path,'result'),'keep');
  assert.throws(()=>pending.publish(),{code:'LocalFileDestinationExists'});
  assert.throws(()=>pending.publish(),{code:'LocalFileDestinationExists'});
  assert.equal(publishes,1,'the original failed publication is never attempted again');
  assert.equal(readFileSync(join(path,'result'),'utf8'),'keep');assert.equal(pending.close().pending,false);
});

test('actual Local write child retains exact POSIX names and rejects concurrently mutable byte backing',()=>{
  const path=directory('writer-child-exact'),name='exact\\e\u0301.txt';
  const child=prepareLocalFileWrite({moon: fileRuntime, native,rootPath:path,path:name,temporaryName:'.stage',
    maxBytes:3,assertCurrent(){}});
  child.start();child.write(Buffer.from('one'));assert.deepEqual(child.publish(),{path:name,bytes:3});
  assert.equal(child.close().pending,false);assert.equal(readFileSync(join(path,name),'utf8'),'one');
  const shared=prepareLocalFileWrite({moon: fileRuntime, native,rootPath:path,path:'never',temporaryName:'.shared',
    maxBytes:3,assertCurrent(){}});
  shared.start();
  assert.throws(()=>shared.write(Buffer.from(new SharedArrayBuffer(3))),{code:'InvalidLocalFileWriteBytes'});
  assert.equal(shared.close().pending,false);assert.equal(existsSync(join(path,'never')),false);
});

test('actual Local file write stages exact bounded bytes and atomically publishes only once',()=>{
  const path=directory('write'),sub=join(path,'sub');mkdirSync(sub);
  const root=native.openFileRoot(path),parent=native.openFileDirectory(root,'sub',1);
  const writer=native.openRootFileWriter(parent,'.original-stage','result.txt',8);
  assert.equal(native.fileRootCurrent(writer),undefined);
  assert.equal(existsSync(join(sub,'result.txt')),false,'staging does not publish a target');
  writeRoot(writer,Buffer.from('exact'));
  writeRoot(writer,Buffer.from('\n'));
  assert.throws(()=>writeRoot(writer,Buffer.from('more')),{code:'LocalFileWriteUnavailable'});
  assert.equal(native.fileRootStat(writer).size,6n);
  publishRoot(writer,false);
  assert.equal(existsSync(join(sub,'.original-stage')),false);
  assert.deepEqual(readFileSync(join(sub,'result.txt')),Buffer.from('exact\n'));
  assert.throws(()=>publishRoot(writer,false),{code:'LocalFileWriteUnavailable'});
  assert.throws(()=>writeRoot(writer,Buffer.from('!')),{code:'LocalFileWriteUnavailable'});
  assert.deepEqual(closeWriter(writer),closed);
  assert.deepEqual(native.fileRootClose(parent),closed);
  assert.deepEqual(native.fileRootClose(root),closed);
});

test('actual Local create refuses an existing destination, abort removes only its original staging file',()=>{
  const path=directory('create-only');writeFileSync(join(path,'result'),'old');
  const root=native.openFileRoot(path),writer=native.openRootFileWriter(root,'.stage','result',4);
  writeRoot(writer,Buffer.from('new'));
  assert.throws(()=>publishRoot(writer,false),{code:'LocalFileDestinationExists'});
  assert.equal(readFileSync(join(path,'result'),'utf8'),'old');
  assert.deepEqual(native.fileRootClose(root),{outcome:'pending',errno:0});
  // Parent stopping blocks more work, not cleanup of its same acquired child.
  assert.deepEqual(closeWriter(writer),closed);
  assert.equal(existsSync(join(path,'.stage')),false);
  assert.deepEqual(native.fileRootClose(root),closed);
});

test('actual Local abort and explicit replacement preserve original directory and symlink boundaries',()=>{
  const path=directory('replace'),outside=directory('write-outside');
  writeFileSync(join(outside,'keep'),'outside');symlinkSync(join(outside,'keep'),join(path,'result'));
  const root=native.openFileRoot(path);
  const abort=native.openRootFileWriter(root,'.aborted','unused',4);
  writeRoot(abort,Buffer.from('temp'));
  assert.deepEqual(closeWriter(abort),closed);
  assert.equal(existsSync(join(path,'.aborted')),false);assert.equal(existsSync(join(path,'unused')),false);
  const writer=native.openRootFileWriter(root,'.stage','result',4);
  writeRoot(writer,Buffer.from('new'));publishRoot(writer,true);
  assert.deepEqual(closeWriter(writer),closed);
  assert.equal(readFileSync(join(path,'result'),'utf8'),'new');
  assert.equal(readFileSync(join(outside,'keep'),'utf8'),'outside','rename replaces an entry, never follows it');
  assert.deepEqual(native.fileRootClose(root),closed);
});

test('actual Local writer retains failed-open cleanup and serializes same-root writers',()=>{
  const path=directory('writer-custody'),root=native.openFileRoot(path);
  const first=native.openRootFileWriter(root,'.first','one',4);
  const independent=native.openFileRoot(path);
  const foreignLock=native.openRootFileWriter(independent,'.other-host','other',4);
  assert.throws(()=>native.fileRootCurrent(foreignLock),{code:'LocalFileOriginalChanged'});
  assert.equal(existsSync(join(path,'.other-host')),false);
  assert.deepEqual(closeWriter(foreignLock),closed);
  assert.deepEqual(native.fileRootClose(independent),closed);
  const blocked=native.openRootFileWriter(root,'.second','two',4);
  assert.throws(()=>native.fileRootCurrent(blocked),{code:'LocalFileOriginalChanged'});
  assert.equal(existsSync(join(path,'.second')),false);
  assert.deepEqual(closeWriter(blocked),closed);
  assert.deepEqual(closeWriter(first),closed);
  writeFileSync(join(path,'.collision'),'keep');
  const collision=native.openRootFileWriter(root,'.collision','three',4);
  assert.throws(()=>native.fileRootCurrent(collision),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(closeWriter(collision),closed);
  assert.equal(readFileSync(join(path,'.collision'),'utf8'),'keep');
  const empty=native.openRootFileWriter(root,'.empty','empty',1);
  publishRoot(empty,false);assert.equal(readFileSync(join(path,'empty')).length,0);
  assert.deepEqual(closeWriter(empty),closed);
  for(const candidate of [{...root},Object.create(root)])
    assert.throws(()=>native.openRootFileWriter(candidate,'.copy','copy',1),{code:'ForeignLocalFileRoot'});
  for(const name of ['../escape','/escape','..','.','bad\0name'])
    assert.throws(()=>native.openRootFileWriter(root,'.bad',name,1),{code:'InvalidLocalFileWrite'});
  assert.deepEqual(native.fileRootClose(root),closed);
});

test('actual root opens nested file by original directory FDs, returns exact metadata and copied chunks',()=>{
  const path=directory('nested'),child=join(path,'sub');mkdirSync(child);
  const bytes=Buffer.from('\uFEFFexact e\u0301\n');writeFileSync(join(child,'e\u0301.txt'),bytes);
  const original=native.openFileRoot(path),dir=native.openFileDirectory(original,'sub',4);
  assert.equal(native.fileRootCurrent(original),undefined);
  assert.deepEqual(native.fileRootNext(dir),Buffer.from('e\u0301.txt'));
  assert.equal(native.fileRootNext(dir),null);
  const file=native.openRootFile(dir,'e\u0301.txt');
  const before=native.fileRootStat(file);assert.equal(before.size,BigInt(bytes.length));
  for(const value of Object.values(before))assert.equal(typeof value,'bigint');
  assert(Object.isFrozen(before));
  const read=native.fileRootRead(file,0,65536);assert.deepEqual(read,bytes);
  assert.deepEqual(native.fileRootStat(file),before);
  assert.deepEqual(native.fileRootRead(file,bytes.length,1),Buffer.alloc(0));
  assert.deepEqual(native.fileRootClose(original),{outcome:'pending',errno:0});
  assert.throws(()=>native.openRootFile(original,'late'),{code:'LocalFileOriginalChanged'});
  assert.throws(()=>native.fileRootCurrent(file),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(native.fileRootClose(dir),{outcome:'pending',errno:0});
  assert.deepEqual(native.fileRootClose(file),closed);
  assert.deepEqual(read,bytes,'returned chunks are copies, not outstanding reader borrows');
  assert.deepEqual(native.fileRootClose(file),closed);
  assert.deepEqual(native.fileRootClose(dir),closed);
  assert.deepEqual(native.fileRootClose(original),closed);
  assert.throws(()=>native.fileRootRead(file,0,1),{code:'LocalFileOriginalChanged'});
});

test('sealed payload reclamation refuses a substituted file with the same size', () => {
  const path = directory('reclaim-file-generation');
  const object = join(path, 'sealed');
  writeFileSync(object, 'original');
  const saved = lstatSync(object, {bigint: true});
  const root = native.openFileRoot(path);
  try {
    renameSync(object, join(path, 'retained-original'));
    writeFileSync(object, 'replaced');
    assert.equal(reclaimRoot(root, 'sealed', saved.dev, saved.ino, saved.size), 1);
    assert.equal(readFileSync(object, 'utf8'), 'replaced');
    assert.equal(readFileSync(join(path, 'retained-original'), 'utf8'), 'original');

    const current = lstatSync(object, {bigint: true});
    assert.equal(reclaimRoot(root, 'sealed', current.dev, current.ino, current.size), 0);
    assert.equal(existsSync(object), false);
    assert.equal(reclaimRoot(root, 'sealed', current.dev, current.ino, current.size), 0);
  } finally {
    assert.deepEqual(native.fileRootClose(root), closed);
  }
});

test('allocation reclamation refuses substituted and nonempty directories', () => {
  const path = directory('reclaim-allocation-generation');
  const allocation = join(path, 'allocation');
  mkdirSync(allocation);
  const saved = lstatSync(allocation, {bigint: true});
  const root = native.openFileRoot(path);
  try {
    const moved = join(path, 'retained-original');
    renameSync(allocation, moved);
    mkdirSync(allocation);
    assert.equal(removeRootDirectory(root, 'allocation', saved.dev, saved.ino).status, 1);
    assert.equal(existsSync(allocation), true);
    assert.equal(existsSync(moved), true);

    const current = lstatSync(allocation, {bigint: true});
    const file = join(allocation, 'kept');
    writeFileSync(file, 'keep');
    const refused = removeRootDirectory(root, 'allocation', current.dev, current.ino);
    assert.equal(refused.status, 3);
    assert.ok([osConstants.errno.ENOTEMPTY, osConstants.errno.EEXIST].includes(refused.errno));
    assert.equal(readFileSync(file, 'utf8'), 'keep');
    assert.deepEqual(removeRootDirectory(root, 'retained-original', saved.dev, saved.ino),
      {status: 0, errno: 0});
    assert.equal(existsSync(moved), false);
    assert.equal(existsSync(allocation), true);
  } finally {
    assert.deepEqual(native.fileRootClose(root), closed);
  }
});

test('directory operations distinguish absence, kinds, and exact generations under the borrowed root', () => {
  const path = directory('inspect-reclamation-generation');
  const root = native.openFileRoot(path);
  const area = join(path, 'area');
  const file = join(path, 'file');
  mkdirSync(area);
  writeFileSync(file, 'kept');
  const directoryStat = lstatSync(area, {bigint: true});
  const fileStat = lstatSync(file, {bigint: true});
  let escaped!: DirectoryLoan;
  try {
    native.withFileRootDirectory(root, loan => {
      escaped = loan;
      assert.equal(loan.stat('absent'), osConstants.errno.ENOENT);
      assert.equal((loan.stat('area') as {mode: number}).mode, 0x4000);
      assert.equal((loan.stat('file') as {mode: number}).mode, 0x8000);
      const directory = loan.stat('area') as {device: bigint; inode: bigint};
      const entry = loan.stat('file') as {device: bigint; inode: bigint; size: bigint};
      assert.deepEqual([directory.device, directory.inode], [directoryStat.dev, directoryStat.ino]);
      assert.deepEqual([entry.device, entry.inode, entry.size], [fileStat.dev, fileStat.ino, fileStat.size]);
      assert.equal(loan.sync(), 0);
    });
    assert.throws(() => escaped.stat('file'), {code: 'LocalFileOriginalChanged'});
    const failure = new Error('abort directory loan');
    assert.throws(() => native.withFileRootDirectory(root, loan => {
      escaped = loan;
      throw failure;
    }), error => error === failure);
    assert.throws(() => escaped.unlink('file'), {code: 'LocalFileOriginalChanged'});
    assert.equal(readFileSync(file, 'utf8'), 'kept');
  } finally {
    assert.deepEqual(native.fileRootClose(root), closed);
  }
  assert.throws(() => native.withFileRootDirectory(root, () => {}), {code: 'LocalFileOriginalChanged'});
});

test('a short write resumes at the reported byte and cleanup retries only parent sync after unlink', () => {
  const path = directory('writer-short-write-retry');
  const root = native.openFileRoot(path);
  const writer = native.openRootFileWriter(root, '.stage', 'result', 8);
  const offsets: number[] = [];
  try {
    writeRootFileBytes(fileRuntime, Buffer.from('abcdef'), 65536, () => {}, (chunk, apply) =>
      native.withFileRootWriter(writer, chunk, original => {
        const loan = original as {writeOnce(offset: number, count: number): number; recordWrite(count: number, errno: number): void};
        apply({
          writeOnce(offset: number, count: number) {
            offsets.push(offset);
            if (offsets.length === 1) return -osConstants.errno.EINTR;
            return loan.writeOnce(offset, Math.min(count, 2));
          },
          recordWrite: loan.recordWrite.bind(loan),
        });
      }));
    assert.deepEqual(offsets, [0, 0, 2, 4]);
    assert.equal(readFileSync(join(path, '.stage'), 'utf8'), 'abcdef');
    let unlinkCalls = 0, syncCalls = 0;
    const close = () => closeRootFile(fileRuntime, use => native.withFileRootCleanup(writer, value => {
      const loan = value as {descriptorStat(): unknown; nameStat(): unknown;
        unlinkOnce(): number; syncOnce(): number; unlinked: boolean};
      return use({
        descriptorStat: loan.descriptorStat.bind(loan),
        nameStat: loan.nameStat.bind(loan), unlinked: loan.unlinked,
        unlinkOnce() { unlinkCalls++; return loan.unlinkOnce(); },
        syncOnce() { return ++syncCalls === 1 ? osConstants.errno.EIO : loan.syncOnce(); },
      });
    }), () => native.fileRootClose(writer));
    assert.deepEqual(close(), {outcome: 'pending', errno: 0});
    assert.equal(existsSync(join(path, '.stage')), false);
    assert.deepEqual(close(), closed);
    assert.equal(unlinkCalls, 1);
    assert.equal(syncCalls, 2);
    assert.equal(existsSync(join(path, 'result')), false);
  } finally {
    closeWriter(writer);
    assert.deepEqual(native.fileRootClose(root), closed);
  }
});

test('original Native file reader preserves the offset above 2 GiB', () => {
  const path = directory('wide-offset');
  const offset = 2 ** 31 + 1;
  const marker = Buffer.from('end');
  const fd = openSync(join(path, 'sparse'), 'wx');
  try { assert.equal(writeSync(fd, marker, 0, marker.length, offset), marker.length); }
  finally { closeSync(fd); }
  const root = native.openFileRoot(path);
  const file = native.openRootFile(root, 'sparse');
  try {
    assert.equal(native.fileRootStat(file).size, BigInt(offset + marker.length));
    assert.deepEqual(native.fileRootRead(file, offset, marker.length), marker);
    assert.deepEqual(native.fileRootRead(file, offset + marker.length, 1), Buffer.alloc(0));
  } finally {
    assert.deepEqual(native.fileRootClose(file), closed);
    assert.deepEqual(native.fileRootClose(root), closed);
  }
});

test('copied, foreign-namespace and invalid path or read inputs cannot select another original',()=>{
  const path=directory('foreign');writeFileSync(join(path,'a'),'abc');
  const original=native.openFileRoot(path),file=native.openRootFile(original,'a');
  for(const foreign of [{},{...original},Object.create(original)]) {
    assert.throws(()=>native.fileRootCurrent(foreign),{code:'LocalFileOriginalChanged'});
    assert.throws(()=>native.fileRootClose(foreign),{code:'ForeignLocalFileRoot'});
  }
  assert.throws(()=>fault.operations.fileRootCurrent(original),{code:'LocalFileOriginalChanged'});
  for(const name of ['../a','/a','.','..','a\0b','\ud800'])
    assert.throws(()=>native.openRootFile(original,name),{code:'InvalidLocalFileChild'});
  for(const [offset,length] of [[-1,1],[NaN,1],[0,0],[0,65537],[0,1.5],[2**53,1]])
    assert.throws(()=>native.fileRootRead(file,offset,length),{code:'InvalidLocalFileReadBounds'});
  assert.deepEqual(native.fileRootClose(file),closed);assert.deepEqual(native.fileRootClose(original),closed);
});

test('symlink and nonregular children refuse without escape and failed opens retain reachable cleanup',()=>{
  const path=directory('links'),outside=directory('outside');
  writeFileSync(join(outside,'secret'),'not in the root');
  symlinkSync(outside,join(path,'escape'));symlinkSync(join(outside,'secret'),join(path,'link'));
  for(const [name,directory] of [['escape',true],['link',false],['absent',false]] as const){
    // Parent cleanup intentionally stops this original. Each independent
    // refusal therefore uses a new Root, not another acquisition after close.
    const original=native.openFileRoot(path);
    let child: object | undefined;
    try {
      child=directory?native.openFileDirectory(original,name,2):native.openRootFile(original,name);
      assert.throws(()=>native.fileRootCurrent(child),{code:'LocalFileOriginalChanged'});
      assert.deepEqual(native.fileRootClose(original),{outcome:'pending',errno:0});
    } finally {
      if(child!==undefined)assert.deepEqual(native.fileRootClose(child),closed);
      assert.deepEqual(native.fileRootClose(original),closed);
    }
  }
  const symlinkRoot=native.openFileRoot(join(path,'escape'));
  assert.throws(()=>native.fileRootCurrent(symlinkRoot),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(native.fileRootClose(symlinkRoot),closed);
});

test('replacement of a file or ancestor refuses the same retained original',()=>{
  const path=directory('replacement');mkdirSync(join(path,'sub'));writeFileSync(join(path,'sub','a'),'before');
  const original=native.openFileRoot(path),dir=native.openFileDirectory(original,'sub',3);
  const file=native.openRootFile(dir,'a');
  renameSync(join(path,'sub','a'),join(path,'sub','old'));writeFileSync(join(path,'sub','a'),'after');
  assert.throws(()=>native.fileRootRead(file,0,1),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(native.fileRootClose(file),closed);
  renameSync(join(path,'sub'),join(path,'moved'));mkdirSync(join(path,'sub'));
  assert.throws(()=>native.fileRootNext(dir),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(native.fileRootClose(dir),closed);assert.deepEqual(native.fileRootClose(original),closed);
});

test('directory entry overflow fails rather than publishing a truncated listing',()=>{
  const path=directory('bounded');writeFileSync(join(path,'a'),'a');writeFileSync(join(path,'b'),'b');
  const original=native.openFileRoot(path),dir=native.openFileDirectory(original,'',1);
  assert(Buffer.isBuffer(native.fileRootNext(dir)));
  assert.throws(()=>native.fileRootNext(dir),{code:'LocalDirectoryEntryLimit'});
  assert.throws(()=>native.fileRootCurrent(dir),{code:'LocalFileOriginalChanged'});
  assert.deepEqual(native.fileRootClose(dir),closed);assert.deepEqual(native.fileRootClose(original),closed);
});

test('consumed close failure remains Unknown and does not retry a possibly recycled descriptor',()=>{
  const path=directory('unknown'),operations=fault.operations;
  const original=operations.openFileRoot(path);
  assert.equal(operations.fileRootCurrent(original),undefined);
  assert.deepEqual(operations.fileRootClose(original),{outcome:'unknown',errno:5});
  for(let index=0;index<3;index++)assert.deepEqual(operations.fileRootClose(original),{outcome:'unknown',errno:5});
  assert.equal(fault.attempts(),1);assert.equal(fault.physicallyClosed(),1);
  assert.throws(()=>operations.fileRootCurrent(original),{code:'LocalFileOriginalChanged'});
});

const limits=Object.freeze({maxEntries:16,maxDepth:4,maxPathBytes:256,maxFiles:8,
  maxFileBytes:131072,maxReadBytes:524288});
const listingLimits = Object.freeze({maxExaminedBytes: 256, maxDurationMs: 30000});
test('actual Local consumer lists original files and pins exact content version through its same Root',async()=>{
  const path=directory('consumer');mkdirSync(join(path,'inbound'));
  const bytes=Buffer.from('\uFEFForiginal e\u0301\n'.repeat(5000));writeFileSync(join(path,'inbound','one.txt'),bytes);
  writeFileSync(join(path,'empty.txt'),'');
  const outside=directory('consumer-outside');writeFileSync(join(outside,'secret'),'not in root');
  symlinkSync(outside,join(path,'not-a-descendant'));
  const shortReads = {...native, fileRootRead(file: unknown, offset: number, length: number) {
    return native.fileRootRead(file, offset, Math.min(length, 4096));
  }};
  const filesystem=openLocalFileRoot({moon: fileRuntime, native: shortReads,path,assertCurrent(){}});
  const listing=filesystem.openReader({limits,assertCurrent(){}}),rows: FileObservation[] = [];
  try {
    await listing.list({...listingLimits,contentVersion:true,onFile(row){rows.push(row);}});
    assert.deepEqual(rows.map(row=>row.path).sort(),['empty.txt','inbound/one.txt']);
    assert.equal(rows.find(row=>row.path==='empty.txt')?.version,
      'sha256:'+createHash('sha256').digest('hex'));
    const original=rows.find(row=>row.path==='inbound/one.txt')!;
    assert.equal(original.version,'sha256:'+createHash('sha256').update(bytes).digest('hex'));
    assert.equal(original.metadata.size,BigInt(bytes.length));
    assert.equal(listing.close().pending,false);
    const content=filesystem.openReader({limits,assertCurrent(){}});
    try {
      const observed=await content.read(original.path,{contentVersion:true,expectedVersion:original.version});
      assert.deepEqual(observed.bytes,bytes);assert.deepEqual(observed.metadata,original.metadata);
      assert.equal(content.close().pending,false);
      assert.deepEqual(observed.bytes,bytes,'copied returned data survives acknowledged physical Reader close');
    } finally {assert.equal(content.close().pending,false);}
    const metadataListing=filesystem.openReader({limits,assertCurrent(){}}),metadataRows: FileObservation[] = [];
    try {
      await metadataListing.list({...listingLimits,onFile(row){metadataRows.push(row);}});
    } finally {assert.equal(metadataListing.close().pending,false);}
    const metadataReader=filesystem.openReader({limits,assertCurrent(){}});
    try {
      const observed=await metadataReader.read(original.path);
      const {size,modifiedSeconds,modifiedNanos}=observed.metadata;
      const metadataWire=JSON.stringify({size:String(size),modifiedSeconds:String(modifiedSeconds),
        modifiedNanos:String(modifiedNanos)});
      assert.equal(observed.version,'sha256:'+createHash('sha256').update(metadataWire).digest('hex'));
      assert.equal(metadataRows.find(row=>row.path===original.path)?.version,observed.version);
      assert.deepEqual(observed.bytes,bytes);
    } finally {assert.equal(metadataReader.close().pending,false);}
  } finally {assert.equal(listing.close().pending,false);assert.equal(filesystem.close().pending,false);}
});

test('Local File content read rejects an empty or oversized chunk after progress', async () => {
  const path = directory('invalid-content-chunk');
  writeFileSync(join(path, 'input.txt'), 'abcdef');
  const faults = {
    empty: () => Buffer.alloc(0),
    oversized: (length: number) => Buffer.alloc(length + 1),
  };
  for (const [mode, invalid] of Object.entries(faults)) {
    const attempts: Array<[number, number]> = [];
    const selected = {...native, fileRootRead(file: unknown, offset: number, length: number) {
      attempts.push([offset, length]);
      return offset === 0 ? native.fileRootRead(file, offset, 2) : invalid(length);
    }};
    const filesystem = openLocalFileRoot({moon: fileRuntime, native: selected, path, assertCurrent() {}});
    const reader = filesystem.openReader({limits, assertCurrent() {}});
    try {
      await assert.rejects(reader.read('input.txt', {contentVersion: true}), {code: 'LocalFileChanged'}, mode);
      assert.deepEqual(attempts, [[0, 6], [2, 4]], mode);
    } finally {
      assert.equal(reader.close().pending, false);
      assert.equal(filesystem.close().pending, false);
    }
  }
});

test('actual Local enumeration charges examined names with no emitted file', async () => {
  const path = directory('scan-byte-limit');
  mkdirSync(join(path, 'aa'));
  mkdirSync(join(path, 'bb'));
  const filesystem = openLocalFileRoot({moon: fileRuntime, native, path, assertCurrent() {}});
  const refused = filesystem.openReader({limits, assertCurrent() {}});
  try {
    const onFile = () => assert.fail('Unexpected file');
    for (const supplied of [{maxExaminedBytes: 4}, {maxDurationMs: 30000}]) {
      assert.throws(() => Reflect.apply(refused.list, refused, [{...supplied, onFile}]),
        {code: 'InvalidLocalFileListing'});
    }
    await assert.rejects(refused.list({...listingLimits, maxExaminedBytes: 3, onFile}),
      {code: 'LocalFileListingScanBytesLimit'});
    assert.equal(refused.close().pending, false);
    const exact = filesystem.openReader({limits, assertCurrent() {}});
    try {
      await exact.list({...listingLimits, maxExaminedBytes: 4, onFile});
    } finally { assert.equal(exact.close().pending, false); }
  } finally {
    assert.equal(refused.close().pending, false);
    assert.equal(filesystem.close().pending, false);
  }
});

test('actual Local listing enforces its duration with a live Run signal and current reader', async t => {
  const path = directory('scan-duration-limit');
  writeFileSync(join(path, 'one'), 'one');
  const filesystem = openLocalFileRoot({moon: fileRuntime, native, path, assertCurrent() {}});
  const signal = new AbortController().signal;
  const reader = filesystem.openReader({limits, signal, assertCurrent() {}});
  let elapsed = 0;
  t.mock.method(performance, 'now', () => elapsed);
  try {
    await assert.rejects(reader.list({...listingLimits, maxDurationMs: 100, onFile() { elapsed = 101; }}),
      {code: 'LocalFileListingDurationLimit'});
    assert.equal(signal.aborted, false);
  } finally {
    assert.equal(reader.close().pending, false);
    assert.equal(filesystem.close().pending, false);
  }
});

test('actual Local listing enforces its duration during content hashing after the first chunk', async t => {
  const path = directory('content-version-duration-limit');
  writeFileSync(join(path, 'input'), Buffer.alloc(65537, 42));
  let elapsed = 0;
  let reads = 0;
  t.mock.method(performance, 'now', () => elapsed);
  const measured = {...native,
    fileRootRead(...args: Parameters<NativeFilesystem['fileRootRead']>) {
      const chunk = native.fileRootRead(...args);
      reads++;
      elapsed = 101;
      return chunk;
    },
  };
  const filesystem = openLocalFileRoot({moon: fileRuntime, native: measured, path, assertCurrent() {}});
  const reader = filesystem.openReader({limits, assertCurrent() {}});
  try {
    await assert.rejects(reader.list({...listingLimits, contentVersion: true, maxDurationMs: 100,
      onFile() { assert.fail('Expired listing emitted a file'); },
    }), {code: 'LocalFileListingDurationLimit'});
    assert.equal(reads, 1);
  } finally {
    assert.equal(reader.close().pending, false);
    assert.equal(filesystem.close().pending, false);
  }
});

test('actual Local consumer keeps in-flight child pending and closes it after original callback settles',async()=>{
  const path=directory('consumer-pending');writeFileSync(join(path,'one'),'one');
  const filesystem=openLocalFileRoot({moon: fileRuntime, native,path,assertCurrent(){}});
  const reader=filesystem.openReader({limits,assertCurrent(){}});
  let enter: () => void,release: () => void;
  const entered=new Promise<void>(resolve=>{enter=resolve;}),barrier=new Promise<void>(resolve=>{release=resolve;});
  const flight=reader.list({...listingLimits,async onFile(){enter!();await barrier;}});
  const outcome=flight.then(()=>({ok:true}),error=>({error}));
  await entered;
  assert.equal(filesystem.close().pending,true);
  assert.equal(reader.status().pending,true);
  release!();
  const stopped=await outcome;assert.equal((stopped as {error?: CleanupFailure}).error?.code,'LocalFileRootClosing');
  assert.equal(reader.close().pending,false);assert.equal(filesystem.close().pending,false);
  assert.throws(()=>filesystem.openReader({limits,assertCurrent(){}}),{code:'LocalFileRootClosing'});
});

test('actual Local consumer refuses bounds and wrong versions without losing original cleanup',async()=>{
  const path=directory('consumer-refusal');writeFileSync(join(path,'one'),'one');
  const filesystem=openLocalFileRoot({moon: fileRuntime, native,path,assertCurrent(){}});
  for(const bad of [{...limits,maxFiles:0},Object.create(limits),{...limits,extra:1}])
    assert.throws(()=>filesystem.openReader({limits:bad,assertCurrent(){}}),{code:'InvalidLocalFileReadLimits'});
  const bounded=filesystem.openReader({limits:{...limits,maxFileBytes:2},assertCurrent(){}});
  await assert.rejects(bounded.read('one'),{code:'LocalFileBytesLimit'});
  assert.equal(bounded.close().pending,false);
  const stale=filesystem.openReader({limits,assertCurrent(){}});
  await assert.rejects(stale.read('one',{contentVersion:true,expectedVersion:'sha256:'+'0'.repeat(64)}),{code:'LocalFileVersionConflict'});
  assert.equal(stale.close().pending,false);assert.equal(filesystem.close().pending,false);
  const attempts=fault.attempts(),physicallyClosed=fault.physicallyClosed();let checks=0,carrier: CleanupFailure | undefined;
  assert.throws(()=>openLocalFileRoot({moon: fileRuntime, native:fault.operations,path,assertCurrent(){
    if(++checks===2)throw Object.assign(new Error('current changed'),{code:'TestCurrentChanged'});
  }}),error=>{carrier=error as CleanupFailure;return (error as CleanupFailure).code==='LocalFileRootCleanupPending';});
  assert.equal(carrier!.cause.code,'TestCurrentChanged');
  assert.equal(carrier!.cleanupHandle.status().pending,true);
  for(let index=0;index<3;index++)assert.equal(carrier!.cleanupHandle.retry().pending,true);
  assert.equal(fault.attempts(),attempts+1);assert.equal(fault.physicallyClosed(),physicallyClosed+1);
});

test('the SQLite Store lock has no other open through the product Files path', async () => {
  const directoryPath = directory('dedicated-store-lock');
  const path = join(directoryPath, 'publication');
  const name = ['.actql-publication-owner', 'sqlite3'].join('.');
  const sources = execFileSync('git', ['grep', '-l', '-F', name, '--', 'src', 'adapters', 'scripts',
    ':(exclude,glob)**/*.test.*'],
    {cwd: root, encoding: 'utf8'}).trim().split('\n');
  assert.deepEqual(sources, ['src/platform_node/sqlite_scope/store_owner_lease_js.mbt']);
  const store = await openCombinedWorkspaceContent({directory: directoryPath, capacityBytes: 65536,
    maxObjectBytes: 4096, maxObjects: 8, maxContractNodes: 100, maxContractDepth: 10});
  try {
    assertStoreOwnerHeld(path);
    writeFileSync(join(path, 'visible.txt'), 'visible file');
    let fileOpens = 0;
    const measured = {...native, openRootFile(...args: Parameters<NativeFilesystem['openRootFile']>) {
      if (args[1].toLowerCase() === name) fileOpens++;
      return native.openRootFile(...args);
    }};
    const files = openLocalFileRoot({moon: fileRuntime, native: measured, path, assertCurrent() {return undefined;}});
    try {
      const reader = files.openReader({limits: {maxEntries: 128, maxDepth: 4,
        maxPathBytes: 256, maxFiles: 32, maxFileBytes: 4096, maxReadBytes: 8192},
      assertCurrent() {return undefined;}});
      const list: string[] = [];
      await reader.list({maxExaminedBytes: 16384, maxDurationMs: 5000,
        onFile(row) {list.push(row.path);}});
      assert(list.includes('visible.txt'));
      for (const target of [name, name.toUpperCase(), name + '-journal']) {
        assert.throws(() => reader.read(target), {code: 'InvalidLocalFilePath'});
        assert.throws(() => prepareLocalFileWrite({moon: fileRuntime, native, rootPath: path, path: target,
          temporaryName: 'staging', maxBytes: 8, assertCurrent() {return undefined;}}),
        {code: 'InvalidLocalFileWrite'});
      }
      assert.equal(fileOpens, 0);
      assertStoreOwnerHeld(path);
      assert.equal(reader.close().pending, false);
    } finally { assert.equal(files.close().pending, false); }
  } finally { assert.equal(await store.close(), true); }
});

test('observes exact payload content without returning bytes and fences the same name until close', async () => {
  const path = directory('publication-payload-observation');
  const name = 'payload-' + 'a'.repeat(64);
  const payload = Buffer.alloc(65537, 42);
  writeFileSync(join(path, name), payload);
  let reads = 0, stats = 0, currents = 0;
  const measured = {...native,
    fileRootRead(...args: Parameters<NativeFilesystem['fileRootRead']>) {
      reads++;
      return native.fileRootRead(...args);
    },
    fileRootStat(...args: Parameters<NativeFilesystem['fileRootStat']>) {
      stats++;
      return native.fileRootStat(...args);
    },
    fileRootCurrent(...args: Parameters<NativeFilesystem['fileRootCurrent']>) {
      currents++;
      return native.fileRootCurrent(...args);
    },
  };
  const root = openLocalFileRoot({moon: fileRuntime, native: measured, path, assertCurrent() {return undefined;}});
  const openReader = (maxBytes = payload.length) => root.openReader({
    limits: {maxEntries: 1, maxDepth: 1, maxPathBytes: 72, maxFiles: 1,
      maxFileBytes: maxBytes, maxReadBytes: maxBytes},
    assertCurrent() {return undefined;},
  });
  const selected = openReader();
  const {metadata} = await selected.read(name);
  assert.equal(selected.close().pending, false);
  const expected = {device: metadata.dev, inode: metadata.ino, size: metadata.size,
    digest: 'sha256:' + createHash('sha256').update(payload).digest('hex')};
  reads = 0;
  const foreign = openReader();
  const supplied = {...expected, inode: expected.inode + 1n};
  const reopening = foreign.observeContent(name, supplied);
  supplied.inode = expected.inode;
  await assert.rejects(reopening, {code: 'LocalFileOriginalChanged'});
  assert.equal(reads, 0);
  assert.equal(foreign.close().pending, false);

  const short = openReader(payload.length - 1);
  await assert.rejects(short.observeContent(name, expected), {code: 'LocalFileBytesLimit'});
  assert.equal(reads, 0);
  assert.equal(short.close().pending, false);

  const wrongDigest = openReader();
  await assert.rejects(wrongDigest.observeContent(name, {...expected, digest: 'sha256:' + 'b'.repeat(64)}),
    {code: 'LocalFileOriginalChanged'});
  assert.equal(reads, 2);
  assert.equal(wrongDigest.close().pending, false);

  reads = 0;
  const reader = openReader();
  const observation = await reader.observeContent(name, expected);
  assert.deepEqual({...observation, assertCurrent: undefined}, {...expected, assertCurrent: undefined});
  assert.equal(reads, 2);
  stats = currents = 0;
  assert.equal(observation.assertCurrent(), undefined);
  assert.equal(stats, 1);
  assert.equal(currents, 1); // Only the already-owned root's currentness.
  assert.equal(reads, 2);
  renameSync(join(path, name), join(path, 'retained-original'));
  writeFileSync(join(path, name), payload);
  assert.throws(observation.assertCurrent, {code: 'LocalFileOriginalChanged'});
  assert.equal(reads, 2);
  assert.equal(reader.close().pending, false);
  assert.throws(observation.assertCurrent, {code: 'LocalFileReadClosing'});
  assert.equal(root.close().pending, false);
});

test('reads a fragmented Result with the existing custody checks', async t => {
  const path = directory('fragmented-result-read');
  const name = 'result';
  const bytes = Buffer.from('[{"id":19}]');
  const digest = 'sha256:' + createHash('sha256').update(bytes).digest('hex');
  writeFileSync(join(path, name), bytes);
  const original = lstatSync(join(path, name), {bigint: true});
  const requests: [number, number][] = [];
  const root = openLocalFileRoot({moon: fileRuntime, path, assertCurrent: () => undefined, native: {...native,
    fileRootRead(file: unknown, offset: number, length: number) {
      requests.push([offset, length]);
      return native.fileRootRead(file, offset, length);
    },
  }});
  let current = 0;
  const reader = root.openReader({limits: {maxEntries: 1, maxDepth: 1, maxPathBytes: 32, maxFiles: 1,
    maxFileBytes: bytes.length, maxReadBytes: 2 * bytes.length}, assertCurrent() {current++; return undefined;}});
  const scopes = t.mock.method(DatabaseSync.prototype, 'exec');
  const get = t.mock.method(StatementSync.prototype, 'get');
  const all = t.mock.method(StatementSync.prototype, 'all');
  const run = t.mock.method(StatementSync.prototype, 'run');
  const delivered: Buffer[] = [];
  try {
    const proof = await reader.observeContent(name, {
      device: original.dev, inode: original.ino, size: original.size, digest,
    }, {windowBytes: 4, currentWindow: () => 4, accept(chunk) {
      assert.ok(requests.length > 3, 'delivery starts after the entire verification pass');
      delivered.push(chunk);
    }});
    assert.equal(proof.digest, digest);
    assert.deepEqual(Buffer.concat(delivered), bytes);
    assert.deepEqual(requests, [[0, 4], [4, 4], [8, 3], [0, 4], [4, 4], [8, 3]]);
    const counts = [current, scopes.mock.callCount(), get.mock.callCount() + all.mock.callCount() +
      run.mock.callCount(), get.mock.callCount()];
    assert.deepEqual(counts, [17, 0, 0, 0], 'current, SQLite scopes, steps, and point reads');
  } finally {
    assert.equal(reader.close().pending, false);
    assert.equal(root.close().pending, false);
  }
});

test('reopens the retained Result generation and rejects a same-size replacement', async () => {
  const path = directory('retained-result-generation');
  const allocation = 'allocation';
  const name = 'result';
  const payload = Buffer.from('retained bytes');
  mkdirSync(join(path, allocation));
  writeFileSync(join(path, name), payload);
  const rootStat = lstatSync(path, {bigint: true});
  const directoryStat = lstatSync(join(path, allocation), {bigint: true});
  const fileStat = lstatSync(join(path, name), {bigint: true});
  const original = {
    directory: {name: allocation, device: directoryStat.dev, inode: directoryStat.ino},
    file: {name, device: fileStat.dev, inode: fileStat.ino, bytes: fileStat.size},
  };
  const openReader = () => prepareLocalPayloadReader(fileRuntime, native, path,
    {device: rootStat.dev, inode: rootStat.ino}, () => undefined);
  const current = openReader();
  try {
    assert.equal(current.observeGeneration(original, payload.length).assertCurrent(), undefined);
  } finally {
    assert.equal((await current.close()).pending, false);
  }
  renameSync(join(path, name), join(path, 'original-result'));
  writeFileSync(join(path, name), payload);
  const changed = openReader();
  try {
    assert.throws(() => changed.observeGeneration(original, payload.length), {code: 'LocalFileOriginalChanged'});
    assert.deepEqual(readFileSync(join(path, name)), payload);
  } finally {
    assert.equal((await changed.close()).pending, false);
  }
});

test('retains the exclusive payload area through sync and refuses a reused name', async () => {
  const path = directory('publication-payload-allocation');
  const name = 'alloc-' + '8'.repeat(64) + '-1';
  const originalRoot = lstatSync(path, {bigint: true});
  const managed = {device: originalRoot.dev, inode: originalRoot.ino};
  const injected = new Error('original directory sync reply lost');
  let syncs = 0;
  const selectedNative = {...native, syncPayloadArea(area: unknown) {
    const result = native.syncPayloadArea(area);
    if (++syncs === 1) throw injected;
    return result;
  }};
  const scope = () => undefined;
  const current = prepareLocalPayloadArea(fileRuntime, selectedNative, path, managed, name, scope);
  const acquired = current.start();
  assert.throws(current.confirmed, {code: 'LocalPublicationPayloadAreaChanged'});
  assert.throws(current.sync, error => error === injected);
  assert.throws(current.confirmed, {code: 'LocalPublicationPayloadAreaChanged'});
  assert.strictEqual(current.sync(), acquired);
  assert.strictEqual(current.confirmed(), acquired);
  assert.throws(current.start, {code: 'LocalPublicationPayloadAreaChanged'});

  const foreign = prepareLocalPayloadArea(fileRuntime, native, path, managed, name, scope);
  assert.throws(foreign.start, {code: 'LocalFileOriginalChanged'});
  assert.equal(await foreign.close(), true);
  assert.equal(lstatSync(join(path, name), {bigint: true}).ino, acquired.inode);

  renameSync(join(path, name), join(path, 'original-allocated-directory'));
  mkdirSync(join(path, name), {mode: 0o700});
  assert.throws(current.confirmed, {code: 'LocalFileOriginalChanged'});
  assert.equal(await current.close(), true);
  assert.notEqual(lstatSync(join(path, name), {bigint: true}).ino, acquired.inode);

  const replacement = directory('foreign-publication-payload-parent');
  const changed = prepareLocalPayloadArea(fileRuntime, native, replacement, managed, name, scope);
  assert.throws(changed.start, {code: 'LocalPublicationPayloadAreaChanged'});
  assert(!existsSync(join(replacement, name)));
  assert.equal(await changed.close(), true);
});

test('opens one confined payload file and preserves its owned bytes across close', async () => {
  const path = directory('publication-owned-payload-file');
  const name = 'alloc-' + '9'.repeat(64) + '-1';
  const originalRoot = lstatSync(path, {bigint: true});
  const scope = () => undefined;
  const area = prepareLocalPayloadArea(fileRuntime, native, path, {device: originalRoot.dev, inode: originalRoot.ino}, name, scope);
  area.start();
  assert.throws(() => area.openFile('payload', 3), {code: 'LocalPublicationPayloadAreaChanged'});
  area.sync();
  const writer = area.openFile('payload', 3);
  const filename = join(path, 'stage-payload');
  assert.throws(() => writer.write('abc'), {code: 'LocalPublicationPayloadAreaChanged'});
  const original = writer.stage('stage-payload');
  assert(!existsSync(join(path, name, 'payload')));
  assert.equal(original.size, 0n);
  assert.throws(() => area.openFile('payload', 3), {code: 'LocalPublicationPayloadAreaChanged'});
  writer.write('abc');
  assert.throws(() => writer.write('d'), {code: 'LocalFileWriteUnavailable'});
  assert.equal(writer.sync().size, 3n);

  renameSync(filename, join(path, 'selected-payload'));
  writeFileSync(filename, 'abc', {mode: 0o600});
  assert.throws(writer.current, {code: 'LocalFileOriginalChanged'});
  assert.throws(writer.sync, {code: 'LocalFileOriginalChanged'});
  assert.throws(() => writer.write('abc'), {code: 'LocalFileWriteUnavailable'});
  assert.equal(await area.close(), true);
  assert.equal(lstatSync(join(path, 'selected-payload'), {bigint: true}).ino, original.inode);
  assert.notEqual(lstatSync(filename, {bigint: true}).ino, original.inode);
  assert.equal(readFileSync(filename, 'utf8'), 'abc');
});

test('a private Result writer moves the same accepted bytes and inode into the staged name', async () => {
  const path = directory('private-result-file');
  const root = lstatSync(path, {bigint: true});
  const name = 'alloc-' + '4'.repeat(64) + '-1';
  const payload = Buffer.from('[{"x":"日本語"}]', 'utf8');
  const area = prepareLocalPayloadArea(fileRuntime, native, path, {device: root.dev, inode: root.ino}, name, () => undefined);
  try {
    area.start();
    area.sync();
    const file = area.openFile('payload', payload.length + 10, 'private');
    const original = file.current();
    assert.throws(() => file.stage('stage-payload'), {code: 'LocalFileOriginalChanged'});
    file.write(payload.subarray(0, 5));
    file.write(payload.subarray(5));
    assert.equal(existsSync(join(path, 'stage-payload')), false);
    assert.deepEqual(readFileSync(join(path, name, 'payload')), payload);
    const moved = file.stage('stage-payload');
    assert.equal(moved.inode, original.inode);
    assert.throws(() => file.write(payload), {code: 'LocalPublicationPayloadAreaChanged'});
    const digest = 'sha256:' + createHash('sha256').update(payload).digest('hex');
    const sealed = await file.finalize('payload-name', digest, undefined, payload.length);
    assert.equal(sealed.inode, original.inode);
    assert.equal(sealed.size, BigInt(payload.length));
    assert.deepEqual(readFileSync(join(path, 'payload-name')), payload);
  } finally {
    assert.equal(await area.close(), true);
  }
});

test('aborting during payload verification stops the reader before reporting a sealed Result', async () => {
  const path = directory('payload-verification-abort');
  const root = lstatSync(path, {bigint: true});
  const abort = new AbortController();
  const reason = new Error('Result publication stopped');
  let reads = 0;
  const selected = {...native, fileRootRead(...args: Parameters<NativeFilesystem['fileRootRead']>) {
    const bytes = native.fileRootRead(...args);
    reads++;
    abort.abort(reason);
    return bytes;
  }};
  const area = prepareLocalPayloadArea(fileRuntime, selected, path, {device: root.dev, inode: root.ino},
    'alloc-' + '3'.repeat(64) + '-1', () => undefined);
  area.start();
  area.sync();
  const file = area.openFile('payload', 3);
  const original = file.stage('stage-name');
  file.write('abc');
  const digest = 'sha256:' + createHash('sha256').update('abc').digest('hex');
  await assert.rejects(file.finalize('payload-name', digest, abort.signal),
    (error: Error) => error === reason || error.cause === reason);
  assert.equal(reads, 1);
  assert.equal(await area.close(), true);
  assert.equal(lstatSync(join(path, 'payload-name'), {bigint: true}).ino, original.inode);
  assert.equal(readFileSync(join(path, 'payload-name'), 'utf8'), 'abc');
});

test('final-name collision preserves the stopped writer and its existing destination', async () => {
  const path = directory('payload-final-name-collision');
  const root = lstatSync(path, {bigint: true});
  const area = prepareLocalPayloadArea(fileRuntime, native, path, {device: root.dev, inode: root.ino},
    'alloc-' + '1'.repeat(64) + '-1', () => undefined);
  area.start();
  area.sync();
  const file = area.openFile('payload', 3);
  const original = file.stage('stage-name');
  file.write('abc');
  const destination = join(path, 'payload-name');
  writeFileSync(destination, 'other', {mode: 0o600});
  const foreign = lstatSync(destination, {bigint: true});
  const digest = 'sha256:' + createHash('sha256').update('abc').digest('hex');
  await assert.rejects(file.finalize('payload-name', digest), {code: 'LocalFileDestinationExists'});
  assert.throws(() => file.write('abc'), {code: 'LocalPublicationPayloadAreaChanged'});
  await assert.rejects(file.finalize('payload-name', digest), {code: 'LocalPublicationPayloadAreaChanged'});
  assert.equal(lstatSync(destination, {bigint: true}).ino, foreign.ino);
  assert.equal(readFileSync(destination, 'utf8'), 'other');
  assert.equal(lstatSync(join(path, 'stage-name'), {bigint: true}).ino, original.inode);
  assert.equal(await area.close(), true);
});

test('losing the final-name reply keeps the same physical carrier without linking again', async () => {
  const path = directory('payload-final-name-unknown');
  const root = lstatSync(path, {bigint: true});
  const lost = new Error('original final name reply lost');
  let links = 0;
  const selected = {...native, withPayloadFilePublication(...args: Parameters<NativeFilesystem['withPayloadFilePublication']>) {
    const returned = native.withPayloadFilePublication(...args);
    links++;
    assert.equal(returned, '');
    throw lost;
  }};
  const area = prepareLocalPayloadArea(fileRuntime, selected, path, {device: root.dev, inode: root.ino},
    'alloc-' + '2'.repeat(64) + '-1', () => undefined);
  area.start();
  area.sync();
  const file = area.openFile('payload', 3);
  const original = file.stage('stage-name');
  file.write('abc');
  const digest = 'sha256:' + createHash('sha256').update('abc').digest('hex');
  await assert.rejects(file.finalize('payload-name', digest), error => error === lost);
  await assert.rejects(file.finalize('payload-name', digest), {code: 'LocalPublicationPayloadAreaChanged'});
  assert.equal(links, 1);
  assert(!existsSync(join(path, 'stage-name')));
  assert.equal(lstatSync(join(path, 'payload-name'), {bigint: true}).ino, original.inode);
  assert.equal(readFileSync(join(path, 'payload-name'), 'utf8'), 'abc');
  assert.equal(await area.close(), true);
});
