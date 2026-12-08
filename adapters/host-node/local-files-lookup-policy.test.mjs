import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, rm, stat} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {localFilesLookupExecutionPolicy, snapshotHostLookupExecutionPolicy, selectInstalledHostEnvironment} from './installed-host-policy.mjs';

import {LOCAL_FILES_DEFAULT_LIMITS} from '../connectors/local/host/installed-project-files.mjs';

const limits={maxFiles:1000,maxPages:64,maxPageBytes:1048576,maxDurationMs:30000};

test('ordinary FILES counts complete serialized items against the byte budget', () => {
  const item = {resource:'', version:'', name:'', path:'', size:'0', modified_time:'',
    media_type:'', size_bytes:0, modified_at:''};
  const itemBytes = Buffer.byteLength(JSON.stringify(item));
  const {maxFiles, maxListingBytes} = LOCAL_FILES_DEFAULT_LIMITS;
  assert(maxFiles * itemBytes <= maxListingBytes);
  assert((maxFiles + 1) * itemBytes > maxListingBytes);
  assert(maxFiles > limits.maxFiles);
});

test('ordinary Local finite lookup policy covers declared keys and pages without claiming capacity or retries',()=>{
  const value=localFilesLookupExecutionPolicy([limits]);
  assert.deepEqual(value,{version:'actql-lookup-execution-policy/0.1',
    max_network_attempts_per_request:1,max_request_bytes_per_attempt:1048576,
    max_total_request_bytes:67108864000,max_total_response_bytes:67108864000,
    max_total_decoded_response_bytes:67108864000,max_total_duration_ms:30000});
  assert.deepEqual(localFilesLookupExecutionPolicy([LOCAL_FILES_DEFAULT_LIMITS]), value);
  assert(Object.isFrozen(value));
  assert.strictEqual(snapshotHostLookupExecutionPolicy(value),value);
  assert.equal(value.Account,undefined);assert.equal(value.cleanup,undefined);
});

test('Local lookup arithmetic stays exact and refuses invalid or unrepresentable service bounds before selection',()=>{
  for(const value of [[],[undefined],[{...limits,maxFiles:0}],
    [{...limits,maxPages:-1}],[{...limits,maxPageBytes:1.5}],
    [{...limits,maxFiles:2147483647,maxPages:2147483647,maxPageBytes:2147483647}]]){
    assert.throws(()=>localFilesLookupExecutionPolicy(value),TypeError);
  }
  let reads=0;
  assert.throws(()=>localFilesLookupExecutionPolicy([{...limits,get maxFiles(){reads++;return 1000;}}]),TypeError);
  assert.equal(reads,0);
  const second={maxFiles:2,maxPages:2,maxPageBytes:100,maxDurationMs:40000};
  assert.deepEqual(localFilesLookupExecutionPolicy([limits,second]),
    {...localFilesLookupExecutionPolicy([limits]),max_total_duration_ms:40000});
  assert.deepEqual(localFilesLookupExecutionPolicy(Array(129).fill(limits)),
    localFilesLookupExecutionPolicy([limits]));
});

test('selected lookup limits enter the same canonical Environment without changing generic absence',()=>{
  const base={version:'actql-check-environment/0.1',host_policy_profile:{capacity:{original:true}},
    evidence_bundle_cid:'sha256:'+'a'.repeat(64)};
  const wire=JSON.stringify(base),policy=localFilesLookupExecutionPolicy([limits]);let admitted;
  const moon={clientProgramCheckEnvironment(value,cid){admitted=JSON.parse(value);
    assert.equal(admitted.evidence_bundle_cid,cid);return {};}};
  assert.strictEqual(selectInstalledHostEnvironment(moon,wire,undefined,undefined),wire);
  assert.equal(admitted,undefined);
  const selected=JSON.parse(selectInstalledHostEnvironment(moon,wire,undefined,policy));
  assert.deepEqual(selected.host_policy_profile.lookup_execution,policy);
  assert.deepEqual(selected.host_policy_profile.capacity,base.host_policy_profile.capacity);
  assert.notEqual(selected.evidence_bundle_cid,base.evidence_bundle_cid);
});

test('Local connection refuses an explicit invalid lookup policy before opening its State directory', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-local-lookup-policy-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const directory = join(root, 'host');
  const policy = localFilesLookupExecutionPolicy([limits]);
  await assert.rejects(connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
    directory, hostLookupExecutionPolicy: {...policy, max_network_attempts_per_request: 0},
  }}), {code: 'InvalidInstalledHostLookupExecutionPolicy'});
  await assert.rejects(stat(directory), {code: 'ENOENT'});

  const client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory, hostLookupExecutionPolicy: policy}});
  await client.close();
});
