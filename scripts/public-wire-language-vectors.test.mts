import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import * as wire from '../packages/client-wire/index.mjs';
import {publicWireLanguageVectors, wireConnection} from './fixtures/public-wire-language-vectors.mjs';

type Vector = (typeof publicWireLanguageVectors)[number];
type PythonResult = {name: string; actual?: boolean; error?: string};

export function jsWireVector(entry: Vector): boolean {
  const value: unknown = JSON.parse(entry.valueJSON);
  switch(entry.operation) {
    case 'profile': return wire.validClientProfile(value,wireConnection);
    case 'admission': return wire.validClientAdmission(value,wireConnection);
    case 'run_ref': return wire.validRunRef(value);
    // These vectors intentionally call the published JS boundary with malformed correlation values.
    case 'lookup': return Reflect.apply(wire.validRequestLookup, undefined, [value, entry.requestId]) as boolean;
    case 'held': return Reflect.apply(wire.validHeldRequest, undefined, [value, entry.requestId]) as boolean;
    case 'cancellation': {
      assert.ok(entry.expectedJSON !== undefined, entry.name);
      const expected: unknown = JSON.parse(entry.expectedJSON);
      return Reflect.apply(wire.validCancellation, undefined, [value, expected]) as boolean;
    }
    case 'check_outcome': return wire.validCheckOutcome(value);
    default: throw Error('UnknownIndependentVector');
  }
}
for(const entry of publicWireLanguageVectors) test('JS public wire: '+entry.name,()=>{
  assert.equal(jsWireVector(entry),entry.expected);
});
let pythonResults: readonly PythonResult[] | undefined;
function pythonVectorResults(): readonly PythonResult[] {
 if(pythonResults) return pythonResults;
 const root=fileURLToPath(new URL('../',import.meta.url));
 const results: unknown = JSON.parse(execFileSync(process.env.ACTQL_PYTHON ?? 'python3',
  ['-I','scripts/fixtures/python-public-wire-vectors.py',root],{
    cwd:root,encoding:'utf8',timeout:10000,
    input:JSON.stringify(publicWireLanguageVectors.map(entry=>({...entry,selected:wireConnection}))),
 }));
 assert.ok(Array.isArray(results));
 assert.equal(results.length,publicWireLanguageVectors.length);
 pythonResults = results;
 return pythonResults;
}
for(const [index,entry] of publicWireLanguageVectors.entries()) test('Python Remote wire: '+entry.name,()=>{
 const result=pythonVectorResults()[index];
 assert.equal(result.name,entry.name);
 assert.equal(result.error,undefined,entry.name);
 assert.equal(result.actual,entry.expected,entry.name);
});
