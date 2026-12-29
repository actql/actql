const {spawnSync: nativeSpawn} = require('node:child_process');
const {readFileSync} = require('node:fs');
const {createHash} = require('node:crypto');
const {basename, join} = require('node:path');
const {syncBuiltinESMExports} = require('node:module');

if (basename(process.argv[1] ?? '') === 'actql.mjs' && process.argv.includes('run')) {
  const childProcess = require('node:child_process');
  childProcess.spawnSync = function (executable, args, options) {
    if (basename(executable) !== 'actql-native-client') return nativeSpawn(executable, args, options);
    const sha256 = createHash('sha256').update(readFileSync(executable)).digest('hex');
    if (sha256 !== 'd3e96a1861e46dc3ab7378f0d2c6a3ea546d643cc1e6cc92ddb5d7c58db1c955') {
      throw new Error('Wrong CLI original for diagnostic offsets');
    }
    return nativeSpawn('gdb', ['-nx', '--batch-silent', '--return-child-result',
      '-iex', 'set auto-load off', '-ex', 'set disable-randomization off',
      '-ex', 'set startup-with-shell off', '-ex', 'starti',
      '-ex', 'source ' + join(__dirname, 'native-probe.py'),
      '-ex', 'continue', '--args', executable, ...args], options);
  };
  syncBuiltinESMExports();
}
