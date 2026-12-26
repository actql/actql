import {readFile} from 'node:fs/promises';
import {checked} from '../../../host-common/runtime-result.mjs';
import type {FixtureSourceDeclaration} from '../../../../scripts/fixtures/declared-source-environment.mjs';

export type GitHubDeclarationRuntime = Readonly<{
  clientProgramRowSourceRestoreRelationDeclaration(connectorId: string, registration: string,
    revision: string, views: string, expectedCatalogCid: string | undefined): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
}>;
type GitHubDeclarationCodec = Readonly<{installedHttpSourcePublicationDefinition(): string}>;

export const INSTALLED_GITHUB_SITE_VERSION = 'actql-installed-github-site/0.1';
export const INSTALLED_GITHUB_SOURCE_VERSION = 'actql-installed-github-source/0.1';
export const githubRegistration = Object.freeze({registration: 'github', revision: 'github/0.1'});
export const githubReadFixtureConnectorId = 'gh-hello';

export async function githubReadFixtureDeclaration() {
  const wire = await readFile(new URL('./github-read-declaration.fixture.json', import.meta.url), 'utf8');
  return JSON.parse(wire) as FixtureSourceDeclaration & Readonly<{catalog_cid: string}>;
}

export function githubSourceFixtureLimits(maxRequests = 4) {
  return {maxResponseBytes: 65_536, maxTotalResponseBytes: 262_144,
    maxNodes: 4_096, maxDepth: 32, maxRows: 3, maxPages: 3, maxRequests,
    perPage: 1, maxRequestBytes: 16_384,
    maxCursorBytes: 3_072, maxIdentityBytes: 65_536, maxTargetBytes: 1_024,
    maxValueNodes: 4_096, maxValueTextBytes: 65_536,
    maxRowsWireBytes: 65_536, maxRowsWireNodes: 4_096, maxRowsWireDepth: 32,
    maxDeclarationBytes: 12_288, maxDeclarationNodes: 16_384, maxSecretBytes: 128, maxCaBytes: 16_384};
}
export type GitHubPublication = Readonly<{
  version: 'actql-github-publication/0.1'; apiOrigin: string; owner: string; repo: string;
  repository: Readonly<{id: number; node_id: string}>;
  catalogCid: string; connectorId: string;
}>;

export type GitHubEffectPublication = GitHubPublication & Readonly<{
  mappings: readonly Readonly<{
    resource: string; kind: 'create'; target: string; mappingRef: string; mappingCid: string;
  }>[];
}>;

export function restoreGitHubDeclaration(moon: GitHubDeclarationRuntime, provider: unknown,
  connectorId: string, expectedCatalogCid?: string) {
  const codec = provider as GitHubDeclarationCodec;
  const {views} = JSON.parse(codec.installedHttpSourcePublicationDefinition()) as {views: string};
  const declaration = checked(moon.clientProgramRowSourceRestoreRelationDeclaration(
    connectorId, githubRegistration.registration, githubRegistration.revision, views, expectedCatalogCid));
  const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration)) as
    FixtureSourceDeclaration & Readonly<{catalog_cid: string}>;
  return {declaration, declared};
}
