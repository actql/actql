import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir,mkdtemp,readFile,writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
import type {IncomingMessage,ServerResponse} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {TestContext} from 'node:test';

export type FixtureCommon = {
  clientProgramRowSourceRestoreRelationDeclaration(name: string, registration: string, revision: string,
    projection: string, catalogCid: undefined): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  clientProgramCheckEnvironment(wire: string, cid: string, textTime: boolean, veca: boolean, rela: boolean,
    sga: boolean, tea: boolean, calendar: boolean, textRank: boolean): unknown;
  clientProgramPrepareSourceWithParameters(program: string, format: string, environment: unknown,
    publication: string, parameters: undefined, optional: undefined): unknown;
  clientProgramPreparationReady(result: unknown): unknown;
  clientProgramPreparationIssueCode(result: unknown): string;
  clientPrepareInstalledSequenceContracts(registry: string, values: string, fragment: string, ordered: string): unknown;
  clientProgramPrepareLocalQueryRequirement(program: unknown, stage: number, source: number,
    contracts: unknown, values: string, fragment: string, ordered: string): unknown;
  clientProgramRowSourcePrepareAcquisition(declaration: unknown, requirement: unknown, query: string, evidence: string): unknown;
  clientProgramAcquisitionLedger(runs: number, branches: number, transfer: bigint, retention: bigint,
    execution: bigint, diagnostics: number): unknown;
  clientProgramRowSourceStartAccounted(acquisition: unknown, id: string, verifyTransport: () => boolean, ledger: unknown,
    transfer: bigint, scratch: bigint): unknown;
  clientProgramRowSourceBegin(run: unknown, bytes: number, pages: number, rows: number, signal: undefined): unknown;
  clientProgramRowSourceChargePage(run: unknown, body: Uint8Array): unknown;
  clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
  clientProgramRowSourceAcceptChargedPage(run: unknown, charge: unknown, rows: Uint8Array): unknown;
  clientProgramRowSourceFinish(run: unknown): unknown;
  clientProgramRowSourceCaptureBegin(run: unknown): unknown;
  clientProgramRowSourceCaptureAdvance(run: unknown, work: number): unknown;
  clientProgramRowSourceCapture(run: unknown): unknown;
  clientProgramRowSourceCaptureSource(capture: unknown): unknown;
  clientProgramIdentifyCapturedSourceRelation(source: unknown): unknown;
  clientProgramCapturedSourceRowCount(source: unknown): number;
  clientProgramMultiCapturedLedgerUsage(ledger: unknown): unknown;
  clientProgramRowSourceCloseAccounted(run: unknown): unknown;
};
type RequestRecord = Readonly<{path: string | undefined; method: string | undefined; authorization: string | undefined;
  contentType: string | undefined; body: Buffer}>;
export type FixtureState = {identity: unknown; pages: unknown[]; requests: RequestRecord[]; resolutions: number;
  charges: number; observationCharges: number; rows: unknown[]; status: number; secret: string;
  beforeResponse?: (request: IncomingMessage, response: ServerResponse) => unknown; resolved?: () => unknown};
export type FixtureOptions = {account?: 'allow' | 'deny'; format?: 'sql' | 'aql'; accounted?: boolean};

const repo=new URL('../../../../',import.meta.url).pathname;
export const userListReadLimits=Object.freeze({maxResponseBytes:8192,maxTotalResponseBytes:24576,
  maxNodes:512,maxDepth:16,maxRows:10,maxTotalRows:20,maxPages:4,pageSize:10,
  maxCursorBytes:128,maxIdentityBytes:128,maxTargetBytes:1024,
  maxValueNodes:100,maxValueTextBytes:4096,maxRowsWireBytes:8192,maxRowsWireNodes:200,maxRowsWireDepth:8});
const userPage=(members: readonly unknown[],nextCursor: string | null)=>({ok:true,members,response_metadata:{next_cursor:nextCursor}});

export async function slackListTransportFixture(t: Pick<TestContext,'after' | 'diagnostic'>,
  kind: 'user' | 'channel',pages: unknown[]){
  const parent=join(repo,'_build','slack-'+kind+'-list-fixtures');await mkdir(parent,{recursive:true});
  const root=await mkdtemp(join(parent,'query-'));
  execFileSync('openssl',['req','-x509','-newkey','rsa:2048','-nodes','-keyout','server.key',
    '-out','server.crt','-days','1','-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd:root,stdio:'ignore'});
  const [key,cert]=await Promise.all([readFile(join(root,'server.key')),readFile(join(root,'server.crt'))]);
  const workspaceId='T-original';
  const state: FixtureState={identity:{ok:true,team_id:workspaceId,user_id:'U-bot',bot_id:'B-original'},
    pages,requests:[],resolutions:0,charges:0,observationCharges:0,rows:[],status:200,
    secret:'slack-fixture-token',beforeResponse:undefined,resolved:undefined};
  const server=createServer({key,cert},async(request,response)=>{
    const chunks: Buffer[]=[];for await(const chunk of request)chunks.push(chunk);
    state.requests.push({path:request.url,method:request.method,authorization:request.headers.authorization,
      contentType:request.headers['content-type'],body:Buffer.concat(chunks)});
    try {
      await state.beforeResponse?.(request,response);
      if(response.destroyed||response.writableEnded)return;
      const body=request.url==='/api/auth.test'?state.identity:state.pages[state.requests.length-2];
      assert.notEqual(body,undefined);
      response.writeHead(state.status,{'content-type':'application/json'});
      response.end(typeof body==='string'?body:JSON.stringify(body));
    } catch(cause){response.destroy(cause as Error);}
  });
  await new Promise<void>((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve);});
  t.after(async()=>{
    t.diagnostic(`Retained original Slack fixture: ${root}`);
    await new Promise<void>((resolve,reject)=>server.close(cause=>cause?reject(cause):resolve()));
  });
  const authority=generateKeyPairSync('ed25519');
  await Promise.all([writeFile(join(root,'credential-authority.key'),authority.privateKey.export({format:'pem',type:'pkcs8'}),{mode:0o600}),
    writeFile(join(root,'credential-authority.pub'),authority.publicKey.export({format:'pem',type:'spki'}))]);
  const scope=Object.freeze({resourceOrigin:`https://127.0.0.1:${(server.address() as AddressInfo).port}`});
  return{root,state,scope,workspaceId};
}

export function userListFixture(t: Pick<TestContext,'after' | 'diagnostic'>){
  return slackListTransportFixture(t,'user',[
    userPage([{id:'U1',name:'one'}],'opaque+/= cursor'),userPage([{id:'U2',name:'two'}],null),
  ]);
}
