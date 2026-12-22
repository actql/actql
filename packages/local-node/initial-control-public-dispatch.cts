'use strict';

const ordinary = process.execArgv.length === 0 && process.env.NODE_OPTIONS === undefined;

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
