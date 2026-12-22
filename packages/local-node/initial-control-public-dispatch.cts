'use strict';

// Registered SDK preparation captures the Node module loader at startup.
// Preloads and loaders can run before that capture. Heap and diagnostic
// options do not run code or change which module images Node selects.
function ordinaryStartup(options: readonly string[]): boolean {
  return options.every(option => option === '--enable-source-maps' || option === '--no-warnings' ||
    /^--max-(?:old|semi)-space-size=[0-9]+$/u.test(option));
}

const environmentOptions = process.env.NODE_OPTIONS?.trim();
const ordinary = ordinaryStartup(process.execArgv) &&
  (!environmentOptions || ordinaryStartup(environmentOptions.split(/\s+/u)));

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
