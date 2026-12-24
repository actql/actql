import assert from 'node:assert/strict';
import test from 'node:test';
import {prepareSlackSourceReadSequence} from '../site/slack-source-read.mjs';

type Family = 'users' | 'channels';
type Context = Parameters<ReturnType<typeof prepareSlackSourceReadSequence>['read']>[0];
type Request = ReturnType<Parameters<Context['readChild']>[0]['prepare']>['request'];
type PageFixtureOptions = Readonly<{
  maxTotalRows?: number;
  pages?: readonly ReturnType<typeof page>[];
  loseCurrentAfterPage?: boolean;
  workspaceId?: string;
}>;

const provider=await import(process.env.ACTQL_TEST_SLACK_URL??
  new URL('../../../../_build/js/release/build/connectors/slack/host_node/host_node.js',import.meta.url).href);
const identityOperation='slack:workspace:identity';
const bounds=Object.freeze({maxResponseBytes:16384,maxTotalResponseBytes:131072,maxNodes:1024,maxDepth:20,
  maxRows:2,maxTotalRows:3,maxPages:4,pageSize:2,maxCursorBytes:128,maxIdentityBytes:128,
  maxTargetBytes:1024,maxValueNodes:128,maxValueTextBytes:4096,
  maxRowsWireBytes:16384,maxRowsWireNodes:2048,maxRowsWireDepth:20});
const cursor='original /+é cursor';

function page(family: Family,ids: readonly string[],next: string | null){
  return {ok:true,[family==='users'?'members':'channels']:ids.map(id=>({id,name:'name-'+id})),
    response_metadata:{next_cursor:next}};
}

// Exercise the installed sequence and actual Catalog with explicit read ports.
// The configured Host tests cover the real grant and charge owners.
function fixture(family: Family,{maxTotalRows=3,pages,loseCurrentAfterPage=false,workspaceId='T-original'}: PageFixtureOptions={}){
  const operation=family==='users'?'slack:users:list':'slack:channels:list';
  const requests: Request[]=[],grants: [string,number][]=[],charges: Buffer[]=[],rows: {id: string}[]=[];
  const observations: Buffer[]=[],deliveries: Buffer[]=[];
  const bodies=[{ok:true,team_id:'T-original',user_id:'U-original'},
    ...(pages??[page(family,['one','two'],cursor),page(family,['three'],null)])].map(value=>Buffer.from(JSON.stringify(value)));
  const cause=new Error('same original current refusal');let current=true,pending: Buffer | undefined;
  const apply: Context['project']=(fn,receiver,args)=>Reflect.apply(fn,receiver,args);
  const sequence=prepareSlackSourceReadSequence({moon:provider,workspaceId,resource:family,names:['id','name'],
    limits:{...bounds,maxTotalRows}},apply);
  const consume=()=>{
    assert(pending);const charge=pending;pending=undefined;return charge;
  };
  const context: Context={project:apply,async readPages(prepare){
    while(true){
      const page=await this.readChild(prepare());
      if(page.rowsWire!==undefined){
        const decoded=JSON.parse(page.rowsWire) as readonly unknown[];
        assert.equal(page.rowCount,decoded.length);
        await this.consumePage(decoded);
      }
      else if(!page.done)await this.consumeObservation();
      if(page.done)return;
    }
  },async readChild(input){
    if(!current)throw cause;
    assert.equal(pending,undefined,'consume the previous charge before issuing another request');
    const {request,project}=input.prepare();
    grants.push([input.operation,grants.filter(([operation])=>operation===input.operation).length]);
    requests.push(request);
    pending=bodies[requests.length-1];assert(pending);charges.push(pending);
    return project({accepted:true,statusCode:200,body:pending});
  },async consumeObservation(){observations.push(consume());},
  async consumePage(values){
    deliveries.push(consume());rows.push(...values as {id: string}[]);
    if(loseCurrentAfterPage)current=false;
  }};
  return{read:()=>sequence.read(context),requests,grants,charges,rows,observations,deliveries,cause,operation};
}

for(const family of ['users','channels'] as const){
  const rowLimit=family==='users'?'SlackUserListRowLimit':'SlackChannelListRowLimit';
  test('Slack '+family+' zero remaining rows refuse before another grant or send',async()=>{
    const f=fixture(family,{maxTotalRows:2});
    await assert.rejects(f.read(),{code:rowLimit});
    assert.equal(f.requests.length,2);assert.equal(f.grants.length,2);assert.equal(f.charges.length,2);
    assert.deepEqual(f.observations,f.charges.slice(0,1));assert.deepEqual(f.deliveries,f.charges.slice(1));
    assert.deepEqual(f.rows.map(row=>row.id),['one','two']);
  });
}
