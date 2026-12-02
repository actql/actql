// Fixture checkouts exercise the real key, archive and `prepare` entry. The
// last tests bind the key to the actual compiler inputs and the workflow use.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { parse } from 'yaml';
import { compilerInputPatterns, emitCacheKey, emitLocations, restoreArchive, saveArchive } from './typescript-emit-cache.mjs';
const repository = fileURLToPath(new URL('../', import.meta.url));
const action = './.github/actions/typescript-emit-cache';
function fixture(t) {
    const root = mkdtempSync(join(tmpdir(), 'actql-ts-emit-cache-'));
    t.after(() => rmSync(root, { recursive: true }));
    const run = (file, args, env = process.env) => {
        const result = spawnSync(file, args, { cwd: root, env, encoding: 'utf8' });
        assert.equal(result.status, 0, result.stdout + result.stderr);
        return result;
    };
    const put = (path, value) => {
        mkdirSync(dirname(join(root, path)), { recursive: true });
        writeFileSync(join(root, path), value);
    };
    const commit = () => {
        run('git', ['add', '-A']);
        run('git', ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgsign=false',
            'commit', '--quiet', '--allow-empty', '-m', 'fixture']);
    };
    run('git', ['init', '--quiet']);
    put('.gitignore', '/scripts/*.mjs\n/scripts/*.d.mts\n/scripts/*.cjs\n/scripts/*.d.cts\n!/scripts/tracked.mjs\n'
        + 'node_modules/\n/build-count\n');
    put('tsconfig.tooling.json', '{"include":["scripts/*.mts"]}\n');
    put('package-lock.json', '{"lockfileVersion":3}\n');
    put('nested/package-lock.json', '{"lockfileVersion":3}\n');
    put('README.md', 'prose\n');
    put('scripts/entry.mts', 'export const entry: number = 1;\n');
    put('scripts/legacy.cts', 'export const legacy: number = 1;\n');
    put('scripts/uncompiled.mts', 'export const template: number = 1;\n');
    put('types/declared.d.mts', 'export declare const declared: number;\n');
    put('scripts/tracked.mts', 'export const tracked: number = 1;\n');
    put('scripts/tracked.mjs', 'export const tracked = 1;\n');
    commit();
    const emit = () => {
        put('scripts/entry.mjs', '#!/usr/bin/env node\nexport const entry = 1;\n');
        chmodSync(join(root, 'scripts/entry.mjs'), 0o755);
        put('scripts/entry.d.mts', 'export declare const entry: number;\n');
        put('scripts/legacy.cjs', 'exports.legacy = 1;\n');
        put('scripts/legacy.d.cts', 'export declare const legacy: number;\n');
        put('scripts/tracked.d.mts', 'export declare const tracked: number;\n');
    };
    return { root, run, put, commit, emit };
}
const outputs = ['scripts/entry.d.mts', 'scripts/entry.mjs', 'scripts/legacy.cjs', 'scripts/legacy.d.cts',
    'scripts/tracked.d.mts'];
function snapshot(root) {
    return outputs.map(path => ({ path, mode: statSync(join(root, path)).mode & 0o777,
        bytes: readFileSync(join(root, path), 'utf8') }));
}
test('the key is the identity of the tracked compiler inputs', t => {
    const f = fixture(t), key = emitCacheKey(f.root);
    assert.match(key, /^[0-9a-f]{64}$/u);
    assert.equal(emitCacheKey(f.root), key);
    f.emit();
    assert.equal(emitCacheKey(f.root), key, 'Ignored emit is not an input');
    f.put('README.md', 'other prose\n');
    f.commit();
    assert.equal(emitCacheKey(f.root), key, 'Prose is not an input');
    const changed = new Set([key]);
    const differs = (reason) => {
        const next = emitCacheKey(f.root);
        assert(!changed.has(next), reason);
        changed.add(next);
    };
    f.put('scripts/entry.mts', 'export const entry: number = 2;\n');
    assert.throws(() => emitCacheKey(f.root), /differ from the Git index/u);
    f.commit();
    differs('A changed module');
    chmodSync(join(f.root, 'scripts/entry.mts'), 0o755);
    f.commit();
    differs('A changed executable mode');
    f.put('types/declared.d.mts', 'export declare const declared: string;\n');
    f.commit();
    differs('A changed declaration');
    f.put('tsconfig.tooling.json', '{"include":["scripts/*.mts","scripts/*.cts"]}\n');
    f.commit();
    differs('Changed compiler configuration');
    f.put('package-lock.json', '{"lockfileVersion":3,"packages":{}}\n');
    f.commit();
    differs('A changed dependency lock');
    f.put('scripts/data.json', '{}\n');
    assert.throws(() => emitCacheKey(f.root), /differ from the Git index/u, 'An untracked input');
    f.commit();
    differs('An added JSON module');
    mkdirSync(join(f.root, 'nested/node_modules'));
    differs('A separately installed dependency tree');
});
test('an archive reproduces emitted bytes and modes and leaves nothing else behind', t => {
    const f = fixture(t), key = emitCacheKey(f.root), archive = join(f.root, 'node_modules/emit.bin');
    assert.deepEqual(emitLocations(f.root), ['scripts/entry.d.mts', 'scripts/entry.mjs', 'scripts/legacy.cjs',
        'scripts/legacy.d.cts', 'scripts/tracked.d.mts', 'scripts/uncompiled.d.mts', 'scripts/uncompiled.mjs']);
    assert.throws(() => saveArchive(f.root, archive, key), /No emitted TypeScript output/u);
    f.emit();
    const original = snapshot(f.root);
    assert.equal(saveArchive(f.root, archive, key), outputs.length);
    for (const path of outputs)
        rmSync(join(f.root, path));
    // Output of a module that these inputs do not compile, and a tracked file.
    f.put('scripts/uncompiled.mjs', 'export const stale = true;\n');
    const previous = process.umask(0o077);
    try {
        assert.equal(restoreArchive(f.root, archive, key), outputs.length);
    }
    finally {
        process.umask(previous);
    }
    assert.deepEqual(snapshot(f.root), original);
    assert.equal(original.find(entry => entry.path === 'scripts/entry.mjs').mode, 0o755);
    assert.equal(existsSync(join(f.root, 'scripts/uncompiled.mjs')), false);
    assert.equal(readFileSync(join(f.root, 'scripts/tracked.mjs'), 'utf8'), 'export const tracked = 1;\n');
    assert.equal(f.run('git', ['status', '--porcelain']).stdout, '');
});
test('an archive for other inputs or with foreign content is refused before any write', t => {
    const f = fixture(t), key = emitCacheKey(f.root), archive = join(f.root, 'node_modules/emit.bin');
    f.emit();
    saveArchive(f.root, archive, key);
    const original = snapshot(f.root), bytes = readFileSync(archive);
    f.put('scripts/entry.mjs', 'export const entry = "current";\n');
    const untouched = () => assert.equal(readFileSync(join(f.root, 'scripts/entry.mjs'), 'utf8'), 'export const entry = "current";\n');
    assert.throws(() => restoreArchive(f.root, archive, '0'.repeat(64)), /other compiler inputs/u);
    untouched();
    writeFileSync(archive, bytes.subarray(0, bytes.length - 1));
    assert.throws(() => restoreArchive(f.root, archive, key), /Truncated/u);
    untouched();
    writeFileSync(archive, Buffer.concat([Buffer.from('other-format\n'), bytes.subarray(bytes.indexOf(10) + 1)]));
    assert.throws(() => restoreArchive(f.root, archive, key), /Unknown TypeScript emit archive format/u);
    untouched();
    for (const path of ['README.md', 'scripts/tracked.mjs', '../outside.mjs', 'scripts/entry.mts']) {
        const body = 'foreign\n';
        writeFileSync(archive, `typescript-emit-archive\n${JSON.stringify({ key,
            entries: [{ path, mode: 0o644, size: body.length }] })}\n${body}`);
        assert.throws(() => restoreArchive(f.root, archive, key), /Unexpected TypeScript emit archive entry/u, path);
        untouched();
    }
    writeFileSync(archive, bytes);
    restoreArchive(f.root, archive, key);
    assert.deepEqual(snapshot(f.root), original);
});
test('prepare compiles once per input state and compiles again whenever reuse is not proven', t => {
    const f = fixture(t), archive = join(f.root, 'node_modules/cache/emit.bin');
    const count = () => existsSync(join(f.root, 'build-count')) ? readFileSync(join(f.root, 'build-count'), 'utf8').length : 0;
    const manifest = JSON.parse(readFileSync(join(repository, 'package.json'), 'utf8'));
    copyFileSync(join(repository, 'scripts/typescript-emit-cache.mts'), join(f.root, 'scripts/typescript-emit-cache.mts'));
    // The fixture build records each run and writes the emit of the fixture.
    f.put('build.cjs', `const {appendFileSync, writeFileSync, chmodSync} = require('node:fs');
appendFileSync('build-count', '.');
const version = require('node:fs').readFileSync('scripts/entry.mts', 'utf8');
writeFileSync('scripts/entry.mjs', '// ' + version);
chmodSync('scripts/entry.mjs', 0o755);
writeFileSync('scripts/entry.d.mts', 'export declare const entry: number;\\n');
`);
    f.put('package.json', JSON.stringify({ name: 'emit-cache-fixture', version: '0.0.0', private: true,
        scripts: { prepare: manifest.scripts.prepare, 'build:typescript': 'node build.cjs' } }));
    f.commit();
    const environment = { ...process.env, npm_config_update_notifier: 'false' };
    const prepare = (env = { ...environment, ACTQL_TYPESCRIPT_EMIT_ARCHIVE: archive }) => f.run('npm', ['run', 'prepare'], env);
    const emitted = () => ({ bytes: readFileSync(join(f.root, 'scripts/entry.mjs'), 'utf8'),
        mode: statSync(join(f.root, 'scripts/entry.mjs')).mode & 0o777 });
    delete environment.ACTQL_TYPESCRIPT_EMIT_ARCHIVE;
    prepare(environment);
    assert.equal(count(), 1, 'Without an archive path prepare is the ordinary build');
    assert.equal(existsSync(archive), false);
    prepare();
    assert.equal(count(), 2, 'A missing archive compiles');
    const built = emitted();
    assert.equal(built.mode, 0o755);
    rmSync(join(f.root, 'scripts/entry.mjs'));
    rmSync(join(f.root, 'scripts/entry.d.mts'));
    prepare();
    assert.equal(count(), 2, 'Identical inputs restore');
    assert.deepEqual(emitted(), built);
    assert(existsSync(join(f.root, 'scripts/entry.d.mts')));
    f.put('scripts/entry.mts', 'export const entry: number = 3;\n');
    prepare();
    assert.equal(count(), 3, 'Inputs that differ from the index compile');
    assert.match(emitted().bytes, /= 3;/u);
    f.commit();
    prepare();
    assert.equal(count(), 4, 'The archive of earlier inputs is not restored');
    assert.match(emitted().bytes, /= 3;/u);
    prepare();
    assert.equal(count(), 4);
    writeFileSync(archive, 'damaged');
    prepare();
    assert.equal(count(), 5, 'A damaged archive compiles');
    prepare();
    assert.equal(count(), 5, 'and is replaced by the compiled emit');
});
test('the key patterns cover every file the compiler reads from this checkout', { timeout: 300_000 }, () => {
    const listed = spawnSync(process.execPath, [join(repository, 'node_modules/typescript/bin/tsc'),
        '--project', 'tsconfig.tooling.json', '--listFilesOnly'], { cwd: repository, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    assert.equal(listed.status, 0, listed.stdout + listed.stderr);
    const inputs = listed.stdout.split('\n').filter(Boolean).map(path => relative(repository, path))
        .filter(path => !path.startsWith('..') && !path.split('/').includes('node_modules'));
    assert(inputs.length > 1000);
    const covered = new Set(spawnSync('git', ['ls-files', '-z', '--', ...compilerInputPatterns], { cwd: repository, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).stdout.split('\0'));
    for (const path of ['tsconfig.tooling.json', 'tsconfig.base.json', 'package.json', 'package-lock.json']) {
        assert(covered.has(path), path);
    }
    assert.deepEqual(inputs.filter(path => !covered.has(path)), []);
});
const read = (path) => parse(readFileSync(join(repository, path), 'utf8'));
test('CI offers the archive to every root installation and never falls back to another key', () => {
    const cache = read('.github/actions/typescript-emit-cache/action.yml');
    const [inputs, store] = cache.runs.steps;
    assert.equal(cache.runs.steps.length, 2);
    assert.match(inputs.run, /typescript-emit-cache\.mts key/u);
    assert.match(store.uses, /^actions\/cache@[0-9a-f]{40}$/u);
    assert.equal(store.if, "steps.inputs.outputs.key != ''");
    assert.deepEqual(Object.keys(store.with).sort(), ['key', 'path']);
    assert(store.with.key.endsWith('${{ steps.inputs.outputs.key }}'));
    assert(store.with.key.includes('${{ runner.os }}') && store.with.key.includes('${{ runner.arch }}'));
    assert(inputs.run.includes('$RUNNER_TEMP/actql-typescript-emit/'));
    assert.equal(store.with.path, '${{ runner.temp }}/actql-typescript-emit');
    const reused = (steps, label, condition) => {
        const installs = steps.flatMap((step, index) => step.run === 'npm ci' ? [index] : []);
        for (const index of installs) {
            assert.equal(steps[index - 1]?.uses, action, `${label}: root installation without the archive`);
            assert.equal(steps[index - 1].if, condition ?? steps[index].if, `${label}: different conditions`);
        }
        return installs.length;
    };
    const toolchain = read('.github/actions/setup-toolchain/action.yml');
    assert.equal(reused(toolchain.runs.steps, 'setup-toolchain', "inputs.reuse-typescript-emit == 'true'"), 1);
    const workflow = read('.github/workflows/ci.yml');
    let installations = 0;
    for (const [name, job] of Object.entries(workflow.jobs))
        installations += reused(job.steps ?? [], name);
    assert(installations >= 10);
    // A release candidate compiles its selected source itself.
    const release = read('.github/workflows/release-candidate.yml');
    const steps = Object.values(release.jobs).flatMap(job => job.steps ?? []);
    assert(!steps.some(step => step.uses === action));
    const setups = steps.filter(step => step.uses === './.github/actions/setup-toolchain');
    assert(setups.length > 0);
    for (const step of setups)
        assert.equal(step.with?.['reuse-typescript-emit'], 'false');
});
