import {copyFileSync, mkdirSync, mkdtempSync, rmSync, symlinkSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = new URL('../../', import.meta.url);

export function withUnselectedProviderEntry<Result>(entry: string, consume: (entry: string) => Result): Result {
  // Node resolves the optional package from the actual entry. Use an entry
  // outside the workspace's workspace-package links, while it imports the
  // same scoped implementation and only the intended relative SDK module.
  const directory = mkdtempSync(join(tmpdir(), 'actql-unselected-sdk-'));
  const entryPath = join(directory, 'adapters/host-node', basename(entry));
  try {
    mkdirSync(dirname(entryPath), {recursive: true});
    copyFileSync(entry, entryPath);
    for (const source of [
      'adapters/host-node/infer-trusted-runtime-view.mjs',
      'adapters/host-node/installed-model.mjs',
      'packages/provider-ai-sdk/_internal/openai-chat.mjs',
    ]) {
      const destination = join(directory, source);
      mkdirSync(dirname(destination), {recursive: true});
      symlinkSync(fileURLToPath(new URL(source, root)), destination, 'file');
    }
    return consume(entryPath);
  } finally {
    rmSync(directory, {recursive: true, force: true});
  }
}
