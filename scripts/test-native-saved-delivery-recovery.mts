import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {copyFile, readFile, realpath} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {basename, dirname, join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {admitInstalledLocalRuntime, localRuntimeHash} from '../packages/native-cli/lib/local-runtime.mjs';
import {projectInitialAdoptionArguments, scaffoldProject} from '../packages/native-cli/lib/project-scaffold.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';

type RuntimeMetadata = Parameters<typeof admitInstalledLocalRuntime>[0]['metadata'];
type BuildCommand = [string, ...string[]];

const repository = fileURLToPath(new URL('../', import.meta.url));
const [artifactPath] = process.argv.slice(2);
assert(artifactPath, 'Select the ordinary Native Local producer artifact');
const artifact = await realpath(artifactPath);
const {revision: sourceSha, clean} = checkoutState(repository);
assert(clean, 'Use the same clean source as the ordinary Native producer');
const {sourceSha: builtSource, platform, localRuntime, binarySha256} =
  JSON.parse(await readFile(join(artifact, 'artifact.json'), 'utf8')) as
    {sourceSha: string; platform: string; localRuntime: RuntimeMetadata; binarySha256: string};
assert.equal(builtSource, sourceSha);
const producer = join(artifact, 'native-producer');
const {source, entry, moon_build_exit, executable} =
  JSON.parse(await readFile(join(producer, 'build.json'), 'utf8')) as
    {source: string; entry: string; moon_build_exit: number; executable: {path: string; sha256: string}};
assert.equal(source, sourceSha);
assert.equal(entry, 'src/cmd/native_client');
assert.equal(moon_build_exit, 0);
assert.equal(executable.sha256, binarySha256);
assert.equal(executable.path, join(producer, 'emission/native/release/build/cmd/native_client/native_client.exe'));
assert.equal(localRuntimeHash(await readFile(executable.path)), binarySha256);
admitInstalledLocalRuntime({root: artifact, metadata: localRuntime,
  expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256}});

const scratch = await createOwnedScratch({parent: await realpath(tmpdir()),
  prefix: 'actql-native-saved-delivery-', label: 'Native saved delivery recovery'});
const commands = JSON.parse(await readFile(join(producer, 'commands.json'), 'utf8')) as BuildCommand[];
const output = (command: BuildCommand) => command.includes('-o') ? command[command.indexOf('-o') + 1] : undefined;
const finalLinks = commands.filter(command => output(command) === executable.path);
assert.equal(finalLinks.length, 1, 'Select the original Native CLI link command');
const link = finalLinks[0].slice() as BuildCommand;
const compiler = link[0];
const runTool = (command: string, args: readonly string[]) =>
  execFileSync(command, args, {cwd: repository, stdio: ['ignore', 'pipe', 'pipe'], timeout: 120_000});
const binary = join(scratch.path, 'native-saved-delivery-test');
link[link.indexOf('-o') + 1] = binary;

// Copy the two affected archives before relinking. The ordinary release
// executable, archives, and selected runtime members stay sealed and intact.
for (const [unit, replacements] of [
  ['sqlite', [
    ['actql_native_sqlite_database_commit', 'recovery_real_commit'],
    ['actql_native_sqlite_lookup_start', 'recovery_real_lookup_start'],
    ['actql_native_sqlite_lookup_stop', 'recovery_real_lookup_stop'],
    ['actql_native_sqlite_database_insert_with_body_extent', 'recovery_real_insert'],
    ['actql_native_sqlite_database_fence_original_store', 'recovery_real_fence'],
    ['actql_native_sqlite_record_cursor_open', 'recovery_real_cursor_open'],
    ['actql_native_sqlite_record_cursor_bind_text', 'recovery_real_cursor_bind'],
    ['actql_native_sqlite_record_cursor_integer', 'recovery_real_cursor_column'],
    ['actql_native_sqlite_record_cursor_copy', 'recovery_real_cursor_copy'],
    ['actql_native_sqlite_record_cursor_finish', 'recovery_real_cursor_finish'],
  ]],
  ['filesystem', [
    ['actql_native_filesystem_create_writer', 'recovery_real_writer'],
    ['actql_native_filesystem_write_staging_once', 'recovery_real_write'],
  ]],
] as const) {
  const selected = commands.filter(command => command.includes('-c') &&
    command.some(arg => resolve(repository, arg) === join(repository, `src/platform_native/${unit}/${unit}_stub.c`)));
  assert.equal(selected.length, 1, `Select the ordinary ${unit} compiler arguments`);
  const [cc, ...args] = selected[0];
  const originalObject = output(selected[0])!;
  const archive = join(dirname(originalObject), `lib${unit}.a`);
  assert(link.includes(archive), `Select the original ${unit} archive in the CLI link`);
  const testArchive = join(scratch.path, basename(archive));
  await copyFile(archive, testArchive);
  runTool('ar', ['-d', testArchive, basename(originalObject)]);
  const object = join(scratch.path, basename(originalObject));
  args[args.indexOf('-o') + 1] = object;
  runTool(cc, [...args, ...replacements.map(([from, to]) => `-D${from}=${to}`)]);
  link.splice(link.indexOf(archive), 1, object, testArchive);
}
const observation = join(scratch.path, 'saved-delivery-observation.o');
runTool(compiler, ['-std=c11', '-Wall', '-Wextra', '-Werror', '-c',
  join(repository, 'scripts/fixtures/native-saved-delivery-recovery.c'), '-o', observation]);
runTool(compiler, [...link.slice(1), observation]);

const environment = {PATH: '/usr/bin:/bin', LANG: 'C', HOME: scratch.path,
  ACTQL_NATIVE_LOCAL_RUNTIME: JSON.stringify({root: artifact, sourceSha, platform, manifestSha256: localRuntime.sha256})};
type Mode = 'recover' | 'foreign';
function cli(project: string, args: readonly string[], fault?: Mode) {
  const result = spawnSync(binary, args, {cwd: project, encoding: 'utf8', timeout: 30_000, env: fault === undefined
    ? environment : {...environment, ACTQL_TEST_SAVED_DELIVERY_FILE: join(project, 'saved.jsonl'),
      ACTQL_TEST_SAVED_DELIVERY_MODE: fault}});
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.equal(result.status, fault === 'foreign' ? 1 : 0, result.stderr);
  return result;
}

let passed = 0;
for (const [mode, title] of [
  ['recover', 'Native CLI recovers the original saved delivery without another COMMIT or body output'],
  ['foreign', 'Native CLI keeps CommitUnknown and returns no receipt for a different terminal row'],
] as const) {
  await test(title, async () => {
    const project = scaffoldProject(join(scratch.path, mode));
    cli(project.directory, projectInitialAdoptionArguments(project));
    await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(project.directory, 'values.json'));
    const submitted = JSON.parse(cli(project.directory, ['run', 'values.json', '--format', 'json', '--json']).stdout);
    assert.equal(submitted.status, 'succeeded');
    const result = cli(project.directory, ['result', submitted.run_id, '--result', 'answer', '--format', 'jsonl',
      '--output', 'saved.jsonl', '--receipt', 'receipt.json', '--json'], mode);
    const report = JSON.parse(result.stdout);
    const events = [...result.stderr.matchAll(/^ACTQL_TEST_SAVED_DELIVERY (\S+) (-?\d+)$/gmu)];
    const observations = (name: string) => events.filter(event => event[1] === name).map(event => Number(event[2]));
    const body = await readFile(join(project.directory, 'saved.jsonl'));
    assert.equal(body.toString(), '{"id":1}\n{"id":2}\n');
    assert.deepEqual(observations('writer'), [1]);
    assert.equal(observations('body-bytes').reduce((total, length) => total + length, 0), body.length);
    assert.deepEqual(observations('commit'), [-3], 'The only terminal COMMIT lost its response');
    assert.deepEqual(observations('lookup-start'), [-1, 0], 'The original read was retried after the first lookup failed');
    assert.equal(report.run.run_id, submitted.run_id);
    assert.equal(report.run.status, 'succeeded');
    assert.equal(report.deliveries.length, 1);
    const [delivery] = report.deliveries;

    using database = new DatabaseSync(join(project.stateDirectory, 'state/client.sqlite3'), {readOnly: true});
    const rows = database.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'delivery_record_head'").all();
    assert.equal(rows.length, 1);
    assert.equal(rows[0].revision, 1);
    assert(typeof rows[0].body === 'string' || rows[0].body instanceof Uint8Array);
    const original = JSON.parse(Buffer.from(rows[0].body).toString());
    assert.equal(original.state, 'succeeded');
    if (mode === 'recover') {
      assert.deepEqual(observations('foreign-revision'), []);
      assert.equal(report.delivery_status, 'delivered');
      assert.equal(delivery.status, 'delivered');
      assert.equal(delivery.receipt.result_delivery_receipt_cid, original.result_delivery_receipt_cid);
      assert.equal(delivery.receipt.delivered_sha256, localRuntimeHash(body));
      assert.deepEqual(JSON.parse(await readFile(join(project.directory, 'receipt.json'), 'utf8')), delivery.receipt);
    } else {
      assert.deepEqual(observations('foreign-revision'), [2]);
      assert.equal(report.delivery_status, 'pending');
      assert.equal(delivery.status, 'pending');
      assert.equal(delivery.error.code, 'LocalResultDeliveryUnconfirmed');
      assert.match(delivery.error.message, /^LocalReadConfirmationUnknown attempt-id=.* lookup=delivery-attempt$/u);
      assert.equal(delivery.receipt, undefined);
      await assert.rejects(readFile(join(project.directory, 'receipt.json')), {code: 'ENOENT'});
    }
    passed++;
  });
}
for (const [mode, title] of [
  ['before', 'Native CLI keeps publication unresolved when COMMIT never ran'],
  ['after', 'Native CLI compares the original publication on the fenced connection without returning a Run state ACK'],
] as const) {
  await test(title, async () => {
    const project = scaffoldProject(join(scratch.path, `publication-${mode}`));
    cli(project.directory, projectInitialAdoptionArguments(project));
    await copyFile(join(repository, 'packages/sdk/fixtures/values.json'), join(project.directory, 'values.json'));
    const result = spawnSync(binary, ['run', 'values.json', '--format', 'json', '--json'], {
      cwd: project.directory, encoding: 'utf8', timeout: 30_000,
      env: {...environment, ACTQL_TEST_PUBLICATION_COMMIT: mode},
    });
    assert.ifError(result.error);
    assert.equal(result.signal, null);
    assert.equal(result.status, 1, result.stderr);
    assert.equal(result.stdout, '');
    assert.match(result.stderr, /LocalPublicationNeedsReconciliation/u);
    const physical = [...result.stderr.matchAll(/^ACTQL_TEST_SAVED_DELIVERY publication-(\S+) (-?\d+)$/gmu)]
      .map(([, step, reply]) => [step, Number(reply)]);
    assert.deepEqual(physical, mode === 'before'
      ? [['insert', 0], ['commit', -5], ['fence', 1]]
      : [['insert', 0], ['commit', -3], ['fence', 1], ['lookup-start', 0],
        ['result', 0], ['head', 0], ['lookup-stop', 0]]);
    using database = new DatabaseSync(join(project.stateDirectory, 'state/client.sqlite3'), {readOnly: true});
    const rows = database.prepare("SELECT namespace, revision FROM actql_records WHERE namespace IN ('committed_result', 'public_index') ORDER BY namespace").all();
    assert.deepEqual(rows.map(({namespace, revision}) => [namespace, revision]), mode === 'before'
      ? [] : [['committed_result', 0], ['public_index', 0]]);
    passed++;
  });
}
if (passed === 4) scratch.passed();
