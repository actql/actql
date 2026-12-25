import {readFile} from 'node:fs/promises';
import {isAbsolute} from 'node:path';
import {rowSourceMapping} from '../../../host-node/installed-row-source.mjs';
import {publishHttpSourceDeclaration} from '../../../host-node/installed-source-publication.mjs';

export type GitHubRepositoryPublication = Readonly<{
  version: 'actql-github-publication/0.1'; apiOrigin: string; owner: string; repo: string;
  repository: Readonly<{id: number; node_id: string}>;
  catalogCid: string; connectorId: string;
}>;

type SourcePublish = Parameters<typeof publishHttpSourceDeclaration>[1];
type Common = SourcePublish['moon'] & Parameters<typeof rowSourceMapping>[0];
type PublishOptions = Omit<SourcePublish, 'moon'> & Readonly<{moon: Common}>;
type Field = Readonly<{target: string; field: string; null_behavior: string}>;
type Write = Readonly<{resource: string; sources: readonly Field[]}>;
type Profile = Parameters<typeof publishHttpSourceDeclaration>[0] & Readonly<{writes: readonly Write[]}>;
type Registration = Readonly<{registration: string; revision: string}>;
type Read = (path: string, options: Readonly<{maxBytes: number}>) => unknown;
type EffectProfileCodec = Readonly<{
  githubCheckEffectProfile(profile: unknown, isAbsolute: (path: string) => boolean): Profile;
}>;

const writesUrl = new URL('../../../../src/connectors/github/writes.json',
  import.meta.url);
// The parts of this installation's identity: the Host profile with its
// account configuration as a document, the Site profile and the publication.
async function identityParts(checked: Profile, read: Read) {
  return [
    {...checked, accountConfigurationWire: JSON.parse(checked.accountConfigurationWire)},
    await read(checked.siteProfilePath, {maxBytes: 1024 * 1024}),
    await read(checked.publicationPath, {maxBytes: 1024 * 1024}),
  ];
}

// The explicit publication step: bind the repository exactly as the GitHub
// source does, and report the Mappings a Program targets.
async function publish(checked: Profile, options: PublishOptions) {
  const {publication, declaration} = await publishHttpSourceDeclaration<GitHubRepositoryPublication>(checked, options);
  const writes = await readFile(writesUrl, 'utf8');
  const mappings = checked.writes.map(write =>
    rowSourceMapping(options.moon, declaration, writes, write.resource, write.sources));
  return Object.freeze({...publication,
    mappings: Object.freeze(mappings.map(mapping => Object.freeze({
      resource: mapping.target.split('/').at(-1), kind: 'create',
      target: mapping.target, mappingRef: mapping.mappingRef,
      mappingCid: mapping.mappingCid})))});
}

export function bindEffect(provider: EffectProfileCodec, _registration: Registration) {
  const check = (profile: unknown) => provider.githubCheckEffectProfile(profile, isAbsolute);
  return Object.freeze({check,
    identityParts: (profile: unknown, read: Read) => identityParts(check(profile), read),
    publish: (profile: Profile, options: PublishOptions) => publish(check(profile), options),
  });
}
