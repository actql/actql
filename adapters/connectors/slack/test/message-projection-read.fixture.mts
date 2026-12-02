// Actual Common/Credential/Account/SQLite/TLS. Tickets and consumers are explicit
// sequencing fixtures, not a normal Resource supplier or installed Source.
import assert from 'node:assert/strict';
import * as providerExports from '../../../../_build/js/release/build/connectors/slack/host_node/host_node.js';
import {messageHistoryFixture,messagePage} from './message-history-read.fixture.mjs';
import {createSlackMessageRepliesReader,coalesceSlackMessageReaders,
  SLACK_MESSAGE_REPLIES_OPERATION} from '../site/message-history-read.mjs';

type History = Awaited<ReturnType<typeof messageHistoryFixture>>;
type Provider = History['options']['moon'] & Readonly<{
  slackCoalesceMessageOriginals(history: unknown, replies: readonly unknown[], maxRows: number,
    maxOccurrences: number, maxWork: number, maxComparisonNodes: number,
    maxComparisonDepth: number, maxComparisonTextBytes: number): unknown;
  slackMessageProjectionRowCount(original: unknown): number;
  slackMessageProjectionRowsWire(original: unknown, names: readonly unknown[], maxBytes: number,
    maxNodes: number, maxDepth: number): unknown;
}>;
type ReplyOptions = Parameters<typeof createSlackMessageRepliesReader>[0];
type ProjectOptions = Parameters<typeof coalesceSlackMessageReaders>[0];
type Projected = Awaited<ReturnType<typeof coalesceSlackMessageReaders>>;
type Row = Readonly<Record<string, unknown>>;
type ProjectionFixture = {moon?: Provider; before?: Row; after?: Row;
  historyRecords?: readonly unknown[]; replyRecords?: readonly unknown[]; readReplies?: boolean};
type CurrentMode = {current?: (operation: string) => unknown; originalCurrentReceiver?: unknown; checkCurrentReceiver?: boolean};
const provider = providerExports as typeof providerExports & Provider;

export const messageProjectionLimits: ProjectOptions['limits']=Object.freeze({maxRows:20,maxOccurrences:64,maxWork:100000,
  maxComparisonNodes:200,maxComparisonDepth:16,maxComparisonTextBytes:8192,
  maxRowsWireBytes:8192,maxRowsWireNodes:200,maxRowsWireDepth:8});

export async function messageProjectionFixture(t: Parameters<typeof messageHistoryFixture>[0],{moon=provider,before={},after={},
  historyRecords,replyRecords,readReplies=true}: ProjectionFixture={}) {
  const f=await messageHistoryFixture(t,{accounted:false});
  const historyRecordsDefault=[{type:'message',ts:'1.000001',text:'parent',reply_count:1,...before}];
  f.state.pages=[messagePage(historyRecords??historyRecordsDefault,null)];
  f.state.replyPages=[messagePage(replyRecords??[
    {type:'message',ts:'1.000001',thread_ts:'1.000001',text:'parent',reply_count:1,...after},
    {type:'message',ts:'2.000001',thread_ts:'1.000001',text:'child'}],null)];
  const tokens: unknown[]=[],historyRows: Row[]=[],replyRows: Row[]=[],mode: CurrentMode={current:undefined};
  let pending: Readonly<{body: Buffer}> | undefined;
  const chargeResponse=(body: Buffer)=>{
    assert.equal(pending,undefined);pending=Object.freeze({body});return pending;
  };
  const consume=(target: Row[],rows: readonly unknown[],{charge}: {charge: unknown})=>{
    assert.equal(charge,pending);target.push(...rows as readonly Row[]);pending=undefined;
  };
  async function current(this: unknown,operation: string) {
    mode.originalCurrentReceiver??=this;
    if(mode.checkCurrentReceiver)assert.equal(this,mode.originalCurrentReceiver);
    await (f.current as (operation: string) => Promise<void>)(operation);await mode.current?.(operation);
  }
  const history=f.create({moon,current,chargeResponse,
    consumeObservation:charge=>{assert.equal(charge,pending);pending=undefined;},
    consumePage:(rows,metadata)=>{tokens.push(metadata.originalPage);consume(historyRows,rows,metadata);}});
  await history.read();
  const scope=Object.freeze({...f.scope,operation:SLACK_MESSAGE_REPLIES_OPERATION});
  const grant=f.control.prepare(scope);f.journal.acceptGrant(f.sign(grant),f.control);
  const replyOptions: ReplyOptions={historyReader:history,originalPage:tokens[0] as object,index:0,
    names:provider.slackMessageColumnNames(),initialAuthorization:{grant,scope,useId:'initial-reply'},
    credential:f.options.credential,current,authorizationFor:({operation,index})=>{
      assert.equal(operation,SLACK_MESSAGE_REPLIES_OPERATION);return {grant,scope,useId:`replies-${index}`};
    },limits:{...f.options.limits,maxComparisonNodes:200,maxComparisonDepth:16,
      maxComparisonTextBytes:8192,maxWork:100000},chargeResponse,
    consumePage:(rows,metadata)=>consume(replyRows,rows,metadata)};
  const replies=createSlackMessageRepliesReader(replyOptions);
  if(readReplies)await replies.read();
  return {...f,history,replies,historyRows,replyRows,tokens,mode,
    project:(overrides?: Partial<ProjectOptions>)=>coalesceSlackMessageReaders({historyReader:history,replyReaders:[replies],
      names:provider.slackMessageColumnNames(),limits:messageProjectionLimits,...overrides}) as Promise<Projected & {rows: readonly Row[]}>,
    assertNoPending:()=>assert.equal(pending,undefined)};
}
