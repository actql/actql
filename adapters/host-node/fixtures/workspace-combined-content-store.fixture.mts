import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {dirname, join} from 'node:path';
import type {TestContext} from 'node:test';
import * as moon from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {prepareOrdinaryHostJournal} from '../ordinary-host-journal.mjs';

type Configuration = Readonly<{directory: string; capacityBytes: number; maxObjectBytes: number;
  maxObjects: number; maxContractNodes: number; maxContractDepth: number}>;

export function observeHoldingDirectorySync(t: TestContext, root: string, observe: () => void) {
  interceptContentDirectorySync(t, root, 'physical-holdings', async sync => {
    await sync();
    observe();
  });
}

export function interceptContentDirectorySync(t: TestContext, root: string,
    directory: 'physical-holdings' | 'objects' | 'prepared-custody', run: (sync: () => Promise<void>) => Promise<void>) {
  const path = join(root, 'publication', directory);
  interceptPublicationDirectorySync(t, root, (selected, sync) => selected === path ? run(sync) : sync());
}

export function interceptPublicationDirectorySync(t: TestContext, root: string,
    run: (path: string, sync: () => Promise<void>) => Promise<void>) {
  const publication = join(root, 'publication');
  const open = fs.open;
  const mock = t.mock.method(fs, 'open', async (...[filePath, ...args]: Parameters<typeof open>) => {
    const file = await open(filePath, ...args);
    if (typeof filePath === 'string' && (filePath === publication || dirname(filePath) === publication)) {
      const sync = file.sync.bind(file);
      file.sync = () => run(filePath, sync);
    }
    return file;
  });
  syncBuiltinESMExports();
  t.after(() => {
    mock.mock.restore();
    syncBuiltinESMExports();
  });
}

export function prepareCombinedWorkspacePublication(configuration: Configuration, assertCurrent?: () => void) {
  const root = configuration.directory;
  const journal = prepareOrdinaryHostJournal({host: {}, installation: {root}, generation: {}}, assertCurrent);
  const runtime = moon as unknown as Parameters<typeof journal.openCanonicalValuesInstallation>[1]['moon'];
  return {journal, async openPublisher() {
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      ...configuration, directory: join(root, 'publication'), storeAuthorityCid: undefined,
    }, {profile: 'standard', moon: runtime, principal: 'ordinary-test', observedAt: new Date().toISOString(),
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    return openPublisher();
  }};
}

export async function openCombinedWorkspaceContent(configuration: Configuration,
    {privateEvidence = false, assertCurrent}:
      Readonly<{privateEvidence?: boolean | Uint8Array; assertCurrent?: () => void}> = {}) {
  const {journal, openPublisher} = prepareCombinedWorkspacePublication(configuration, assertCurrent);
  let closed = false;
  async function close() {
    if (closed) return true;
    assert.equal((await journal.closeValuesJournal()).pending, false);
    assert.equal((await journal.close()).pending, false);
    closed = true;
    return true;
  }
  try {
    const publisher = await openPublisher();
    const raw = privateEvidence === true
      ? await publisher.withCheckpointEvidenceKey(({key}) => publisher.bindPrivateEvidence(key))
      : publisher.bindPrivateEvidence(privateEvidence || undefined);
    return {...await raw.capturedContent(), storeAuthorityCid: raw.storeAuthorityCid,
      openEffectCapture: raw.effectCapture,
      withEvidenceKey: publisher.withCheckpointEvidenceKey,
      privateEvidenceWireLimit: publisher.view.privateEvidenceWireLimit,
      publicationCapacitySupports: publisher.view.publicationCapacitySupports,
      putSemantic: raw.putSemantic,
      confirmModelRawCaptureOriginals: raw.confirmModelRawCaptureOriginals,
      prepareModelRawEvidence: raw.prepareModelRawEvidence,
      prepareLookupRawEvidence: raw.prepareLookupRawEvidence,
      confirmLookupRawEvidence: raw.confirmLookupRawEvidence,
      confirmModelRawEvidence: raw.confirmModelRawEvidence,
      status: () => {
        const {bytes, objects} = raw.usage();
        return {closed, storedBytes: Number(bytes), objectCount: Number(objects)};
      }, closeContentStore: raw.close, close};
  } catch (cause) {
    await close();
    throw cause;
  }
}
