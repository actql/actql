import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {join} from 'node:path';
import {promisify} from 'node:util';
import {nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {connect} from '../../../../packages/sdk/index.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect as connectLocal} from '@actql/node';
import {publishEffect as publishInstalledEffect,
  publishSource as publishInstalledSource} from '@actql/local-node';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {createPublishedSheetsSiteAdopter} from './sheets-adopted-source.fixture.mjs';
import {registerSheetsAcceptance} from './sheets-public-acceptance.fixture.mjs';
import {fileURLToPath} from 'node:url';

await registerSheetsAcceptance({connect, connectLocal,
  openInstalledRemoteHttpHost, publishInstalledSource, publishInstalledEffect,
  canonicalJson, fixtureCertificates, openHttpsExchangeFixture,
  async approveLocal(directory, checkpoint, token) {
    const binary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
    const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')));
    const runtime = await nativeLocalAdoptionRuntimeForTest(artifactDirectory);
    assert(binary && runtime, 'Use the same Native CLI and Local runtime as adoption');
    const {stdout} = await promisify(execFile)(binary, ['--mode', 'local', '--config-root', join(directory, 'source'),
      '--config-file', 'config.json', 'approve', checkpoint, '--wait', '--json'], {
      cwd: directory, timeout: 20_000,
      env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime, ACTQL_TEST_SHEETS_TOKEN: token},
    });
    return JSON.parse(stdout);
  },
  adoptPublishedSite: createPublishedSheetsSiteAdopter(
    fileURLToPath(new URL('../../../../scripts/fixtures/native-https-site-adoption.mjs', import.meta.url))),
  replayEntry: new URL('./sheets-replay-source.fixture.mjs', import.meta.url),
  scratch: fileURLToPath(new URL('../../../../_build/sheets-host/', import.meta.url))});
