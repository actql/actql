// Project the build-checked definition into the existing finite GET wire
// and the immutable request data used by the adapter.
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {admitDeclaredList} from './connector-declared-list.mjs';

export function generateNotionUserListReadWire(root: string, write = false) {
  const input = join(root, 'src/connectors/notion/user-list-request.json');
  const output = join(root, 'adapters/connectors/notion/site/user-list-read-wire.generated.mjs');
  const declaration = join(root, 'adapters/connectors/notion/site/user-list-read-wire.generated.d.mts');
  const {operation, read, pagination} = admitDeclaredList(JSON.parse(readFileSync(input, 'utf8')));
  assert('pageSize' in read && read.fixed === undefined, 'Invalid Notion user-list request DATA');
  const wire = JSON.stringify(read);
  const quote = (value: unknown) => JSON.stringify(value);
  const header = '// Generated from src/connectors/notion/user-list-request.json; edit that original asset.\n';
  const generated = header + `export const notionUserListReadWire = ${quote(wire)};\n` +
    `export const notionUserListOperation = ${quote(operation)};\n` +
    'export const notionUserListRequest = Object.freeze({\n' +
    `  read: Object.freeze({method: ${quote(read.method)}, path: ${quote(read.path)},\n` +
    `    pageSize: Object.freeze(${quote(read.pageSize)}), versionHeader: Object.freeze(${quote(read.versionHeader)})}),\n` +
    `  pagination: Object.freeze({kind: ${quote(pagination.kind)}, items: Object.freeze(${quote(pagination.items)}),\n` +
    `    next: Object.freeze(${quote(pagination.next)}), parameter: ${quote(pagination.parameter)}}),\n` +
    '});\n';
  const generatedDeclaration = header + 'export declare const notionUserListReadWire: string;\n' +
    `export declare const notionUserListOperation: ${quote(operation)};\n` +
    'export declare const notionUserListRequest: Readonly<{\n' +
    "  read: Readonly<{method: 'GET'; path: string; pageSize: Readonly<{parameter: string; limit: number}>;\n" +
    '    versionHeader: Readonly<{name: string; value: string}>}>;\n' +
    "  pagination: Readonly<{kind: 'cursor'; items: readonly string[]; next: readonly string[]; parameter: string}>;\n" +
    '}>;\n';
  for (const [file, expected] of [[output, generated], [declaration, generatedDeclaration]]) {
    if (write) writeFileSync(file, expected);
    else assert.equal(readFileSync(file, 'utf8'), expected, `Stale original Notion user-list read wire: ${file}`);
  }
  return {input, output};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  assert(args.length === 1 && ['--check', '--write'].includes(args[0]), 'Select --check or --write');
  generateNotionUserListReadWire(fileURLToPath(new URL('../', import.meta.url)), args[0] === '--write');
}
