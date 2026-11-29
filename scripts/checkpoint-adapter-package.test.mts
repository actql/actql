// Actual adapter producer/public-module linkage, not a runtime/Host receipt.
import assert from 'node:assert/strict';
import {mkdir,mkdtemp,readFile} from 'node:fs/promises';
import {resolve,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {parse} from 'acorn';
import test from 'node:test';
import * as wire from '../packages/client-wire/index.mjs';
import {buildLocalNodeAdapters} from './build-local-node-adapters.mjs';

test('ordinary adapter producer links Checkpoint lookup through existing public wire exports',async()=>{
  const parent=resolve('_build/checkpoint-adapter-package');await mkdir(parent,{recursive:true});
  const destination=await mkdtemp(join(parent,'copy-'));
  await buildLocalNodeAdapters({destination});
  await buildLocalNodeAdapters({destination,check:true});
  const path = join(destination, 'adapters/host-node/client-http.mjs');
  const source=await readFile(path,'utf8');
  const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'});
  const publicExports: Readonly<Record<string, unknown>> = wire;
  const imported = [];
  for (const entry of ast.body) {
    if (entry.type !== 'ImportDeclaration' || entry.source.value !== '@actql/client-wire') continue;
    for (const specifier of entry.specifiers) {
      if (specifier.type !== 'ImportSpecifier') continue;
      assert.ok(specifier.imported.type === 'Identifier');
      const name = specifier.imported.name;
      assert.ok(Object.hasOwn(publicExports, name));
      imported.push(name);
    }
  }
  assert.ok(imported.includes('validCheckpointLookup'), 'the copied HTTP adapter uses the public lookup validator');
  assert.equal(typeof publicExports.validCheckpointLookup, 'function');
  const checkpointPath = join(destination, 'adapters/host-node/client-checkpoints.mjs');
  const module: typeof import('../adapters/host-node/client-checkpoints.mjs') =
    await import(pathToFileURL(checkpointPath).href);
  assert.equal(typeof module.installRemoteCheckpoints,'function');
});

test('public lookup Owner admits only the original bounded whole ID and closed page',()=>{
  for(const id of ['original','with space','東京','a\u2028\u2029b','x'.repeat(256)])
    assert.equal(wire.validCheckpointLookup({items:[]},id),true);
  for(const id of [null,undefined,true,0,'','x'.repeat(257),'original\n','original\r','x\0y'])
    assert.equal(Reflect.apply(wire.validCheckpointLookup, wire, [{items: []}, id]), false);
  assert.equal(wire.validCheckpointLookup({items:[],next:'cursor'},'original'),false);
  assert.equal(wire.validCheckpointLookup({items:[],foreign:true},'original'),false);
});
