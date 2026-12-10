import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {existsSync, mkdtempSync, realpathSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';

const root = fileURLToPath(new URL('../', import.meta.url));

test('actual HTTP loader separates absent TLS from unknown or advertised TLS debt', async t => {
  assert(process.env.MOON_HOME, 'The pinned MoonBit runtime is required');
  const scratch = mkdtempSync(join(realpathSync(tmpdir()), 'actql-http-lifetime-'));
  t.after(() => rmSync(scratch, {recursive: true}));
  const executable = join(scratch, 'diagnostic');
  const scopedExecutable = join(scratch, 'scoped-diagnostic');
  const commandHeaders = join(root, 'src/platform_native/host_bootstrap');
  function compile(args: readonly string[]) {
    const result = spawnSync('cc', ['-std=c11', '-O0', '-Wall', '-Wextra', '-Werror', ...args],
      {cwd: root, encoding: 'utf8', timeout: 30_000});
    assert.equal(result.status, 0, `${result.error ?? ''}\n${result.stdout}\n${result.stderr}`);
  }
  const loaderInputs = ['-Wno-unused-parameter', '-pthread', '-DACTQL_HTTP_LIFETIME_TEST',
    '-I', join(process.env.MOON_HOME, 'include'),
    join(root, 'scripts/fixtures/native-http-library-lifetime.c'),
    join(root, 'src/platform_native/filesystem/filesystem_stub.c'),
    join(process.env.MOON_HOME, 'lib/runtime/runtime.c'),
    ...(process.platform === 'linux' ? ['-ldl', '-lm'] : [])];
  compile([...loaderInputs, '-o', executable]);
  const sqliteHeaders = process.env.ACTQL_TEST_SQLITE_HEADER_DIR;
  const sqliteComponent = process.env.ACTQL_TEST_NATIVE_SQLITE_COMMAND_COMPONENT;
  const cryptoComponent = process.env.ACTQL_TEST_NATIVE_CRYPTO_COMMAND_COMPONENT;
  if (sqliteComponent !== undefined) {
    assert(sqliteHeaders !== undefined && existsSync(join(sqliteHeaders, 'sqlite3.h')),
      'The prepared SQLite component requires its original header');
    assert(existsSync(sqliteComponent), 'The prepared SQLite component is required');
  }
  if (cryptoComponent !== undefined) assert(existsSync(cryptoComponent), 'The prepared Crypto component is required');
  const sqliteInputs: string[] = [];
  if (sqliteHeaders !== undefined) {
    const sqliteObject = join(scratch, 'sqlite.o');
    const sqliteCustody = '-DACTQL_SQLITE_NATIVE_READ_CUSTODY';
    compile(['-Wno-unused-parameter', '-D_GNU_SOURCE', '-DACTQL_SCOPED_READ_ALLOCATOR', sqliteCustody,
      '-I', join(process.env.MOON_HOME, 'include'), '-I', sqliteHeaders,
      '-c', join(root, 'src/platform_native/sqlite/sqlite_stub.c'), '-o', sqliteObject]);
    sqliteInputs.push(sqliteCustody, sqliteObject);
  }
  compile([...loaderInputs, '-DACTQL_HTTP_SCOPED_LIFETIME_TEST', '-I', commandHeaders,
    '-DACTQL_SCOPED_READ_ALLOCATOR', '-DACTQL_FILE_NATIVE_READ_CUSTODY', '-DACTQL_CRYPTO_NATIVE_READ_CUSTODY',
    ...(process.platform === 'darwin' ? ['-Wl,-exported_symbol,_actql_native_read_is_current'] : ['-rdynamic']),
    '-I', scratch, join(root, 'src/platform_native/signature/signature_stub.c'), ...sqliteInputs,
    '-o', scopedExecutable]);
  const titles = new Map([
    ['scoped-original-read', sqliteComponent !== undefined && cryptoComponent !== undefined
      ? 'Prepared SQLite and Crypto reject a foreign Read and return their original heap charges after close'
      : 'HTTP Library and Client reject a foreign Read and keep the original until TLS ACK'],
    ['tls-ack-retry', 'checked HTTP Library close holds its original TLS image until its ACK'],
    ['inflight', 'HTTP client refuses a second request while the original request is active'],
  ]);
  let cases = 0;
  await t.test('Native File rejects a foreign process and Read scope and retains the Read until its close ACK', () => {
    const result = spawnSync(scopedExecutable, [scratch, 'file-original-read'],
      {cwd: root, encoding: 'utf8', timeout: 10_000});
    assert.equal(result.status, 0, `${result.error ?? ''}\n${result.stdout}\n${result.stderr}`);
    assert.equal(result.stdout.trim(), 'PASS file-original-read');
    cases++;
  });
  for (const [variant, definitions, modes] of [
    ['no-ssl', [], ['no-ssl', 'ready-child', 'failed-child', 'foreign-process', 'lost-release']],
    ['ssl', ['-DACTQL_HTTP_SSL_CAPABILITY'], ['ssl-pending', 'inflight']],
    ['tls-ack', ['-DACTQL_HTTP_SSL_CAPABILITY', '-DACTQL_HTTP_TLS_ACK_FIXTURE'], ['tls-ack-retry', 'scoped-original-read']],
    ['unknown', ['-DACTQL_HTTP_UNKNOWN_VERSION_INFO'], ['unknown-pending']],
    ['missing-info', ['-DACTQL_HTTP_OMIT_VERSION_INFO'], ['unknown-pending']],
    ['failed-load', ['-DACTQL_HTTP_OMIT_PERFORM'], ['foreign-failed-finalizer', 'concurrent-failed-load']],
  ] as const) {
    const module = join(scratch, `${variant}.${process.platform === 'darwin' ? 'dylib' : 'so'}`);
    compile([...(process.platform === 'darwin' ? ['-dynamiclib'] : ['-shared', '-fPIC']),
      ...definitions, join(root, 'scripts/fixtures/native-http-lifetime-library.c'), '-o', module]);
    for (const mode of modes) {
      const name = titles.get(mode) ?? `${variant}/${mode}`;
      await t.test(name, () => {
        const program = mode === 'scoped-original-read' ? scopedExecutable : executable;
        const result = spawnSync(program, [module, mode], {cwd: root,
          encoding: 'utf8', timeout: 10_000});
        assert.equal(result.status, 0, `${variant}/${mode}: ${result.error ?? ''}\n${result.stderr}`);
        assert.match(result.stdout, /^PASS /u);
        cases++;
      });
    }
  }
  assert.equal(cases, 14);
  console.log(JSON.stringify({cases, physical_requests: 0, public_acceptance: false}));
});
