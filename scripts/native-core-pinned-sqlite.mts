import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {execFileSync, type ExecFileSyncOptionsWithStringEncoding} from 'node:child_process';
import {existsSync, readFileSync, realpathSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {parseCommands} from './verification-actions.mjs';

type Original = {path: string; bytes: number; sha256: string};
export type PinnedSqlite = {gitlink: string; library: Original; header: Original};

export const pinnedSqliteStub = '.mooncakes/mizchi/sqlite/stub.c';
export const pinnedSqliteArchive = 'mizchi/sqlite/libsqlite.a';

export function pinnedSqliteMember(sqlite: PinnedSqlite | undefined, name: 'library' | 'header') {
  const member = sqlite?.[name];
  assert(member, 'The original pinned SQLite static build is required');
  const data = readFileSync(member.path);
  assert.equal(data.length, member.bytes, 'Original native SQLite input changed');
  assert.equal(createHash('sha256').update(data).digest('hex'), member.sha256,
    'Original native SQLite input changed');
  return member.path;
}

export const withoutSystemSqlite = (args: readonly string[]) => args.filter(value => value !== '-lsqlite3');

export function withPinnedSqliteLibrary(sqlite: PinnedSqlite | undefined, args: readonly string[]) {
  return [...withoutSystemSqlite(args), pinnedSqliteMember(sqlite, 'library')];
}

export function preparePinnedSqlite(repository: string, destination: string, compiler: string,
  archiver: string, archive: string, {
    env = process.env, platform = process.platform, execute = execFileSync,
  }: {env?: NodeJS.ProcessEnv; platform?: NodeJS.Platform;
      execute?: (command: string, args: readonly string[], options: ExecFileSyncOptionsWithStringEncoding) => string} = {}) {
  const options = {cwd: repository, env, encoding: 'utf8' as const};
  const sdk = platform === 'darwin' ? realpathSync(execute('xcrun', ['--sdk', 'macosx', '--show-sdk-path'],
    {...options, timeout: 5000}).trim()) : undefined;
  const prepared = JSON.parse(execute('python3',
    [join(repository, 'scripts/pinned_sqlite_dependency.py'), 'native-archive',
      '--archive', realpathSync(archive), '--destination', destination,
      '--clang', realpathSync(compiler), '--archiver', realpathSync(archiver),
      ...(sdk ? ['--sdk', sdk] : [])], {...options, timeout: 120000})) as PinnedSqlite;
  const expectedGitlink = execute('git',
    ['rev-parse', 'HEAD:packages/sqlite-binding/vendor/sqlite'], {...options, timeout: 5000}).trim();
  assert.equal(prepared.gitlink, expectedGitlink, 'Native binding requires the original SQLite Git link');
  return prepared;
}

export function ordinaryPinnedSqliteArguments(repository: string, args: readonly string[],
  sqlite: PinnedSqlite | undefined) {
  if (args.includes('-c')) {
    return args.some(value => resolve(repository, value) === join(repository, pinnedSqliteStub))
      ? ['-I' + dirname(pinnedSqliteMember(sqlite, 'header')), ...args] : args;
  }
  const output = args[args.indexOf('-o') + 1];
  if (!args.includes('-o') || !output) return args;
  const profile = /^(.*\/native\/(?:debug|release)\/test)\/.+\.(?:internal|whitebox|blackbox)_test\.exe$/u
    .exec(resolve(repository, output))?.[1] ??
    /^(.*\/native\/release\/build)\/actql\/actql\/cmd\/native_client\/native_client\.exe$/u
      .exec(resolve(repository, output))?.[1];
  if (!profile || !args.some(value => resolve(repository, value) === join(profile, pinnedSqliteArchive))) return args;
  return withPinnedSqliteLibrary(sqlite, args);
}

export function ordinaryNativeSqlitePreparation(repository: string, scratch: string, args: readonly string[],
  env: NodeJS.ProcessEnv, workspace = repository, action: 'test' | 'build' = 'test') {
  const stub = join(workspace, pinnedSqliteStub);
  if (!existsSync(stub)) return;
  const options = {cwd: workspace, env, encoding: 'utf8' as const};
  const plan = execFileSync('moon', [action, '--target', 'native', ...args, '--dry-run'],
    {...options, timeout: 60000, maxBuffer: 16 * 1024 ** 2});
  const compilesStub = plan.split('\n').some(line => line.includes(pinnedSqliteStub) &&
    parseCommands(line).commands.some(({argv}) => argv.includes('-c') &&
      argv.some(value => resolve(workspace, value) === stub)));
  if (!compilesStub) return;
  assert(env.MOON_CC === undefined, 'The ordinary SQLite link requires the original Native Core C compiler profile');
  const compiler = execFileSync('/bin/sh', ['-c', 'command -v cc'], {...options, timeout: 5000}).trim();
  let archive = env.ACTQL_NATIVE_CLI_SQLITE_ARCHIVE;
  if (archive === undefined) {
    const recipe = JSON.parse(readFileSync(join(repository,
      'packages/python-local-runtime/native/sqlite-component/source.json'), 'utf8')) as {
      upstream: {url: string; bytes: number};
    };
    archive = join(scratch, 'sqlite-original.zip');
    execFileSync('curl', ['--fail', '--silent', '--show-error', '--location',
      '--max-filesize', String(recipe.upstream.bytes), '--output', archive, recipe.upstream.url],
    {...options, timeout: 60000});
  }
  const sqlite = preparePinnedSqlite(repository, scratch, compiler, join(dirname(compiler), 'ar'), archive, {env});
  const receipt = join(scratch, 'pinned-sqlite-link.json');
  writeFileSync(receipt, JSON.stringify(sqlite) + '\n', {flag: 'wx'});
  return receipt;
}
