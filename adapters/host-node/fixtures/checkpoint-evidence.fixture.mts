import {createHash} from 'node:crypto';
import {lstat, mkdir} from 'node:fs/promises';
import {join} from 'node:path';
import {installRemoteCheckpoints as install} from './retired-checkpoint-installation.fixture.mjs';
import {openNodeEvidenceKey} from '../local-continuation-evidence.mjs';

// These tests construct a private Checkpoint Store without the installed Host
// assembly. Provision its original on setup and pass that Store's authority.
export function installRemoteCheckpoints(options: Parameters<typeof install>[0]) {
  return install({...options, async contentEvidence() {
    const directory = join(options.root, 'checkpoints');
    const storeAuthorityCid = `sha256:${createHash('sha256').update(directory).digest('hex')}`;
    try {await lstat(directory);}
    catch (cause) {
      if ((cause as NodeJS.ErrnoException).code !== 'ENOENT') throw cause;
      await mkdir(options.root, {recursive: true, mode: 0o700});
      const key = await openNodeEvidenceKey(directory, storeAuthorityCid, {mode: 'fresh'});
      key.fill(0);
    }
    return {storeAuthorityCid};
  }});
}
