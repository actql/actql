import {execFileSync} from 'node:child_process';
import {join, resolve, sep} from 'node:path';

const schemaReplyLossPackages = ['src/platform_native/remote_journal', 'src/platform_native/runtime_bundle'];

export function selectsNativeSchemaReplyLossFixture(repository: string, inputs: readonly string[]) {
  return schemaReplyLossPackages.some(packagePath => {
    const owner = resolve(repository, packagePath);
    return inputs.some(input => {
      const selected = resolve(repository, input);
      return selected === owner || selected.startsWith(owner + sep) || owner.startsWith(selected + sep);
    });
  });
}

export function nativeSchemaReplyLossFixture(repository: string, directory: string) {
  const darwin = process.platform === 'darwin';
  const library = join(directory, darwin ? 'schema-reply-loss.dylib' : 'schema-reply-loss.so');
  const linkedSQLite = darwin ? ['-dynamiclib', '-Wl,-reexport-lsqlite3'] :
    ['-shared', '-fPIC', '-Wl,--no-as-needed', '-l:libsqlite3.so.0', '-ldl'];
  execFileSync('cc', ['-std=c11', '-O2', '-Wall', '-Wextra', '-Werror',
    join(repository, 'scripts/fixtures/native-schema-reply-loss.c'), ...linkedSQLite,
    '-o', library], {stdio: 'inherit'});
  return {ACTQL_TEST_NATIVE_SCHEMA_REPLY_LOSS_LIBRARY: library};
}
