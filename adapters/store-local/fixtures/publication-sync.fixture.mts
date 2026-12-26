import fs from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {dirname, join} from 'node:path';
import type {TestContext} from 'node:test';

export function interceptContentDirectorySync(t: TestContext, root: string,
    directory: 'physical-holdings' | 'objects' | 'prepared-custody', run: (sync: () => Promise<void>) => Promise<void>) {
  const path = join(root, 'publication', directory);
  interceptPublicationDirectorySync(t, root, (selected, sync) => selected === path ? run(sync) : sync());
}

export function interceptPublicationDirectorySync(t: TestContext, root: string,
    run: (path: string, sync: () => Promise<void>) => Promise<void>) {
  const publication = join(root, 'publication');
  const open = fs.open;
  const mock = t.mock.method(fs, 'open', async (...[filePath, ...args]: Parameters<typeof open>) => {
    const file = await open(filePath, ...args);
    if (typeof filePath === 'string' && (filePath === publication || dirname(filePath) === publication)) {
      const sync = file.sync.bind(file);
      file.sync = () => run(filePath, sync);
    }
    return file;
  });
  syncBuiltinESMExports();
  t.after(() => {
    mock.mock.restore();
    syncBuiltinESMExports();
  });
}
