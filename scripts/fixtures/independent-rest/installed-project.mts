import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
import {resolveInstalledCompletionModules} from '../external-rest/timed-installed-context.fixture.mjs';

// A Project supplies definition files. Resolve only the installed public clients
// and check their shared Host and SDK identity before executing any module.
export async function loadInstalledRestProject(consumerRoot: string) {
  const paths = await resolveInstalledCompletionModules(consumerRoot);
  assert.equal(createRequire(paths.node).resolve('@actql/local-node'), paths.host,
    'StandardRestHostNamespaceMismatch');
  const {connect}: typeof import('@actql/node') = await import(pathToFileURL(paths.node).href);
  const {publishSource}: typeof import('@actql/local-node') = await import(pathToFileURL(paths.host).href);
  const publicSdk: typeof import('@actql/sdk') = await import(pathToFileURL(paths.sdk).href);
  assert.equal(typeof connect, 'function');
  assert.equal(typeof publishSource, 'function');
  assert.equal(typeof publicSdk.getSubmissionInput, 'function');
  return {connect, publishSource, publicSdk, paths};
}
