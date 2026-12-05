import type {TestContext} from 'node:test';
import {slackListTransportFixture,userListReadLimits} from './user-list-read.fixture.mjs';

export const channelListReadLimits=userListReadLimits;
const channelPage=(channels: readonly unknown[],nextCursor: string | null)=>({ok:true,channels,response_metadata:{next_cursor:nextCursor}});

export function channelListFixture(t: Pick<TestContext,'after' | 'diagnostic'>){
  return slackListTransportFixture(t,'channel',[
    channelPage([{id:'C1',name:'one',num_members:2,created:0,is_private:false,is_archived:false}],'opaque+/= cursor'),
    channelPage([{id:'C2',name:'two',num_members:3,created:1,is_private:true,is_archived:true}],null),
  ]);
}
