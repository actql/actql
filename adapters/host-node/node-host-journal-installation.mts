import {createRequire} from 'node:module';
import {prepareOrdinaryHostJournal, type HostJournalOriginals} from './ordinary-host-journal.mjs';

// Capture the selected preload's original combined Journal preparation port
// while its namespace loads. The preload authenticates the original Host
// before preparation and owns the currentness check it lends to the Journal.
const require = createRequire(import.meta.url);
const explicitStartup = process.execArgv.some(value =>
  value === '@actql/node/selected-infer-startup' || value === '@actql/local-node/selected-infer-startup');
const owner: object = explicitStartup ? require('./infer-trusted-node-preload.cjs') : Object.freeze({});
const apply = Reflect.apply;
const port = Object.getOwnPropertyDescriptor(owner, 'prepareCombinedHostJournal');
const prepareCombined = port !== undefined && Object.hasOwn(port, 'value')
  ? port.value as typeof prepareOrdinaryHostJournal | undefined : undefined;

export async function prepareHostJournalInstallation(originals: HostJournalOriginals) {
  if (!explicitStartup) return prepareOrdinaryHostJournal(originals);
  if (typeof prepareCombined !== 'function') {
    throw Object.assign(new Error('HostJournalPreparationUnavailable'),
      {code: 'HostJournalPreparationUnavailable'});
  }
  return apply(prepareCombined, owner, [originals]);
}
