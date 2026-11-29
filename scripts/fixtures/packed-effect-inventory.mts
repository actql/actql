import {connect} from '@actql/sdk';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {publishEffect} from '@actql/local-node';
import type * as Acceptance from './installed-effect-inventory-acceptance.mjs';

const {runInstalledEffectInventoryAcceptance}: typeof Acceptance = await import(
  new URL('./scripts/fixtures/installed-effect-inventory-acceptance.mjs', import.meta.url).href);

const result = await runInstalledEffectInventoryAcceptance({connect,
  openInstalledRemoteHttpHost, publishEffect});
console.log('PACKED_EFFECT_INVENTORY', JSON.stringify(result));
