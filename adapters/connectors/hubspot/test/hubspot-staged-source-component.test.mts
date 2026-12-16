// Component only: actual portable provider and selected managed caller with
// explicit generic Reader ports. No Site/Grant/send/current or physical ACK is
// claimed. Real Common/Resource admission is a distinct MoonBit component.
import assert from 'node:assert/strict';
import test from 'node:test';
import {checked} from '../../../host-common/runtime-result.mjs';
import {prepareHubSpotManagedSequence} from '../site/hubspot-managed-sequence.mjs';
import {HUBSPOT_ACCOUNT_DETAILS_OPERATION} from '../site/hubspot-account-read.mjs';
import {HUBSPOT_PROPERTIES_READ_OPERATION} from '../site/hubspot-object-read.mjs';

type SequenceOptions = Parameters<typeof prepareHubSpotManagedSequence>[0];
type Provider = SequenceOptions['moon'];
type Reader = Parameters<ReturnType<typeof prepareHubSpotManagedSequence>['read']>[0];
type Rows = readonly Readonly<Record<string, unknown>>[];
type Mode = 'ok' | 'grow' | 'http' | 'mutate' | 'cancel' | 'bom';

const providerPath = '../../../../_build/js/debug/build/connectors/hubspot/host_node/host_node.js';
const moon = await import(providerPath) as Provider & Readonly<{
  hubspotProjectProperties(body: Uint8Array, objectType: string, maxBytes: number, maxNodes: number,
    maxDepth: number, maxProperties: number, maxNameUnits: number): unknown;
}>;

const limits=Object.freeze({maxResponseBytes:100000,maxNodes:1000,maxDepth:16,maxProperties:8,
  maxNameUnits:100,maxPages:1,maxRows:1,maxRequests:4,perPage:1,maxColumns:2,maxCursorUnits:64,
  maxValueNodes:100,maxValueTextBytes:10000,maxRowsWireBytes:10000,maxRowsWireNodes:100,maxRowsWireDepth:16});
const schema={results:[{name:'name',type:'string',fieldType:'text'}],unknown:'日'.repeat(10000)};
const bytes=(value: unknown)=>Buffer.from(JSON.stringify(value));

function fixture(mode: Mode) {
  const original=checked(moon.hubspotProjectProperties(bytes(schema),'companies',100000,1000,16,8,100));
  const controller=new AbortController();
  const events: string[]=[];
  let count=0,total=0n,rechecked=0;
  let originalGeometry: readonly number[] | undefined;
  const primary=Object.assign(new Error('selected grow refused'),{code:'SelectedGrowRefusal'});
  const provider: Provider={...moon,
    hubspotRunManagedHttpRead(read, receive, consumeMetadata, consumeRows, checkCurrent) {
      return moon.hubspotRunManagedHttpRead(read,
        (operation, metadata, index, request, projectResponse) =>
          receive(operation, metadata, index, request,
            (accepted, status, body) => projectResponse(accepted, status, () => {
              if (operation === HUBSPOT_PROPERTIES_READ_OPERATION) {
                rechecked++;
                events.push('recheck');
              }
              return body();
            })),
        consumeMetadata, consumeRows, checkCurrent);
    },
  };
  let currentBody: Buffer;
  let rows: Rows | undefined;
  const sequence=prepareHubSpotManagedSequence({moon:provider,originalPortalId:'7',originalCatalog:original,
    objectType:'companies',properties:['name'],limits,
    async authorizeMetadata(operation){return {originalAuthorization:{operation},authorization:{operation},verifyCurrent(){}};},
    responseCapacity(bodies,received,geometry){
      assert.equal(received,total);assert.equal(bodies.length,count);events.push('reserve');
      if(count===2){
        assert.ok(geometry);
        originalGeometry=geometry;
        events.push('preflight funded');
        assert.equal(geometry.length,mode==='http'?0:12);
        if(geometry.length){assert(geometry[11]<32);assert.equal(geometry[0],currentBody.byteLength);}
        if(mode==='grow')throw primary;
        if(mode==='mutate')currentBody[0]=0x20;
        if(mode==='cancel')controller.abort();
      }
      if (count>2) assert.strictEqual(geometry, originalGeometry);
      return {sameOriginalPrefix:bodies};
    },
  });
  const context: Reader=Object.freeze({signal:controller.signal,
    async readChild(input){
      const prepared=input.prepare();
      const body=input.operation===HUBSPOT_ACCOUNT_DETAILS_OPERATION?bytes({portalId:7}):
        input.operation===HUBSPOT_PROPERTIES_READ_OPERATION?(mode==='http'&&count===1?Buffer.from([255]):
          mode==='bom'&&count===1?Buffer.from('\uFEFF'+JSON.stringify(schema).slice(0,-1)+',"numeric":-12.50e2}'):bytes(schema)):
          bytes({results:[{id:'41',archived:false,properties:{name:'Expected'}}]});
      currentBody=body;total+=BigInt(body.length);count++;events.push('charged');
      sequence.responseCapacity(body.length,body,prepared.request.path,total,count);
      // The unchanged generic Reader performs these local fences after grow.
      controller.signal.throwIfAborted();events.push('project');
      return prepared.project({accepted:mode!=='http'||count!==2,statusCode:mode==='http'&&count===2?503:200,body});
    },
    async consumeObservation(){events.push('observation');},
    async consumePageWire(wire,count){
      rows=JSON.parse(wire) as Rows;assert.equal(count,rows.length);
    },
  });
  const assertRetired = () => {
    assert.equal(sequence.retire(),true);
    assert.equal(sequence.retire(),true);
    assert.throws(() => sequence.responseCapacity(0, Buffer.alloc(0), '/never', 0n, count+1),
      {code:'HubSpotManagedSequenceClosed'});
  };
  return {sequence,context,events,primary,rechecked:()=>rechecked,
    geometry:()=>originalGeometry,assertRetired,rows:()=>rows};

}

test('staged ordinary managed caller consumes SAME Source after reserve and keeps final unknown role complete',async()=>{
  const f=fixture('ok');await f.sequence.read(f.context);
  assert.deepEqual(f.rows(),[{id:'41',name:'Expected'}]);
  assert.equal(f.rechecked(),2);
  const i=f.events.indexOf('preflight funded');assert.deepEqual(f.events.slice(i-1,i+3),['reserve','preflight funded','project','recheck']);
  f.assertRetired();
});

test('staged grow refusal keeps original primary and unconsumed Source until SAME Reader retirement',async()=>{
  const f=fixture('grow');await assert.rejects(f.sequence.read(f.context),e=>e===f.primary);
  assert.equal(f.geometry()?.length,12);
  assert.equal(f.rechecked(),0);
  f.assertRetired();
});

test('staged Unicode failure remains behind original HTTP refusal',async()=>{
  const f=fixture('http');await assert.rejects(f.sequence.read(f.context),{code:'HubSpotReadRejected'});
  assert.equal(f.rechecked(),0);f.assertRetired();
});

test('staged mutation and cancellation cannot decode or fall back to replacement input',async()=>{
  const mutated=fixture('mutate');await assert.rejects(mutated.sequence.read(mutated.context),{code:'MoonBitHostFailure'});
  assert.equal(mutated.rechecked(),1);mutated.assertRetired();
  const canceled=fixture('cancel');await assert.rejects(canceled.sequence.read(canceled.context),{name:'AbortError'});
  assert.equal(canceled.rechecked(),0);canceled.assertRetired();
});

test('staged final matching provider caller preserves BOM numeric input and one-use original',async()=>{
  const f=fixture('bom');await f.sequence.read(f.context);
  assert.deepEqual(f.rows(),[{id:'41',name:'Expected'}]);
  assert.equal(f.rechecked(),2);
  f.assertRetired();
});
