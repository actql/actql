# Adopted Delivery authorization and CI fixtures

Pre-change source is `d374fadf060177e0ef3884d813660608b90751e7`. The CI 930 distribution log reported four Local failures at cases 473–476. The fixture toggled a wrapper around `createLocalReadAuthorizations`. The public Local client now calls `clientInstalledLocalDeliveryAttempt` in Common and never entered that wrapper.

## Retained public coverage

- Local now withdraws Result read permission in the fixture's adopted Account file and restores the exact original bytes. A known and an absent DeliveryAttempt both return `ResultAccessDenied` under the changed Account. Restoring the original Account makes the original observation available again. The normal, before-COMMIT and after-COMMIT cases still check the original Run, receipt or its absence, and the existing physical read and admission counts.
- HTTPS continues to withdraw the real `currentAccount` callback used by configured HTTPS. The same found and absent attempts are refused. The public lookup-failure test retains the five HTTPS transport reply faults and also checks how the SDK explains actual Account denial for both entrances.
- The Common [Delivery observation tests](../../src/client_local_run/sdk_read_delivery_observation_wbtest.mbt) retain the current publisher check after head observation and distinguish a confirmed miss from invalid or unavailable Store evidence.

## Retired fixture behavior

The Local `lookupFailures` mode previously tried to inject lost, future, malformed, and foreign DeliveryAttempt replies through `createNodeInProcessClientHost`. The shared Local client does not use that transport. The test now exercises a real Local refusal and checks the same original-reference and non-disclosure guarantees. The [SDK reply tests](../../packages/sdk/delivery-lookup-failure.test.mts) still exercise malformed and foreign replies, protocol interpretation, and lost or failed exchanges. The legacy observation ingress hooks used by other fixture modes remain.

The 121-row capacity cases are still enrolled with their original expectations. The focused Local and HTTPS rows cases fail first because the saved prepared and authorization records agree on the adopted policy CID `sha256:82b342f2e44d864077b1246f4fd457acea9293d72b35e0c874f30be8c6a2e965`, while the fixture expects the old synthetic `sha256:2a787ad72e33a9c5f5932f7678ee43f2e9778408ca42055cd121244688ffca9f`. A separate diagnostic proceeding past that assertion read all 121 rows with no hit on `prepareLocalPayloadReader` in either entrance. The capacity cases still need a real physical interruption after the original 120-row prefix. The patch replaces their old Account toggle with the shared withdrawal helper and leaves the physical fault and assertions in place.
