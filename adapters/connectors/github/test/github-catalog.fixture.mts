import {sourceCatalogData} from '../../../../scripts/fixtures/assert-row-source-declaration.mjs';
import type {FixtureSourceDeclaration} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {githubRegistration} from './github-publication.fixture.mjs';

const provider: {installedHttpSourcePublicationDefinition(): string} = await import(new URL(
  '../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href);
const definition = JSON.parse(provider.installedHttpSourcePublicationDefinition()) as {views: string};

export function githubSourceCatalog(connectorId: string, expectedCatalogCid: string,
  views = definition.views) {
  const {registration, revision} = githubRegistration;
  const wire = sourceCatalogData(connectorId, registration, revision, views, expectedCatalogCid);
  return JSON.parse(wire) as FixtureSourceDeclaration & Readonly<{catalog_cid: string}>;
}
