import test from 'node:test';
import * as source from './result-access.mjs';
import {loadResultDeliveryRuntime} from './result-delivery-store.mjs';
import {runtimeCore} from './runtime-core.mjs';
import {deliveryAcceptanceCases} from '../../scripts/fixtures/result-delivery-acceptance.mjs';

const control = runtimeCore(await loadResultDeliveryRuntime()).publicationControl;

for (const [name, run] of Object.entries(deliveryAcceptanceCases)) {
  test(name, () => run(source, control));
}
