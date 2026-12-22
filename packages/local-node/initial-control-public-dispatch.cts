'use strict';

// Source maps affect diagnostic locations without changing module selection.
const sourceMaps = '--enable-source-maps';
const environmentOptions = process.env.NODE_OPTIONS;
const ordinary = process.execArgv.every(option => option === sourceMaps) &&
  (environmentOptions === undefined || environmentOptions.trim().split(/\s+/u).every(option => option === sourceMaps));

function prepareOrdinaryModelSdkInstallation(source: unknown) {
  if (!ordinary) {
    throw Object.assign(new Error('InitialControlSdkImageUnavailable'), {code: 'InitialControlSdkImageUnavailable'});
  }
  (require('./adapters/host-node/initial-control-package-custody.cjs') as
    {prepareOrdinaryModelSdkInstallation(source: unknown): void}).prepareOrdinaryModelSdkInstallation(source);
}

module.exports = {prepareOrdinaryModelSdkInstallation};
Object.setPrototypeOf(module.exports, null);
Object.freeze(module.exports);
