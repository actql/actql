import {openSharedProjectPublication} from './shared-local-host.mjs';
import type {RestConnectorOptions} from './index.js';

export type ProjectSourcePublicationOptions = Readonly<{
  directory?: string;
  projectDirectory: string;
  decodePage?: RestConnectorOptions['decodePage'];
  signal?: AbortSignal;
}>;

/** Adopt the original Project connection definitions and return their checked Source publication. */
export async function publishProjectSource({
  directory, projectDirectory, decodePage, signal,
}: ProjectSourcePublicationOptions) {
  const current = () => signal?.throwIfAborted();
  current();
  const host = await openSharedProjectPublication({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, restConnectors: {projectDirectory, decodePage}}}, current);
  return host.publishProjectSource(current);
}
