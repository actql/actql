import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import type {Dirent} from 'node:fs';
import {lstat, readFile, readdir} from 'node:fs/promises';
import {relative, resolve} from 'node:path';

const isSdkDependency = (name: string) => name === 'ai' || name === '@actql/provider-ai-sdk' || name.startsWith('@ai-sdk/');

export const adoptedDirectModelCases = [
  'direct-project', 'direct-response-loss', 'direct-partial-raw', 'direct-complete-refusal',
] as const;

export function isAdoptedDirectModelCase(value: unknown): value is typeof adoptedDirectModelCases[number] {
  return adoptedDirectModelCases.some(caseId => caseId === value);
}

export const directProviderRefusalBody = 'Controlled provider unavailable';
export const directPartialResponseBody = 'Controll';

export const directChatRequest = JSON.stringify({max_tokens: 100, messages: [
  {content: 'Return the exact boolean.', role: 'system'},
  {content: '{"text":"first"}', role: 'user'},
], model: 'fixture-chat', n: 1, response_format: {
  json_schema: {name: 'actql_output', schema: {additionalProperties: false, properties: {answer: {type: 'boolean'}},
    required: ['answer'], type: 'object'}, strict: true}, type: 'json_schema',
}, stream: false, temperature: 0, top_p: 1});

export const directChatResponse = JSON.stringify({id: 'installed-1', object: 'chat.completion', created: 1,
  model: 'fixture-chat', choices: [{index: 0, message: {role: 'assistant', content: '{"answer":true}'},
    finish_reason: 'stop'}], usage: {prompt_tokens: 2, completion_tokens: 3, total_tokens: 5}});

export async function installedDirectDependencyClosure(modules: string) {
  const installed: string[] = [];
  const pending = [modules];
  async function inspect(entry: Dirent, directory: string, scope = '') {
    assert(entry.isDirectory(), 'Direct HTTP package ownership requires a real installed directory');
    const path = resolve(directory, entry.name);
    const manifest = JSON.parse(await readFile(resolve(path, 'package.json'), 'utf8'));
    assert.equal(typeof manifest.name, 'string');
    assert.equal(typeof manifest.version, 'string');
    const requested = scope + entry.name;
    assert(!isSdkDependency(requested) && !isSdkDependency(manifest.name),
      'SDK-free installation contains ' + relative(modules, path));
    const dependencies = ['dependencies', 'optionalDependencies', 'peerDependencies']
      .flatMap(field => Object.keys(manifest[field] ?? {})).sort();
    assert(!dependencies.some(isSdkDependency), 'SDK-free installation declares a dependency on AI SDK in ' + manifest.name);
    installed.push(JSON.stringify([relative(modules, path), manifest.name, manifest.version, dependencies]));
    pending.push(resolve(path, 'node_modules'));
  }
  for (const directory of pending) {
    const status = await lstat(directory).catch(error => {
      if ((error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
      throw error;
    });
    if (status === undefined) continue;
    assert(status.isDirectory(), 'Direct HTTP dependency tree must be a real installed directory');
    const entries = await readdir(directory, {withFileTypes: true});
    for (const entry of entries) {
      if (entry.name.startsWith('.')) continue;
      if (entry.name.startsWith('@')) {
        assert(entry.isDirectory(), 'Direct HTTP package scope must be a real installed directory');
        const scope = resolve(directory, entry.name);
        for (const child of await readdir(scope, {withFileTypes: true})) {
          await inspect(child, scope, entry.name + '/');
        }
      } else await inspect(entry, directory);
    }
  }
  assert(installed.length > 0);
  return {packages: installed.length, sha256: createHash('sha256').update(installed.sort().join('\n')).digest('hex')};
}
