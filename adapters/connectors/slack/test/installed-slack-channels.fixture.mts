import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import type {TestContext} from 'node:test';
import type {loadInstalledSource} from '../../../host-node/installed-source.mjs';
import type {FixtureState} from './user-list-read.fixture.mjs';
const common=await import(process.env.ACTQL_TEST_SLACK_COMMON_MODULE ??
  new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',import.meta.url).href) as InstalledSlackFixtureCommon;
const providerUrl=process.env.ACTQL_SLACK_PROVIDER_MODULE ??
  new URL('../../../../_build/js/release/build/connectors/slack/host_node/host_node.js',import.meta.url);
const provider=await import(providerUrl as string);
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {loadInstalledSlackSource} from '../host/installed-slack-source.mjs';
import {channelListFixture,channelListReadLimits} from './channel-list-read.fixture.mjs';

// Actual initial Source services and shared reader. Explicit component Run
// ports are not the public Host/Request entrance or ordinary acceptance.
import {checked} from '../../../host-common/runtime-result.mjs';
import {installedConnectors} from '../../../connectors-builtin/installations.generated.mjs';
import {createInstalledConnectorTable,installedConnectorForTable} from '../../../host-node/installed-connectors.mjs';
import {installedSourceFixtureLifetime} from '../../../host-node/fixtures/installed-source-initialization.mjs';
type Source = Awaited<ReturnType<typeof loadInstalledSlackSource>>;
type SourceInput = Parameters<Source['prepare']>[0];
type SourceLoadOptions = NonNullable<Parameters<typeof loadInstalledSlackSource>[1]>;
type SourceEnvironment = {evidence_bundle_cid: string; schema_snapshots: readonly {source_ref: string;
  source_view_contract_cid: string; carrier_schema_contract_cid: string}[]};
type QueryOptions = {format?: string; selection?: string; resource?: string; predicate?: string;
  text?: string; parameterDeclarations?: string; parameters?: string};
type VendorMessage = {type: string; ts: string; thread_ts?: string; text?: unknown; reply_count?: number};
type ChannelState = FixtureState & {conversations: unknown[];
  messages: Record<string, VendorMessage[]>;
  replies: Record<string, VendorMessage[]>;
  afterResponse?: FixtureState['beforeResponse']};

export type InstalledSlackFixtureCommon = NonNullable<SourceLoadOptions['moon']> &
  Parameters<typeof loadInstalledSource>[1]['moon'] & {
  clientProgramCheckEnvironment(wire: string, cid: string, ...features: boolean[]): unknown;
  clientProgramPrepareSourceWithParameters(text: string, format: string, check: unknown,
    publication: string, declarations?: string, parameters?: string): unknown;
  clientProgramPreparationReady(outcome: unknown): SourceInput['preparedProgram'] | undefined;
  clientProgramPreparationIssueCode(outcome: unknown): string;
  clientPrepareInstalledSequenceContracts(registry: string, values: string, fragment: string, ordered: string): unknown;
  clientProgramPrepareSingleCapturedLocalInstalledLedger(prepared: unknown, capacity: unknown,
    transfer: unknown, execution: unknown, contracts: unknown, values: string, fragment: string, ordered: string): unknown;
  clientProgramTaskCount(program: unknown): number;
  clientProgramMultiCapturedLedgerUsage(ledger: unknown): readonly unknown[];
  clientProgramExportSourceCapture(source: unknown, requirement: unknown, fact: string): unknown;
  clientProgramSourceCaptureExportRows(exported: unknown): string[];
  clientProgramRequestIdentity(program: unknown, contract: string, attempt: string, input: unknown): unknown;
  clientProgramSourceFreeInputIntentCid(): unknown;
  clientRequestParametersCid(request: unknown): string;
  clientProgramMatchesRequestIdentity(program: unknown, request: unknown): boolean;
};
export type InstalledSlackQueryCapture = Awaited<ReturnType<Source['openCapture']>> & {requirement: unknown};

export type InstalledSlackFailure = {code?: string; outcome?: string; cause?: InstalledSlackFailure;
  primaryFailure?: InstalledSlackFailure; recovery?: {close(): Promise<unknown>; cleanup(): Promise<unknown>;
  cleanupPending(): boolean}};

const retainedWitnesses=new Set();
const repo=new URL('../../../../',import.meta.url);
export async function slackConversationSiteFixture(t: Parameters<typeof channelListFixture>[0],
  {account='allow',resource='channels'}={}){
  const f=await channelListFixture(t);
  const site={version:'actql-installed-slack-site/0.1',apiOrigin:f.scope.resourceOrigin,
    credentialAuthorityId:'installed-slack',credentialKeyId:'key',
    credentialPrivateKeyPath:join(f.root,'credential-authority.key'),environment:'test',
    journalRoot:join(f.root,'installed-journal'),namespaceId:'installed-slack',
    siteGeneration:1,siteKey:'installed-slack',caPath:join(f.root,'server.crt')};
  const siteProfilePath=join(f.root,'installed-site.json');
  await writeFile(siteProfilePath,JSON.stringify(site));
  const policy=canonicalJson({version:'actql-execution-account-config/0.1',account_id:'installed',entries:[{
    entry_id:'channels',outcome:account,principal:{all:true},connection:{any_of:['slack:workspace']},
    resource:{any_of:[resource]},operation:{any_of:['read']},exclusions:[]}]});
  const profile:{version: string; connectorId: string; workspaceId: string; siteProfilePath: string;
    accountConfigurationWire: string; limits: Record<keyof typeof channelListReadLimits | 'maxDeclarationBytes' |
      'maxDeclarationNodes' | 'maxSecretBytes' | 'maxCaBytes', number>}={version:'actql-installed-slack-source/0.1',connectorId:'workspace',workspaceId:f.workspaceId,
    siteProfilePath,accountConfigurationWire:policy,limits:{...channelListReadLimits,
      maxDeclarationBytes:4096,maxDeclarationNodes:1000,maxSecretBytes:128,maxCaBytes:16384}};
  const resolveSecret=async()=>{f.state.resolutions++;await f.state.resolved?.();return f.state.secret;};
  return{...f,state:f.state as ChannelState,profile,site,resolveSecret};
}

export async function installedSlackChannelsFixture(t: TestContext, optionsInput?: Parameters<typeof slackConversationSiteFixture>[1]){
  const lifetime=installedSourceFixtureLifetime(t);
  const f=await slackConversationSiteFixture(lifetime.transportContext,optionsInput);
  const {profile,site,resolveSecret}=f;
  const resource=optionsInput?.resource??'channels';
  const sources=lifetime.sources;
  const options={root:f.root,principalId:'operator',moon:common,providerMoon:provider,
    runtimeBundleCid:`sha256:${createHash('sha256').update(await readFile(providerUrl)).digest('hex')}`,
    baseEnvironmentWire:await readFile(new URL('spec/local-check-environment.json',repo),'utf8'),
    resolveSecret};
  const table=createInstalledConnectorTable(installedConnectors),installation=installedConnectorForTable(table,'source',profile);
  const initial=lifetime.open({...options,installation});
  const load=async(overrides: Partial<typeof options> = {})=>initial.load(loadInstalledSlackSource,profile,{...options,...overrides});
  // The default authored component query selects the Query-only ports below;
  // explicit caller text is retained without adding or rewriting a predicate.
  const prepare=async(source: Source,{format='sql',selection='id, name',resource:selectedResource=resource,predicate='TRUE',text:originalText,parameterDeclarations,parameters}: QueryOptions={})=>{
    const env=JSON.parse(source.environmentWire) as SourceEnvironment;
    const check=common.clientProgramCheckEnvironment(source.environmentWire,env.evidence_bundle_cid,
      false,false,true,false,false,false,false);assert.ok(check);
    const view=env.schema_snapshots.find(v=>v.source_ref===source.sourceReadAccesses.find(v=>v.resource===selectedResource)!.sourceRef);assert.ok(view);
    const publication=JSON.stringify({environmentCid:env.evidence_bundle_cid,aliases:[{name:'slack.'+selectedResource,
      sourceRef:view.source_ref,sourceViewContractCid:view.source_view_contract_cid,
      schemaContractCid:view.carrier_schema_contract_cid}]});
    const text=originalText??(format==='sql'?`SELECT ${selection} FROM slack.${selectedResource}${predicate===undefined?'':' WHERE '+predicate}`
      :`FROM slack.${selectedResource}${predicate===undefined?'':' |> WHERE '+predicate} |> SELECT ${selection}`);
    const outcome=common.clientProgramPrepareSourceWithParameters(text,format,check,publication,parameterDeclarations,parameters);
    const preparedProgram=common.clientProgramPreparationReady(outcome);
    assert.ok(preparedProgram,common.clientProgramPreparationIssueCode(outcome));
    const [registry,aoa]=await Promise.all([readFile(new URL('spec/dependencies/aoa-pipeline-registry.json',repo),'utf8'),
      readFile(new URL('spec/contracts/actql-aoa.json',repo),'utf8').then(JSON.parse)]);
    const values=JSON.stringify(aoa.execution_contracts['REL.values']),
      fragment=JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']),
      ordered=JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
    const contracts=checked(common.clientPrepareInstalledSequenceContracts(registry,values,fragment,ordered));
    const preparation={preparedProgram,registry:contracts as SourceInput['registry'],values,
      fragment,ordered};
    const preparedSource=await source.prepare(preparation),planned=source.ledgerCapacity(preparedSource);
    const ledger=common.clientProgramPrepareSingleCapturedLocalInstalledLedger(preparedProgram,
      planned.capacity,planned.transferBytes,planned.executionBytes,contracts,
      preparation.values,preparation.fragment,preparation.ordered);
    assert.ok(ledger,`original ${format} Source graph must prepare its same installed Ledger; tasks=${common.clientProgramTaskCount(preparedProgram)}`);
    return{...preparation,preparedSource,ledger};
  };
  const retain=async(capture: unknown,ledger: unknown)=>{
    retainedWitnesses.add({capture,ledger,sources,f});
    await writeFile(join(f.root,'retained-reader-witness.json'),JSON.stringify({
      qualification:'Fixture witness retention only; retirement asserted separately through the original shared reader',
      usage:common.clientProgramMultiCapturedLedgerUsage(ledger).map(v=>typeof v==='bigint'?v.toString():v)}));
  };
  return{...f,state:f.state as ChannelState,profile,site,options,load,prepare,retain,common,initial};
}
