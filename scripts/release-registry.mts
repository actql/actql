// Public and explicitly supplied owner read observations are historical DATA, not
// owner approval, a publication lease, upload permission or public install.
import assert from 'node:assert/strict';
import {closeSync, fsyncSync, openSync, writeSync} from 'node:fs';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {
  RegistryConflict, RegistryUnavailable, artifactBody, artifactBytes, conflict, discard, fields, identity,
  metadata, normalizedName, npmObservation, pypiObservation, unavailable,
} from './release-registry-observation.mjs';
export {observeNativeCliNpmRelease, observeNpmPackageRelease, observeNpmReleaseTarget,
  observePythonReleaseTarget, observeReleaseChannels} from './release-registry-observation.mjs';
import {nativeReleaseDraftRequest, resumeReleaseSet, verifyReleaseSet} from './release-set-verification.mjs';

type FixedSet = Awaited<ReturnType<typeof verifyReleaseSet>>;
type FixedArtifact = FixedSet['manifest']['artifacts'][number];
type NpmArtifact = FixedArtifact & Parameters<typeof npmObservation>[0];
type Requests = Parameters<typeof metadata>[2];
type Fetch = typeof fetch;
type Metadata = Record<string, unknown>;
type GitObject = {sha: string; type: 'commit' | 'tag'};
type GitHubAsset = Metadata & {id: number; name: string};
type GitHubReleaseIdentity = {id: number; draft: boolean};
type AssetIdentity = ReturnType<typeof identity>;
type Unresolved = 'unknown' | 'conflict';
type PublicTarget = Pick<FixedArtifact, 'targetId' | 'file'>;
type NamedTarget = PublicTarget & Pick<FixedArtifact, 'name' | 'version'>;
type Observation = PublicTarget & ({state: 'present'; identity: AssetIdentity} | {state: 'absent' | Unresolved});
type Issue = {state: Unresolved; reason: string};
type NativeAssetObservation = Pick<FixedArtifact, 'file'> &
  ({state: 'present'; assetId: number; identity: AssetIdentity} | {state: 'absent' | Unresolved});
type NativeReleaseObservation = {schemaVersion: string; manifestSha256: string; targetId: string;
  startedAt: string; endedAt?: string; state: 'absent' | 'draft' | 'published' | Unresolved;
  releaseId: number | null; uploadUrl?: string; immutableSetting?: Metadata; reason?: string;
  observations: NativeAssetObservation[]; requests: Requests; qualification: string};
type NativeReleaseSummary = {releaseId: number; tag: string; draft: boolean; prerelease: boolean};
type PresentLatest = {state: 'present'; releaseId: number; tag: string};
type LatestReply = PresentLatest | {state: 'unresolved'; status: 404};
type LatestSelection = PresentLatest | {state: 'unassigned-or-selected'; releaseId: number};
type LatestObservation = {schemaVersion: string; manifestSha256: string; targetId: string;
  startedAt: string; endedAt?: string; state: 'observed' | Unresolved; requests: Requests; qualification: string;
  reason?: string; candidate?: {releaseId: number; tag: string; source: string; version: string};
  current?: LatestSelection; inventory?: NativeReleaseSummary[]; publication?: NativeReleaseObservation};
type StageObservation = NamedTarget & ({state: 'published'; identity: AssetIdentity} |
  {state: 'pending'; stageId: string; tag: string; identity: AssetIdentity} |
  {state: 'missing'; namespace: 'absent' | 'present'} | {state: Unresolved});
type DownloadFile = {file: string; path: string; expectedBytes: number; expectedSha256: string;
  status: 'incomplete' | 'verified'; retainedBytes: number};
type NativeDownload = {schemaVersion: string; manifestSha256: string; targetId: string;
  startedAt: string; endedAt?: string; status: 'incomplete' | 'verified'; files: DownloadFile[];
  requests: Requests; qualification: string; failure?: 'conflict' | 'unavailable-or-incomplete'};

function record(value: unknown): Metadata | undefined {
  return value && typeof value === 'object' ? value as Metadata : undefined;
}
function npmArtifact(artifact: FixedArtifact): asserts artifact is NpmArtifact {
  assert(artifact.ecosystem === 'npm' && typeof artifact.integrity === 'string');
}

const githubApi = 'https://api.github.com/repos/actql/actql';
const githubHeaders = {accept: 'application/vnd.github+json', 'x-github-api-version': '2026-03-10'};
const positiveId = (value: unknown): value is number => typeof value === 'number' && Number.isSafeInteger(value) && value > 0;
const gitObject = (value: unknown): value is GitObject => {
  const object = record(value);
  return typeof object?.sha === 'string' && /^[a-f0-9]{40}$/u.test(object.sha) && (object.type === 'commit' || object.type === 'tag');
};
const stageId = (value: unknown): value is string =>
  typeof value === 'string' && value.length === 36 && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu.test(value);

async function githubGet(url: string, fetchResponse: Fetch, accept = githubHeaders.accept) {
  try {
    return await fetchResponse(url, {method: 'GET', credentials: 'omit', redirect: 'manual',
      signal: AbortSignal.timeout(15_000), headers: {...githubHeaders, accept}});
  } catch {unavailable('Public GitHub GET failed or timed out');}
}

async function githubMetadata(path: string, fetchResponse: Fetch, requests: Requests) {
  const reply = await metadata(`${githubApi}${path}`, fetchResponse, requests, githubGet);
  // An anonymous 404 cannot rule out an existing draft or private resource.
  if (reply.status !== 200) unavailable('Public GitHub metadata unavailable; an invisible draft is not absence');
  return reply.body;
}

async function githubReleaseContext(fixed: FixedSet, fetchResponse: Fetch, requests: Requests, selectedRelease: unknown = null) {
  const {manifest} = fixed, tag = manifest.release.gitTag;
  const release = record(selectedRelease ?? await githubMetadata(`/releases/tags/${encodeURIComponent(tag)}`, fetchResponse, requests));
  if (!release || !positiveId(release.id) || typeof release.draft !== 'boolean' ||
      typeof release.immutable !== 'boolean' || typeof release.prerelease !== 'boolean' || typeof release.tag_name !== 'string')
    unavailable('Incomplete public GitHub release identity');
  if (release.draft || !release.immutable || release.tag_name !== tag ||
      release.prerelease !== manifest.release.prerelease)
    conflict('Occupied GitHub release is draft, mutable or has a different tag/prerelease identity');
  // target_commitish can be a moving branch. Resolve the actual tag instead.
  await githubTagCommit(fixed, fetchResponse, requests);
  const assets = await githubReleaseAssets(fixed, {id: release.id, draft: release.draft}, fetchResponse, requests);
  if (assets.length !== manifest.artifacts.filter(value => value.ecosystem === 'native').length)
    conflict('An immutable public GitHub release is missing a selected asset; it cannot be appended to');
  return assets;
}

async function githubTagCommit(fixed: FixedSet, fetchResponse: Fetch, requests: Requests, allowMissing = false) {
  const {manifest} = fixed, tag = manifest.release.gitTag;
  const reply = await metadata(`${githubApi}/git/ref/tags/${encodeURIComponent(tag)}`, fetchResponse, requests, githubGet);
  if (reply.status === 404 && allowMissing) return null;
  if (reply.status !== 200) unavailable('Exact public Git tag reference unavailable');
  const ref = record(reply.body);
  if (ref?.ref !== `refs/tags/${tag}` || !gitObject(ref.object)) unavailable('Exact public Git tag reference unavailable');
  let object = ref.object;
  const seen = new Set();
  for (let count = 0; object.type === 'tag'; count++) {
    if (count === 8 || seen.has(object.sha)) unavailable('Public annotated tag chain exceeds its finite bound or cycles');
    seen.add(object.sha);
    const tagged = record(await githubMetadata(`/git/tags/${object.sha}`, fetchResponse, requests));
    if (tagged?.sha !== object.sha || !gitObject(tagged.object)) unavailable('Incomplete public annotated tag object');
    object = tagged.object;
  }
  if (object.sha !== manifest.request.source.commit) conflict('Occupied GitHub release tag resolves to another source commit');
  return object.sha;
}

async function githubReleaseAssets(fixed: FixedSet, release: GitHubReleaseIdentity, fetchResponse: Fetch, requests: Requests) {
  const {manifest} = fixed, tag = manifest.release.gitTag;
  const expected = manifest.artifacts.filter(value => value.ecosystem === 'native');
  if (new Set(expected.map(value => value.file)).size !== expected.length)
    conflict('Selected standalone assets have duplicate names in the one GitHub release');
  const assets: GitHubAsset[] = [], ids = new Set<number>(), names = new Set<string>();
  for (let page = 1; ; page++) {
    if (page > 10) unavailable('Public GitHub asset inventory exceeds its finite page bound');
    const batch = await githubMetadata(`/releases/${release.id}/assets?per_page=100&page=${page}`, fetchResponse, requests);
    if (!Array.isArray(batch) || batch.length > 100) unavailable('Malformed public GitHub asset page');
    for (const raw of batch as unknown[]) {
      const item = record(raw);
      if (!item || !positiveId(item.id) || typeof item.name !== 'string' || names.has(item.name) || ids.has(item.id))
        unavailable('Malformed or duplicate public GitHub asset identity');
      names.add(item.name); ids.add(item.id); assets.push({...item, id: item.id, name: item.name});
    }
    if (batch.length < 100) break;
  }
  for (const item of assets) {
    const artifact = expected.find(value => value.file === item.name);
    if (!artifact) conflict(`Occupied GitHub release contains an unselected asset: ${item.name}`);
    if (item.state !== 'uploaded' || item.size !== artifact.bytes ||
        (item.digest !== undefined && item.digest !== null && item.digest !== `sha256:${artifact.sha256}`))
      conflict(`Occupied GitHub asset metadata differs: ${item.name}`);
    if (!release.draft && item.browser_download_url !== `https://github.com/actql/actql/releases/download/${tag}/${encodeURIComponent(item.name)}`)
      unavailable('Public GitHub asset download identity is outside the selected release');
  }
  return assets;
}

function githubCdnUrl(value: unknown) {
  if (typeof value !== 'string' || value !== value.trim() || /[\u0000-\u0020\u007f]/u.test(value))
    unavailable('Malformed GitHub asset redirect');
  let url;
  try {url = new URL(value);} catch {unavailable('Malformed GitHub asset redirect URL');}
  if (!['https://release-assets.githubusercontent.com', 'https://objects.githubusercontent.com'].includes(url.origin) ||
      url.username || url.password || url.hash) unavailable('GitHub asset redirect is outside the selected public CDN origins');
  return url;
}

async function githubArtifactBytes(item: GitHubAsset, artifact: FixedArtifact, fetchResponse: Fetch, requests: Requests,
  retain?: Parameters<typeof artifactBody>[3], fetchCdn = fetchResponse) {
  let url = `${githubApi}/releases/assets/${item.id}`;
  const seen = new Set();
  for (let redirects = 0; ; redirects++) {
    if (redirects > 3 || seen.has(url)) unavailable('Public GitHub asset redirect limit or cycle');
    seen.add(url);
    let response;
    if (redirects === 0) response = await githubGet(url, fetchResponse, 'application/octet-stream');
    else {
      try {response = await fetchCdn(url, {method: 'GET', credentials: 'omit', redirect: 'manual',
        signal: AbortSignal.timeout(15_000), headers: {accept: 'application/octet-stream'}});}
      catch {unavailable('Public GitHub asset CDN GET failed or timed out');}
    }
    // Signed CDN queries are needed for the GET but never retained in a receipt.
    const observed = new URL(url);
    const request = {url: `${observed.origin}${observed.pathname}`, status: response.status};
    requests.push(request);
    if (response.status === 302) {
      const next = response.headers.get('location'); await discard(response);
      url = githubCdnUrl(next).href;
    } else {
      await artifactBody(response, artifact, request, retain);
      return;
    }
  }
}

// This supplied API-only owner reader must have actual complete draft visibility
// and Administration-read permission. Its presence/JSON cannot prove those
// permissions, owner approval or exclusive execution. Anonymous 404 is never
// used as draft absence. API credentials must never reach the separate CDN port.
export async function observeNativePublicationTarget(directory: string, expectedSha256: string, targetId: string,
  {fetchOwner, fetchCdn = fetch}: {fetchOwner?: Fetch; fetchCdn?: Fetch} = {}) {
  assert(typeof fetchOwner === 'function', 'A separate protected Native owner read port is required');
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const spec = nativeReleaseDraftRequest(fixed, targetId), artifacts = fixed.manifest.artifacts.filter(value => value.targetId === targetId);
  const requests: Requests = [], startedAt = new Date().toISOString();
  const result: NativeReleaseObservation = {schemaVersion: 'actql-native-publication-observation/0.1', manifestSha256: fixed.sha256, targetId,
    startedAt, state: 'unknown', releaseId: null, observations: [], requests,
    qualification: 'historical owner-port settings/draft/actual-byte observation only; not permission, approval, exclusive execution, signature, public install or CAS'};
  try {
    const setting = record(await githubMetadata('/immutable-releases', fetchOwner, requests));
    if (setting?.enabled !== true || typeof setting.enforced_by_owner !== 'boolean')
      unavailable('Original immutable-release setting is unavailable or disabled');
    result.immutableSetting = setting;
    const matches: number[] = [], ids = new Set<number>();
    for (let page = 1; ; page++) {
      if (page > 10) unavailable('Owner release inventory exceeds its finite page bound');
      const batch = await githubMetadata(`/releases?per_page=100&page=${page}`, fetchOwner, requests);
      if (!Array.isArray(batch) || batch.length > 100) unavailable('Incomplete original owner release page');
      for (const raw of batch as unknown[]) {
        const release = record(raw);
        if (!positiveId(release?.id) || ids.has(release.id) || typeof release.tag_name !== 'string')
          unavailable('Malformed or duplicated owner release identity');
        ids.add(release.id); if (release.tag_name === spec.tag_name) matches.push(release.id);
      }
      if (batch.length < 100) break;
    }
    if (matches.length > 1) conflict('Multiple original releases occupy the selected tag');
    if (!matches.length) {
      await githubTagCommit(fixed, fetchOwner, requests, true);
      result.state = 'absent';
      result.observations = artifacts.map(item => ({file: item.file, state: 'absent'}));
    } else {
      const selectedId = matches[0];
      const release = record(await githubMetadata(`/releases/${selectedId}`, fetchOwner, requests));
      if (!release || release.id !== selectedId || release.tag_name !== spec.tag_name ||
          release.prerelease !== spec.prerelease || typeof release.draft !== 'boolean' || typeof release.immutable !== 'boolean')
        unavailable('Original selected release identity changed or is incomplete');
      if (release.name !== spec.name || release.body !== spec.body)
        conflict('Occupied release presentation belongs to a different fixed candidate');
      result.releaseId = selectedId;
      let assets;
      if (release.draft) {
        if (release.immutable || release.target_commitish !== spec.target_commitish)
          conflict('Draft source/immutability differs from the original candidate');
        if (release.upload_url !== `https://uploads.github.com/repos/actql/actql/releases/${release.id}/assets{?name,label}`)
          unavailable('Original Draft upload template is missing or outside the exact release');
        result.uploadUrl = release.upload_url;
        await githubTagCommit(fixed, fetchOwner, requests, true);
        assets = await githubReleaseAssets(fixed, {id: selectedId, draft: release.draft}, fetchOwner, requests);
        result.state = 'draft';
      } else {
        assets = await githubReleaseContext(fixed, fetchOwner, requests, release);
        result.state = 'published';
      }
      for (const item of artifacts) {
        const asset = assets.find(value => value.name === item.file);
        if (!asset) {result.observations.push({file: item.file, state: 'absent'}); continue;}
        await githubArtifactBytes(asset, item, fetchOwner, requests, undefined, fetchCdn);
        result.observations.push({file: item.file, state: 'present', assetId: asset.id, identity: identity(item)});
      }
      // Mutable Draft assets and presentation must be reobserved after their
      // streams, against the exact original selected release id, not just tag.
      const after = await githubMetadata(`/releases/${selectedId}`, fetchOwner, requests) as Metadata;
      for (const field of ['id', 'tag_name', 'draft', 'immutable', 'prerelease', 'name', 'body', 'target_commitish', 'upload_url'])
        if (after[field] !== release[field]) unavailable('Original release changed during byte observation');
      const afterAssets = await githubReleaseAssets(fixed, {id: selectedId, draft: release.draft}, fetchOwner, requests);
      const pin = (values: readonly GitHubAsset[]) => values.map(value => fields(value, ['id', 'name', 'state', 'size', 'digest', 'browser_download_url']))
        .sort((a,b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
      if (JSON.stringify(pin(afterAssets)) !== JSON.stringify(pin(assets))) unavailable('Original asset inventory changed during byte observation');
      await githubTagCommit(fixed, fetchOwner, requests, release.draft);
    }
    const finalSetting = record(await githubMetadata('/immutable-releases', fetchOwner, requests));
    if (finalSetting?.enabled !== true || finalSetting.enforced_by_owner !== setting.enforced_by_owner)
      unavailable('Original immutable-release setting changed during observation');
  } catch (failure) {
    if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
    const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
    result.state = state;
    result.reason = failure.message;
    result.observations = artifacts.map(item => ({file: item.file, state}));
  }
  await verifyReleaseSet(directory, {expectedSha256}); result.endedAt = new Date().toISOString();
  return result;
}

// A Latest 404 stays unresolved. Conditional initialization is safe only if
// the complete SAME owner inventory positively confines every eligible full
// release to the exact already-published immutable candidate. It is not an
// absence claim, cached permission or an alternative to exclusive execution.
export async function observeNativeLatestTarget(directory: string, expectedSha256: string, targetId: string,
  {fetchOwner, fetchCdn = fetch}: {fetchOwner?: Fetch; fetchCdn?: Fetch} = {}) {
  assert(typeof fetchOwner === 'function','A protected complete Native owner reader is required');
  const fixed=await verifyReleaseSet(directory,{expectedSha256});
  const target=fixed.manifest.request.targets.find(value=>value.id===targetId);
  assert(target?.ecosystem==='native'&&target.channels.includes('latest'),'Select the explicit Native Latest channel');
  assert(!fixed.manifest.release.prerelease,'A prerelease cannot become GitHub Latest');
  const requests: Requests = [];
  const result: LatestObservation = {schemaVersion:'actql-native-latest-observation/0.1',manifestSha256:expectedSha256,targetId,
    startedAt:new Date().toISOString(),state:'unknown',requests,
    qualification:'same-owner historical inventory/current/actual-byte DATA only; no approval, public-install acceptance, exclusive lease or CAS'};
  const publication=async()=>{
    const value=await observeNativePublicationTarget(directory,expectedSha256,targetId,{fetchOwner,fetchCdn});
    if(value.state==='conflict')conflict('Original immutable candidate publication conflicts');
    if(value.state!=='published'||value.releaseId===null||!value.observations.every(item=>item.state==='present'))
      unavailable('Original immutable candidate and all actual assets are not confirmed');
    return value as NativeReleaseObservation & {releaseId: number};
  };
  const inventory=async()=>{
    const rows: NativeReleaseSummary[]=[],ids=new Set<number>();
    for(let page=1;;page++){
      if(page>10)unavailable('Complete Latest owner inventory exceeds its finite bound');
      const batch=await githubMetadata(`/releases?per_page=100&page=${page}`,fetchOwner,requests);
      if(!Array.isArray(batch)||batch.length>100)unavailable('Complete Latest owner inventory unavailable');
      for(const raw of batch as unknown[]){
        const value = record(raw);
        if(!positiveId(value?.id)||ids.has(value.id)||typeof value.tag_name!=='string'||
          typeof value.draft!=='boolean'||typeof value.prerelease!=='boolean')unavailable('Malformed or duplicate Latest owner inventory');
        ids.add(value.id);rows.push({releaseId:value.id,tag:value.tag_name,draft:value.draft,prerelease:value.prerelease});
      }
      if(batch.length<100)break;
    }
    return rows.sort((a,b)=>a.releaseId-b.releaseId);
  };
  const latest=async(rows: readonly NativeReleaseSummary[]): Promise<LatestReply>=>{
    const reply=await metadata(`${githubApi}/releases/latest`,fetchOwner,requests,githubGet);
    if(reply.status===404)return {state:'unresolved',status:404};
    const value=record(reply.body);
    if(!positiveId(value?.id)||typeof value.tag_name!=='string'||value.draft!==false||value.prerelease!==false||typeof value.immutable!=='boolean')
      unavailable('Latest original full release identity unavailable');
    if(value.tag_name===fixed.manifest.release.gitTag&&value.immutable!==true)
      unavailable('Latest candidate metadata contradicts its original immutable publication');
    if(!rows.some(item=>item.releaseId===value.id&&item.tag===value.tag_name&&!item.draft&&!item.prerelease))
      unavailable('Latest identity differs from the complete owner inventory');
    return {state:'present',releaseId:value.id,tag:value.tag_name};
  };
  try{
    const before=await publication(),rows=await inventory(),first=await latest(rows);
    const after=await publication(),lastRows=await inventory(),last=await latest(lastRows);
    if(before.releaseId!==after.releaseId)unavailable('Original immutable candidate release was replaced');
    if(JSON.stringify(rows)!==JSON.stringify(lastRows)||JSON.stringify(first)!==JSON.stringify(last))
      unavailable('Latest or full owner inventory changed during the original read window');
    const selected=rows.find(item=>item.releaseId===after.releaseId);
    if(!selected||selected.tag!==fixed.manifest.release.gitTag||selected.draft||selected.prerelease)
      unavailable('Exact immutable full candidate is missing from the complete owner inventory');
    let current: LatestSelection;
    if(last.state==='unresolved'){
      const eligible=rows.filter(item=>!item.draft&&!item.prerelease);
      if(eligible.length!==1||eligible[0].releaseId!==after.releaseId)
        unavailable('Latest is unresolved and another eligible full release prevents conditional initialization');
      current={state:'unassigned-or-selected',releaseId:after.releaseId};
    } else current=last;
    result.state = 'observed';
    result.candidate = {releaseId:after.releaseId, tag:fixed.manifest.release.gitTag,
      source:fixed.manifest.request.source.commit, version:fixed.manifest.release.version};
    result.current = current;
    result.inventory = rows;
    result.publication = after;
  }catch(failure){
    if(!(failure instanceof RegistryUnavailable||failure instanceof RegistryConflict))throw failure;
    result.state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
    result.reason = failure.message;
  }
  await verifyReleaseSet(directory,{expectedSha256});result.endedAt=new Date().toISOString();return result;
}

function stagedIdentity(input: unknown, artifact: FixedArtifact, tag: string, id: string) {
  const body = record(input);
  if (!body || !stageId(body.id) || typeof body.packageName !== 'string' || typeof body.version !== 'string' ||
      typeof body.tag !== 'string' || typeof body.status !== 'string') unavailable('Incomplete owner stage observation');
  if (body.id !== id || body.packageName !== artifact.name || body.version !== artifact.version || body.tag !== tag)
    conflict('Occupied stage has another original name/version/tag/id');
  if (body.status !== 'awaiting_approval') conflict('Selected stage is no longer awaiting owner approval');
  return fields(body, ['id', 'packageName', 'version', 'tag', 'status']);
}

async function pendingStage(artifact: FixedArtifact, tag: string, fetchStage: Fetch, requests: Requests) {
  const matches: (Metadata & {id: string})[] = [], ids = new Set<string>();
  let observed = 0, total: number | undefined;
  for (let page = 0; ; page++) {
    if (page === 10) unavailable('Owner stage inventory exceeds its finite page bound');
    const reply = await metadata(`https://registry.npmjs.org/-/stage?page=${page}&perPage=100&package=${encodeURIComponent(artifact.name)}`,
      fetchStage, requests);
    // Neither an anonymous nor authenticated error establishes no pending stage.
    const body = record(reply.body);
    if (reply.status !== 200 || !body || !Array.isArray(body.items) || body.items.length > 100 ||
        typeof body.total !== 'number' || !Number.isSafeInteger(body.total) || body.total < 0)
      unavailable('Complete owner stage inventory unavailable');
    if (total !== undefined && total !== body.total) unavailable('Owner stage inventory changed during pagination');
    total = body.total; observed += body.items.length;
    if (observed > total) unavailable('Owner stage inventory count differs');
    for (const raw of body.items as unknown[]) {
      const item = record(raw);
      if (!item || !stageId(item.id) || ids.has(item.id) || typeof item.packageName !== 'string' || typeof item.version !== 'string')
        unavailable('Malformed or duplicated owner stage inventory');
      ids.add(item.id);
      if (item.packageName === artifact.name && item.version === artifact.version) matches.push({...item, id: item.id});
    }
    if (observed === total) break;
    if (body.items.length !== 100) unavailable('Incomplete owner stage inventory page');
  }
  if (matches.length > 1) conflict('More than one stage occupies the exact selected version');
  if (matches.length === 0) return null;
  const id = matches[0].id;
  stagedIdentity(matches[0], artifact, tag, id);
  const url = `https://registry.npmjs.org/-/stage/${id}`;
  const before = await metadata(url, fetchStage, requests);
  if (before.status !== 200) unavailable('Exact owner stage unavailable');
  const original = stagedIdentity(before.body, artifact, tag, id);
  // View/list shasum is insufficient: stream the exact pending tarball through
  // the existing full length/SHA256/SRI owner, with the same finite byte bound.
  await artifactBytes(`${url}/tarball`, artifact, fetchStage, requests);
  const after = await metadata(url, fetchStage, requests);
  if (after.status !== 200) unavailable('Exact owner stage unavailable after byte read');
  if (JSON.stringify(stagedIdentity(after.body, artifact, tag, id)) !== JSON.stringify(original))
    unavailable('Owner stage changed during byte observation');
  return id;
}

// fetchStage is a separately supplied protected read port. Stage-only trust
// tokens cannot list/view/download, so there is deliberately no default reader
// and no environment/token discovery or anonymous-404 absence inference.
export async function observeNpmStageTarget(directory: string, expectedSha256: string, targetId: string,
  {fetchStage, fetchResponse = fetch, file = null}: {fetchStage?: Fetch; fetchResponse?: Fetch; file?: string | null} = {}) {
  assert(typeof fetchStage === 'function', 'A separate original owner stage reader is required');
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert(target?.ecosystem === 'npm', 'Select an original npm target');
  const cohort = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert(cohort);
  assert(['node-npm', 'native-npm'].includes(cohort.kind));
  const child = JSON.parse(await readFile(join(directory, cohort.path), 'utf8')) as {cohort: {tag: string}};
  const tag = child.cohort.tag;
  assert(target.channels.includes(tag));
  const artifacts = fixed.manifest.artifacts.filter(value => value.targetId === targetId && (file === null || value.file === file));
  assert(artifacts.length && (file === null || artifacts.length === 1), 'Select exact original npm files');
  const startedAt = new Date().toISOString(), observations: StageObservation[] = [],
    issues: (NamedTarget & Issue)[] = [], requests: Requests = [];
  for (const artifact of artifacts) {
    const base = fields(artifact, ['targetId', 'file', 'name', 'version']);
    npmArtifact(artifact);
    try {
      const published = await npmObservation(artifact, fetchResponse, requests);
      if (published === 'present') {observations.push({...base, state: 'published', identity: identity(artifact)}); continue;}
      const pending = await pendingStage(artifact, tag, fetchStage, requests);
      if (pending) {observations.push({...base, state: 'pending', stageId: pending, tag, identity: identity(artifact)}); continue;}
      const namespace = await metadata(`https://registry.npmjs.org/${encodeURIComponent(artifact.name)}`, fetchResponse, requests);
      const body = record(namespace.body);
      if (namespace.status === 200 && (body?.name !== artifact.name || !body.versions ||
          typeof body.versions !== 'object' || Array.isArray(body.versions) || Object.keys(body.versions).length === 0))
        unavailable('Exact active public package namespace unavailable');
      if (namespace.status === 200) {
        const tags = body?.['dist-tags'];
        if (!tags || typeof tags !== 'object' || Array.isArray(tags)) unavailable('Current staging tag map unavailable');
        if (Object.hasOwn(tags, tag)) conflict('Selected staging tag is already occupied; no implicit channel move');
      }
      observations.push({...base, state: 'missing', namespace: namespace.status === 404 ? 'absent' : 'present'});
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
      const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
      observations.push({...base, state}); issues.push({...base, state, reason: failure.message});
    }
  }
  await verifyReleaseSet(directory, {expectedSha256});
  return {schemaVersion: 'actql-npm-stage-observation/0.1', manifestSha256: fixed.sha256, targetId,
    files: artifacts.map(value => value.file), startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    qualification: 'historical original public/owner-read-port observations only; no owner approval, stage send, exclusive execution, lock or CAS'};
}

export async function observeReleaseSet(directory: string, expectedSha256: string, {fetchResponse = fetch} = {}) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u, 'Supply the externally retained fixed manifest digest');
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const startedAt = new Date().toISOString(), observations: Observation[] = [],
    issues: (PublicTarget & Issue)[] = [], requests: Requests = [];
  let nativeContext: ReturnType<typeof githubReleaseContext> | undefined;
  for (const artifact of fixed.manifest.artifacts) {
    const base = fields(artifact, ['targetId', 'file']);
    try {
      let state: 'present' | 'absent';
      if (artifact.ecosystem === 'npm') {
        npmArtifact(artifact);
        state = await npmObservation(artifact, fetchResponse, requests);
      } else if (artifact.ecosystem === 'pypi') state = await pypiObservation(artifact,
        fixed.manifest.artifacts.filter(value => value.ecosystem === 'pypi' &&
          normalizedName(value.name) === normalizedName(artifact.name) && value.version === artifact.version), fetchResponse, requests);
      else {
        nativeContext ??= githubReleaseContext(fixed, fetchResponse, requests);
        const assets = await nativeContext;
        const asset = assets.find(value => value.name === artifact.file);
        assert(asset);
        await githubArtifactBytes(asset, artifact, fetchResponse, requests);
        state = 'present';
      }
      observations.push(state === 'present' ? {...base, state, identity: identity(artifact)} : {...base, state});
    } catch (failure) {
      if (!(failure instanceof RegistryUnavailable || failure instanceof RegistryConflict)) throw failure;
      const state = failure instanceof RegistryConflict ? 'conflict' : 'unknown';
      observations.push({...base, state});
      issues.push({...base, state, reason: failure.message});
    }
  }
  // Registry operations cannot mutate or repair the candidate, and a local
  // change during the read window invalidates this observation's binding.
  await verifyReleaseSet(directory, {expectedSha256});
  return {schemaVersion: 'actql-release-observation/0.1', manifestSha256: fixed.sha256,
    startedAt, endedAt: new Date().toISOString(), observations, issues, requests,
    plan: resumeReleaseSet(fixed, observations),
    qualification: 'anonymous bounded public HTTP byte observations only; no credentials, upload, approval, lock/CAS or public consumer acceptance; reobserve at the actual execution boundary'};
}

// The same original bounded reader can retain the bytes it actually checked.
// There is no second downloader, local-archive substitute or publisher here.
export async function downloadNativeReleaseTarget(directory: string, expectedSha256: string, targetId: string, destination: string,
  {fetchResponse = fetch} = {}) {
  assert.match(expectedSha256, /^[a-f0-9]{64}$/u, 'Supply the externally retained fixed manifest digest');
  const fixed = await verifyReleaseSet(directory, {expectedSha256});
  const target = fixed.manifest.request.targets.find(value => value.id === targetId);
  assert.equal(target?.ecosystem, 'native');
  const cohort = fixed.manifest.cohorts.find(value => value.targetId === targetId);
  assert(cohort);
  assert.equal(cohort.kind, 'native-standalone');
  const {verifyNativeStandalone} = await import('./native-standalone-release.mjs');
  const {requireNativeCohortPackageVersions} = await import('./native-cli-artifact-reader.mjs');
  const standalone = await verifyNativeStandalone(dirname(join(directory, cohort.path)));
  requireNativeCohortPackageVersions(JSON.parse(standalone.origin.manifest));
  destination = resolve(destination); await mkdir(destination, {mode: 0o700});
  const record: NativeDownload = {schemaVersion: 'actql-native-public-download/0.1', manifestSha256: fixed.sha256, targetId,
    startedAt: new Date().toISOString(), status: 'incomplete', files: [], requests: [],
    qualification: 'actual bounded public bytes only; installation/profile/approval/publication remain separate'};
  try {
    const before = await githubReleaseContext(fixed, fetchResponse, record.requests);
    for (const artifact of fixed.manifest.artifacts.filter(value => value.targetId === targetId)) {
      const path = join(destination, artifact.file), fd = openSync(path, 'wx', 0o600);
      const file: DownloadFile = {file: artifact.file, path, expectedBytes: artifact.bytes, expectedSha256: artifact.sha256,
        status: 'incomplete', retainedBytes: 0}; record.files.push(file);
      try {
        const asset = before.find(value => value.name === artifact.file);
        assert(asset);
        await githubArtifactBytes(asset, artifact, fetchResponse, record.requests, chunk => {
          for (let offset = 0; offset < chunk.byteLength;) {
            const count = writeSync(fd, chunk, offset, chunk.byteLength - offset);
            assert(count > 0, 'Public Native download made no file progress'); offset += count; file.retainedBytes += count;
          }
        });
        fsyncSync(fd); file.status = 'verified';
      } finally {closeSync(fd);}
    }
    const after = await githubReleaseContext(fixed, fetchResponse, record.requests);
    const identity = (items: readonly GitHubAsset[]) => items.map(item => fields(item,
      ['id', 'name', 'state', 'size', 'digest', 'browser_download_url']))
      .sort((a, b) => a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    assert.deepEqual(identity(after), identity(before), 'Public immutable Native asset identity changed during download');
    await verifyReleaseSet(directory, {expectedSha256}); record.status = 'verified';
    return {download: record, standalone};
  } catch (failure) {
    record.failure = failure instanceof RegistryConflict ? 'conflict' : 'unavailable-or-incomplete';
    throw failure;
  } finally {
    record.endedAt = new Date().toISOString();
    // Failed and partial bytes stay owned evidence. No success record, cleanup,
    // automatic retry or alternative source can make them usable.
    await writeFile(join(destination, 'download.json'), `${JSON.stringify(record, null, 2)}\n`, {flag: 'wx', mode: 0o600});
  }
}
