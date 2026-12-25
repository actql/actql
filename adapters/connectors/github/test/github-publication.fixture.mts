import {registeredHttpPublicationDefinition, restoreHttpSourcePublicationDeclaration,
  type HttpPublicationRuntime} from '../../../host-node/installed-source-publication.mjs';

export const INSTALLED_GITHUB_SITE_VERSION = 'actql-installed-github-site/0.1';
export const INSTALLED_GITHUB_SOURCE_VERSION = 'actql-installed-github-source/0.1';
export const githubRegistration = Object.freeze({registration: 'github', revision: 'github/0.1'});
export type {GitHubRepositoryPublication as GitHubPublication} from '../host/github-effect-ports.mjs';

export function restoreGitHubDeclaration(moon: HttpPublicationRuntime, provider: unknown,
  connectorId: string, expectedCatalogCid?: string) {
  return restoreHttpSourcePublicationDeclaration(moon, githubRegistration,
    connectorId, registeredHttpPublicationDefinition(provider).views, expectedCatalogCid);
}
