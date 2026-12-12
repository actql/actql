import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {basename, join} from 'node:path';

export function registeredMoonCases(files: readonly string[], target: 'native' | 'js' = 'native') {
  const compiler = process.env.MOON_HOME ? join(process.env.MOON_HOME, 'bin', 'moonc') : 'moonc';
  assert.equal(new Set(files.map(file => basename(file))).size, files.length);
  const output = execFileSync(compiler, ['gen-test-info', '-json', '-target', target, ...files],
    {encoding: 'utf8', timeout: 5000});
  const {tests} = JSON.parse(output) as {tests: Record<string, {index: number; name: string}[]>};
  assert(tests && typeof tests === 'object');
  return new Map(files.map(file => [file, tests[basename(file)] ?? []]));
}
