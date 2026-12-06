import {execFileSync} from 'node:child_process';

// A gitlink names another repository, even when its checkout is populated.
// Collectors use the index mode so ordinary paths keep their existing checks.
export function excludeGitlinks(repository: string, paths: readonly string[], env = process.env) {
  const entries = execFileSync('git', ['ls-files', '--stage', '-z'],
    {cwd: repository, env, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024}).split('\0');
  const gitlinks = new Set(entries.filter(entry => entry.startsWith('160000 '))
    .map(entry => entry.slice(entry.indexOf('\t') + 1)));
  return paths.filter(path => !gitlinks.has(path));
}
