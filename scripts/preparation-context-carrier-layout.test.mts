import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
type Site = {path: string; sites: number; payload_slots_upper: number;
  source_payload_slots: number; live_multiplier: number; max_slots: number};
const inventory: {rows: Site[]; sites: number; payload_slots_upper: number;
  source_payload_slots: number}=JSON.parse(readFileSync(path.join(root,'scripts/fixtures/closed-values-context-carrier-sites.json'),'utf8'));
function carrierArities(source: string){
 source=source.replace(/\/\/[^\n]*|"(?:\\.|[^"\\])*"/g,'').replace(/,\s*\)/gu,')');
 const stack: number[]=[],arities: number[]=[];
 for(const char of source){
  if(char==='(')stack.push(1);
  else if(char===','&&stack.length)stack[stack.length-1]++;
  else if(char===')'){assert.ok(stack.length);arities.push(stack.pop()!);}
 }
 assert.equal(stack.length,0);
 return arities;
}
function assertCarrierShape(source: string, row: Pick<Site, 'path' | 'sites' | 'source_payload_slots'>) {
 const arities = carrierArities(source);
 assert.equal(arities.length, row.sites, row.path);
 assert.equal(arities.reduce((sum, arity) => sum + arity, 0), row.source_payload_slots, row.path);
}
test('fixed acyclic scaffold carrier source inventory remains matched',()=>{
 let weightedSites = 0;
 let fundedSlots = 0;
 let sourceSlots = 0;
 for (const row of inventory.rows) {
  assertCarrierShape(readFileSync(path.join(root, row.path), 'utf8'), row);
  // Keep the reviewed funding upper while checking the exact syntax with
  // optional trailing commas ignored.
  assert(row.source_payload_slots <= row.payload_slots_upper, row.path);
  weightedSites += row.sites * row.live_multiplier;
  fundedSlots += row.payload_slots_upper * row.live_multiplier;
  sourceSlots += row.source_payload_slots * row.live_multiplier;
 }
 const helper=readFileSync(path.join(root,'src/program_check/closed_values_local_owner_layout.mbt'),'utf8');
 assert.ok(helper.includes(`let sites = ${weightedSites}L`));
 assert.ok(helper.includes(`let payload_slots = ${fundedSlots}L`));
 assert.equal(weightedSites, inventory.sites);
 assert.equal(fundedSlots, inventory.payload_slots_upper);
 assert.equal(sourceSlots, inventory.source_payload_slots);
});

test('a trailing comma preserves carrier arity and an extra argument is refused', () => {
 const row = {path: 'two-argument carrier', sites: 1, source_payload_slots: 2};
 assertCarrierShape('carry(left, right)', row);
 assertCarrierShape('carry(left, right,\n)', row);
 assert.throws(() => assertCarrierShape('carry(left, right, extra,)', row),
   {code: 'ERR_ASSERTION', actual: 3, expected: 2});
});

test('exact Timestamp comparison adds one conservative site and two payload slots',()=>{
 // Hand-authored expression inventories, not expectations derived from the
 // current product totals. The returned Option and its Some comparison remain
 // counted even though this branch is unreachable on the closed Values route.
 assert.deepEqual(carrierArities('start.compare(end)'),[1]);
 assert.deepEqual(carrierArities('@value.compare_timestamp_text(start, end) == Some(1)'),[2,1]);
 const row=inventory.rows.find(row=>row.path==='src/pipeline_check_context/operation_ranges.mbt')!;
 const source=readFileSync(path.join(root,row.path),'utf8');
 assert.match(source,/if @value\.compare_timestamp_text\(start, end\) == Some\(1\) \{/);
 assert.deepEqual([row.sites,row.payload_slots_upper,row.live_multiplier,row.max_slots],[104,155,1,7]);
 // The existing two-carrier projection adds 2H/3R/4W, hence 88 bytes;
 // neither a new grant nor a measured allocation is inferred from this upper.
 assert.equal(16*2+8*3+8*4,88);
});
