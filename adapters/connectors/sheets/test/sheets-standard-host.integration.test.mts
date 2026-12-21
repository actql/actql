import {connect} from '../../../../packages/sdk/index.mjs';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connectEmbeddedLocal} from '../../../../adapters/host-node/embedded-local.mjs';
import {publishEffect as publishInstalledEffect,
  publishSource as publishInstalledSource} from '@actql/local-node';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {createPublishedSheetsSourceOpener} from './sheets-adopted-source.fixture.mjs';
import {registerSheetsAcceptance} from './sheets-public-acceptance.fixture.mjs';
import {fileURLToPath} from 'node:url';
// The existing Sheets gate owns the pure declaration/recovery regressions too.
// Packed acceptance continues to import only its portable public fixtures.
import './sheets-range-command.test.mjs';
import './sheets-clear-command.test.mjs';
import './sheets-clear-profile.test.mjs';
import '../../../host-common/captured-effect-dependency-schemas.test.mjs';

await registerSheetsAcceptance({connect, connectEmbeddedLocal,
  openInstalledRemoteHttpHost, publishInstalledSource, publishInstalledEffect,
  canonicalJson, fixtureCertificates, openHttpsExchangeFixture,
  openPublishedSource: createPublishedSheetsSourceOpener(
    fileURLToPath(new URL('../../../../scripts/fixtures/native-https-site-adoption.mjs', import.meta.url))),
  replayEntry: new URL('./sheets-replay-source.fixture.mjs', import.meta.url),
  scratch: fileURLToPath(new URL('../../../../_build/sheets-host/', import.meta.url))});
