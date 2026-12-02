// Reuse one in-place TypeScript emit across CI jobs that have identical
// compiler inputs. The key is the exact Git identity of every tracked compiler
// input; the archive holds only the emitted files with their modes. A restore
// that cannot be proven to belong to the checkout compiles instead.
//
// This entry runs before any emit exists (`node --experimental-strip-types`),
// so it uses erasable syntax and Node built-ins only.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { chmodSync, closeSync, existsSync, lstatSync, mkdirSync, openSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync, writeSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
const format = 'typescript-emit-archive';
// Every file the compiler can read from the checkout: sources, declarations,
// JSON modules, package manifests, compiler configuration and the dependency
// lock that fixes the compiler and the installed declarations.
export const compilerInputPatterns = Object.freeze(['*.mts', '*.cts', '*.ts', '*.json']);
function git(root, args) {
    const result = spawnSync('git', args, { cwd: root, maxBuffer: 256 * 1024 * 1024 });
    if (result.error)
        throw result.error;
    if (result.status !== 0)
        throw new Error(`git ${args[0]} failed: ${result.stderr.toString('utf8').trim()}`);
    return result.stdout;
}
function records(output) {
    return output.toString('utf8').split('\0').filter(Boolean);
}
// A modified or untracked input is not described by the index identities.
export function describedByIndex(root) {
    return git(root, ['status', '--porcelain', '-z', '--untracked-files=all', '--', ...compilerInputPatterns]).length === 0;
}
export function emitCacheKey(root) {
    if (!describedByIndex(root))
        throw new Error('Compiler inputs differ from the Git index');
    const hash = createHash('sha256').update(format + '\0');
    // Mode, blob and stage of each input; the status tag separates entries that
    // a sparse checkout left out of the working tree.
    hash.update(git(root, ['ls-files', '-s', '-t', '-z', '--', ...compilerInputPatterns]));
    // An independently installed dependency tree can satisfy a compiler path
    // mapping. Its lock is tracked above; its presence is part of the inputs.
    for (const lock of records(git(root, ['ls-files', '-z', '--', 'package-lock.json', '*/package-lock.json']))) {
        const directory = dirname(lock);
        if (directory !== '.')
            hash.update(`${directory}\0${existsSync(join(root, directory, 'node_modules')) ? 1 : 0}\0`);
    }
    return hash.digest('hex');
}
// The emit location of every tracked module. Not all of them are compiled.
export function emitLocations(root) {
    const tracked = new Set(records(git(root, ['ls-files', '-z'])));
    const locations = [];
    for (const input of tracked) {
        const match = /^(.+)\.([mc])ts$/u.exec(input);
        if (!match || match[1].endsWith('.d'))
            continue;
        for (const output of [`${match[1]}.${match[2]}js`, `${match[1]}.d.${match[2]}ts`]) {
            if (!tracked.has(output))
                locations.push(output);
        }
    }
    return locations.sort();
}
function emitted(root) {
    const entries = [];
    for (const path of emitLocations(root)) {
        const status = lstatSync(join(root, path), { throwIfNoEntry: false });
        if (!status)
            continue;
        if (!status.isFile())
            throw new Error(`Emit location is not a regular file: ${path}`);
        entries.push({ path, mode: status.mode & 0o777, size: status.size });
    }
    return entries;
}
export function saveArchive(root, archive, key) {
    const entries = emitted(root);
    if (!entries.length)
        throw new Error('No emitted TypeScript output to save');
    mkdirSync(dirname(archive), { recursive: true });
    const partial = `${archive}.partial`;
    const file = openSync(partial, 'w', 0o600);
    try {
        writeSync(file, `${format}\n${JSON.stringify({ key, entries })}\n`);
        for (const entry of entries) {
            const bytes = readFileSync(join(root, entry.path));
            if (bytes.length !== entry.size)
                throw new Error(`Emit changed while it was saved: ${entry.path}`);
            writeSync(file, bytes);
        }
    }
    catch (error) {
        closeSync(file);
        rmSync(partial, { force: true });
        throw error;
    }
    closeSync(file);
    renameSync(partial, archive);
    return entries.length;
}
// Validate the complete archive before the first write. Emit locations that
// the archive does not hold are removed, so no earlier output can remain.
export function restoreArchive(root, archive, key) {
    const bytes = readFileSync(archive);
    const first = bytes.indexOf(10), second = bytes.indexOf(10, first + 1);
    if (first < 0 || second < 0 || bytes.subarray(0, first).toString('utf8') !== format) {
        throw new Error('Unknown TypeScript emit archive format');
    }
    const header = JSON.parse(bytes.subarray(first + 1, second).toString('utf8'));
    if (header.key !== key)
        throw new Error('TypeScript emit archive belongs to other compiler inputs');
    const locations = new Set(emitLocations(root)), seen = new Set();
    if (!Array.isArray(header.entries) || !header.entries.length)
        throw new Error('Empty TypeScript emit archive');
    const entries = header.entries;
    let offset = second + 1;
    for (const entry of entries) {
        if (!entry || typeof entry.path !== 'string' || !locations.has(entry.path) || seen.has(entry.path)) {
            throw new Error(`Unexpected TypeScript emit archive entry: ${String(entry?.path)}`);
        }
        if (!Number.isSafeInteger(entry.size) || entry.size < 0 || ![0o644, 0o755].includes(entry.mode)) {
            throw new Error(`Invalid TypeScript emit archive entry: ${entry.path}`);
        }
        seen.add(entry.path);
        offset += entry.size;
    }
    if (offset !== bytes.length)
        throw new Error('Truncated TypeScript emit archive');
    for (const path of locations)
        if (!seen.has(path))
            rmSync(join(root, path), { force: true });
    offset = second + 1;
    for (const entry of entries) {
        const target = join(root, entry.path);
        rmSync(target, { force: true });
        writeFileSync(target, bytes.subarray(offset, offset + entry.size), { mode: entry.mode });
        // The requested mode is reduced by the process umask.
        chmodSync(target, entry.mode);
        offset += entry.size;
    }
    return entries.length;
}
function build(root) {
    const result = spawnSync('npm', ['run', 'build:typescript'], { cwd: root, stdio: 'inherit',
        shell: process.platform === 'win32' });
    if (result.error)
        throw result.error;
    if (result.status !== 0)
        process.exit(result.status ?? 1);
}
// `npm ci` enters here through the root `prepare` script. Without an archive
// path this is the ordinary build.
function prepare(root) {
    const archive = process.env.ACTQL_TYPESCRIPT_EMIT_ARCHIVE;
    let key = null;
    if (archive) {
        try {
            key = emitCacheKey(root);
        }
        catch (error) {
            console.error(`TypeScript emit reuse unavailable: ${error.message}`);
        }
    }
    if (archive && key && existsSync(archive)) {
        try {
            console.error(`Restored ${restoreArchive(root, archive, key)} emitted TypeScript files for inputs ${key}`);
            return;
        }
        catch (error) {
            console.error(`TypeScript emit restore refused, compiling instead: ${error.message}`);
        }
    }
    build(root);
    if (archive && key) {
        try {
            console.error(`Saved ${saveArchive(root, archive, key)} emitted TypeScript files for inputs ${key}`);
        }
        catch (error) {
            rmSync(archive, { force: true });
            console.error(`TypeScript emit was not saved: ${error.message}`);
        }
    }
}
function main() {
    const root = process.cwd(), [command, archive] = process.argv.slice(2);
    if (command === 'prepare' && !archive)
        return prepare(root);
    if (command === 'key' && !archive)
        return void console.log(emitCacheKey(root));
    if (command === 'save' && archive)
        return void console.log(saveArchive(root, resolve(archive), emitCacheKey(root)));
    if (command === 'restore' && archive)
        return void console.log(restoreArchive(root, resolve(archive), emitCacheKey(root)));
    console.error('Usage: typescript-emit-cache.mts prepare | key | save <archive> | restore <archive>');
    process.exit(2);
}
if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1]))
    main();
